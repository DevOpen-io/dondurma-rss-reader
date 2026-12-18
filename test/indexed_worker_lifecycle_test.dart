import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:sqlite3/sqlite3.dart';

// D-1: the database worker's lifetime. Every worker has an owner (the
// IndexedArchive, and the isolate that created it); it ends with an
// explicit close or when that isolate exits (Android tearing the engine
// down with its Activity), its connection closed and nothing it was not
// asked to commit committed.

const _feed = 'https://lifecycle.test/feed';
ArticleRecord _record(String id) => ArticleRecord(
  id: id,
  feedUrl: _feed,
  title: id,
  owners: const {'bookmark'},
  generation: 1,
);

/// Whether no connection holds [db] open. SQLite removes the WAL when the
/// last connection closes, but Apple's system SQLite keeps it (persistent
/// WAL), so a present WAL is settled by leaving WAL mode: SQLite allows
/// that only to the sole connection to the database.
bool _noConnection(String db) {
  if (!File('$db-wal').existsSync()) return true;
  final probe = sqlite3.open(db);
  try {
    probe.execute('PRAGMA busy_timeout=0');
    final mode = probe.select('PRAGMA journal_mode=DELETE').first.values.first;
    return mode == 'delete';
  } on SqliteException {
    return false;
  } finally {
    probe.close();
  }
}

