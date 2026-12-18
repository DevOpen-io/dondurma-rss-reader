import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;

import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_media_store.dart';
import 'package:ice_cream_rss_reader/services/article_preparation_service.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';
import 'package:ice_cream_rss_reader/services/temp_cache_membership.dart';

import 'support/delegating_journal.dart';

/// Phase 3 addendum A: temp-cache membership must never report durable
/// membership that storage refused.
void main() {
  late Directory dir;
  late File snapshot;
  late Directory media;
  const feed = 'https://f.com/feed';
  final day = DateTime.utc(2026, 1, 10, 12);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('membership_failure_test_');
    snapshot = File('${dir.path}/feeds.hive.article-archive.v3.json');
    media = Directory('${dir.path}/media')..createSync();
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  ArticleRef ref(String id) => ArticleRef(feed, id);
  FeedItem item(String id, {DateTime? pubDate}) => FeedItem(
    id: id,
    siteName: 'F',
    title: 't $id',
    description: 'd $id',
    link: 'https://example.com/$id',
    pubDate: pubDate ?? day,
    feedUrl: feed,
  );

  ArticleRecordStore plain() =>
      ArticleRecordStore(KernelLockedArchivePersistence(stateFile: snapshot));

  TempCacheMembership membership(ObservedArticlePersistence persistence) {
    final store = ArticleRecordStore(persistence);
    return TempCacheMembership(
      records: store,
      preparation: ArticlePreparationService(
        recordStore: store,
        mediaStore: ArticleMediaStore(root: media),
        client: http_testing.MockClient((_) async => http.Response('x', 404)),
      ),
    );
  }

  Future<MembershipPass> reconcile(
    TempCacheMembership m,
    List<FeedItem> items, {
    int limit = 10,
    int? epoch,
  }) => m.reconcile(
    items: items,
    isBookmarked: (_) => false,
    subscribedFeedUrls: const [feed],
    globalKeywords: const [],
    feedKeywordsMap: const {},
    limit: limit,
    fullTextFor: (_) => false,
    epoch: epoch,
  );

  Future<Set<String>> owners(String id) async =>
      (await plain().read(ref(id)))?.owners ?? const {};

  test('a registration storage refuses is reported unsettled', () async {
    final journal = _Faulty(KernelLockedArchivePersistence(stateFile: snapshot))
      ..failAppends = 1 << 30;
    final pass = await reconcile(membership(journal), [item('a'), item('b')]);
    expect(pass.selected, {ref('a'), ref('b')});
    expect(pass.unsettled, {ref('a'), ref('b')});
    expect(pass.settled, isFalse);
    expect(await owners('a'), isEmpty);

    // Storage recovers: the next pass makes the durable state match.
    journal.failAppends = 0;
    final healed = await reconcile(membership(journal), [item('a'), item('b')]);
    expect(healed.settled, isTrue);
    expect(await owners('a'), {TempCacheMembership.owner});
  });

  test('a strip storage refuses keeps the claim and is reported', () async {
    final journal = _Faulty(
      KernelLockedArchivePersistence(stateFile: snapshot),
    );
    expect((await reconcile(membership(journal), [item('a')])).settled, isTrue);
    journal.failAppends = 1 << 30;
    final pass = await reconcile(membership(journal), const [], limit: 0);
    expect(pass.selected, isEmpty);
    expect(pass.unsettled, {ref('a')});
    // Durable truth: the claim is still there — never reported removed.
    expect(await owners('a'), {TempCacheMembership.owner});
  });

  test('retries stop at the first repeat failure', () async {
    final journal = _Faulty(KernelLockedArchivePersistence(stateFile: snapshot))
      ..failAppends = 1 << 30;
    final items = [for (var i = 0; i < 6; i++) item('i$i')];
    final pass = await reconcile(membership(journal), items);
    expect(pass.unsettled, hasLength(6));
    // Six first attempts, then one retry: the other five are not retried.
    expect(journal.appends, 7);
  });

  test('a transient failure heals within the pass (one retry)', () async {
    final journal = _Faulty(KernelLockedArchivePersistence(stateFile: snapshot))
      ..failAppends = 1;
    final pass = await reconcile(membership(journal), [item('a'), item('b')]);
    expect(pass.settled, isTrue);
    expect(await owners('a'), {TempCacheMembership.owner});
    expect(await owners('b'), {TempCacheMembership.owner});
  });

  test('an unknown outcome is retried, never taken as success', () async {
    final journal = _Faulty(KernelLockedArchivePersistence(stateFile: snapshot))
      ..failAppends = 1
      ..failTruncates = 1;
    final pass = await reconcile(membership(journal), [item('a')]);
    // The retry re-plans on current state: whether or not the first frame
    // survived, the claim is durable exactly once.
    expect(pass.settled, isTrue);
    expect(await owners('a'), {TempCacheMembership.owner});
  });

  test('a lock held past the timeout is reported unsettled', () async {
    final holder = KernelLockedArchivePersistence(stateFile: snapshot);
    final release = Completer<void>();
    final held = Completer<void>();
    final holding = holder.runExclusive(() async {
      held.complete();
      await release.future;
    });
    await held.future;
    final m = membership(
      KernelLockedArchivePersistence(
        stateFile: snapshot,
        lockTimeout: const Duration(milliseconds: 50),
        readTimeout: const Duration(milliseconds: 50),
      ),
    );
    final pass = await reconcile(m, [item('a')]);
    release.complete();
    await holding;
    expect(pass.unsettled, {ref('a')});
    expect(await owners('a'), isEmpty);
  });

  test('a reset fence is not a failure: nothing is retried', () async {
    final journal = _Faulty(
      KernelLockedArchivePersistence(stateFile: snapshot),
    );
    final m = membership(journal);
    await reconcile(m, [item('a')]);
    final stale = await plain().currentEpoch();
    expect(await plain().bumpEpoch(), isTrue);
    final appendsBefore = journal.appends;
    final pass = await reconcile(m, [item('b')], epoch: stale);
    expect(pass.fenced, isTrue);
    expect(pass.settled, isFalse);
    expect(pass.unsettled, isEmpty);
    expect(journal.appends, appendsBefore);
    expect(await owners('b'), isEmpty);
  });
}

/// Fails the next [failAppends] appends after the frame reached the file
/// (a failed flush), and the next [failTruncates] rollbacks.
class _Faulty with DelegatingJournal implements ObservedArticlePersistence {
  _Faulty(this.delegate);

  final FileObservedArticlePersistence delegate;
  int failAppends = 0;
  int failTruncates = 0;
  int appends = 0;

  @override
  ObservedArticlePersistence get journalDelegate => delegate;

  @override
  Future<String?> read() => delegate.read();

  @override
  Future<void> write(String value) => delegate.write(value);

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action) =>
      delegate.runExclusive(action);

  @override
  Future<void> appendLog(Uint8List frame) async {
    appends++;
    if (failAppends == 0) return super.appendLog(frame);
    failAppends--;
    final file = await delegate.logFile.open(mode: FileMode.append);
    try {
      await file.writeFrom(frame);
    } finally {
      await file.close();
    }
    throw const FileSystemException('fsync failed (injected)');
  }

  @override
  Future<void> truncateLog(int length) async {
    if (failTruncates > 0) {
      failTruncates--;
      throw const FileSystemException('truncate failed (injected)');
    }
    return super.truncateLog(length);
  }
}
