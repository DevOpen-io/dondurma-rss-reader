import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

/// Matches keyword-rule patterns that could backtrack for a long time
/// (repeated variable groups, several variable quantifiers) off the calling
/// isolate, with a time budget per match.
///
/// A synchronous `RegExp.hasMatch` cannot be interrupted and a
/// `Future.timeout` around it never fires while it runs. Matching therefore
/// happens in one long-lived worker isolate; when a single match exceeds
/// [perMatchBudget], the worker is killed (`Isolate.kill` stops a running
/// regexp, in JIT and AOT) and that rule is marked [isTooSlow] for the
/// session. The rule itself is never changed or deleted — the caller shows
/// its state and the user edits or removes it.
///
/// [verdict] is a synchronous cache lookup: an unknown verdict is queued for
/// the worker and reads as null (not decided yet). When verdicts or rule
/// states change, [version] increments so list filters can recompute.
class BoundedRegexMatcher {
  BoundedRegexMatcher({
    this.perMatchBudget = const Duration(milliseconds: 250),
    this.cacheCapacity = 100000,
  });

  static BoundedRegexMatcher instance = BoundedRegexMatcher();

  /// Longest one match may run before its rule counts as too slow.
  final Duration perMatchBudget;

  /// Most verdicts kept; the oldest are dropped beyond it.
  final int cacheCapacity;

  /// Increments when verdicts land or a rule is found too slow.
  final ValueNotifier<int> version = ValueNotifier(0);

  final _verdicts = <String, bool>{};
  final _tooSlow = <String>{};
  final _queue = Queue<_Job>();
  final _queued = <String>{};

  _Worker? _worker;
  List<_Job> _inFlight = const [];
  int _acked = 0;
  Timer? _watchdog;
  Stopwatch? _sinceProgress;
  Timer? _notify;
  Completer<void>? _idle;
  bool _disposed = false;
  bool _scheduled = false;

  /// Whether [pattern] has been found too slow this session.
  bool isTooSlow(String pattern) => _tooSlow.contains(pattern);

  /// Cached verdict of [pattern] on [title] (and [description] unless
  /// [titleOnly]); null while it is not known yet, in which case it is
  /// queued. A too-slow pattern reads as false.
  bool? verdict(
    String pattern, {
    required String title,
    required String description,
    required bool titleOnly,
  }) {
    if (_tooSlow.contains(pattern)) return false;
    final key = _key(pattern, title, titleOnly ? null : description);
    final cached = _verdicts[key];
    if (cached != null) return cached;
    if (!_disposed && _queued.add(key)) {
      _queue.add(_Job(key, pattern, title, titleOnly ? null : description));
      _schedule();
    }
    return null;
  }

  /// Completes when every queued match has a verdict (or its rule was found
  /// too slow).
  Future<void> idle() {
    if (_queue.isEmpty && _inFlight.isEmpty) return Future.value();
    return (_idle ??= Completer<void>()).future;
  }

  /// Stops the worker and drops pending work. Pending verdicts stay unknown.
  Future<void> dispose() async {
    _disposed = true;
    _queue.clear();
    _queued.clear();
    _inFlight = const [];
    _watchdog?.cancel();
    _notify?.cancel();
    _worker?.kill();
    _worker = null;
    _completeIdle();
  }

  static String _key(String pattern, String title, String? description) =>
      '${pattern.length}:$pattern\u0000${title.length}:${title.hashCode}'
      '\u0000${description?.length ?? -1}:${description?.hashCode ?? 0}';

  void _schedule() {
    if (_scheduled || _inFlight.isNotEmpty) return;
    _scheduled = true;
    // Batches every lookup made in one synchronous pass (a whole list
    // filter) into one worker job.
    scheduleMicrotask(() {
      _scheduled = false;
      unawaited(_dispatch());
    });
  }

