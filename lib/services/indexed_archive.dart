import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import 'indexed_archive_api.dart';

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
  });

  /// The database file.
  final String path;
  final int maxQueued;

  /// How long a write waits for another connection's write lock (SQLite
  /// busy timeout): the archive's lock-timeout contract.
  final Duration busyTimeout;
  final Duration transactionTimeout;

  static const int schemaVersion = 1;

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
  listRecords({bool withBodies = false, bool quarantine = false}) async {
    final r = (await _call('list', [withBodies, quarantine])) as List;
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
    // past the worker's own timeout.
    Timer(transactionTimeout, () => _release(id));
    return (id, (r[1] as Map).cast<String, dynamic>());
  }

  Future<void> _txnTail = Future<void>.value();
  final _open = <int, Completer<void>>{};

  void _release(int txn) {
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
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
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

  void _pump() {
    if (_running != null || _closed) return;
    final next = _queue.isNotEmpty
        ? _queue.removeFirst()
        : _maintenance.isNotEmpty
        ? _maintenance.removeFirst()
        : null;
    if (next == null) return;
    if (_room.isNotEmpty && _pending < maxQueued) {
      _room.removeFirst().complete();
    }
    _running = next;
    unawaited(_run(next));
  }

  Future<void> _run(_Request request) async {
    try {
      final worker = await (_worker != null
          ? Future.value(_worker!)
          : _starting ??= _Worker.spawn(
              path: path,
              busyTimeoutMs: busyTimeout.inMilliseconds,
              transactionTimeoutMs: transactionTimeout.inMilliseconds,
            ));
      _worker = worker;
      _starting = null;
      request.done.complete(await worker.call(request.op, request.args));
    } catch (error) {
      _starting = null;
      if (error is IndexedArchiveException) {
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
  int _next = 0;
  bool _dead = false;

  static Future<_Worker> spawn({
    required String path,
    required int busyTimeoutMs,
    required int transactionTimeoutMs,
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
      final done = worker._pending.remove(id);
      if (done == null) return;
      if (ok) {
        done.complete(value);
      } else {
        final [kind as String, text as String] = value as List<Object?>;
        done.completeError(switch (kind) {
          'unknown' => const IndexedCommitUnknown(),
          'busy' => IndexedArchiveException(text, busy: true),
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
      (replies.sendPort, path, busyTimeoutMs, transactionTimeoutMs),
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
    _commands.send([id, op, args]);
    return done.future;
  }

  void _fail(String why) {
    _dead = true;
    for (final c in _pending.values) {
      c.completeError(IndexedArchiveException(why));
    }
    _pending.clear();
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

  static void _main((SendPort, String, int, int) args) {
    final (replies, path, busyTimeoutMs, transactionTimeoutMs) = args;
    final commands = ReceivePort();
    final engine = _Engine(path, busyTimeoutMs);
    Timer? txnTimer;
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
        if (op == 'close') commands.close();
      } on _CommitUnknown catch (e) {
        replies.send([
          id,
          false,
          ['unknown', '$e'],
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

class _CommitUnknown implements Exception {
  const _CommitUnknown(this.cause);
  final Object cause;
  @override
  String toString() => 'commit outcome unknown: $cause';
}

/// The database side, on the worker isolate.
class _Engine {
  _Engine(this.path, this.busyTimeoutMs);
  final String path;
  final int busyTimeoutMs;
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
        return _list(params[0] as bool, params[1] as bool);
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

  List<Object?> _list(bool withBodies, bool quarantine) {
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
        : db.select('SELECT key, has_body, meta FROM records');
    for (final r in rows) {
      final record = jsonDecode(r['meta'] as String) as Map;
      if (withBodies && r['body'] != null) record['body'] = r['body'];
      records.add(record);
      if (r['has_body'] == 1) withBody.add(r['key'] as String);
    }
    return [records, withBody];
  }

  List<Object?> _begin(List<String> recordKeys, List<String> seenKeys) {
    if (_txn != null) throw StateError('a transaction is already open');
    db.execute('BEGIN IMMEDIATE');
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
      db.execute('COMMIT');
    } catch (e) {
      // SQLite may have rolled back or not: the outcome is not known here.
      _txn = null;
      try {
        if (!db.autocommit) db.execute('ROLLBACK');
      } catch (_) {}
      throw _CommitUnknown(e);
    }
    _txn = null;
    return null;
  }

  void _rollback() {
    _txn = null;
    try {
      if (!db.autocommit) db.execute('ROLLBACK');
    } catch (_) {}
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

  Object? _wipe(int epoch) {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('''
        DELETE FROM bodies; DELETE FROM records; DELETE FROM seen;
        DELETE FROM quarantine;
      ''');
      db.execute("UPDATE meta SET v = ? WHERE k = 'epoch'", ['$epoch']);
      db.execute('COMMIT');
    } catch (_) {
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    }
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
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
