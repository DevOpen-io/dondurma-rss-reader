import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:meta/meta.dart' show visibleForTesting;
import 'package:sqlite3/sqlite3.dart';

import 'archive_journal.dart';
import 'archive_stream.dart';
import 'indexed_archive_api.dart';
import 'lifecycle_mutex.dart';
import 'owner_bound_isolate.dart';

export 'indexed_archive_api.dart';

/// The indexed (SQLite) article archive — Phase 4 candidate, ADR-003.
/// Not active in production: `ArticleRecordStore.forBox` selects it only
/// when built with `--dart-define=DONDURMA_INDEXED_STORAGE=true`.
///
/// One long-lived worker isolate per [IndexedArchive] owns the database
/// connection: every statement, every commit's fsync and every maintenance
/// step runs there, never on the calling (UI) isolate. Other isolates of the
/// process (Workmanager) open their own [IndexedArchive]; SQLite's file
/// locks serialize them (WAL: readers never wait for writers).
///
/// Writes are two-phase so that mutation plans — which read live caller
/// state, e.g. whether a bookmark is still set — run on the caller: [begin]
/// opens a write transaction (BEGIN IMMEDIATE) and returns the rows the
/// plan reads; [commit] applies the plan's delta and commits (fsync);
/// [rollback] abandons it. A transaction the caller never finishes is
/// rolled back after [transactionTimeout].
///
/// Requests queue in a bounded queue ([maxQueued]; callers beyond it wait
/// for room). Interactive requests run before maintenance ones.
class IndexedArchive implements IndexedArchiveApi {
  IndexedArchive({
    required this.path,
    this.maxQueued = 256,
    this.busyTimeout = const Duration(seconds: 2),
    this.transactionTimeout = const Duration(seconds: 10),
    @visibleForTesting this.debugFreeBytes,
    @visibleForTesting this.debugFault,
  });

  /// Test seam: the free space the migration sees.
  final int? debugFreeBytes;

  /// Test seam: the migration step that fails (Phase 5 B) — `copy` (a
  /// disk-full error part way through the copy), `checkpoint`, `rename`
  /// (activation), `syncdir` (after the rename), `removeSource`; `commit`
  /// (the COMMIT fails: outcome unknown), `exitAfterCommit` (the worker
  /// dies after a durable commit, before acknowledging it).
  final String? debugFault;

  /// The database file.
  final String path;
  final int maxQueued;

  /// How long a write waits for another connection's write lock (SQLite
  /// busy timeout): the archive's lock-timeout contract.
  final Duration busyTimeout;
  final Duration transactionTimeout;

  static const int schemaVersion = 1;

  /// Bumped when the migration code changes: a failure recorded by an
  /// older migration (`migrationFailedSuffix`) is then retried once.
  static const int migrationCode = 1;

  _Worker? _worker;
  Future<_Worker>? _starting;
  final _queue = Queue<_Request>();
  final _maintenance = Queue<_Request>();
  final _room = Queue<Completer<void>>();
  _Request? _running;
  bool _closed = false;

  /// The record (metadata and body) for [key], or null.
  @override
  Future<Map<String, Object?>?> readRecord(String key) async =>
      (await _call('read', [key])) as Map<String, Object?>?;

  /// Every record's metadata (bodies left out unless [withBodies]), and the
  /// keys of records holding a non-empty body.
  @override
  Future<({List<Map<String, Object?>> records, Set<String> withBody})>
  listRecords({
    bool withBodies = false,
    bool quarantine = false,
    String? only,
    String? title,
  }) async {
    final r =
        (await _call('list', [withBodies, quarantine, only, title])) as List;
    return (
      records: (r[0] as List).cast<Map<String, Object?>>(),
      withBody: (r[1] as List).cast<String>().toSet(),
    );
  }

  @override
  Future<int> epoch() async => (await _call('epoch', const [])) as int;

  @override
  Future<Map<String, String>> allSeen() async =>
      ((await _call('allSeen', const [])) as Map).cast<String, String>();

  /// Opens a write transaction and returns the partial state the plan
  /// reads: `records` (full, with bodies) for [recordKeys], `seen` for
  /// [seenKeys], `epoch`. Finish it with [commit] or [rollback].
  @override
  Future<(int, Map<String, dynamic>)> begin(
    List<String> recordKeys,
    List<String> seenKeys,
  ) async {
    // One connection holds one transaction: a begin waits for the previous
    // transaction of this archive to commit, roll back or time out.
    final previous = _txnTail;
    final mine = Completer<void>();
    _txnTail = mine.future;
    await previous;
    final List r;
    try {
      r = (await _call('begin', [recordKeys, seenKeys])) as List;
    } catch (_) {
      mine.complete();
      rethrow;
    }
    final id = r[0] as int;
    _open[id] = mine;
    // A caller that never finishes must not block the next transaction
    // past the worker's own timeout. Cancelled when it finishes: one
    // dangling timer per write otherwise (Phase 5).
    _timeouts[id] = Timer(transactionTimeout, () => _release(id));
    return (id, (r[1] as Map).cast<String, dynamic>());
  }

  Future<void> _txnTail = Future<void>.value();
  final _open = <int, Completer<void>>{};
  final _timeouts = <int, Timer>{};

  void _release(int txn) {
    _timeouts.remove(txn)?.cancel();
    final gate = _open.remove(txn);
    if (gate != null && !gate.isCompleted) gate.complete();
  }

  /// Applies [delta] (the journal's delta format: `r`, `p`, `s`, `e`) and
  /// commits. Throws [IndexedArchiveException] — nothing committed — when
  /// it cannot be applied; [IndexedCommitUnknown] when the commit itself
  /// failed and its outcome is unknown.
  @override
  Future<void> commit(int txn, Map<String, Object?> delta) async {
    try {
      await _call('commit', [txn, delta]);
    } finally {
      _release(txn);
    }
  }

  @override
  Future<void> rollback(int txn) async {
    try {
      await _call('rollback', [txn]);
    } finally {
      _release(txn);
    }
  }

  /// Empties the archive and sets [epoch] (factory reset): one transaction.
  @override
  Future<void> wipe(int epoch) => _call('wipe', [epoch]);

  /// Bulk load used by migration: [records] (full record json by key),
  /// [seen], [quarantine], [epoch]; all in one transaction.
  @override
  Future<void> load({
    required Map<String, Object?> records,
    Map<String, Object?> seen = const {},
    Map<String, Object?> quarantine = const {},
    int? epoch,
  }) => _call('load', [records, seen, quarantine, epoch], maintenance: true);

  /// `PRAGMA quick_check`: true when the database is consistent.
  @override
  Future<bool> check() async =>
      (await _call('check', const [], maintenance: true)) as bool;

  /// Folds the WAL into the database (bounded, off the caller).
  @override
  Future<void> checkpoint() => _call('checkpoint', const [], maintenance: true);

  @override
  Future<bool> isActive() async =>
      (await _call('active', const [], maintenance: true)) as bool;