  Future<void> _dispatch() async {
    if (_disposed || _inFlight.isNotEmpty) return;
    final batch = <_Job>[];
    while (_queue.isNotEmpty) {
      final job = _queue.removeFirst();
      if (_tooSlow.contains(job.pattern)) {
        _queued.remove(job.key);
        continue;
      }
      batch.add(job);
    }
    if (batch.isEmpty) {
      _completeIdle();
      return;
    }
    _inFlight = batch;
    _acked = 0;
    final worker = _worker ??= await _Worker.spawn(_onResult);
    if (_disposed) return;
    _sinceProgress = Stopwatch()..start();
    _watchdog?.cancel();
    final tick = Duration(
      microseconds: (perMatchBudget.inMicroseconds ~/ 4).clamp(1000, 100000),
    );
    _watchdog = Timer.periodic(tick, (_) => _checkStall());
    worker.send([
      for (final j in batch) [j.pattern, j.title, j.description],
    ]);
  }

  void _onResult(Object? message) {
    if (_disposed || message is! bool || _acked >= _inFlight.length) return;
    final job = _inFlight[_acked++];
    _queued.remove(job.key);
    _store(job.key, message);
    _sinceProgress?.reset();
    if (_acked == _inFlight.length) _finishBatch();
  }

  void _checkStall() {
    final since = _sinceProgress;
    if (since == null || since.elapsed <= perMatchBudget) return;
    // The match after the last answer has run past its budget: its rule
    // is too slow. Kill the worker (stops the running regexp) and requeue
    // the rest of the batch on a fresh one.
    final stuck = _inFlight[_acked];
    _tooSlow.add(stuck.pattern);
    debugPrint('Keyword rule exceeded its match budget and is paused.');
    _worker?.kill();
    _worker = null;
    for (final job in _inFlight.skip(_acked)) {
      _queued.remove(job.key);
      if (!_tooSlow.contains(job.pattern) && _queued.add(job.key)) {
        _queue.add(job);
      }
    }
    _finishBatch();
  }

  void _finishBatch() {
    _watchdog?.cancel();
    _watchdog = null;
    _sinceProgress = null;
    _inFlight = const [];
    _notifySoon();
    if (_queue.isEmpty) {
      _completeIdle();
    } else {
      _schedule();
    }
  }

  void _store(String key, bool value) {
    _verdicts[key] = value;
    if (_verdicts.length > cacheCapacity) {
      final drop = _verdicts.length - cacheCapacity + cacheCapacity ~/ 10;
      final old = _verdicts.keys.take(drop).toList();
      for (final k in old) {
        _verdicts.remove(k);
      }
    }
  }

  void _notifySoon() {
    // One rebuild for a burst of answers rather than one per verdict.
    _notify ??= Timer(Duration.zero, () {
      _notify = null;
      if (!_disposed) version.value++;
    });
  }

  void _completeIdle() {
    final idle = _idle;
    _idle = null;
    if (idle != null && !idle.isCompleted) idle.complete();
  }

  @visibleForTesting
  bool get debugHasWorker => _worker != null;

  @visibleForTesting
  int get debugCacheSize => _verdicts.length;
}

class _Job {
  _Job(this.key, this.pattern, this.title, this.description);
  final String key;
  final String pattern;
  final String title;
  final String? description;
}

/// The worker isolate: compiles each pattern once and answers one bool per
/// match, in order, so the caller always knows which match is running.
class _Worker {
  _Worker._(this._isolate, this._commands, this._results);

  final Isolate _isolate;
  final SendPort _commands;
  final ReceivePort _results;

  static Future<_Worker> spawn(void Function(Object?) onResult) async {
    final results = ReceivePort();
    final ready = Completer<SendPort>();
    results.listen((message) {
      if (message is SendPort) {
        ready.complete(message);
      } else {
        onResult(message);
      }
    });
    final isolate = await Isolate.spawn(
      _main,
      results.sendPort,
      debugName: 'keyword-regex',
    );
    return _Worker._(isolate, await ready.future, results);
  }

  void send(List<List<String?>> jobs) => _commands.send(jobs);

  void kill() {
    _isolate.kill(priority: Isolate.immediate);
    _results.close();
  }

  static void _main(SendPort results) {
    final commands = ReceivePort();
    results.send(commands.sendPort);
    final compiled = <String, RegExp>{};
    commands.listen((message) {
      for (final job in message as List) {
        final [pattern as String, title as String, description] =
            job as List<Object?>;
        final regex = compiled[pattern] ??= RegExp(
          pattern,
          caseSensitive: false,
          unicode: true,
        );
        results.send(
          regex.hasMatch(title) ||
              (description is String && regex.hasMatch(description)),
        );
      }
    });
  }
}
