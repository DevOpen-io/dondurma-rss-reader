import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'owner_bound_isolate.dart';

/// Matches keyword-rule patterns that could backtrack for a long time off
/// the calling isolate, with a time budget per match.
///
/// A synchronous `RegExp.hasMatch` cannot be interrupted and a
/// `Future.timeout` around it never fires while it runs. Matching therefore
/// happens in one long-lived worker isolate; when a single match exceeds
/// [perMatchBudget], the worker is killed (`Isolate.kill` stops a running
/// regexp, in JIT and AOT) and that rule is marked [isTooSlow] for the
/// session. A pattern that makes the worker fail is marked [isBroken]. The
/// rule itself is never changed or deleted — the caller shows its state and
/// the user edits or removes it.
///
/// Two ways to ask:
/// - [verdict]: a synchronous cache lookup for display filters; an unknown
///   verdict is queued and reads as null (not decided yet). When verdicts or
///   rule states change, [version] increments so list filters recompute.
/// - [request]: a future that completes with the verdict, or fails with
///   [MatchUnavailable] (worker unusable, matcher disposed). One-shot
///   decisions (cache membership) use it and never act on a pending value.
///
/// Verdicts are keyed by the full pattern and texts (record equality), never
/// by hashes. Every queue is bounded: [maxQueued] pending matches (beyond it
/// [verdict] does not queue — the list asks again on its next pass — and
/// [request] waits for room), [maxBatch] matches per worker message,
/// [cacheCapacity] cached verdicts (least recently used dropped first) and
/// [maxCompiled] compiled patterns in the worker.
class BoundedRegexMatcher {
  BoundedRegexMatcher({
    this.perMatchBudget = const Duration(milliseconds: 250),
    this.cacheCapacity = 100000,
    this.maxQueued = 20000,
    this.maxBatch = 256,
    this.maxCompiled = 256,
    this.startTimeout = const Duration(seconds: 10),
    @visibleForTesting this.debugSpawn,
  });

  static BoundedRegexMatcher instance = BoundedRegexMatcher();

  /// Longest one match may run before its rule counts as too slow.
  final Duration perMatchBudget;

  /// Most verdicts kept; the least recently used are dropped beyond it.
  final int cacheCapacity;

  /// Most matches waiting for the worker.
  final int maxQueued;

  /// Most matches sent to the worker in one message.
  final int maxBatch;

  /// Most compiled patterns the worker keeps.
  final int maxCompiled;

  /// Longest the worker may take to start.
  final Duration startTimeout;

  /// Test seam replacing the worker spawn.
  final Future<Isolate> Function(SendPort results)? debugSpawn;

  /// Increments when verdicts land or a rule is found too slow or broken.
  final ValueNotifier<int> version = ValueNotifier(0);

  // Insertion-ordered: removal + re-insert moves a key to the young end.
  final _verdicts = <_Key, bool>{};
  final _tooSlow = <String>{};
  final _broken = <String>{};
  final _queue = Queue<_Job>();
  final _queued = <_Key, _Job>{};
  final _room = Queue<Completer<void>>();

  _Worker? _worker;
  Future<_Worker?>? _starting;
  List<_Job> _inFlight = const [];
  int _acked = 0;
  int _batchId = 0;
  Timer? _watchdog;
  Stopwatch? _sinceProgress;
  Timer? _notify;
  Completer<void>? _idle;
  bool _disposed = false;
  bool _scheduled = false;

  /// Whether [pattern] has been found too slow this session.
  bool isTooSlow(String pattern) => _tooSlow.contains(pattern);

  /// Whether [pattern] made the worker fail (it could not be matched).
  bool isBroken(String pattern) => _broken.contains(pattern);

  bool _paused(String pattern) =>
      _tooSlow.contains(pattern) || _broken.contains(pattern);

