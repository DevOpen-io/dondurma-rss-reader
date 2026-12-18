import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

/// Phase 4 N: one storage contract, run against every production candidate
/// — the hardened journal and the indexed (SQLite) archive.
void main() {
  final backends = <String, ArticleRecordStore Function(String dir)>{
    'journal': (dir) => ArticleRecordStore(
      KernelLockedArchivePersistence(
        stateFile: File('$dir/feeds.hive.article-archive.v3.json'),
      ),
    ),
    'indexed': (dir) => ArticleRecordStore.indexed(
      IndexedArchive(path: '$dir/feeds.hive.article-archive.db'),
    ),
  };

  for (final MapEntry(key: name, value: open) in backends.entries) {
    group(name, () {
      late Directory dir;
      final opened = <ArticleRecordStore>[];
      ArticleRecordStore store() {
        final s = open(dir.path);
        opened.add(s);
        return s;
      }

      const feed = 'https://contract.test/feed';
      ArticleRef ref(String id) => ArticleRef(feed, id);
      ArticleRecord record(
        String id, {
        String? body = 'body',
        Set<String> owners = const {'bookmark'},
        int generation = 1,
      }) => ArticleRecord(
        id: id,
        feedUrl: feed,
        title: 'T $id',
        body: body,
        owners: owners,
        generation: generation,
      );

      setUp(() {
        dir = Directory.systemTemp.createTempSync('storage_contract_');
      });

      tearDown(() async {
        opened.clear();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      test('write, read back, survive a reopen', () async {
        final s = store();
        expect(await s.write(record('a')), StoreWriteResult.applied);
        expect((await s.read(ref('a')))?.body, 'body');
        expect((await store().read(ref('a')))?.title, 'T a');
        expect(await s.read(ref('missing')), isNull);
      });

      test('mutate changes one field and keeps the body', () async {
        final s = store();
        await s.write(record('a', body: 'x' * 5000));
        expect(
          await s.mutate(ref('a'), (c) => c!.copyWith(attempts: 3)),
          StoreWriteResult.applied,
        );
        final back = await store().read(ref('a'));
        expect(back?.attempts, 3);
        expect(back?.body, 'x' * 5000);
      });

      test('mutateMany is all or nothing and sees earlier results', () async {
        final s = store();
        await s.write(record('a'));
        expect(
          await s.mutateMany([ref('a'), ref('a'), ref('b')], (r, c) {
            if (r.id == 'b') return record('b');
            return c!.copyWith(attempts: c.attempts + 1);
          }),
          StoreWriteResult.applied,
        );
        expect((await store().read(ref('a')))?.attempts, 2);
        expect(await store().read(ref('b')), isNotNull);
      });

      test('a stale epoch is rejected and writes nothing', () async {
        final s = store();
        await s.write(record('a'));
        final stale = await s.currentEpoch();
        expect(await s.bumpEpoch(), isTrue);
        expect(await s.currentEpoch(), isNot(stale));
        expect(
          await s.mutate(
            ref('a'),
            expectedEpoch: stale,
            (c) => c!.copyWith(attempts: 9),
          ),
          StoreWriteResult.rejected,
        );
        expect((await store().read(ref('a')))?.attempts, 0);
      });

      test('tombstones fence writes; delete removes', () async {
        final s = store();
        await s.write(record('a'));
        await s.tombstone(ref('a'));
        expect(await s.isTombstoned(ref('a')), isTrue);
        expect(await s.write(record('a')), StoreWriteResult.rejected);
        await s.deleteRecord(ref('a'));
        expect(await store().read(ref('a')), isNull);
      });

      test('writeIfGeneration refuses another generation', () async {
        final s = store();
        await s.write(record('a', generation: 2));
        expect(
          await s.writeIfGeneration(record('a', generation: 1), 1),
          StoreWriteResult.rejected,
        );
        expect(
          await s.writeIfGeneration(record('a', generation: 2, body: 'new'), 2),
          StoreWriteResult.applied,
        );
        expect((await store().read(ref('a')))?.body, 'new');
      });

      test('first-seen stamps keep the earliest and can be removed', () async {
        final s = store();
        await s.recordFirstSeen(ref('a'), DateTime.utc(2026, 3));
        await s.recordFirstSeen(ref('a'), DateTime.utc(2026, 5));
        await s.recordFirstSeen(ref('a'), DateTime.utc(2026, 1));
        expect(await store().firstSeen(ref('a')), DateTime.utc(2026, 1));
        expect((await store().allFirstSeen())[ref('a')], DateTime.utc(2026, 1));
        await s.deleteFirstSeen(ref('a'));
        expect(await store().firstSeen(ref('a')), isNull);
      });

      test('lists name the records holding a body', () async {
        final s = store();
        await s.write(record('a'));
        await s.write(record('b', body: null));
        final gc = await store().listRecordsForGc();
        expect(gc.clean, isTrue);
        expect(gc.records.map((r) => r.id), unorderedEquals(['a', 'b']));
        expect(gc.withBody, {ref('a')});
        expect(
          (await store().listRecords()).map((r) => r.id),
          unorderedEquals(['a', 'b']),
        );
      });

      test('wipeAll empties everything and moves the epoch on', () async {
        final s = store();
        await s.write(record('a'));
        await s.recordFirstSeen(ref('a'), DateTime.utc(2026));
        final before = await s.currentEpoch();
        expect(await s.wipeAll(), isTrue);
        final fresh = store();
        expect(await fresh.listRecords(), isEmpty);
        expect(await fresh.allFirstSeen(), isEmpty);
        expect(await fresh.currentEpoch(), greaterThan(before));
      });

      test('two instances interleaving writes lose nothing', () async {
        final a = store();
        final b = store();
        await Future.wait([
          for (var i = 0; i < 40; i++) (i.isEven ? a : b).write(record('r$i')),
        ]);
        expect(await store().listRecords(), hasLength(40));
      });

      test('writers in another isolate are serialized with this one', () async {
        final path = dir.path;
        final other = Isolate.run(() async {
          final s = name == 'journal'
              ? ArticleRecordStore(
                  KernelLockedArchivePersistence(
                    stateFile: File('$path/feeds.hive.article-archive.v3.json'),
                  ),
                )
              : ArticleRecordStore.indexed(
                  IndexedArchive(path: '$path/feeds.hive.article-archive.db'),
                );
          var ok = 0;
          for (var i = 0; i < 30; i++) {
            if (await s.write(
                  ArticleRecord(id: 'iso$i', feedUrl: feed, generation: 1),
                ) ==
                StoreWriteResult.applied) {
              ok++;
            }
          }
          return ok;
        });
        final s = store();
        var mine = 0;
        for (var i = 0; i < 30; i++) {
          if (await s.write(record('main$i')) == StoreWriteResult.applied) {
            mine++;
          }
        }
        expect(await other, 30);
        expect(mine, 30);
        expect(await store().listRecords(), hasLength(60));
      });
    });
  }
}