  @override
  Future<String> migrateFrom({
    required String snapshotPath,
    required String logPath,
    required String lockPath,
    bool create = true,
  }) async =>
      (await _call('migrate', [
            snapshotPath,
            logPath,
            lockPath,
            create,
          ], maintenance: true))
          as String;

  @override
  Future<String> state() async =>
      (await _call('state', const [], maintenance: true)) as String;

  @override
  Future<void> reset(int epoch) => _call('reset', [epoch]);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final timer in _timeouts.values) {
      timer.cancel();
    }
    _timeouts.clear();
    // A begin waiting for an open transaction would otherwise wait for
    // ever: let it through, to be refused as closed.
    for (final gate in _open.values) {
      if (!gate.isCompleted) gate.complete();
    }
    _open.clear();
    for (final r in [..._queue, ..._maintenance]) {
      r.done.completeError(const IndexedArchiveException('closed'));
    }
    _queue.clear();
    _maintenance.clear();
    while (_room.isNotEmpty) {
      _room.removeFirst().complete();
    }
    final running = _running;
    if (running != null) {
      try {
        await running.done.future;
      } catch (_) {}
    }
    final worker = _worker;
    _worker = null;
    await worker?.close();
  }

  int get _pending => _queue.length + _maintenance.length;

  Future<Object?> _call(
    String op,
    List<Object?> args, {
    bool maintenance = false,
  }) async {
    while (!_closed && _pending >= maxQueued) {
      final room = Completer<void>();
      _room.add(room);
      await room.future;
    }
    if (_closed) throw const IndexedArchiveException('closed');
    final request = _Request(op, args);
    (maintenance ? _maintenance : _queue).add(request);
    _pump();
    return request.done.future;
  }

  /// Interactive requests run since the last maintenance one.
  int _interactiveStreak = 0;

  /// Interactive requests go first, but after this many in a row a waiting
  /// maintenance request (checkpoint, migration) runs: a steady stream of
  /// reads cannot starve it (Phase 5 G).
  static const _maxInteractiveStreak = 8;

  void _pump() {
    if (_running != null || _closed) return;
    final maintenanceTurn =
        _maintenance.isNotEmpty &&
        (_queue.isEmpty || _interactiveStreak >= _maxInteractiveStreak);
    final next = maintenanceTurn
        ? _maintenance.removeFirst()
        : _queue.isNotEmpty
        ? _queue.removeFirst()
        : null;
    if (next == null) return;
    _interactiveStreak = maintenanceTurn ? 0 : _interactiveStreak + 1;
    if (_room.isNotEmpty && _pending < maxQueued) {
      _room.removeFirst().complete();
    }
    _running = next;
    unawaited(_run(next));
  }

  Future<void> _run(_Request request) async {
    try {
      // A worker that died (crash, Isolate.exit) is replaced, never waited
      // on: its requests already failed (or became unknown, below).
      if (_worker?._dead ?? false) _worker = null;
      final worker = await (_worker != null
          ? Future.value(_worker!)
          : _starting ??= _Worker.spawn(
              path: path,
              busyTimeoutMs: busyTimeout.inMilliseconds,
              transactionTimeoutMs: transactionTimeout.inMilliseconds,
              debugFreeBytes: debugFreeBytes,
              debugFault: debugFault,
            ));
      _worker = worker;
      _starting = null;
      request.done.complete(await worker.call(request.op, request.args));
    } catch (error) {
      _starting = null;
      // An unknown commit outcome keeps its meaning: wrapping it as an
      // IndexedArchiveException ("nothing was committed") reported a commit
      // that may have happened as a plain failure (Phase 5 G).
      if (error is IndexedArchiveException || error is IndexedCommitUnknown) {
        request.done.completeError(error);
      } else {
        request.done.completeError(IndexedArchiveException('$error'));
      }
    } finally {
      _running = null;
      _pump();
    }
  }
}

class _Request {
  _Request(this.op, this.args);
  final String op;
  final List<Object?> args;
  final done = Completer<Object?>();
}

class _Worker {
  _Worker._(this._isolate, this._commands, this._replies, this._exits);

  final Isolate _isolate;
  final SendPort _commands;
  final ReceivePort _replies;
  final ReceivePort _exits;
  final _pending = <int, Completer<Object?>>{};

  /// The operation of each pending request: a commit cut off by the
  /// worker's death may have been durable.
  final _ops = <int, String>{};
  int _next = 0;
  bool _dead = false;

  static Future<_Worker> spawn({
    required String path,
    required int busyTimeoutMs,
    required int transactionTimeoutMs,
    int? debugFreeBytes,
    String? debugFault,
  }) async {
    final replies = ReceivePort();
    final exits = ReceivePort();
    final ready = Completer<SendPort>();
    late final _Worker worker;
    var started = false;
    replies.listen((message) {
      if (!ready.isCompleted && message is SendPort) {
        ready.complete(message);
        return;
      }
      if (!started) return;
      final [id as int, ok as bool, value] = message as List<Object?>;
      worker._ops.remove(id);
      final done = worker._pending.remove(id);
      if (done == null) return;
      if (ok) {
        done.complete(value);
      } else {
        final [kind as String, text as String, ...rest] =
            value as List<Object?>;
        done.completeError(switch (kind) {
          'unknown' => const IndexedCommitUnknown(),
          'busy' => IndexedArchiveException(text, busy: true),
          'state' => IndexedArchiveException(
            text,
            state: rest[0] as String?,
            migrationFailed: rest[1] as bool,
            busy: rest[0] == ArchiveDbState.unavailable,
          ),
          _ => IndexedArchiveException(text),
        });
      }
    });
    exits.listen((_) {
      if (!ready.isCompleted) {
        ready.completeError(
          const IndexedArchiveException('worker exited while starting'),
        );
      }
      if (started) worker._fail('worker exited');
    });
    final isolate = await Isolate.spawn(
      _main,
      (
        replies.sendPort,
        path,
        busyTimeoutMs,
        transactionTimeoutMs,
        debugFreeBytes,
        debugFault,
        Isolate.current.controlPort,
      ),
      debugName: 'indexed-archive',
      onExit: exits.sendPort,
    );
    try {
      final commands = await ready.future.timeout(const Duration(seconds: 10));
      worker = _Worker._(isolate, commands, replies, exits);
      started = true;
      return worker;
    } catch (_) {
      isolate.kill(priority: Isolate.immediate);
      replies.close();
      exits.close();
      rethrow;
    }
  }

  Future<Object?> call(String op, List<Object?> args) {
    if (_dead) {
      return Future.error(const IndexedArchiveException('worker exited'));
    }
    final id = _next++;
    final done = Completer<Object?>();
    _pending[id] = done;
    _ops[id] = op;
    _commands.send([id, op, args]);
    return done.future;
  }

  void _fail(String why) {
    _dead = true;
    for (final MapEntry(key: id, value: c) in _pending.entries) {
      // The commit may have reached the disk before the worker died.
      c.completeError(
        _ops[id] == 'commit'
            ? const IndexedCommitUnknown()
            : IndexedArchiveException(why),
      );
    }
    _pending.clear();
    _ops.clear();
    _replies.close();
    _exits.close();
  }