  /// Cached verdict of [pattern] on [title] (and [description] unless
  /// [titleOnly]); null while it is not known yet, in which case it is
  /// queued (when there is room). A paused pattern reads as false.
  bool? verdict(
    String pattern, {
    required String title,
    required String description,
    required bool titleOnly,
  }) {
    if (_paused(pattern)) return false;
    final key = (pattern, title, titleOnly ? null : description);
    final cached = _hit(key);
    if (cached != null) return cached;
    if (!_disposed && !_queued.containsKey(key) && _pending < maxQueued) {
      _enqueue(_Job(key));
    }
    return null;
  }

  /// The verdict of [pattern] on [title] (and [description] unless
  /// [titleOnly]) once matched — false for a paused pattern. Fails with
  /// [MatchUnavailable] when no verdict can be obtained.
  Future<bool> request(
    String pattern, {
    required String title,
    required String description,
    required bool titleOnly,
  }) async {
    if (_paused(pattern)) return false;
    final key = (pattern, title, titleOnly ? null : description);
    final cached = _hit(key);
    if (cached != null) return cached;
    while (!_disposed && _pending >= maxQueued && !_queued.containsKey(key)) {
      final room = Completer<void>();
      _room.add(room);
      await room.future;
    }
    if (_disposed) throw const MatchUnavailable();
    final job = _queued[key] ?? _enqueue(_Job(key));
    final waiter = Completer<bool>();
    job.waiters.add(waiter);
    return waiter.future;
  }

  int get _pending => _queue.length + _inFlight.length - _acked;

  _Job _enqueue(_Job job) {
    _queued[job.key] = job;
    _queue.add(job);
    _schedule();
    return job;
  }

  bool? _hit(_Key key) {
    final cached = _verdicts.remove(key);
    if (cached != null) _verdicts[key] = cached;
    return cached;
  }

  /// Completes when every queued match has a verdict (or its rule was
  /// paused, or the matcher gave up on it).
  Future<void> idle() {
    if (_queue.isEmpty && _inFlight.isEmpty) return Future.value();
    return (_idle ??= Completer<void>()).future;
  }

  /// Stops the worker and fails pending requests with [MatchUnavailable].
  Future<void> dispose() async {
    _disposed = true;
    _fail([..._inFlight.skip(_acked), ..._queue]);
    _queue.clear();
    _queued.clear();
    _inFlight = const [];
    _watchdog?.cancel();
    _notify?.cancel();
    _worker?.kill();
    _worker = null;
    _wakeRoom();
    _completeIdle();
  }

  void _schedule() {
    if (_scheduled || _inFlight.isNotEmpty) return;
    _scheduled = true;
    // Batches every lookup made in one synchronous pass (a whole list
    // filter) into worker jobs of at most [maxBatch].
    scheduleMicrotask(() {
      _scheduled = false;
      unawaited(_dispatch());
    });
  }

  Future<void> _dispatch() async {
    if (_disposed || _inFlight.isNotEmpty) return;
    final batch = <_Job>[];
    while (_queue.isNotEmpty && batch.length < maxBatch) {
      final job = _queue.removeFirst();
      if (_paused(job.key.$1)) {
        _queued.remove(job.key);
        _resolve(job, false);
        continue;
      }
      batch.add(job);
    }
    _wakeRoom();
    if (batch.isEmpty) {
      _completeIdle();
      return;
    }
    _inFlight = batch;
    _acked = 0;
    final id = ++_batchId;
    final worker = await _ensureWorker();
    if (_disposed) {
      worker?.kill();
      return;
    }
    if (worker == null) {
      // The worker could not start: these matches cannot be decided now.
      // Fail them explicitly; display lookups ask again later.
      _fail(batch);
      for (final job in batch) {
        _queued.remove(job.key);
      }
      _inFlight = const [];
      _completeIdleIfDone();
      return;
    }
    _sinceProgress = Stopwatch()..start();
    _watchdog?.cancel();
    final tick = Duration(
      microseconds: (perMatchBudget.inMicroseconds ~/ 4).clamp(1000, 100000),
    );
    _watchdog = Timer.periodic(tick, (_) => _checkStall());
    worker.send(id, maxCompiled, [
      for (final j in batch) [j.key.$1, j.key.$2, j.key.$3],
    ]);
  }