Future<void> _untilClosed(String db) async {
  final until = DateTime.now().add(const Duration(seconds: 10));
  while (!_noConnection(db)) {
    if (DateTime.now().isAfter(until)) {
      fail('a connection to $db is still open');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<bool> _has(String db, String id) async {
  final archive = IndexedArchive(path: db);
  try {
    return await ArticleRecordStore.indexed(
          archive,
        ).read(ArticleRef(_feed, id)) !=
        null;
  } finally {
    await archive.close();
  }
}

/// An "engine": opens the archive, commits `committed`, opens a
/// transaction it never finishes, then is torn down (Isolate.exit, as the
/// engine shuts its root isolate down whatever ports are open).
Future<void> _engine((String, SendPort) args) async {
  final (db, report) = args;
  final archive = IndexedArchive(path: db);
  final store = ArticleRecordStore.indexed(archive);
  await store.write(_record('committed'));
  final (txn, _) = await archive.begin(['never'], const []);
  report.send(txn);
  Isolate.exit();
}

/// An engine torn down while the database is being written in bulk.
Future<void> _engineDuringLoad((String, SendPort) args) async {
  final (db, report) = args;
  final archive = IndexedArchive(path: db);
  await archive.epoch(); // worker up
  unawaited(
    archive
        .load(
          records: {
            for (var i = 0; i < 2000; i++)
              ArticleRef(_feed, 'bulk-$i').key: _record('bulk-$i').toJson(),
          },
        )
        .catchError((_) {}),
  );
  report.send('loading');
  Isolate.exit();
}

void main() {
  late Directory dir;
  late String db;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('indexed_lifecycle_');
    db = '${dir.path}/a.db';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Matcher closedError() => throwsA(
    isA<IndexedArchiveException>().having(
      (e) => e.message,
      'message',
      'closed',
    ),
  );

  // The probe itself: it must see a connection that is still open, with a
  // WAL whether or not this SQLite deletes it on the last close.
  test('the closed-connection probe sees an open connection', () async {
    final open = sqlite3.open(db)
      ..execute('PRAGMA journal_mode=WAL')
      ..execute('CREATE TABLE t(x)')
      ..execute('INSERT INTO t VALUES(1)');
    expect(File('$db-wal').existsSync(), isTrue);
    expect(_noConnection(db), isFalse);
    open.close();
    await _untilClosed(db);
  });

  test('a worker starts and closes; its connection is closed', () async {
    final archive = IndexedArchive(path: db);
    await ArticleRecordStore.indexed(archive).write(_record('a'));
    await archive.close();
    await _untilClosed(db);
    expect(await _has(db, 'a'), isTrue);
  });

  test('close is idempotent; requests after it are refused', () async {
    final archive = IndexedArchive(path: db);
    await archive.epoch();
    await archive.close();
    await archive.close();
    await expectLater(archive.epoch(), closedError());
    await _untilClosed(db);
  });

  test('close while the worker is starting leaks no worker', () async {
    for (var i = 0; i < 5; i++) {
      final archive = IndexedArchive(path: db);
      final first = archive.epoch().then<Object?>((v) => v, onError: (e) => e);
      await archive.close();
      await first; // finished or refused, never hanging
    }
    await _untilClosed(db);
  });

  test('close during a pending read: it finishes or is refused', () async {
    final archive = IndexedArchive(path: db);
    await ArticleRecordStore.indexed(archive).write(_record('a'));
    final reads = [
      for (var i = 0; i < 20; i++)
        archive
            .readRecord(ArticleRef(_feed, 'a').key)
            .then<Object?>((v) => v, onError: (e) => e),
    ];
    await archive.close();
    for (final r in await Future.wait(reads)) {
      expect(
        r,
        anyOf(isA<Map<String, Object?>>(), isA<IndexedArchiveException>()),
      );
    }
    await _untilClosed(db);
  });

  test(
    'close during an open write: it is rolled back, nothing half-written',
    () async {
      final archive = IndexedArchive(path: db);
      await archive.begin([ArticleRef(_feed, 'open').key], const []);
      await archive.close();
      await _untilClosed(db);
      expect(await _has(db, 'open'), isFalse);
    },
  );

  test('close right after a commit was sent: the commit completes', () async {
    final archive = IndexedArchive(path: db);
    final write = ArticleRecordStore.indexed(archive).write(_record('late'));
    await Future<void>.delayed(Duration.zero);
    await archive.close();
    final result = await write.then<Object?>((v) => v, onError: (e) => e);
    await _untilClosed(db);
    // Acknowledged means durable; anything else may not claim it.
    if (result == StoreWriteResult.applied) {
      expect(await _has(db, 'late'), isTrue);
    }
  });

  test('close during maintenance and with waiters beyond the queue', () async {
    final archive = IndexedArchive(path: db, maxQueued: 4);
    await archive.epoch();
    final calls = <Future<Object?>>[
      archive.checkpoint().then<Object?>((_) => null, onError: (e) => e),
      for (var i = 0; i < 30; i++)
        archive.epoch().then<Object?>((v) => v, onError: (e) => e),
    ];
    await archive.close();
    await Future.wait(calls).timeout(const Duration(seconds: 10));
    await _untilClosed(db);
  });

  test('close releases a begin waiting for the open transaction', () async {
    final archive = IndexedArchive(path: db);
    await archive.begin(['k1'], const []);
    final second = archive
        .begin(['k2'], const [])
        .then<Object?>((v) => v, onError: (e) => e);
    await archive.close();
    expect(
      await second.timeout(const Duration(seconds: 5)),
      isA<IndexedArchiveException>(),
    );
    await _untilClosed(db);
  });

  test('a new archive works after a legitimate close, 20 times', () async {
    for (var i = 0; i < 20; i++) {
      final archive = IndexedArchive(path: db);
      await ArticleRecordStore.indexed(archive).write(_record('r$i'));
      await archive.close();
    }
    await _untilClosed(db);
    for (var i = 0; i < 20; i += 7) {
      expect(await _has(db, 'r$i'), isTrue);
    }
  });

  test(
    'closing one owner leaves another owner of the same database working',
    () async {
      final foreground = IndexedArchive(path: db);
      final background = IndexedArchive(path: db);
      await ArticleRecordStore.indexed(foreground).write(_record('fg'));
      await ArticleRecordStore.indexed(background).write(_record('bg1'));
      await foreground.close();
      final store = ArticleRecordStore.indexed(background);
      expect(await store.write(_record('bg2')), StoreWriteResult.applied);
      expect(await store.read(ArticleRef(_feed, 'fg')), isNotNull);
      await background.close();
      await _untilClosed(db);
    },
  );

  group('engine teardown (the isolate that owns the archive exits)', () {
    test('the worker closes the database and ends; an open transaction is '
        'rolled back, committed data stays', () async {
      final report = ReceivePort();
      await Isolate.spawn(_engine, (db, report.sendPort));
      await report.first;
      // Before D-1 the orphan worker kept the connection and the write
      // lock for ever: the WAL never went away.
      await _untilClosed(db);
      expect(await _has(db, 'committed'), isTrue);
      expect(await _has(db, 'never'), isFalse);
      // The write lock is free: a new owner writes at once.
      final next = IndexedArchive(path: db);
      expect(
        await ArticleRecordStore.indexed(next).write(_record('next')),
        StoreWriteResult.applied,
      );
      await next.close();
    });

    test('repeated engine generations leave no worker behind', () async {
      for (var i = 0; i < 10; i++) {
        final report = ReceivePort();
        await Isolate.spawn(_engine, (db, report.sendPort));
        await report.first;
        await _untilClosed(db);
      }
      expect(await _has(db, 'committed'), isTrue);
    });

    test('teardown during a bulk write: all of it or none of it', () async {
      final report = ReceivePort();
      await Isolate.spawn(_engineDuringLoad, (db, report.sendPort));
      await report.first;
      await _untilClosed(db);
      final archive = IndexedArchive(path: db);
      final n = (await archive.listRecords()).records.length;
      await archive.close();
      expect(n, anyOf(0, 2000));
    });
  });
}
