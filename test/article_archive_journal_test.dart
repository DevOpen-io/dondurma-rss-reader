import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/lifecycle_mutex.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

import 'support/delegating_journal.dart';

/// ADR-002: the article archive as snapshot + append-only log.
void main() {
  late Directory dir;
  late File snapshot;
  File log() => File('${snapshot.path}.log');

  const feed = 'https://example.com/feed.xml';
  ArticleRef ref(String id) => ArticleRef(feed, id);
  ArticleRecord record(String id, {String? body, int generation = 1}) =>
      ArticleRecord(
        id: id,
        feedUrl: feed,
        title: 'Title $id',
        body: body ?? 'Body of $id',
        owners: const {'bookmark'},
        generation: generation,
      );

  ArticleRecordStore store({int? compactAfter}) => ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: snapshot),
    compactAfterLogBytes: compactAfter,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('archive_journal_test_');
    snapshot = File('${dir.path}/feeds.hive.article-archive.v3.json');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<List<String>> ids(ArticleRecordStore s) async =>
      (await s.listRecords()).map((r) => r.id).toList()..sort();

  group('append log', () {
    test(
      'a mutation appends one frame and leaves the snapshot alone',
      () async {
        final s = store();
        await s.write(record('a'));
        final before = snapshot.readAsBytesSync();
        final logBefore = log().lengthSync();

        expect(await s.write(record('b')), StoreWriteResult.applied);

        expect(snapshot.readAsBytesSync(), before);
        final appended = log().lengthSync() - logBefore;
        final frame = encodeJournalFrame({
          'r': {ref('b').key: record('b').toJson()},
        });
        expect(appended, frame.length);
        expect(await ids(store()), ['a', 'b']);
      },
    );

    test('another instance catches up from the log alone', () async {
      final writer = store();
      final reader = store();
      await writer.write(record('a'));
      expect(await ids(reader), ['a']);
      await writer.write(record('a', body: 'edited'));
      await writer.deleteRecord(ref('a'));
      await writer.write(record('b'));
      await writer.recordFirstSeen(ref('b'), DateTime.utc(2026));
      expect(await ids(reader), ['b']);
      expect(await reader.read(ref('a')), isNull);
      expect(await reader.firstSeen(ref('b')), DateTime.utc(2026));
    });

    test('mutateMany is one frame; later refs see earlier results', () async {
      final s = store();
      await s.write(record('a'));
      final logBefore = log().lengthSync();
      final result = await s.mutateMany([ref('a'), ref('a'), ref('b')], (
        r,
        current,
      ) {
        if (r.id == 'b') return record('b');
        return current!.copyWith(attempts: current.attempts + 1);
      });
      expect(result, StoreWriteResult.applied);
      expect((await store().read(ref('a')))!.attempts, 2);
      expect(await ids(store()), ['a', 'b']);
      final frames = <Object?>[];
      readJournalFrames(
        Uint8List.sublistView(log().readAsBytesSync(), logBefore),
        0,
        frames.add,
      );
      expect(frames, hasLength(1));
    });

    test('an interrupted append is ignored, then cut by the next writer', () {
      return () async {
        final s = store();
        await s.write(record('a'));
        final good = log().lengthSync();
        final frame = encodeJournalFrame({
          'r': {ref('torn').key: record('torn').toJson()},
        });
        // The process died mid-append: only part of the frame reached disk.
        log().writeAsBytesSync(
          frame.sublist(0, frame.length - 3),
          mode: FileMode.append,
        );

        expect(await ids(store()), ['a']);
        expect(await store().write(record('b')), StoreWriteResult.applied);
        expect(await ids(store()), ['a', 'b']);
        final reread = <Object?>[];
        final read = readJournalFrames(log().readAsBytesSync(), 0, reread.add);
        expect(read.tail, JournalTail.clean);
        expect(log().lengthSync(), greaterThan(good));
      }();
    });

    // Phase 4 A.3: before, a complete final frame failing its checksum was
    // taken as a torn append and cut. It may be an acknowledged frame gone
    // bad, so it now fails closed and is kept (journal_recovery_test).
    test('a complete final frame failing its checksum fails closed', () async {
      final s = store();
      await s.write(record('a'));
      final frame = encodeJournalFrame({
        'r': {ref('bad').key: record('bad').toJson()},
      });
      frame[frame.length - 1] ^= 0xff;
      log().writeAsBytesSync(frame, mode: FileMode.append);
      final before = log().readAsBytesSync();

      expect(await ids(store()), isEmpty);
      expect(await store().write(record('b')), StoreWriteResult.failed);
      expect(log().readAsBytesSync(), before);
    });

    test('a corrupt frame with more frames after it fails closed', () async {
      final s = store();
      await s.write(record('a'));
      final start = log().lengthSync();
      await s.write(record('b'));
      await s.write(record('c'));
      final bytes = log().readAsBytesSync();
      bytes[start + journalFrameOverhead + 2] ^= 0xff;
      log().writeAsBytesSync(bytes);
      final snapshotBefore = snapshot.readAsBytesSync();

      final fresh = store();
      expect(await fresh.read(ref('a')), isNull);
      expect((await fresh.listRecordsForGc()).clean, isFalse);
      expect(await fresh.write(record('d')), StoreWriteResult.failed);
      expect(log().readAsBytesSync(), bytes);
      expect(snapshot.readAsBytesSync(), snapshotBefore);
    });

    test('a meta-only update writes a patch, not the body', () async {
      final s = store();
      final body = 'b' * 20000;
      await s.write(record('a', body: body));
      final before = log().lengthSync();
      await s.mutate(ref('a'), (c) => c!.copyWith(attempts: 3));
      expect(log().lengthSync() - before, lessThan(200));
      final fresh = await store().read(ref('a'));
      expect(
        fresh!.toJson(),
        record('a', body: body).copyWith(attempts: 3).toJson(),
      );
      // An update that changes nothing writes nothing.
      final unchanged = log().lengthSync();
      await s.mutate(ref('a'), (c) => c!.copyWith());
      expect(log().lengthSync(), unchanged);
    });

    test('concurrent cold reads share one full load', () async {
      await store().write(record('a'));
      final counting = _CountingLoads(
        KernelLockedArchivePersistence(stateFile: snapshot),
      );
      final s = ArticleRecordStore(counting);
      final reads = await Future.wait([
        for (var i = 0; i < 10; i++) s.read(ref('a')),
      ]);
      expect(reads.every((r) => r?.id == 'a'), isTrue);
      expect(counting.loads, 1);
    });

    test('a failed append is rolled back and leaves no trace', () async {
      final persistence = _FailingAppend(
        KernelLockedArchivePersistence(stateFile: snapshot),
      );
      final s = ArticleRecordStore(persistence);
      await s.write(record('a'));
      final length = log().lengthSync();
      persistence.fail = true;
      expect(await s.write(record('lost')), StoreWriteResult.failed);
      persistence.fail = false;
      expect(log().lengthSync(), length);
      expect(await ids(s), ['a']);
      expect(await ids(store()), ['a']);
    });
  });

  group('compaction', () {
    test('folds the log into a new snapshot generation', () async {
      final s = store(compactAfter: 2000);
      final reader = store();
      await s.write(record('a'));
      expect(await ids(reader), ['a']);
      for (var i = 0; i < 20; i++) {
        await s.write(record('n$i', body: 'x' * 200));
      }
      final generation = snapshotGenerationOf(snapshot.readAsStringSync());
      expect(generation, greaterThan(1));
      final header = readJournalHeader(log().readAsBytesSync())!;
      expect(header.generation, generation);
      expect(log().lengthSync(), lessThan(2000 + 1000));
      // A reader cached at an older generation reloads.
      expect(await ids(reader), hasLength(21));
      expect(await ids(store()), hasLength(21));
    });

    test('a crash between snapshot and log loses nothing', () async {
      final s = store();
      await s.write(record('a'));
      await s.write(record('b'));
      // Compaction published snapshot G+1 and died before the fresh log:
      // the old log (generation G) is still there.
      final g = snapshotGenerationOf(snapshot.readAsStringSync())!;
      final load = loadJournalState(
        snapshot.readAsStringSync(),
        log().readAsBytesSync(),
        schema: ArticleRecordStore.schemaVersion,
      );
      snapshot.writeAsStringSync(encodeArchiveSnapshot(load.state!, g + 1));

      expect(await ids(store()), ['a', 'b']);
      // The writer cached at G must notice the new snapshot before it
      // appends — appending to the stale log would lose the write.
      expect(await s.write(record('c')), StoreWriteResult.applied);
      expect(await ids(store()), ['a', 'b', 'c']);
      expect(readJournalHeader(log().readAsBytesSync())!.generation, g + 1);
    });

    test('large archives load and compact off the calling isolate', () async {
      final s = store(compactAfter: 64 * 1024);
      final big = 'y' * 40000;
      for (var i = 0; i < 12; i++) {
        await s.write(record('big$i', body: '$i$big'));
      }
      expect(
        snapshot.lengthSync() + log().lengthSync(),
        greaterThan(FileObservedArticlePersistence.offloadBytes),
      );
      final fresh = store();
      expect(await ids(fresh), hasLength(12));
      expect((await fresh.read(ref('big7')))!.body, '7$big');
    });
  });

  group('migration and reset', () {
    late File v2;
    late File v1;
    ArticleRecordStore migrating() => ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: snapshot),
      previous: FileObservedArticlePersistence(stateFile: v2),
      legacy: FileObservedArticlePersistence(stateFile: v1),
    );

    setUp(() {
      v2 = File('${dir.path}/feeds.hive.article-archive.v2.json');
      v1 = File('${dir.path}/feeds.hive.article-archive.json');
    });

    test('the schema-2 archive migrates once, then is emptied', () async {
      final raw = jsonEncode({
        'schema': 2,
        'records': {ref('old').key: record('old').toJson()},
        'seen': {ref('old').key: '2026-01-01T00:00:00.000Z'},
        'quarantine': <String, dynamic>{},
        'epoch': 7,
      });
      v2.writeAsStringSync(raw);

      final s = migrating();
      expect(await ids(s), ['old']);
      expect(await s.currentEpoch(), 7);
      expect(await s.firstSeen(ref('old')), DateTime.utc(2026));
      expect(snapshot.existsSync(), isTrue);
      // Its content now lives in the journal; the old copy is emptied so
      // bodies deleted later do not linger in it.
      final retired = jsonDecode(v2.readAsStringSync()) as Map;
      expect(retired['records'], isEmpty);
      expect(retired['epoch'], 7);
      await s.write(record('new'));
      expect(await ids(migrating()), ['new', 'old']);
    });

    test('an undecodable schema-2 archive fails closed', () async {
      v2.writeAsStringSync('{"schema": 2, "records": [');
      final s = migrating();
      expect(await s.read(ref('x')), isNull);
      expect(await s.write(record('x')), StoreWriteResult.failed);
      expect(snapshot.existsSync(), isFalse);
      expect(v2.readAsStringSync(), '{"schema": 2, "records": [');
    });

    test('wipeAll empties the journal and every older archive', () async {
      v2.writeAsStringSync(
        jsonEncode({
          'schema': 2,
          'records': {ref('old').key: record('old').toJson()},
          'epoch': 3,
        }),
      );
      v1.writeAsStringSync(
        jsonEncode({
          'schema': 1,
          'records': {'legacy': record('legacy').toJson()},
          'seen': <String, dynamic>{},
        }),
      );
      final s = migrating();
      await s.write(record('a'));
      final before = await s.currentEpoch();

      expect(await s.wipeAll(), isTrue);

      expect(await ids(migrating()), isEmpty);
      expect(await migrating().currentEpoch(), greaterThan(before));
      for (final file in [v2, v1]) {
        final decoded = jsonDecode(file.readAsStringSync()) as Map;
        expect(decoded['records'], isEmpty);
      }
      expect(readJournalHeader(log().readAsBytesSync()), isNotNull);
      expect(
        await s.mutate(ref('a'), (_) => record('a'), expectedEpoch: before),
        StoreWriteResult.rejected,
      );
    });
  });

  group('kernel lock', () {
    test('a held lock times out as failed and is never removed', () async {
      final s = ArticleRecordStore(
        KernelLockedArchivePersistence(
          stateFile: snapshot,
          lockTimeout: const Duration(milliseconds: 100),
        ),
      );
      await s.write(record('a'));
      final lockPath = '${snapshot.path}.flock';
      final holder = LifecycleMutexBindings().open(lockPath);
      expect(holder.tryAcquire(), isTrue);
      try {
        expect(await s.write(record('b')), StoreWriteResult.failed);
        // Lock-free readers are not blocked.
        expect(await ids(s), ['a']);
      } finally {
        holder.close();
      }
      expect(await s.write(record('b')), StoreWriteResult.applied);
      expect(File(lockPath).existsSync(), isTrue);
    });

    test('two instances interleaving writes lose nothing', () async {
      final a = store();
      final b = store();
      await Future.wait([
        for (var i = 0; i < 40; i++) (i.isEven ? a : b).write(record('r$i')),
      ]);
      expect(await ids(store()), hasLength(40));
    });

    test('writers in another isolate are serialized with this one', () async {
      final path = snapshot.path;
      final other = Isolate.run(() async {
        final s = ArticleRecordStore(
          KernelLockedArchivePersistence(stateFile: File(path)),
        );
        for (var i = 0; i < 30; i++) {
          final result = await s.write(
            ArticleRecord(id: 'iso$i', feedUrl: feed, generation: 1),
          );
          if (result != StoreWriteResult.applied) return false;
        }
        return true;
      });
      final s = store();
      for (var i = 0; i < 30; i++) {
        expect(await s.write(record('main$i')), StoreWriteResult.applied);
      }
      expect(await other, isTrue);
      expect(await ids(store()), hasLength(60));
      expect(await ids(s), hasLength(60));
    });
  });

  group('snapshot mode (no journal: web Hive store, plain doubles)', () {
    test('keeps the whole-state contract', () async {
      final s = ArticleRecordStore(
        _SnapshotOnly(FileObservedArticlePersistence(stateFile: snapshot)),
      );
      await s.write(record('a'));
      await s.mutateMany([ref('a'), ref('b')], (r, current) {
        return current ?? record(r.id);
      });
      expect(await ids(s), ['a', 'b']);
      expect(log().existsSync(), isFalse);
      final decoded = jsonDecode(snapshot.readAsStringSync()) as Map;
      expect((decoded['records'] as Map).keys, hasLength(2));
      expect(await s.wipeAll(), isTrue);
      expect(await ids(s), isEmpty);
    });
  });
}

