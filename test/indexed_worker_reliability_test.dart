import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';

/// Phase 5 G: the database worker's failures reach callers with the right
/// meaning — a commit that may have happened is never a plain failure.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('indexed_worker_'));
  tearDown(() => dir.deleteSync(recursive: true));

  const feed = 'https://worker.test/feed';
  ArticleRecord record(String id) => ArticleRecord(
    id: id,
    feedUrl: feed,
    title: id,
    owners: const {'bookmark'},
    generation: 1,
  );

  test('a COMMIT that fails is unknown, not failed', () async {
    final s = ArticleRecordStore.indexed(
      IndexedArchive(path: '${dir.path}/a.db', debugFault: 'commit'),
    );
    expect(await s.write(record('a')), StoreWriteResult.unknown);
  });

  test('a worker that dies after a durable commit: unknown, and the write '
      'is there', () async {
    final s = ArticleRecordStore.indexed(
      IndexedArchive(path: '${dir.path}/a.db', debugFault: 'exitAfterCommit'),
    );
    expect(await s.write(record('a')), StoreWriteResult.unknown);
    // A fresh connection sees it: "unknown" was right, "failed" would not.
    final fresh = ArticleRecordStore.indexed(
      IndexedArchive(path: '${dir.path}/a.db'),
    );
    expect((await fresh.read(ArticleRef(feed, 'a')))?.title, 'a');
  });

  test('after a worker death the next request starts a new worker', () async {
    final archive = IndexedArchive(
      path: '${dir.path}/a.db',
      debugFault: 'exitAfterCommit',
    );
    final s = ArticleRecordStore.indexed(archive);
    expect(await s.write(record('a')), StoreWriteResult.unknown);
    // Reads go through: the dead worker is replaced, not waited on.
    expect(
      await s.read(ArticleRef(feed, 'a')).timeout(
        const Duration(seconds: 10),
      ),
      isNotNull,
    );
  });

  test('maintenance is not starved by a steady stream of reads', () async {
    final archive = IndexedArchive(path: '${dir.path}/a.db', maxQueued: 4096);
    final s = ArticleRecordStore.indexed(archive);
    expect(await s.write(record('a')), StoreWriteResult.applied);
    var readsDone = 0;
    final reads = [
      for (var i = 0; i < 400; i++)
        archive.readRecord(ArticleRef(feed, 'a').key).then((_) => readsDone++),
    ];
    var readsBeforeCheckpoint = -1;
    final checkpoint = archive.checkpoint().then(
      (_) => readsBeforeCheckpoint = readsDone,
    );
    await Future.wait([...reads, checkpoint]);
    // Queued behind 400 interactive requests, it still ran long before
    // the last of them.
    expect(readsBeforeCheckpoint, lessThan(100));
  });
}