  Future<_Worker?> _ensureWorker() {
    final worker = _worker;
    if (worker != null) return Future.value(worker);
    return _starting ??=
        _Worker.spawn(
          onResult: _onResult,
          onExit: _onWorkerExit,
          timeout: startTimeout,
          spawn: debugSpawn,
        ).then<_Worker?>(
          (w) {
            _starting = null;
            if (_disposed) {
              w.kill();
              return null;
            }
            return _worker = w;
          },
          onError: (Object _) {
            _starting = null;
            debugPrint('Keyword matching worker could not start.');
            return null;
          },
        );
  }

  void _onResult(int batch, Object? message) {
    // A message of an earlier batch (a killed worker's last words) or after
    // the batch ended is stale.
    if (_disposed || batch != _batchId || message is! bool) return;
    if (_acked >= _inFlight.length) return;
    final job = _inFlight[_acked++];
    _queued.remove(job.key);
    _store(job.key, message);
    _resolve(job, message);
    _sinceProgress?.reset();
    if (_acked == _inFlight.length) _finishBatch();
  }

  /// The worker died on its own: an uncaught error while matching (a
  /// pattern it cannot run) or an unexpected exit. The match it was on
  /// marks its pattern broken; the rest of the batch runs again.
  void _onWorkerExit() {
    _worker = null;
    if (_disposed || _inFlight.isEmpty) return;
    _abandonBatch(_broken, 'could not be matched');
  }

  void _checkStall() {
    final since = _sinceProgress;
    if (since == null || since.elapsed <= perMatchBudget) return;
    // The match after the last answer has run past its budget: its rule
    // is too slow. Kill the worker (stops the running regexp) and requeue
    // the rest of the batch on a fresh one.
    _worker?.kill();
    _worker = null;
    _abandonBatch(_tooSlow, 'exceeded its match budget');
  }

