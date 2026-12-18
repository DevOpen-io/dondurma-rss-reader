import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';
import 'package:sqlite3/sqlite3.dart';

/// Phase 4 G: migration from the journaled archive (and, through it, from
/// v2/v1) to the indexed archive.
void main() {
  late Directory dir;
  String base() => '${dir.path}/feeds.hive';
  File v3() => File('${base()}.article-archive.v3.json');
  File v3log() => File('${v3().path}.log');
  File v2() => File('${base()}.article-archive.v2.json');
  File db() => File('${base()}.article-archive.db');
  const feed = 'https://migrate.test/feed';
  ArticleRef ref(String id) => ArticleRef(feed, id);

  ArticleRecordStore journal() => ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: v3()),
    previous: FileObservedArticlePersistence(stateFile: v2()),
    legacy: FileObservedArticlePersistence(
      stateFile: File('${base()}.article-archive.json'),
    ),
  );

  ArticleRecordStore indexed({int? freeBytes, String? fault}) =>
      ArticleRecordStore.migratingTo(
        IndexedArchive(
          path: db().path,
          debugFreeBytes: freeBytes,
          debugFault: fault,
        ),
        journal: journal(),
        journalBase: v3().path,
      );

  ArticleRecord record(int i) => ArticleRecord(
    id: 'id$i',
    feedUrl: feed,
    title: 'Title $i ğüşçö',
    body: i % 7 == 0 ? null : 'Body $i ${'çevrimdışı ' * (i % 40)}',
    owners: {i.isEven ? 'bookmark' : 'tempCache'},
    generation: 1 + i % 3,
    tombstoned: i % 11 == 0,
    attempts: i % 4,
  );

  /// Everything a store holds, comparable across backends.
  Future<Map<String, Object?>> contents(ArticleRecordStore s) async {
    final gc = await s.listRecordsForGc();
    expect(gc.clean, isTrue);
    final records = <String, Object?>{};
    for (final r in gc.records) {
      // Lists may leave bodies out: read each whole.
      records[ArticleRef(r.feedUrl, r.id).key] = (await s.read(
        ArticleRef(r.feedUrl, r.id),
      ))!.toJson();
    }
    return {
      'records': records,
      'withBody': (gc.withBody.map((r) => r.key).toList()..sort()),
      'seen': {
        for (final e in (await s.allFirstSeen()).entries)
          e.key.key: e.value.toIso8601String(),
      },
      'epoch': await s.currentEpoch(),
    };
  }

  /// A v3 archive with a snapshot AND log frames on top of it: patches,
  /// replaces, deletes, stamps.
  Future<Map<String, Object?>> seedV3(int n) async {
    final j = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: v3()),
      compactAfterLogBytes: 1 << 40,
    );
    for (var i = 0; i < n; i++) {
      await j.write(record(i));
    }
    // Fold what we have into the snapshot, then keep a log on top.
    final compacting = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: v3()),
      compactAfterLogBytes: 0,
    );
    await compacting.recordFirstSeen(ref('id0'), DateTime.utc(2026, 1, 2));
    await j.mutate(ref('id1'), (c) => c!.copyWith(attempts: 9));
    await j.deleteRecord(ref('id2'));
    await j.write(record(n + 1));
    await j.recordFirstSeen(ref('id3'), DateTime.utc(2026, 2, 3));
    await j.bumpEpoch();
    expect(v3log().lengthSync(), greaterThan(journalHeader(1).length));
    return contents(journal());
  }

  setUp(() => dir = Directory.systemTemp.createTempSync('indexed_migration_'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('no archive at all: an empty database, nothing else', () async {
    final s = indexed();
    expect(await s.listRecords(), isEmpty);
    expect(await s.write(record(1)), StoreWriteResult.applied);
    expect(db().existsSync(), isTrue);
    expect(v3().existsSync(), isFalse);
  });

  test('a v3 snapshot with a log migrates exactly; the source goes', () async {
    final before = await seedV3(60);
    final s = indexed();
    expect(await contents(s), before);
    expect(v3().existsSync(), isFalse);
    expect(v3log().existsSync(), isFalse);
    // And it is the store from now on: a write lands and a reopen sees it.
    expect(
      await s.mutate(ref('id1'), (c) => c!.copyWith(attempts: 2)),
      StoreWriteResult.applied,
    );
    expect((await indexed().read(ref('id1')))!.attempts, 2);
  });

  test('a larger archive (2,000 records with bodies)', () async {
    final before = await seedV3(2000);
    expect(await contents(indexed()), before);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a v2 archive goes through the journal migration first', () async {
    v2().writeAsStringSync(
      jsonEncode({
        'schema': 2,
        'records': {
          for (var i = 0; i < 20; i++) ref('id$i').key: record(i).toJson(),
        },
        'seen': {ref('id4').key: '2026-03-01T00:00:00.000Z'},
        'quarantine': <String, dynamic>{},
        'epoch': 5,
      }),
    );
    final s = indexed();
    final after = await contents(s);
    expect((after['records'] as Map), hasLength(20));
    expect(after['epoch'], 5);
    expect((after['seen'] as Map), hasLength(1));
    expect(v3().existsSync(), isFalse);
    final v2left = jsonDecode(v2().readAsStringSync()) as Map;
    expect(v2left['records'] as Map, isEmpty);
  });

  test('a damaged source fails the migration: nothing activates, the '
      'source is kept, the store fails closed and retries', () async {
    await seedV3(10);
    final bytes = v3log().readAsBytesSync();
    bytes[bytes.length - 3] ^= 0xff; // a complete frame gone bad
    v3log().writeAsBytesSync(bytes);
    final s = indexed();
    expect(await s.read(ref('id1')), isNull);
    expect(await s.write(record(99)), StoreWriteResult.failed);
    expect(db().existsSync(), isFalse);
    expect(v3log().readAsBytesSync(), bytes);
  });

  test('too little free space refuses before writing anything', () async {
    await seedV3(10);
    final s = indexed(freeBytes: 0);
    expect(await s.read(ref('id1')), isNull);
    expect(db().existsSync(), isFalse);
    expect(File('${db().path}.migrating').existsSync(), isFalse);
    expect(v3().existsSync(), isTrue);
  });

  test('a migration that died part way starts over from the source', () async {
    final before = await seedV3(30);
    // A dead attempt's half-built database.
    File('${db().path}.migrating').writeAsStringSync('half a database');
    expect(await contents(indexed()), before);
    expect(File('${db().path}.migrating').existsSync(), isFalse);
  });

  test('activated but the source not yet removed: it is removed, and the '
      'database (not the stale source) is the truth', () async {
    final before = await seedV3(20);
    final kept = v3().readAsBytesSync();
    final keptLog = v3log().readAsBytesSync();
    final s = indexed();
    expect(await contents(s), before);
    await s.mutate(ref('id1'), (c) => c!.copyWith(attempts: 3));
    // Simulate the death between the rename and the source removal.
    v3().writeAsBytesSync(kept);
    v3log().writeAsBytesSync(keptLog);
    final again = indexed();
    expect((await again.read(ref('id1')))!.attempts, 3);
    expect(v3().existsSync(), isFalse);
  });

  test('migration runs once; a second open is a no-op', () async {
    final before = await seedV3(15);
    expect(await contents(indexed()), before);
    expect(await contents(indexed()), before);
  });

  test(
    'two isolates migrating at once end with one verified database',
    () async {
      final before = await seedV3(200);
      final path = dir.path;
      final other = Isolate.run(() async {
        final b = '$path/feeds.hive';
        final s = ArticleRecordStore.migratingTo(
          IndexedArchive(path: '$b.article-archive.db'),
          journal: ArticleRecordStore(
            KernelLockedArchivePersistence(
              stateFile: File('$b.article-archive.v3.json'),
            ),
          ),
          journalBase: '$b.article-archive.v3.json',
        );
        return (await s.listRecords()).length;
      });
      final mine = await contents(indexed());
      expect(await other, (before['records'] as Map).length);
      expect(mine, before);
    },
  );

  // CI (Linux, full suite): "two isolates migrating at once" once saw an
  // empty list in the second isolate. One way there: the activation check
  // opened the database without a busy timeout, so another connection
  // holding a lock at that moment (WAL set-up, recovery, a checkpoint)
  // failed the whole migration step at once.
  test('an active database briefly locked by another connection still '
      'opens', () async {
    final before = await seedV3(20);
    final first = IndexedArchive(path: db().path);
    expect(
      await contents(
        ArticleRecordStore.migratingTo(
          first,
          journal: journal(),
          journalBase: v3().path,
        ),
      ),
      before,
    );
    await first.close();
    final holder = sqlite3.open(db().path)
      ..execute('PRAGMA locking_mode=EXCLUSIVE')
      ..execute('BEGIN EXCLUSIVE');
    final released = Future<void>.delayed(
      const Duration(milliseconds: 300),
      () => holder
        ..execute('COMMIT')
        ..close(),
    );
    final fresh = indexed();
    final listed = await fresh.listRecords();
    await released;
    expect(listed, hasLength((before['records'] as Map).length));
  });

  test('a reset during the migration leaves everything empty', () async {
    await seedV3(300);
    final s = indexed();
    final reading = s.listRecords();
    final reset = s.wipeAll();
    await reading;
    expect(await reset, isTrue);
    final fresh = indexed();
    expect(await fresh.listRecords(), isEmpty);
    expect(v3().existsSync() && v3().lengthSync() > 200, isFalse);
    expect(File('${db().path}.migrating').existsSync(), isFalse);
  });

  test('v1 to SQLite end to end: the re-keyed record and the quarantined '
      'one both arrive; the epoch carries over', () async {
    File('${base()}.article-archive.json').writeAsStringSync(
      jsonEncode({
        'schema': 1,
        'records': {
          for (final id in ['solo', 'shared'])
            id: {
              'id': id,
              'feedUrl': feed,
              'body': '<p>$id</p>',
              'owners': ['bookmark'],
              'generation': 1,
            },
        },
        'seen': <String, Object?>{},
        'epoch': 42,
      }),
    );
    FeedItem item(String id, String feedUrl) => FeedItem(
      id: id,
      siteName: 'Site',
      title: id,
      description: '',
      link: '$feedUrl/$id',
      feedUrl: feedUrl,
    );
    final known = [
      item('solo', feed),
      item('shared', feed),
      item('shared', 'https://other.test/feed'),
    ];
    final s = ArticleRecordStore.migratingTo(
      IndexedArchive(path: db().path),
      journal: ArticleRecordStore(
        KernelLockedArchivePersistence(stateFile: v3()),
        previous: FileObservedArticlePersistence(stateFile: v2()),
        legacy: FileObservedArticlePersistence(
          stateFile: File('${base()}.article-archive.json'),
        ),
        knownInstances: () => known,
      ),
      journalBase: v3().path,
    );
    expect((await s.read(ref('solo')))!.body, '<p>solo</p>');
    expect(await s.read(ref('shared')), isNull);
    final gc = await s.listRecordsForGc();
    expect(gc.clean, isTrue);
    expect(gc.quarantine.map((r) => r.id), ['shared']);
    expect(await s.currentEpoch(), greaterThanOrEqualTo(42));
    expect(db().existsSync(), isTrue);
    expect(v3().existsSync(), isFalse);
  });

  group('Phase 5 B: a failure at each migration step', () {
    Future<void> failsBeforeActivation(String fault) async {
      final before = await seedV3(40);
      final s = indexed(fault: fault);
      expect(await s.write(record(500)), StoreWriteResult.failed);
      expect(db().existsSync(), isFalse, reason: 'nothing activated');
      expect(await contents(journal()), before, reason: 'source untouched');
      final again = indexed();
      expect(await contents(again), before);
      expect(File('${db().path}.migrating').existsSync(), isFalse);
      expect(File('${db().path}$migrationFailedSuffix').existsSync(), isFalse);
    }

    test('disk full part way through the copy', () async {
      await failsBeforeActivation('copy');
    });

    test('the checkpoint fails', () async {
      await failsBeforeActivation('checkpoint');
    });

    test('the activation rename fails', () async {
      await failsBeforeActivation('rename');
    });

    Future<void> failsAfterActivation(String fault) async {
      final before = await seedV3(40);
      final s = indexed(fault: fault);
      // The step after the rename failed: this call fails …
      expect(await s.write(record(500)), StoreWriteResult.failed);
      expect(db().existsSync(), isTrue, reason: 'the rename happened');
      // … the next one finds the active database and retires the source,
      // which is exactly what it was built from.
      expect(await contents(s), before);
      expect(v3().existsSync(), isFalse);
      expect(v3log().existsSync(), isFalse);
      expect(
        dir.listSync().where((e) => e.path.contains('.orphan-')),
        isEmpty,
      );
      expect(await contents(indexed()), before);
    }

    test('the directory sync after the rename fails, on every retry too: '
        'the source stays until a sync succeeds', () async {
      final before = await seedV3(40);
      final s = indexed(fault: 'syncdir');
      expect(await s.write(record(500)), StoreWriteResult.failed);
      expect(db().existsSync(), isTrue, reason: 'the rename happened');
      // The database is found active again, but its publication still
      // cannot be synced: the only proven-durable copy must stay.
      for (var i = 0; i < 3; i++) {
        await s.write(record(501 + i));
        expect(v3().existsSync(), isTrue, reason: 'retry $i kept the source');
      }
      expect(dir.listSync().where((e) => e.path.contains('.orphan-')), isEmpty);
      final healthy = indexed();
      expect(await contents(healthy), before);
      expect(v3().existsSync(), isFalse);
      expect(v3log().existsSync(), isFalse);
    });

    test('removing the source fails', () async {
      await failsAfterActivation('removeSource');
    });

    test('repeated activation: ten opens, one database, same contents',
        () async {
      final before = await seedV3(25);
      for (var i = 0; i < 10; i++) {
        expect(await contents(indexed()), before);
      }
      expect(
        dir.listSync().where((e) => e.path.contains('.orphan-')),
        isEmpty,
      );
    });
  });

  group('Phase 5 B: the log is streamed frame by frame, same rules', () {
    /// A seeded v3 archive: its contents and its log's bytes.
    Future<Map<String, Object?>> seededLog() async {
      final before = await seedV3(10);
      return {'before': before, 'bytes': v3log().readAsBytesSync()};
    }

    test('a final frame cut short (torn) is ignored', () async {
      final seeded = await seededLog();
      final bytes = seeded['bytes'] as List<int>;
      final epochBefore = await journal().currentEpoch();
      v3log().writeAsBytesSync([
        ...bytes,
        ...encodeJournalFrame({'e': epochBefore + 5}).sublist(0, 11),
      ]);
      final s = indexed();
      expect(await contents(s), seeded['before']);
    });

    test('a zero-filled tail (the append never reached the disk) is '
        'ignored', () async {
      final seeded = await seededLog();
      v3log().writeAsBytesSync([
        ...seeded['bytes'] as List<int>,
        ...List.filled(5000, 0),
      ]);
      expect(await contents(indexed()), seeded['before']);
    });

    test('a complete final frame that fails its checksum fails closed',
        () async {
      final seeded = await seededLog();
      final frame = encodeJournalFrame({'e': 99});
      frame[frame.length - 2] ^= 0x01;
      v3log().writeAsBytesSync([...seeded['bytes'] as List<int>, ...frame]);
      final kept = v3log().readAsBytesSync();
      final s = indexed();
      expect(await s.write(record(900)), StoreWriteResult.failed);
      expect(db().existsSync(), isFalse);
      expect(v3log().readAsBytesSync(), kept);
      expect(File('${db().path}$migrationFailedSuffix').existsSync(), isTrue);
    });

    test('a damaged frame in the middle fails closed', () async {
      final seeded = await seededLog();
      final bytes = List<int>.of(seeded['bytes'] as List<int>);
      // The header frame is ~16 bytes; corrupt a byte well inside the first
      // delta frame after it.
      final header = readJournalHeader(Uint8List.fromList(bytes))!;
      bytes[header.length + journalFrameOverhead + 3] ^= 0x20;
      v3log().writeAsBytesSync(bytes);
      expect(await indexed().write(record(900)), StoreWriteResult.failed);
      expect(db().existsSync(), isFalse);
    });
  });
}