  Future<void> close() async {
    if (_dead) return;
    try {
      await call('close', const []);
    } catch (_) {}
    _isolate.kill();
    _fail('closed');
  }

  // ------------------------------------------------------------- isolate

  static void _main(
    (SendPort, String, int, int, int?, String?, SendPort) args,
  ) {
    final (
      replies,
      path,
      busyTimeoutMs,
      transactionTimeoutMs,
      freeBytes,
      fault,
      ownerControl,
    ) = args;
    final commands = ReceivePort();
    final engine = _Engine(path, busyTimeoutMs, freeBytes, fault);
    Timer? txnTimer;
    // D-1: when the isolate that spawned this worker exits (Android tears
    // the engine down with its Activity), close the database and end, so
    // the worker no longer keeps the dead engine's isolate group alive.
    // Requests run synchronously, so a running one (a commit, a migration)
    // finishes first; a transaction left open has no caller to finish it
    // and is rolled back by the close, as a dying process would.
    final owner = OwnerBoundIsolate.watch(ownerControl, () {
      txnTimer?.cancel();
      try {
        engine.handle('close', const []);
      } catch (_) {}
      commands.close();
    });
    commands.listen((message) {
      final [id as int, op as String, params as List] =
          message as List<Object?>;
      try {
        final result = engine.handle(op, params);
        if (op == 'begin') {
          // A caller that never finishes its transaction must not hold the
          // write lock forever.
          txnTimer?.cancel();
          txnTimer = Timer(Duration(milliseconds: transactionTimeoutMs), () {
            engine.abandon();
          });
        } else if (op == 'commit' || op == 'rollback') {
          txnTimer?.cancel();
        }
        replies.send([id, true, result]);
        if (op == 'close') {
          owner.close();
          commands.close();
        }
      } on _CommitUnknown catch (e) {
        replies.send([
          id,
          false,
          ['unknown', '$e'],
        ]);
      } on _StateError catch (e) {
        replies.send([
          id,
          false,
          ['state', '$e', e.state, e.migrationFailed],
        ]);
      } on SqliteException catch (e) {
        final busy = e.resultCode == 5 || e.resultCode == 6; // BUSY, LOCKED
        replies.send([
          id,
          false,
          [busy ? 'busy' : 'error', 'sqlite ${e.resultCode}'],
        ]);
      } catch (e) {
        replies.send([
          id,
          false,
          ['error', '$e'],
        ]);
      }
    });
    replies.send(commands.sendPort);
  }
}

/// A request refused because of the database's [ArchiveDbState], or a
/// migration that failed for good ([migrationFailed]).
class _StateError implements Exception {
  const _StateError(this.state, this.message, {this.migrationFailed = false});
  final String? state;
  final String message;
  final bool migrationFailed;
  @override
  String toString() => 'archive ${state ?? 'migration'}: $message';
}

class _CommitUnknown implements Exception {
  const _CommitUnknown(this.cause);
  final Object cause;
  @override
  String toString() => 'commit outcome unknown: $cause';
}

/// The database side, on the worker isolate.
class _Engine {
  _Engine(this.path, this.busyTimeoutMs, this.debugFreeBytes, this.debugFault);

  /// Test seam: see [IndexedArchive.debugFault].
  final String? debugFault;

  /// Fails here when the test seam names [point].
  void _fault(String point) {
    if (debugFault != point) return;
    if (point == 'copy' || point == 'checkpoint') {
      throw SqliteException(
        extendedResultCode: point == 'copy' ? 13 : 10, // FULL, IOERR
        message: 'injected $point failure',
      );
    }
    throw FileSystemException('injected $point failure', path);
  }
  final String path;
  final int busyTimeoutMs;

  /// Test seam: the free space the migration sees.
  final int? debugFreeBytes;
  Database? _db;
  int? _txn;
  int _txnCounter = 0;

  Database get db => _db ??= _openRetrying();

  /// Switching to WAL and creating the schema take locks the busy timeout
  /// does not wait for; a second connection opening at the same moment is
  /// retried for up to the busy timeout.
  Database _openRetrying() {
    final deadline = DateTime.now().add(Duration(milliseconds: busyTimeoutMs));
    while (true) {
      try {
        return _open();
      } on SqliteException catch (e) {
        final busy = e.resultCode == 5 || e.resultCode == 6;
        if (!busy || DateTime.now().isAfter(deadline)) rethrow;
        sleep(const Duration(milliseconds: 5));
      }
    }
  }

  Database _open() {
    File(path).parent.createSync(recursive: true);
    final d = sqlite3.open(path);
    try {
      d.execute('PRAGMA busy_timeout=$busyTimeoutMs');
      // WAL: readers never block writers, and see committed data only.
      // FULL: the WAL is fsynced at every commit — an acknowledged write
      // survives power loss (NORMAL would not).
      final mode = d.select('PRAGMA journal_mode=WAL').first.values.first;
      if ('$mode'.toLowerCase() != 'wal') {
        throw StateError('WAL unavailable ($mode)');
      }
      d.execute('PRAGMA synchronous=FULL');
      d.execute('PRAGMA foreign_keys=ON');
      final version = d.select('PRAGMA user_version').first.values.first as int;
      if (version == 0) {
        _createSchema(d);
      } else if (version != IndexedArchive.schemaVersion) {
        throw StateError('unsupported archive schema $version');
      }
      return d;
    } catch (_) {
      d.close();
      rethrow;
    }
  }

  static void _createSchema(Database d) {
    d.execute('BEGIN IMMEDIATE');
    // A second connection may have created it meanwhile.
    final version = d.select('PRAGMA user_version').first.values.first as int;
    if (version != 0) {
      d.execute('COMMIT');
      return;
    }
    d.execute('''
      CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT NOT NULL) WITHOUT ROWID;
      CREATE TABLE records(
        key TEXT PRIMARY KEY,
        feed_url TEXT NOT NULL,
        id TEXT NOT NULL,
        generation INTEGER NOT NULL,
        tombstoned INTEGER NOT NULL,
        published_at TEXT,
        has_body INTEGER NOT NULL,
        meta TEXT NOT NULL
      ) WITHOUT ROWID;
      CREATE INDEX records_feed ON records(feed_url);
      CREATE INDEX records_published ON records(published_at DESC);
      CREATE TABLE bodies(
        key TEXT PRIMARY KEY REFERENCES records(key) ON DELETE CASCADE,
        body TEXT NOT NULL
      ) WITHOUT ROWID;
      CREATE TABLE seen(key TEXT PRIMARY KEY, at TEXT NOT NULL) WITHOUT ROWID;
      CREATE TABLE quarantine(key TEXT PRIMARY KEY, record TEXT NOT NULL)
        WITHOUT ROWID;
      INSERT INTO meta VALUES('epoch', '0');
    ''');
    d.execute('PRAGMA user_version=${IndexedArchive.schemaVersion}');
    d.execute('COMMIT');
  }