  void _abandonBatch(Set<String> mark, String why) {
    final stuck = _inFlight[_acked];
    mark.add(stuck.key.$1);
    debugPrint('Keyword rule $why and is paused.');
    final rest = _inFlight.skip(_acked).toList();
    _batchId++; // anything still in flight from that worker is stale
    for (final job in rest) {
      if (_paused(job.key.$1)) {
        _queued.remove(job.key);
        _resolve(job, false);
      } else {
        _queue.addFirst(job);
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

  void _store(_Key key, bool value) {
    _verdicts[key] = value;
    if (_verdicts.length > cacheCapacity) {
      final drop = _verdicts.length - cacheCapacity + cacheCapacity ~/ 10;
      final old = _verdicts.keys.take(drop).toList();
      for (final k in old) {
        _verdicts.remove(k);
      }
    }
  }

  void _resolve(_Job job, bool value) {
    for (final w in job.waiters) {
      if (!w.isCompleted) w.complete(value);
    }
    job.waiters.clear();
  }

  void _fail(Iterable<_Job> jobs) {
    for (final job in jobs) {
      for (final w in job.waiters) {
        if (!w.isCompleted) w.completeError(const MatchUnavailable());
      }
      job.waiters.clear();
    }
  }

  void _wakeRoom() {
    while (_room.isNotEmpty && (_disposed || _pending < maxQueued)) {
      _room.removeFirst().complete();
    }
  }

  void _notifySoon() {
    // One rebuild for a burst of answers rather than one per verdict.
    _notify ??= Timer(Duration.zero, () {
      _notify = null;
      if (!_disposed) version.value++;
    });
  }

  void _completeIdleIfDone() {
    if (_queue.isEmpty && _inFlight.isEmpty) {
      _completeIdle();
    } else {
      _schedule();
    }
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

  @visibleForTesting
  int get debugQueued => _queue.length;
}

/// A verdict could not be obtained: the worker cannot run, or the matcher
/// was disposed. Callers must not decide as if the rule did not match.
class MatchUnavailable implements Exception {
  const MatchUnavailable();
  @override
  String toString() => 'MatchUnavailable';
}

/// Pattern, title, and description (null: title only). Records compare
/// field by field, so equal keys mean equal texts — no hash collisions.
typedef _Key = (String, String, String?);

class _Job {
  _Job(this.key);
  final _Key key;
  final waiters = <Completer<bool>>[];
}

/// The worker isolate: compiles each pattern once (at most `maxCompiled`
/// kept) and answers one bool per match, in order, tagged with its batch,
/// so the caller always knows which match is running and drops stale ones.
class _Worker {
  _Worker._(this._isolate, this._commands, this._results, this._exits);

  final Isolate _isolate;
  final SendPort _commands;
  final ReceivePort _results;
  final ReceivePort _exits;
  bool _killed = false;

  static Future<_Worker> spawn({
    required void Function(int batch, Object? result) onResult,
    required void Function() onExit,
    required Duration timeout,
    Future<Isolate> Function(SendPort results)? spawn,
  }) async {
    final results = ReceivePort();
    final exits = ReceivePort();
    final ready = Completer<SendPort>();
    _Worker? worker;
    results.listen((message) {
      if (message is SendPort) {
        if (!ready.isCompleted) ready.complete(message);
      } else if (message is List && message.length == 2) {
        onResult(message[0] as int, message[1]);
      }
    });
    exits.listen((_) {
      if (!ready.isCompleted) {
        ready.completeError(StateError('worker exited while starting'));
      }
      final w = worker;
      if (w != null && !w._killed) {
        w._close();
        onExit();
      }
    });
    Isolate? isolate;
    try {
      isolate =
          await (spawn?.call(results.sendPort) ??
              Isolate.spawn(
                _main,
                (results.sendPort, Isolate.current.controlPort),
                debugName: 'keyword-regex',
                errorsAreFatal: true,
                onExit: exits.sendPort,
              ));
      if (spawn != null) isolate.addOnExitListener(exits.sendPort);
      final commands = await ready.future.timeout(timeout);
      return worker = _Worker._(isolate, commands, results, exits);
    } catch (_) {
      isolate?.kill(priority: Isolate.immediate);
      results.close();
      exits.close();
      rethrow;
    }
  }

  void send(int batch, int maxCompiled, List<List<String?>> jobs) =>
      _commands.send([batch, maxCompiled, jobs]);

  void kill() {
    _killed = true;
    _isolate.kill(priority: Isolate.immediate);
    _close();
  }

  void _close() {
    _results.close();
    _exits.close();
  }

  static void _main((SendPort, SendPort) args) {
    final (results, owner) = args;
    final commands = ReceivePort();
    // Ends with the isolate that spawned it (an engine torn down with its
    // Activity), instead of keeping that isolate group alive (D-1).
    OwnerBoundIsolate.watch(owner, commands.close);
    results.send(commands.sendPort);
    final compiled = <String, RegExp>{};
    commands.listen((message) {
      final [batch as int, maxCompiled as int, jobs as List] =
          message as List<Object?>;
      for (final job in jobs) {
        final [pattern as String, title as String, description] =
            job as List<Object?>;
        if (!compiled.containsKey(pattern) && compiled.length >= maxCompiled) {
          compiled.clear();
        }
        final regex = compiled[pattern] ??= RegExp(
          pattern,
          caseSensitive: false,
          unicode: true,
        );
        results.send([
          batch,
          regex.hasMatch(title) ||
              (description is String && regex.hasMatch(description)),
        ]);
      }
    });
  }
}