class _FailingAppend
    with DelegatingJournal
    implements ObservedArticlePersistence {
  _FailingAppend(this._inner);
  final ObservedArticlePersistence _inner;
  bool fail = false;

  @override
  ObservedArticlePersistence get journalDelegate => _inner;

  @override
  Future<void> appendLog(Uint8List frame) async {
    if (fail) {
      // Part of the frame reached the file before the error.
      await super.appendLog(Uint8List.sublistView(frame, 0, 5));
      throw const FileSystemException('disk full');
    }
    await super.appendLog(frame);
  }

  @override
  Future<String?> read() => _inner.read();

  @override
  Future<void> write(String value) => _inner.write(value);

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action) =>
      _inner.runExclusive(action);
}

class _CountingLoads
    with DelegatingJournal
    implements ObservedArticlePersistence {
  _CountingLoads(this._inner);
  final ObservedArticlePersistence _inner;
  int loads = 0;

  @override
  ObservedArticlePersistence get journalDelegate => _inner;

  @override
  Future<JournalLoad> loadJournal({required int schema, bool shared = false}) {
    loads++;
    return super.loadJournal(schema: schema, shared: shared);
  }

  @override
  Future<String?> read() => _inner.read();

  @override
  Future<void> write(String value) => _inner.write(value);

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action) =>
      _inner.runExclusive(action);
}

class _SnapshotOnly implements ObservedArticlePersistence {
  _SnapshotOnly(this._inner);
  final ObservedArticlePersistence _inner;

  @override
  Future<String?> read() => _inner.read();

  @override
  Future<void> write(String value) => _inner.write(value);

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action) =>
      _inner.runExclusive(action);
}