  Object? handle(String op, List params) {
    switch (op) {
      case 'read':
        return _read(params[0] as String);
      case 'list':
        return _list(
          params[0] as bool,
          params[1] as bool,
          only: params[2] as String?,
          title: params[3] as String?,
        );
      case 'epoch':
        return _epoch();
      case 'allSeen':
        return {
          for (final r in db.select('SELECT key, at FROM seen'))
            r['key'] as String: r['at'] as String,
        };
      case 'begin':
        return _begin(
          (params[0] as List).cast<String>(),
          (params[1] as List).cast<String>(),
        );
      case 'commit':
        return _commit(params[0] as int, (params[1] as Map).cast());
      case 'rollback':
        if (_txn == params[0]) _rollback();
        return null;
      case 'wipe':
        return _wipe(params[0] as int);
      case 'load':
        return _load(
          (params[0] as Map).cast(),
          (params[1] as Map).cast(),
          (params[2] as Map).cast(),
          params[3] as int?,
        );
      case 'check':
        final rows = db.select('PRAGMA quick_check');
        return rows.length == 1 && rows.first.values.first == 'ok';
      case 'checkpoint':
        db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
        return null;
      case 'active':
        return _db != null || _classify(path) == ArchiveDbState.active;
      case 'state':
        return _db != null ? ArchiveDbState.active : _classify(path);
      case 'reset':
        return _reset(params[0] as int);
      case 'migrate':
        return _migrate(
          params[0] as String,
          params[1] as String,
          params[2] as String,
          create: params[3] as bool,
        );
      case 'close':
        abandon();
        _db?.close();
        _db = null;
        return null;
    }
    throw ArgumentError('unknown op $op');
  }

  int _epoch() => int.parse(
    db.select("SELECT v FROM meta WHERE k = 'epoch'").first['v'] as String,
  );

  Map<String, Object?>? _read(String key) {
    final rows = db.select(
      'SELECT r.meta, b.body FROM records r LEFT JOIN bodies b USING(key) '
      'WHERE r.key = ?',
      [key],
    );
    if (rows.isEmpty) return null;
    final record = jsonDecode(rows.first['meta'] as String) as Map;
    final body = rows.first['body'];
    if (body != null) record['body'] = body;
    return record.cast<String, Object?>();
  }

  List<Object?> _list(
    bool withBodies,
    bool quarantine, {
    String? only,
    String? title,
  }) {
    if (quarantine) {
      return [
        [
          for (final r in db.select('SELECT record FROM quarantine'))
            jsonDecode(r['record'] as String),
        ],
        const <String>[],
      ];
    }
    final records = <Object?>[];
    final withBody = <String>[];
    final rows = withBodies
        ? db.select(
            'SELECT r.key, r.has_body, r.meta, b.body FROM records r '
            'LEFT JOIN bodies b USING(key)',
          )
        : db.select(
            'SELECT key, has_body, meta FROM records'
            '${only == null ? '' : ' WHERE tombstoned = 0'}',
          );
    for (final r in rows) {
      final record = jsonDecode(r['meta'] as String) as Map;
      if (only == RecordFilter.pendingWork &&
          !RecordFilter.mayHavePendingWork(record)) {
        continue;
      }
      if (only == RecordFilter.titled && record['title'] != title) continue;
      if (withBodies && r['body'] != null) record['body'] = r['body'];
      records.add(record);
      if (r['has_body'] == 1) withBody.add(r['key'] as String);
    }
    return [records, withBody];
  }

  /// Announced by a connection waiting for the write lock; the holder
  /// yields briefly after its commit while it is fresh.
  File get _waitingMarker => File('$path.writer-waiting');

  /// BEGIN IMMEDIATE within the busy timeout, fairly across connections
  /// (Phase 5): SQLite's busy handler sleeps between retries, and another
  /// connection committing back to back re-took the lock each time — two
  /// isolates' interleaved writes failed with busy under load (CI, and 4
  /// of 10 local runs on one loaded core). The waiter polls and announces
  /// itself; the holder yields after its commit ([_yieldToWaiter]). The
  /// wait is still bounded by the same busy timeout.
  void _beginImmediate() {
    final deadline = DateTime.now().add(Duration(milliseconds: busyTimeoutMs));
    var waiting = false;
    db.execute('PRAGMA busy_timeout=0');
    try {
      while (true) {
        try {
          db.execute('BEGIN IMMEDIATE');
          return;
        } on SqliteException catch (e) {
          final busy = (e.resultCode & 0xff) == 5 || (e.resultCode & 0xff) == 6;
          if (!busy || DateTime.now().isAfter(deadline)) rethrow;
          try {
            _waitingMarker.writeAsStringSync('');
          } catch (_) {}
          waiting = true;
          sleep(const Duration(milliseconds: 2));
        }
      }
    } finally {
      db.execute('PRAGMA busy_timeout=$busyTimeoutMs');
      if (waiting) {
        try {
          _waitingMarker.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// After a write: another connection announced itself within the last
  /// 100 ms — leave it the lock for a moment before this worker's next
  /// transaction.
  void _yieldToWaiter() {
    try {
      final stat = _waitingMarker.statSync();
      if (stat.type != FileSystemEntityType.notFound &&
          DateTime.now().difference(stat.modified) <
              const Duration(milliseconds: 100)) {
        sleep(const Duration(milliseconds: 5));
      }
    } catch (_) {}
  }

  List<Object?> _begin(List<String> recordKeys, List<String> seenKeys) {
    if (_txn != null) throw StateError('a transaction is already open');
    _beginImmediate();
    _txn = ++_txnCounter;
    try {
      final records = <String, Object?>{};
      for (final key in recordKeys) {
        final record = _read(key);
        if (record != null) records[key] = record;
      }
      final seen = <String, Object?>{};
      for (final key in seenKeys) {
        final rows = db.select('SELECT at FROM seen WHERE key = ?', [key]);
        if (rows.isNotEmpty) seen[key] = rows.first['at'];
      }
      return [
        _txn,
        {
          'records': records,
          'seen': seen,
          'quarantine': <String, Object?>{},
          'epoch': _epoch(),
        },
      ];
    } catch (_) {
      _rollback();
      rethrow;
    }
  }

  Object? _commit(int txn, Map<String, Object?> delta) {
    if (_txn != txn) {
      throw StateError('transaction $txn is not open (timed out?)');
    }
    try {
      _apply(delta);
    } catch (_) {
      _rollback();
      rethrow;
    }
    try {
      if (debugFault == 'commit') {
        throw SqliteException(extendedResultCode: 10, message: 'injected');
      }
      db.execute('COMMIT');
      // The commit is durable; the worker dies before it can say so.
      if (debugFault == 'exitAfterCommit') Isolate.exit();
    } catch (e) {
      // SQLite may have rolled back or not: the outcome is not known here.
      _txn = null;
      try {
        if (!db.autocommit) db.execute('ROLLBACK');
      } catch (_) {}
      throw _CommitUnknown(e);
    }
    _txn = null;
    _yieldToWaiter();
    return null;
  }

  void _rollback() {
    _txn = null;
    try {
      if (!db.autocommit) db.execute('ROLLBACK');
    } catch (_) {}
    _yieldToWaiter();
  }

  void abandon() {
    if (_txn != null) _rollback();
  }

  /// Applies a journal-format delta inside the open transaction.
  void _apply(Map<String, Object?> delta) {
    final replace = (delta['r'] as Map?)?.cast<String, Object?>() ?? const {};
    for (final MapEntry(:key, :value) in replace.entries) {
      if (value == null) {
        db.execute('DELETE FROM records WHERE key = ?', [key]);
      } else {
        _put(key, (value as Map).cast<String, Object?>());
      }
    }
    final seen = (delta['s'] as Map?)?.cast<String, Object?>() ?? const {};
    for (final MapEntry(:key, :value) in seen.entries) {
      if (value == null) {
        db.execute('DELETE FROM seen WHERE key = ?', [key]);
      } else {
        db.execute('INSERT OR REPLACE INTO seen VALUES(?, ?)', [key, value]);
      }
    }
    final patches = (delta['p'] as Map?)?.cast<String, Object?>() ?? const {};
    for (final MapEntry(:key, :value) in patches.entries) {
      final base = _read(key);
      if (base == null || value is! Map) {
        throw const FormatException('patch on a missing record');
      }
      _put(key, {...base, ...value.cast<String, Object?>()});
    }
    final epoch = delta['e'];
    if (epoch != null) {
      db.execute("UPDATE meta SET v = ? WHERE k = 'epoch'", ['$epoch']);
    }
  }

  void _put(String key, Map<String, Object?> record) {
    final body = record['body'];
    final meta = {...record}..remove('body');
    final hasBody = body is String && body.isNotEmpty;
    db.execute(
      'INSERT INTO records VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(key) DO UPDATE '
      'SET feed_url=excluded.feed_url, id=excluded.id, '
      'generation=excluded.generation, tombstoned=excluded.tombstoned, '
      'published_at=excluded.published_at, has_body=excluded.has_body, '
      'meta=excluded.meta',
      [
        key,
        record['feedUrl'] ?? '',
        record['id'] ?? '',
        (record['generation'] as num?)?.toInt() ?? 0,
        record['tombstoned'] == true ? 1 : 0,
        record['publishedAt'],
        hasBody ? 1 : 0,
        jsonEncode(meta),
      ],
    );
    if (body is String) {
      db.execute('INSERT OR REPLACE INTO bodies VALUES(?, ?)', [key, body]);
    } else {
      db.execute('DELETE FROM bodies WHERE key = ?', [key]);
    }
  }

  // ------------------------------------------------------------ migration

  /// What is at [path] (Phase 5 A/B), without changing it. Another
  /// connection may hold a lock at this moment (WAL set-up, recovery, a
  /// checkpoint): waited for up to the busy timeout, then `unavailable` —
  /// never `absent`. Only a missing or empty file without WAL data, or a
  /// database without a single table, is `absent`.
  String _classify(String path) {
    final file = File(path);
    final wal = File('$path-wal');
    final walData = wal.existsSync() && wal.lengthSync() > 0;
    if (!file.existsSync() || file.lengthSync() == 0) {
      return walData ? ArchiveDbState.unknown : ArchiveDbState.absent;
    }
    final deadline = DateTime.now().add(Duration(milliseconds: busyTimeoutMs));
    while (true) {
      try {
        // Read-write without create, not read-only: Apple's system SQLite
        // cannot open a WAL database read-only while its -shm file is
        // missing (SQLITE_CANTOPEN; Phase 5 macOS CI). Only pragmas and
        // the meta table are read; at most the open recovers the WAL, as
        // any open does.
        final d = sqlite3.open(path, mode: OpenMode.readWrite);
        try {
          d.execute('PRAGMA busy_timeout=$busyTimeoutMs');
          final version = d.select('PRAGMA user_version').first.values.first;
          final tables = {
            for (final r in d.select(
              "SELECT name FROM sqlite_master WHERE type = 'table'",
            ))
              r['name'] as String,
          };
          if (version == 0) {
            return tables.isEmpty
                ? ArchiveDbState.absent
                : ArchiveDbState.unknown;
          }
          if (version != IndexedArchive.schemaVersion) {
            return ArchiveDbState.unsupported;
          }
          if (!tables.containsAll(_tables)) return ArchiveDbState.unknown;
          final rows = d.select("SELECT v FROM meta WHERE k = 'activated'");
          return rows.isNotEmpty && rows.first['v'] == '1'
              ? ArchiveDbState.active
              : ArchiveDbState.candidate;
        } finally {
          d.close();
        }
      } on SqliteException catch (e) {
        switch (e.resultCode & 0xff) {
          case 5 || 6: // BUSY, LOCKED
            if (DateTime.now().isAfter(deadline)) {
              return ArchiveDbState.unavailable;
            }
            sleep(const Duration(milliseconds: 5));
          case 11 || 26: // CORRUPT, NOTADB
            return ArchiveDbState.corrupt;
          case 3 || 10 || 14 || 23: // PERM, IOERR, CANTOPEN, AUTH
            return ArchiveDbState.unavailable;
          default:
            return ArchiveDbState.unknown;
        }
      } on FileSystemException {
        return ArchiveDbState.unavailable;
      }
    }
  }

  static const _tables = {'meta', 'records', 'bodies', 'seen', 'quarantine'};

  /// Throws unless a migration may go on from [state]: `absent` with
  /// [create], or `active` (nothing to build).
  static void _require(String state, {required bool create}) {
    if (state == ArchiveDbState.active) return;
    if (state == ArchiveDbState.absent) {
      if (create) return;
      throw const _StateError(
        ArchiveDbState.absent,
        'no archive, and this build may not create one',
      );
    }
    throw _StateError(state, 'refusing to replace the database at its path');
  }

  /// What identifies the journal a database was built from: sizes and
  /// modification times of its snapshot and log (unchanged while the
  /// migration holds the journal's lock).
  static String _fingerprint(File snapshot, File log) {
    String of(File f) => f.existsSync()
        ? '${f.lengthSync()}@${f.lastModifiedSync().microsecondsSinceEpoch}'
        : '-';
    return '${of(snapshot)}|${of(log)}';
  }

  /// Whether the journal holds nothing — no record, stamp or quarantined
  /// record, no committed frame (what a reset leaves). Anything not
  /// provably empty is not.
  static bool _journalEmpty(File snapshot, File log) {
    try {
      if (!snapshot.existsSync()) {
        return !log.existsSync() || log.lengthSync() == 0;
      }
      if (snapshot.lengthSync() > 64 * 1024) return false;
      final scanner = ArchiveSnapshotScanner(snapshot);
      var entries = 0;
      scanner.scan((_, _, _) => entries++);
      if (entries > 0 || scanner.scalars['schema'] != 2) return false;
      final generation = scanner.scalars['gen'];
      var any = false;
      _eachFrame(log, generation is int ? generation : 0, (_) {
        any = true;
        return false;
      });
      return !any;
    } catch (_) {
      return false;
    }
  }

  /// A journal beside the active database. The exact source it was built
  /// from (a death between activation and source removal), or an empty
  /// one, goes. Anything else may hold writes the database never saw —
  /// e.g. an older app that cannot read the database — and is kept aside
  /// (`.orphan-<ms>`), never deleted; a factory reset removes it.
  ///
  /// The database's publication is synced first: an earlier attempt may
  /// have renamed it into place and died (or failed) before its directory
  /// sync, and the source is the only copy proven durable until then.
  /// Sync fails: throws, the source stays.
  void _retireSource(File snapshot, File log) {
    if (!snapshot.existsSync() && !log.existsSync()) return;
    final directory = File(path).parent.path;
    _syncPublished(directory);
    final rows = db.select("SELECT v FROM meta WHERE k = 'source'");
    final built = rows.isEmpty ? null : rows.first['v'] as String;
    if (built == _fingerprint(snapshot, log) || _journalEmpty(snapshot, log)) {
      for (final f in [snapshot, log]) {
        if (f.existsSync()) f.deleteSync();
      }
    } else {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      for (final f in [snapshot, log]) {
        if (f.existsSync()) f.renameSync('${f.path}.orphan-$stamp');
      }
    }
    LifecycleMutexBindings().syncDirectory(directory);
  }

  static void _deleteDb(String path) {
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      final f = File('$path$suffix');
      if (f.existsSync()) f.deleteSync();
    }
  }

  String _migrate(
    String snapshotPath,
    String logPath,
    String lockPath, {
    required bool create,
  }) {
    final snapshot = File(snapshotPath);
    final log = File(logPath);
    bool sourceLeft() => snapshot.existsSync() || log.existsSync();
    var state = _db != null ? ArchiveDbState.active : _classify(path);
    if (state == ArchiveDbState.active && !sourceLeft()) return 'active';
    _require(state, create: create);
    final bindings = LifecycleMutexBindings();
    // The journal writers' gate then lock (their order): no journal write
    // can run while the source is read, built from and removed.
    final gate = bindings.open('$lockPath.gate');
    final lock = bindings.open(lockPath);
    try {
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      for (final h in [gate, lock]) {
        while (!h.tryAcquire()) {
          if (DateTime.now().isAfter(deadline)) {
            throw StateError('journal lock busy');
          }
          sleep(const Duration(milliseconds: 5));
        }
      }
      // Again under the lock: another migration may have finished.
      state = _db != null ? ArchiveDbState.active : _classify(path);
      if (state == ArchiveDbState.active) {
        _retireSource(snapshot, log);
        return 'active';
      }
      _require(state, create: create);
      final temp = '$path.migrating';
      // An earlier attempt died part way: its database is not trusted.
      _deleteDb(temp);
      final directory = File(path).parent.path;
      if (!snapshot.existsSync()) {
        if (log.existsSync() && log.lengthSync() > 0) {
          // Frames without a snapshot: damage, never an empty archive.
          _failMigration('journal log without a snapshot');
        }
        _build(temp, (_) {});
        _activate(temp, directory);
        return 'empty';
      }
      // The database (about the source's size) and the verification's
      // scratch file (at most the records the log touched: <= the log).
      final logBytes = log.existsSync() ? log.lengthSync() : 0;
      final needed = snapshot.lengthSync() + 2 * logBytes;
      try {
        final free = debugFreeBytes ?? bindings.freeBytes(directory);
        if (free < needed + 8 * 1024 * 1024) {
          throw StateError('not enough space to migrate');
        }
      } on FileSystemException {
        // Free space unknown (Apple): the build fails safely if full.
      }
      final source = _fingerprint(snapshot, log);
      final ({int records, int seen, int quarantine, int epoch}) expected;
      try {
        expected = _build(
          temp,
          (db) => _copy(db, snapshot, log),
          source: source,
        );
        _verify(temp, snapshot, log, expected);
      } on FormatException catch (e) {
        _deleteDb(temp);
        _failMigration('damaged source: ${e.message}');
      } on StateError catch (e) {
        _deleteDb(temp);
        _failMigration(e.message);
      } catch (_) {
        // Disk full, I/O: worth another attempt — no half copy kept.
        _deleteDb(temp);
        rethrow;
      }
      _activate(temp, directory);
      // The verified database is active: the source goes (no hidden copy
      // of the user's articles stays behind), the rename made durable first.
      _fault('removeSource');
      for (final f in [snapshot, log]) {
        if (f.existsSync()) f.deleteSync();
      }
      bindings.syncDirectory(directory);
      return 'migrated';
    } finally {
      lock.close();
      gate.close();
    }
  }

  /// Records that the migration failed for good — the source is damaged
  /// or the built copy did not verify — so later launches leave the
  /// journal authoritative instead of retrying (Phase 5 B), then throws.
  Never _failMigration(String why) {
    try {
      File('$path$migrationFailedSuffix').writeAsStringSync(
        jsonEncode({'code': IndexedArchive.migrationCode, 'reason': why}),
        flush: true,
      );
    } catch (_) {}
    throw _StateError(null, why, migrationFailed: true);
  }

  /// Factory reset (Phase 5 C): a healthy database is emptied in place
  /// (other isolates keep their handles); any other database is replaced
  /// by an empty activated one, its WAL and SHM removed first so none of
  /// it is replayed into the new file. Busy or unavailable: throws.
  Object? _reset(int epoch) {
    final state = _db != null ? ArchiveDbState.active : _classify(path);
    if (state == ArchiveDbState.active) return _wipe(epoch);
    if (state == ArchiveDbState.unavailable) {
      throw _StateError(state, 'cannot reset an unavailable archive');
    }
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      final f = File('$path$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    final temp = '$path.migrating';
    _deleteDb(temp);
    _build(
      temp,
      (d) => d.execute("UPDATE meta SET v = ? WHERE k = 'epoch'", ['$epoch']),
    );
    _activate(temp, File(path).parent.path);
    _removeResetLeftovers();
    return null;
  }

  /// What a reset must not leave beside the archive: journals kept aside
  /// (`.orphan-<ms>`) and a recorded migration failure.
  void _removeResetLeftovers() {
    final marker = File('$path$migrationFailedSuffix');
    if (marker.existsSync()) marker.deleteSync();
    final file = File(path);
    final name = file.uri.pathSegments.last;
    final prefix = name.substring(0, name.lastIndexOf('.') + 1);
    for (final e in file.parent.listSync()) {
      final n = e.uri.pathSegments.last;
      if (e is File && n.startsWith(prefix) && n.contains('.orphan-')) {
        e.deleteSync();
      }
    }
  }

  /// Creates [temp], runs [fill] on it, returns what fill returned.
  T _build<T>(String temp, T Function(Database db) fill, {String? source}) {
    final d = sqlite3.open(temp);
    try {
      d.execute('PRAGMA journal_mode=WAL');
      d.execute('PRAGMA synchronous=FULL');
      d.execute('PRAGMA foreign_keys=ON');
      _createSchema(d);
      final result = fill(d);
      if (source != null) {
        d.execute("INSERT OR REPLACE INTO meta VALUES('source', ?)", [source]);
      }
      d.execute("INSERT OR REPLACE INTO meta VALUES('activated', '1')");
      _fault('checkpoint');
      d.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      return result;
    } finally {
      d.close();
    }
  }

  void _activate(String temp, String directory) {
    // The WAL was checkpointed and the connection closed: the database is
    // one complete file. The rename is the activation point.
    _fault('rename');
    File(temp).renameSync(path);
    for (final suffix in const ['-wal', '-shm']) {
      final f = File('$temp$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    _syncPublished(directory);
  }

  /// Makes the database's rename into [path] durable. Everything that
  /// deletes the source runs after this returned.
  void _syncPublished(String directory) {
    _fault('syncdir');
    LifecycleMutexBindings().syncDirectory(directory);
  }

  /// Streams the snapshot and replays the log into [d]; returns the
  /// expected counts and epoch.
  ({int records, int seen, int quarantine, int epoch}) _copy(
    Database d,
    File snapshot,
    File log,
  ) {
    final previous = _db;
    _db = d;
    try {
      final scanner = ArchiveSnapshotScanner(snapshot);
      var inBatch = 0;
      d.execute('BEGIN');
      scanner.scan((map, key, raw) {
        final value = jsonDecode(raw);
        switch (map) {
          case 'records':
            _put(key, (value as Map).cast<String, Object?>());
          case 'seen':
            d.execute('INSERT OR REPLACE INTO seen VALUES(?, ?)', [key, value]);
          case 'quarantine':
            d.execute('INSERT OR REPLACE INTO quarantine VALUES(?, ?)', [
              key,
              jsonEncode(value),
            ]);
        }
        if (inBatch == 10) _fault('copy');
        if (++inBatch >= 1000) {
          d.execute('COMMIT');
          d.execute('BEGIN');
          inBatch = 0;
        }
      });
      if (scanner.scalars['schema'] != 2) {
        throw const FormatException('not a schema-2 archive');
      }
      d.execute("UPDATE meta SET v = ? WHERE k = 'epoch'", [
        '${scanner.scalars['epoch'] ?? 0}',
      ]);
      final generation = scanner.scalars['gen'];
      _eachFrame(log, generation is int ? generation : 0, (delta) {
        _apply(delta.cast<String, Object?>());
        return true;
      });
      d.execute('COMMIT');
      int count(String table) =>
          d.select('SELECT count(*) AS n FROM $table').first['n'] as int;
      return (
        records: count('records'),
        seen: count('seen'),
        quarantine: count('quarantine'),
        epoch: int.parse(
          d.select("SELECT v FROM meta WHERE k = 'epoch'").first['v'] as String,
        ),
      );
    } catch (_) {
      if (!d.autocommit) d.execute('ROLLBACK');
      rethrow;
    } finally {
      _db = previous;
    }
  }

  /// The log's committed frames for [generation], read from the file one
  /// frame at a time — memory is bounded by the largest frame, not the log
  /// (Phase 5 B). A stale log (one generation behind: its frames are in
  /// the snapshot) or none gives nothing; a torn tail ends it; anything
  /// else that does not verify fails the migration (fail closed, source
  /// kept) — the rules of readJournalFrames.
  ///
  /// [onFrame] gets each delta in order and returns false to stop. A
  /// callback, not a generator: an iteration stopped early (or a consumer
  /// that throws) left a generator's file open — on Windows the log then
  /// could not be renamed or deleted (Phase 5 CI).
  static void _eachFrame(
    File log,
    int generation,
    bool Function(Map delta) onFrame,
  ) {
    if (!log.existsSync() || log.lengthSync() == 0) return;
    final file = log.openSync();
    try {
      final length = file.lengthSync();
      final header = readJournalHeader(
        file.readSync(length < journalHeadBytes ? length : journalHeadBytes),
      );
      if (header == null) throw const FormatException('damaged journal header');
      if (header.generation == generation - 1) return;
      if (header.generation != generation) {
        throw const FormatException('journal of another generation');
      }
      var at = header.length;
      while (at < length) {
        file.setPositionSync(at);
        // Fewer bytes than a frame header: an append cut short.
        if (length - at < journalFrameOverhead) return;
        final head = file.readSync(journalFrameOverhead);
        // The file grew but nothing of the append reached the disk.
        if (head.every((b) => b == 0) && _zeroFrom(file, at, length)) return;
        final next =
            at + journalFrameOverhead + ByteData.sublistView(head).getUint32(0);
        if (next > length) return; // a final frame never completely written
        file.setPositionSync(at);
        final frame = file.readSync(next - at);
        Object? payload;
        final read = readJournalFrames(frame, 0, (p) => payload = p);
        if (read.tail != JournalTail.clean) {
          // Only the file's final frame, its payload never written, is torn.
          if (read.tail == JournalTail.torn && next == length) return;
          throw const FormatException('corrupt journal frame');
        }
        if (payload is! Map) throw const FormatException('journal delta');
        if (!onFrame(payload as Map)) return;
        at = next;
      }
    } finally {
      file.closeSync();
    }
  }

  /// Whether [file] holds only zero bytes from [at] to [length].
  static bool _zeroFrom(RandomAccessFile file, int at, int length) {
    file.setPositionSync(at);
    while (file.positionSync() < length) {
      final chunk = file.readSync(1 << 16);
      if (chunk.isEmpty) break;
      if (chunk.any((b) => b != 0)) return false;
    }
    return true;
  }

  /// Every record, stamp and quarantined record of the built database
  /// against the source: untouched records directly from the snapshot,
  /// records the log touched by replaying the log over their snapshot
  /// values (only those are held in memory).
  void _verify(
    String temp,
    File snapshot,
    File log,
    ({int records, int seen, int quarantine, int epoch}) built,
  ) {
    final d = sqlite3.open(temp, mode: OpenMode.readOnly);
    final previous = _db;
    _db = d;
    // The touched records' expected values are rebuilt in a scratch file,
    // not in memory: a log that rewrote most of a large archive would
    // otherwise hold all of it at once (Phase 5 B measured 3.6 GB at 50k).
    // A throwaway, deleted below: no durability needed.
    final scratchPath = '$temp.verify';
    _deleteDb(scratchPath);
    final x = sqlite3.open(scratchPath);
    try {
      final check = d.select('PRAGMA integrity_check');
      if (check.length != 1 || check.first.values.first != 'ok') {
        throw StateError('integrity check failed');
      }
      x.execute('PRAGMA journal_mode=OFF');
      x.execute('PRAGMA synchronous=OFF');
      x.execute('''
        CREATE TABLE r(key TEXT PRIMARY KEY, v TEXT NOT NULL) WITHOUT ROWID;
        CREATE TABLE s(key TEXT PRIMARY KEY, v TEXT NOT NULL) WITHOUT ROWID;
      ''');
      final scanner = ArchiveSnapshotScanner(snapshot);
      // Pass 1 over the log: which keys it touches (keys only). The
      // snapshot's generation is its first member.
      final head = snapshot.openSync();
      final gen = snapshotGenerationOf(
        String.fromCharCodes(head.readSync(journalHeadBytes)),
      );
      head.closeSync();
      final touchedRecords = <String>{};
      final touchedSeen = <String>{};
      _eachFrame(log, gen ?? 0, (delta) {
        for (final part in const ['r', 'p']) {
          touchedRecords.addAll(
            ((delta[part] as Map?) ?? const {}).keys.cast(),
          );
        }
        touchedSeen.addAll(((delta['s'] as Map?) ?? const {}).keys.cast());
        return true;
      });
      // Pass 2 over the snapshot: compare untouched entries directly; the
      // touched ones' bases go to the scratch file.
      var records = 0, seen = 0, quarantine = 0;
      x.execute('BEGIN');
      scanner.scan((map, key, raw) {
        switch (map) {
          case 'records':
            if (touchedRecords.contains(key)) {
              x.execute('INSERT OR REPLACE INTO r VALUES(?, ?)', [key, raw]);
            } else {
              records++;
              if (!_same(_read(key), _record(jsonDecode(raw)))) {
                throw StateError('record differs after migration');
              }
            }
          case 'seen':
            if (touchedSeen.contains(key)) {
              x.execute('INSERT OR REPLACE INTO s VALUES(?, ?)', [key, raw]);
            } else {
              seen++;
              final rows = d.select('SELECT at FROM seen WHERE key = ?', [key]);
              if (rows.isEmpty || rows.first['at'] != jsonDecode(raw)) {
                throw StateError('first-seen stamp differs after migration');
              }
            }
          case 'quarantine':
            quarantine++;
            final rows = d.select(
              'SELECT record FROM quarantine WHERE key = ?',
              [key],
            );
            if (rows.isEmpty ||
                !_same(
                  jsonDecode(rows.first['record'] as String),
                  jsonDecode(raw),
                )) {
              throw StateError('quarantined record differs after migration');
            }
        }
      });
      // Pass 3 over the log: replay each delta on just the rows it names,
      // with the journal's own applyJournalDelta (not this engine's copy).
      var epoch = scanner.scalars['epoch'] ?? 0;
      Object? load(String table, String key) {
        final rows = x.select('SELECT v FROM $table WHERE key = ?', [key]);
        return rows.isEmpty ? null : jsonDecode(rows.first['v'] as String);
      }

      void store(String table, String key, Object? value) => value == null
          ? x.execute('DELETE FROM $table WHERE key = ?', [key])
          : x.execute('INSERT OR REPLACE INTO $table VALUES(?, ?)', [
              key,
              jsonEncode(value),
            ]);

      _eachFrame(log, gen ?? 0, (delta) {
        final recordKeys = <String>{
          for (final part in const ['r', 'p'])
            ...((delta[part] as Map?) ?? const {}).keys.cast<String>(),
        };
        final seenKeys = ((delta['s'] as Map?) ?? const {}).keys
            .cast<String>();
        final state = <String, dynamic>{
          'records': <String, dynamic>{
            for (final key in recordKeys) key: ?load('r', key),
          },
          'seen': <String, dynamic>{},
          'epoch': epoch,
        };
        applyJournalDelta(state, delta);
        final after = state['records'] as Map;
        for (final key in recordKeys) {
          store('r', key, after[key]);
        }
        final stamps = state['seen'] as Map;
        for (final key in seenKeys) {
          store('s', key, stamps[key]);
        }
        epoch = state['epoch'];
        return true;
      });
      x.execute('COMMIT');
      for (final key in touchedRecords) {
        final want = load('r', key);
        final have = _read(key);
        if (want == null ? have != null : !_same(have, _record(want))) {
          throw StateError('replayed record differs after migration');
        }
        if (want != null) records++;
      }
      for (final key in touchedSeen) {
        final want = load('s', key);
        final rows = d.select('SELECT at FROM seen WHERE key = ?', [key]);
        if (want == null
            ? rows.isNotEmpty
            : (rows.isEmpty || rows.first['at'] != want)) {
          throw StateError('replayed stamp differs after migration');
        }
        if (want != null) seen++;
      }
      if (records != built.records ||
          seen != built.seen ||
          quarantine != built.quarantine ||
          epoch != built.epoch) {
        throw StateError('migrated counts or epoch differ');
      }
    } finally {
      _db = previous;
      d.close();
      x.close();
      _deleteDb(scratchPath);
    }
  }

  /// A source record as the database gives it back: a null body is stored
  /// as no body (the same to ArticleRecord.fromJson).
  static Object? _record(Object? value) => value is Map && value['body'] == null
      ? ({...value}..remove('body'))
      : value;

  /// Deep equality of decoded JSON values (maps compared by key, not
  /// order), without encoding them.
  static bool _same(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final MapEntry(:key, :value) in a.entries) {
        if (!b.containsKey(key) || !_same(value, b[key])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_same(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  Object? _wipe(int epoch) {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('''
        DELETE FROM bodies; DELETE FROM records; DELETE FROM seen;
        DELETE FROM quarantine;
      ''');
      db.execute("UPDATE meta SET v = ? WHERE k = 'epoch'", ['$epoch']);
      // A reset's result is an active (empty) archive by definition.
      db.execute("INSERT OR REPLACE INTO meta VALUES('activated', '1')");
      db.execute('COMMIT');
    } catch (_) {
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    }
    // Deleted rows stay in free pages until rewritten: a reset rewrites
    // the file without them, and drops what a dead migration left.
    db.execute('VACUUM');
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    _deleteDb('$path.migrating');
    _removeResetLeftovers();
    return null;
  }

  Object? _load(
    Map<String, Object?> records,
    Map<String, Object?> seen,
    Map<String, Object?> quarantine,
    int? epoch,
  ) {
    db.execute('BEGIN IMMEDIATE');
    try {
      for (final MapEntry(:key, :value) in records.entries) {
        _put(key, (value as Map).cast<String, Object?>());
      }
      for (final MapEntry(:key, :value) in seen.entries) {
        db.execute('INSERT OR REPLACE INTO seen VALUES(?, ?)', [key, value]);
      }
      for (final MapEntry(:key, :value) in quarantine.entries) {
        db.execute('INSERT OR REPLACE INTO quarantine VALUES(?, ?)', [
          key,
          jsonEncode(value),
        ]);
      }
      if (epoch != null) {
        db.execute("UPDATE meta SET v = ? WHERE k = 'epoch'", ['$epoch']);
      }
      db.execute('COMMIT');
    } catch (_) {
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    }
    return null;
  }
}
