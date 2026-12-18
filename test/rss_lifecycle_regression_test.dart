import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/feed_cache_policy.dart';
import 'package:ice_cream_rss_reader/models/feed_subscription.dart';
import 'package:ice_cream_rss_reader/models/refresh_progress.dart';
import 'package:ice_cream_rss_reader/providers/bookmark_provider.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/services/article_media_store.dart';
import 'package:ice_cream_rss_reader/services/article_preparation_service.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/background_fetch_service.dart';
import 'package:ice_cream_rss_reader/services/app_lifecycle_gate.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/feed_backoff.dart';
import 'package:ice_cream_rss_reader/services/feed_refresh.dart';
import 'package:ice_cream_rss_reader/services/feed_service.dart';
import 'package:ice_cream_rss_reader/services/observed_article_store.dart';
import 'package:ice_cream_rss_reader/services/read_state.dart';
import 'package:ice_cream_rss_reader/utils/host_pacer.dart';
import 'package:ice_cream_rss_reader/services/storage_owner.dart';
import 'package:ice_cream_rss_reader/services/full_text_extraction_service.dart';

typedef RequestHandler = FutureOr<void> Function(HttpRequest request);

class _FeedServer {
  _FeedServer._(this._server) {
    _server.listen((request) async {
      final handler = handlers[request.uri.path];
      if (handler == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      counts.update(request.uri.path, (value) => value + 1, ifAbsent: () => 1);
      await handler(request);
    });
  }

  final HttpServer _server;
  final Map<String, RequestHandler> handlers = {};
  final Map<String, int> counts = {};

  static Future<_FeedServer> start() async =>
      _FeedServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  String url(String path) =>
      'http://${_server.address.host}:${_server.port}$path';

  Future<void> close() => _server.close(force: true);
}

FeedItem _item(String feedUrl, String id, {DateTime? date}) => FeedItem(
  id: id,
  siteName: 'Test Feed',
  title: id,
  description: '',
  feedUrl: feedUrl,
  category: 'Test',
  pubDate: date ?? DateTime.utc(2026, 8, 26, 10),
);

String _rss(String title, Iterable<String> ids, {int hour = 10}) {
  final entries = ids.toList();
  return '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"><channel><title>$title</title><link>https://example.test</link>
${entries.indexed.map((entry) {
    final (index, id) = entry;
    final minute = (59 - index).clamp(0, 59).toString().padLeft(2, '0');
    return '<item><title>$id</title><guid>$id</guid><link>https://example.test/$id</link><pubDate>Wed, 26 Aug 2026 ${hour.toString().padLeft(2, '0')}:$minute:00 +0000</pubDate></item>';
  }).join()}
</channel></rss>''';
}

Future<void> _respond200(
  HttpRequest request,
  String body, {
  String? etag,
}) async {
  request.response.statusCode = HttpStatus.ok;
  request.response.headers.contentType = ContentType('application', 'rss+xml');
  if (etag != null) request.response.headers.set(HttpHeaders.etagHeader, etag);
  request.response.write(body);
  await request.response.close();
}

Future<void> _respondConditional(
  HttpRequest request,
  String body, {
  String etag = '"v1"',
}) async {
  if (request.headers.value(HttpHeaders.ifNoneMatchHeader) == etag) {
    request.response.statusCode = HttpStatus.notModified;
    await request.response.close();
    return;
  }
  await _respond200(request, body, etag: etag);
}

Future<void> _waitUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 4),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TestFailure('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<void> _waitForRefresh(FeedProvider feed) async {
  await _waitUntil(() => !feed.isSyncing);
  await Future<void>.delayed(const Duration(milliseconds: 20));
  if (feed.isSyncing) await _waitUntil(() => !feed.isSyncing);
}

/// The start-up refresh of a fresh provider has finished: it has synced
/// (online) and is not syncing. [_waitForRefresh] guesses with a 20 ms
/// pause, which returns before a refresh that starts later than that —
/// under load it did (Phase 5 E).
Future<void> _waitForStartupRefresh(FeedProvider feed) =>
    _waitUntil(() => feed.lastSyncTime != null && !feed.isSyncing);

List<FeedItem> _persistedItems() {
  final raw = readListSnapshot(Hive.box('feeds'));
  if (raw == null) return [];
  return (jsonDecode(raw) as List<dynamic>)
      .map((entry) => FeedItem.fromJson(entry as Map<String, dynamic>))
      .toList();
}

Future<void> _seedSubscriptions(Iterable<FeedSubscription> subscriptions) =>
    Hive.box('feeds').put(
      'subscriptions',
      jsonEncode(
        subscriptions.map((subscription) => subscription.toJson()).toList(),
      ),
    );

Future<void> _seedCache(Iterable<FeedItem> items) => Hive.box('feeds').put(
  'cachedItemsJson',
  jsonEncode(items.map((item) => item.toJson()).toList()),
);

({
  SubscriptionProvider subscriptions,
  SettingsProvider settings,
  BookmarkProvider bookmarks,
  FeedProvider feed,
})
_providers({bool wire = true, HostPacer? pacer}) {
  final subscriptions = SubscriptionProvider();
  final settings = SettingsProvider();
  final bookmarks = BookmarkProvider();
  final feed = FeedProvider(hostPacer: pacer);
  if (wire) feed.update(subscriptions, settings, bookmarks);
  return (
    subscriptions: subscriptions,
    settings: settings,
    bookmarks: bookmarks,
    feed: feed,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDirectory;
  late _FeedServer server;

  setUpAll(() async {
    // Flutter's widget-test binding installs a 400-only HttpOverrides client.
    // These lifecycle tests use a real loopback server for deterministic HTTP.
    HttpOverrides.global = null;
    tempDirectory = await Directory.systemTemp.createTemp('rss-lifecycle-red-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tempDirectory.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('home_widget'),
          (_) async => true,
        );
    Hive.init(tempDirectory.path);
    await Hive.openBox('settings');
    await Hive.openBox('feeds');
    await Hive.openBox('bookmarks');
  });

  setUp(() async {
    await Hive.box('settings').clear();
    await Hive.box('feeds').clear();
    await clearListSnapshot(Hive.box('feeds'));
    await Hive.box('bookmarks').clear();
    // The durable record/seen sidecar lives outside the boxes — wipe it too,
    // or members from earlier tests would leak slots into this one. Through
    // the shared store the app (and the background pass) uses: a separate
    // instance would leave the shared one reading a pre-wipe epoch from its
    // cached journal view, and the pass's epoch fence would then refuse its
    // own snapshot.
    await ArticleRecordStore.of(Hive.box('feeds')).wipeAll();
    await Hive.box('settings').put('syncBackground', false);
    await Hive.box('settings').put('offlineCacheLimit', 50);
    server = await _FeedServer.start();
  });

  tearDown(() async {
    await server.close();
  });

  tearDownAll(() async {
    await Hive.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('home_widget'), null);
    // A late background write can refill the directory mid-delete; leftover
    // temp files must not fail the suite.
    try {
      await tempDirectory.delete(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  });

  test(
    'bookmarks with shared GUID survive independent toggles and restart',
    () async {
      final a = _item('feed-a', 'shared');
      final b = _item('feed-b', 'shared');
      final bookmarks = BookmarkProvider();
      bookmarks.toggleBookmark(a);
      await bookmarks.persistBookmarks();
      bookmarks.toggleBookmark(b);
      await bookmarks.persistBookmarks();
      expect(bookmarks.bookmarkedItems.map((i) => i.feedUrl), [
        'feed-a',
        'feed-b',
      ]);
      bookmarks.dispose();
      final restarted = BookmarkProvider();
      expect(restarted.bookmarkedItems.length, 2);
      expect(await restarted.removeBookmark(a), isTrue);
      expect(restarted.bookmarkedItems.single.feedUrl, 'feed-b');
      expect(restarted.bookmarkedItemIds, contains('shared'));
      await restarted.persistBookmarks();
      restarted.dispose();
      final offline = BookmarkProvider();
      expect(offline.bookmarkedItems.single.feedUrl, 'feed-b');
      offline.dispose();
    },
  );

  test('legacy ID-only bookmark can be removed and stays removed', () async {
    await Hive.box('bookmarks').put('bookmarkedItemIds', ['legacy', 'other']);
    final item = _item('feed-a', 'legacy');
    final bookmarks = BookmarkProvider();
    expect(bookmarks.isBookmarked(item.id, feedUrl: item.feedUrl), isTrue);
    expect(await bookmarks.removeBookmark(item), isTrue);
    expect(bookmarks.isBookmarked(item.id), isFalse);
    bookmarks.dispose();
    final restarted = BookmarkProvider();
    expect(restarted.isBookmarked(item.id), isFalse);
    // Persisting the removal must not drop the other legacy memberships.
    expect(restarted.isBookmarked('other', feedUrl: 'feed-b'), isTrue);
    restarted.dispose();
  });

  test(
    'fast feed is visible before slow feed completes, without early persistence',
    () async {
      final fast = server.url('/incremental-fast.xml');
      final slow = server.url('/incremental-slow.xml');
      final releaseSlow = Completer<void>();
      server.handlers['/incremental-fast.xml'] = (request) =>
          _respond200(request, _rss('Fast', ['fast-new']));
      server.handlers['/incremental-slow.xml'] = (request) async {
        await releaseSlow.future;
        await _respond200(request, _rss('Slow', ['slow-new']));
      };
      await _seedSubscriptions([
        FeedSubscription(url: fast, name: 'Fast', category: 'Test'),
        FeedSubscription(url: slow, name: 'Slow', category: 'Test'),
      ]);
      await _seedCache([_item(fast, 'fast-old'), _item(slow, 'slow-old')]);
      final providers = _providers();
      try {
        await _waitUntil(
          () => providers.feed.items.any((i) => i.id == 'fast-new'),
        );
        expect(providers.feed.isSyncing, isTrue);
        expect(
          providers.feed.items.map((i) => i.id),
          containsAll(['fast-new', 'slow-old']),
        );
        expect(
          providers.feed.items.map((i) => i.id),
          isNot(contains('fast-old')),
        );
        expect(_persistedItems().map((i) => i.id), ['fast-old', 'slow-old']);
        expect(providers.feed.refreshProgress.value.completed, 1);
        releaseSlow.complete();
        await _waitForRefresh(providers.feed);
        expect(
          providers.feed.items.map((i) => i.id),
          containsAll(['fast-new', 'slow-new']),
        );
        expect(
          providers.feed.items.map((i) => i.id),
          isNot(contains('slow-old')),
        );
        expect(
          _persistedItems().map((i) => i.id),
          containsAll(['fast-new', 'slow-new']),
        );
      } finally {
        if (!releaseSlow.isCompleted) releaseSlow.complete();
        await _waitForRefresh(providers.feed);
        providers.feed.dispose();
      }
    },
  );

  test(
    'reset publication acceptance C old background HTTP cannot replace new lifecycle projections',
    () async {
      final url = server.url('/reset-publication-old.xml');
      final requested = Completer<void>();
      final release = Completer<void>();
      server.handlers['/reset-publication-old.xml'] = (request) async {
        requested.complete();
        await release.future;
        await _respond200(
          request,
          _rss('Old', ['pre-reset-item']),
          etag: 'old-etag',
        );
      };
      await _seedSubscriptions([
        FeedSubscription(url: url, name: 'Old', category: 'Test'),
      ]);
      await Hive.box('settings').put('notificationsEnabled', false);
      // As at every app entry point, this isolate runs under the app gate.
      LifecycleGate.current = await openAppLifecycleGate();
      addTearDown(() => LifecycleGate.current = null);
      final providers = _providers(wire: false);
      try {
        await providers.feed
            .refreshAll(); // Finish startup, no foreground fetch.
        final background = runBgFetch();
        await requested.future;
        expect(await providers.feed.factoryReset(), isTrue);
        final box = Hive.box('feeds');
        final records = ArticleRecordStore.forBox(box);
        final current = _item('https://current.test/rss', 'post-reset-item');
        await records.write(
          ArticleRecord(
            id: current.id,
            feedUrl: current.feedUrl,
            body: '<p>current</p>',
            owners: {'bookmark'},
            generation: 1,
          ),
        );
        // New-era writers start their work with a new-era ticket.
        await ObservedArticleStore.forBox(box).claimFeedBatch(
          feedUrl: current.feedUrl,
          items: [current],
          ticket: await LifecycleGate.current!.beginWork(),
        );
        await _seedCache([current]);
        await box.put(
          'feedValidators',
          jsonEncode({
            'current-key': {'etag': 'current-etag'},
          }),
        );
        release.complete();
        await background;
        final observation =
            jsonDecode(
                  await File(
                    '${box.path}.observed-articles.json',
                  ).readAsString(),
                )
                as Map;
        final feeds = observation['feeds'] as Map;
        final validators =
            jsonDecode(box.get('feedValidators') as String) as Map;
        expect(
          {
            'oldArchivePresent':
                await records.read(ArticleRef(url, 'pre-reset-item')) != null,
            'newArchivePresent':
                await records.read(ArticleRef.of(current)) != null,
            'oldObservationPresent': feeds.keys.any(
              (key) => key.toString().startsWith('$url\u0000'),
            ),
            'newObservationPresent': feeds.keys.any(
              (key) => key.toString().startsWith('${current.feedUrl}\u0000'),
            ),
            'cachedIds': _persistedItems().map((i) => i.id).toList(),
            'validatorKeys': validators.keys.toList(),
          },
          {
            'oldArchivePresent': false,
            'newArchivePresent': true,
            'oldObservationPresent': false,
            'newObservationPresent': true,
            'cachedIds': ['post-reset-item'],
            'validatorKeys': ['current-key'],
          },
        );
      } finally {
        if (!release.isCompleted) release.complete();
        providers.feed.dispose();
      }
    },
  );

  test('gated foreground refresh still publishes observation claims', () async {
    final url = server.url('/gated-claims.xml');
    server.handlers['/gated-claims.xml'] = (request) =>
        _respond200(request, _rss('Gated', ['gated-item']));
    await _seedSubscriptions([
      FeedSubscription(url: url, name: 'Gated', category: 'Test'),
    ]);
    LifecycleGate.current = await openAppLifecycleGate();
    addTearDown(() => LifecycleGate.current = null);
    final providers = _providers();
    try {
      await _waitForRefresh(providers.feed);
      await providers.feed.refreshAll();
      final box = Hive.box('feeds');
      final observation =
          jsonDecode(
                await File('${box.path}.observed-articles.json').readAsString(),
              )
              as Map;
      expect(
        (observation['feeds'] as Map).keys.any(
          (key) => key.toString().startsWith('$url\u0000'),
        ),
        isTrue,
      );
    } finally {
      providers.feed.dispose();
    }
  });

  test('clearing cache cancels an unpublished source batch', () async {
    final release = Completer<void>();
    final cleared = Completer<void>();
    final fast = server.url('/unpublished-fast.xml');
    final slow = server.url('/unpublished-slow.xml');
    server.handlers['/unpublished-fast.xml'] = (request) =>
        _respond200(request, _rss('Fast', ['unpublished-fast']));
    server.handlers['/unpublished-slow.xml'] = (request) async {
      await release.future;
      await _respond200(request, _rss('Slow', ['unpublished-slow']));
    };
    await _seedSubscriptions([
      FeedSubscription(url: fast, name: 'Fast', category: 'Test'),
      FeedSubscription(url: slow, name: 'Slow', category: 'Test'),
    ]);
    final providers = _providers();
    var clearing = false;
    providers.feed.refreshProgress.addListener(() {
      if (!clearing && providers.feed.refreshProgress.value.completed == 1) {
        clearing = true;
        providers.feed.clearCache().then(
          cleared.complete,
          onError: cleared.completeError,
        );
      }
    });
    try {
      await cleared.future.timeout(const Duration(seconds: 4));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(providers.feed.items, isEmpty);
      release.complete();
      await _waitForRefresh(providers.feed);
      expect(providers.feed.items, isEmpty);
      expect(_persistedItems(), isEmpty);
    } finally {
      if (!release.isCompleted) release.complete();
      await _waitForRefresh(providers.feed);
      providers.feed.dispose();
    }
  });

  test(
    'cache clearing fences article publication but retains a learned Retry-After',
    () async {
      final url = server.url('/clear-cooldown.xml');
      server.handlers['/clear-cooldown.xml'] = (request) async {
        request.response.statusCode = HttpStatus.tooManyRequests;
        request.response.headers.set(HttpHeaders.retryAfterHeader, '600');
        await request.response.close();
      };
      await _seedSubscriptions([
        FeedSubscription(url: url, name: 'Limited', category: 'Test'),
      ]);
      final providers = _providers();
      Future<void>? clearing;
      providers.feed.refreshProgress.addListener(() {
        if (providers.feed.refreshProgress.value.completed == 1) {
          clearing ??= providers.feed.clearCache();
        }
      });
      try {
        await _waitUntil(() => clearing != null);
        await clearing;
        await _waitForRefresh(providers.feed);
        final backoff = FeedBackoff();
        backoff.load(
          jsonDecode(Hive.box('feeds').get('feedBackoffUntil') as String)
              as Map<String, dynamic>,
        );
        expect(backoff.isBackedOff(url, DateTime.now()), isTrue);
        expect(_persistedItems(), isEmpty);
      } finally {
        await _waitForRefresh(providers.feed);
        providers.feed.dispose();
      }
    },
  );

  test('final merge uses bookmarks changed while a feed is blocked', () async {
    final release = Completer<void>();
    final url = server.url('/bookmark-race.xml');
    server.handlers['/bookmark-race.xml'] = (request) async {
      await release.future;
      await _respond200(request, _rss('Feed', ['fresh-bookmark-race']));
    };
    await _seedSubscriptions([
      FeedSubscription(url: url, name: 'Feed', category: 'Test'),
    ]);
    final oldBookmark = _item('unsubscribed', 'old-bookmark');
    final newBookmark = _item('unsubscribed', 'new-bookmark');
    await Hive.box(
      'bookmarks',
    ).put('bookmarkedItemsJson', jsonEncode([oldBookmark.toJson()]));
    final providers = _providers();
    try {
      await _waitUntil(() => server.counts['/bookmark-race.xml'] == 1);
      await providers.bookmarks.removeBookmark(oldBookmark);
      providers.bookmarks.toggleBookmark(newBookmark);
      release.complete();
      await _waitForRefresh(providers.feed);
      expect(
        providers.feed.items.map((i) => i.id),
        containsAll(['fresh-bookmark-race', 'new-bookmark']),
      );
      expect(
        providers.feed.items.map((i) => i.id),
        isNot(contains('old-bookmark')),
      );
    } finally {
      if (!release.isCompleted) release.complete();
      await _waitForRefresh(providers.feed);
      providers.feed.dispose();
    }
  });

  for (final action in ['clear', 'reset', 'dispose', 'unsubscribe']) {
    test(
      'late feed result is fenced after $action during incremental refresh',
      () async {
        final fast = server.url('/fence-fast-$action.xml');
        final slow = server.url('/fence-slow-$action.xml');
        final release = Completer<void>();
        server.handlers['/fence-fast-$action.xml'] = (request) =>
            _respond200(request, _rss('Fast', ['fence-fast-$action']));
        server.handlers['/fence-slow-$action.xml'] = (request) async {
          await release.future;
          await _respond200(request, _rss('Slow', ['fence-slow-$action']));
        };
        await _seedSubscriptions([
          FeedSubscription(url: fast, name: 'Fast', category: 'Test'),
          FeedSubscription(url: slow, name: 'Slow', category: 'Test'),
        ]);
        final providers = _providers();
        var disposed = false;
        try {
          await _waitUntil(
            () => providers.feed.items.any((i) => i.feedUrl == fast),
          );
          switch (action) {
            case 'clear':
              await providers.feed.clearCache();
            case 'reset':
              expect(await providers.feed.factoryReset(), isTrue);
            case 'dispose':
              providers.feed.dispose();
              disposed = true;
            case 'unsubscribe':
              await providers.subscriptions.removeFeed(slow);
              providers.feed.update(
                providers.subscriptions,
                providers.settings,
                providers.bookmarks,
              );
          }
          release.complete();
          await _waitForRefresh(providers.feed);
          expect(providers.feed.items.any((i) => i.feedUrl == slow), isFalse);
          if (action == 'reset') expect(providers.feed.items, isEmpty);
          if (action == 'clear' || action == 'reset' || action == 'dispose') {
            expect(_persistedItems(), isEmpty);
          }
        } finally {
          if (!release.isCompleted) release.complete();
          await _waitForRefresh(providers.feed);
          if (!disposed) providers.feed.dispose();
        }
      },
    );
  }

  test(
    'nearby source completions publish as one batch before a blocked source',
    () async {
      final release = Completer<void>();
      final urls = [for (var i = 0; i < 5; i++) server.url('/batch-$i.xml')];
      for (var i = 0; i < 5; i++) {
        server.handlers['/batch-$i.xml'] = (request) async {
          if (i == 4) await release.future;
          await _respond200(request, _rss('Batch', ['batch-item-$i']));
        };
      }
      await _seedSubscriptions([
        for (final url in urls)
          FeedSubscription(url: url, name: 'Batch', category: 'Test'),
      ]);
      final providers = _providers(pacer: HostPacer(minGap: Duration.zero));
      var publishes = 0;
      var previousCount = 0;
      providers.feed.addListener(() {
        final count = providers.feed.items
            .where((i) => i.id.startsWith('batch-item-'))
            .length;
        if (count != previousCount) {
          previousCount = count;
          publishes++;
        }
      });
      try {
        await _waitUntil(() => previousCount == 4);
        expect(providers.feed.isSyncing, isTrue);
        expect(publishes, 1);
        release.complete();
        await _waitForRefresh(providers.feed);
        expect(previousCount, 5);
        expect(publishes, 2);
      } finally {
        if (!release.isCompleted) release.complete();
        await _waitForRefresh(providers.feed);
        providers.feed.dispose();
      }
    },
  );

  test(
    'subscription mutation schedules foreground refresh from immutable snapshot',
    () async {
      final url = server.url('/snapshot.xml');
      server.handlers['/snapshot.xml'] = (request) =>
          _respond200(request, _rss('Snapshot', ['snapshot-article']));
      final providers = _providers();
      await _waitForRefresh(providers.feed);

      await providers.subscriptions.addFeed(url, 'Snapshot', 'Test');
      providers.feed.update(
        providers.subscriptions,
        providers.settings,
        providers.bookmarks,
      );
      await _waitUntil(
        () => providers.feed.items.any((item) => item.id == 'snapshot-article'),
      );

      expect(server.counts['/snapshot.xml'], 1);
      expect(
        providers.feed.items.map((item) => item.id),
        contains('snapshot-article'),
      );
      providers.feed.dispose();
    },
  );

  test(
    'manual add immediately fetches, renders, and persists with stale validator',
    () async {
      final url = server.url('/manual.xml');
      final existingUrl = server.url('/manual-existing.xml');
      server.handlers['/manual.xml'] = (request) =>
          _respondConditional(request, _rss('Manual', ['manual-article']));
      server.handlers['/manual-existing.xml'] = (request) =>
          _respond200(request, _rss('Existing', ['existing-article']));
      await _seedSubscriptions([
        FeedSubscription(url: existingUrl, name: 'Existing', category: 'Test'),
      ]);
      await Hive.box('feeds').put(
        'feedValidators',
        jsonEncode({
          url: {'etag': '"v1"'},
        }),
      );
      final providers = _providers();
      await _waitForRefresh(providers.feed);

      expect(
        await providers.feed.addSubscriptionAndRefresh(url, 'Manual', 'Test'),
        isTrue,
      );
      providers.feed.update(
        providers.subscriptions,
        providers.settings,
        providers.bookmarks,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        providers.feed.items.map((item) => item.id),
        contains('manual-article'),
      );
      expect(
        _persistedItems().map((item) => item.id),
        contains('manual-article'),
      );
      expect(
        server.counts['/manual-existing.xml'],
        1,
        reason: 'adding one feed must not refresh every existing subscription',
      );
      providers.feed.dispose();
    },
  );

  // Phase 4 D (TH-029): the reset generation was checked before the
  // subscription write but not after the observation claim; a reset landing
  // while the claim ran let the add write its errors and article cache into
  // the wiped box.
  test('a reset during a new subscription\'s claim leaves the wiped box '
      'wiped', () async {
    final url = server.url('/added-during-reset.xml');
    server.handlers['/added-during-reset.xml'] = (request) =>
        _respond200(request, _rss('Added', ['added-article']));
    final subscriptions = SubscriptionProvider();
    final settings = SettingsProvider();
    final bookmarks = BookmarkProvider();
    final observed = _PausingClaims(Hive.box('feeds'));
    final feed = FeedProvider(observedArticleStore: observed);
    feed.update(subscriptions, settings, bookmarks);
    await _waitForRefresh(feed);

    final adding = feed.addSubscriptionAndRefresh(url, 'Added', 'Test');
    await observed.claiming.future;
    expect(await feed.factoryReset(), isTrue);
    final wiped = Map.of(Hive.box('feeds').toMap());
    observed.release.complete();
    final added = await adding;
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(added, isFalse);
    expect(
      _persistedItems().map((i) => i.id),
      isNot(contains('added-article')),
    );
    expect(Hive.box('feeds').get('feedErrors'), wiped['feedErrors']);
    expect(feed.items.map((i) => i.id), isNot(contains('added-article')));
    feed.dispose();
  });

  test('an add without a name takes the feed\'s own title', () async {
    final url = server.url('/rss/index.xml');
    server.handlers['/rss/index.xml'] = (request) => _respond200(
      request,
      _rss('The Verge | Tech news, reviews and the future of everything', [
        'verge-article',
      ]),
    );
    final providers = _providers();
    await _waitForRefresh(providers.feed);

    expect(
      await providers.feed.addSubscriptionAndRefresh(url, '', 'Test'),
      isTrue,
    );
    expect(
      providers.subscriptions.subscriptions.single.name,
      'The Verge',
      reason: 'the cleaned channel title, not the domain',
    );
    providers.feed.dispose();
  });

  test('an add without a name falls back to the domain for an untitled '
      'feed, and a typed name always wins', () async {
    final untitled = server.url('/untitled.xml');
    final named = server.url('/named.xml');
    server.handlers['/untitled.xml'] = (request) => _respond200(
      request,
      // No channel title and nothing else to take one from.
      '<?xml version="1.0"?><rss version="2.0"><channel>'
      '<link>https://example.test</link></channel></rss>',
    );
    server.handlers['/named.xml'] = (request) =>
        _respond200(request, _rss('Feed Title', ['named-a']));
    final providers = _providers();
    await _waitForRefresh(providers.feed);

    await providers.feed.addSubscriptionAndRefresh(untitled, '  ', 'Test');
    await providers.feed.addSubscriptionAndRefresh(named, 'Mine', 'Test');
    final names = {
      for (final s in providers.subscriptions.subscriptions) s.url: s.name,
    };
    expect(names[untitled], '127.0.0.1');
    expect(names[named], 'Mine');
    providers.feed.dispose();
  });

  test(
    'a web page is not a feed: add fails with a parse error, discovery finds its feed',
    () async {
      final page = server.url('/site/');
      server.handlers['/site/'] = (request) async {
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<html><head><link rel="alternate" '
          'type="application/rss+xml" href="feed.xml"></head></html>',
        );
        await request.response.close();
      };
      server.handlers['/site/feed.xml'] = (request) =>
          _respond200(request, _rss('Site', ['site-article']));
      final providers = _providers();
      await _waitForRefresh(providers.feed);

      FeedFetchException? failure;
      try {
        await providers.feed.addSubscriptionAndRefresh(page, 'Site', 'Test');
      } on FeedFetchException catch (e) {
        failure = e;
      }
      expect(failure?.kind, FeedFetchErrorKind.parse);
      expect(providers.subscriptions.hasFeedUrl(page), isFalse);

      final found = await providers.feed.discoverFeeds(failure!.page!);
      expect([for (final f in found) f.url], [server.url('/site/feed.xml')]);
      expect(
        await providers.feed.addSubscriptionAndRefresh(
          found.single.url,
          'Site',
          'Test',
        ),
        isTrue,
      );
      expect(
        providers.feed.items.map((item) => item.id),
        contains('site-article'),
      );
      providers.feed.dispose();
    },
  );

  test(
    'suggested add uses same immediate foreground fetch and persistence lifecycle',
    () async {
      final url = server.url('/suggested.xml');
      server.handlers['/suggested.xml'] = (request) => _respondConditional(
        request,
        _rss('Suggested', ['suggested-article']),
      );
      await Hive.box('feeds').put(
        'feedValidators',
        jsonEncode({
          url: {'etag': '"v1"'},
        }),
      );
      final providers = _providers();
      await _waitForRefresh(providers.feed);

      expect(
        await providers.feed.addSubscriptionAndRefresh(
          url,
          'Suggested',
          'Test',
        ),
        isTrue,
      );
      expect(
        providers.feed.items.map((item) => item.id),
        contains('suggested-article'),
      );
      expect(
        _persistedItems().map((item) => item.id),
        contains('suggested-article'),
      );
      providers.feed.dispose();
    },
  );

  test(
    'manual and suggested UI use one awaited provider-level subscription API',
    () async {
      final manual = await File(
        'lib/widgets/add_feed_dialog.dart',
      ).readAsString();
      final suggested = await File(
        'lib/screens/explore_feeds_page.dart',
      ).readAsString();

      expect(manual.contains('await feeds.addSubscriptionAndRefresh('), isTrue);
      expect(
        suggested.contains('await feedProvider.addSubscriptionAndRefresh('),
        isTrue,
      );
      expect(manual.contains('subscriptions.addFeed('), isFalse);
    },
  );

  test(
    'queued pull refresh includes subscription added during in-flight refresh',
    () async {
      final aUrl = server.url('/queued-a.xml');
      final bUrl = server.url('/queued-b.xml');
      final aRequested = Completer<void>();
      final releaseA = Completer<void>();
      server.handlers['/queued-a.xml'] = (request) async {
        if (!aRequested.isCompleted) aRequested.complete();
        await releaseA.future;
        await _respond200(request, _rss('A', ['a-article']));
      };
      server.handlers['/queued-b.xml'] = (request) =>
          _respond200(request, _rss('B', ['b-article']));
      await _seedSubscriptions([
        FeedSubscription(url: aUrl, name: 'A', category: 'Test'),
      ]);
      final providers = _providers(wire: false);
      providers.feed.update(
        providers.subscriptions,
        providers.settings,
        providers.bookmarks,
      );
      await aRequested.future;

      await providers.subscriptions.addFeed(bUrl, 'B', 'Test');
      providers.feed.update(
        providers.subscriptions,
        providers.settings,
        providers.bookmarks,
      );
      final queued = providers.feed.refreshAll();
      releaseA.complete();
      await queued;
      await _waitForRefresh(providers.feed);

      expect(server.counts['/queued-b.xml'], 1);
      expect(
        providers.feed.items.map((item) => item.id),
        contains('b-article'),
      );
      providers.feed.dispose();
    },
  );

  test(
    'startup cache load completes before conditional refresh can replace state',
    () async {
      final url = server.url('/startup.xml');
      final cached = _item(url, 'cached-startup');
      await _seedSubscriptions([
        FeedSubscription(url: url, name: 'Startup', category: 'Test'),
      ]);
      await _seedCache([cached]);
      await Hive.box('feeds').put(
        'feedValidators',
        jsonEncode({
          url: {'etag': '"v1"'},
        }),
      );
      late FeedProvider feed;
      server.handlers['/startup.xml'] = (request) async {
        await _waitUntil(() => feed.items.isNotEmpty);
        request.response.statusCode = HttpStatus.notModified;
        await request.response.close();
      };

      final subscriptions = SubscriptionProvider();
      final settings = SettingsProvider();
      final bookmarks = BookmarkProvider();
      feed = FeedProvider();
      feed.update(subscriptions, settings, bookmarks);
      await _waitForRefresh(feed);

      expect(feed.items.map((item) => item.id), contains('cached-startup'));
      feed.dispose();
    },
  );

  test(
    'cacheless 304 retries once without validators and processes 200',
    () async {
      final url = server.url('/cacheless-304.xml');
      server.handlers['/cacheless-304.xml'] = (request) =>
          _respondConditional(request, _rss('304', ['after-retry']));
      await _seedSubscriptions([
        FeedSubscription(url: url, name: '304', category: 'Test'),
      ]);
      await Hive.box('feeds').put(
        'feedValidators',
        jsonEncode({
          url: {'etag': '"v1"'},
        }),
      );
      final providers = _providers();
      await _waitForRefresh(providers.feed);

      expect(server.counts['/cacheless-304.xml'], 2);
      expect(
        providers.feed.items.map((item) => item.id),
        contains('after-retry'),
      );
      expect(_persistedItems().map((item) => item.id), contains('after-retry'));
      providers.feed.dispose();
    },
  );

  test(
    'cacheless 304 retried and still 304 drops the validator (issue #28)',
    () async {
      final url = server.url('/always-304.xml');
      server.handlers['/always-304.xml'] = (request) async {
        request.response.statusCode = HttpStatus.notModified;
        await request.response.close();
      };
      await _seedSubscriptions([
        FeedSubscription(url: url, name: '304', category: 'Test'),
      ]);
      await Hive.box('feeds').put(
        'feedValidators',
        jsonEncode({
          url: {'etag': '"v1"'},
        }),
      );
      final providers = _providers();
      await _waitForRefresh(providers.feed);

      // Conditional 304 + unconditional retry 304 → validator must be gone
      // so the next pass is a plain GET instead of retry-looping.
      expect(server.counts['/always-304.xml'], 2);
      final raw = Hive.box('feeds').get('feedValidators') as String?;
      final validators = raw == null
          ? <String, dynamic>{}
          : jsonDecode(raw) as Map;
      expect(validators.containsKey(url), isFalse);
      providers.feed.dispose();
    },
  );

  test(
    'redirected feed learns final URL and skips the hop next pass (#31)',
    () async {
      final oldUrl = server.url('/old.xml');
      server.handlers['/new.xml'] = (request) async {
        request.response.write('''<?xml version="1.0"?>
<rss version="2.0"><channel><title>R</title>
<item><title>R1</title><guid>r1</guid><link>https://x/r1</link></item>
</channel></rss>''');
        await request.response.close();
      };
      server.handlers['/old.xml'] = (request) async {
        request.response.statusCode = HttpStatus.movedPermanently;
        request.response.headers.set(HttpHeaders.locationHeader, '/new.xml');
        await request.response.close();
      };
      await _seedSubscriptions([
        FeedSubscription(url: oldUrl, name: 'R', category: 'Test'),
      ]);
      final providers = _providers();
      await _waitForRefresh(providers.feed);

      // Learned redirect persisted against the canonical subscription URL.
      final raw = Hive.box('feeds').get('feedRedirects') as String?;
      final redirects = raw == null
          ? <String, dynamic>{}
          : jsonDecode(raw) as Map;
      expect(redirects[oldUrl], server.url('/new.xml'));
      expect(providers.feed.items.map((i) => i.id), contains('r1'));

      // Next pass fetches the resolved URL directly — no request to /old.xml.
      final oldHits = server.counts['/old.xml'] ?? 0;
      await providers.feed.refreshAll();
      expect(server.counts['/old.xml'], oldHits);
      expect(server.counts['/new.xml'], greaterThanOrEqualTo(2));

      // Items fetched via the learned URL stay tagged with the canonical
      // subscription URL — feed-scoped cache/filter lookups keep matching.
      expect(
        providers.feed.items.where((i) => i.id == 'r1').map((i) => i.feedUrl),
        everyElement(oldUrl),
      );

      // A failing learned-URL pass keeps the feed's existing items.
      server.handlers['/new.xml'] = (request) async {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      };
      await providers.feed.refreshAll();
      expect(providers.feed.items.map((i) => i.id), contains('r1'));
      providers.feed.dispose();
    },
  );

  test(
    'foreground mixed 200 failure and 304 preserves durable per-feed cache',
    () async {
      final aUrl = server.url('/mixed-a.xml');
      final bUrl = server.url('/mixed-b.xml');
      final cUrl = server.url('/mixed-c.xml');
      await _seedSubscriptions([
        FeedSubscription(url: aUrl, name: 'A', category: 'Test'),
        FeedSubscription(url: bUrl, name: 'B', category: 'Test'),
        FeedSubscription(url: cUrl, name: 'C', category: 'Test'),
      ]);
      await _seedCache([
        _item(aUrl, 'a-old'),
        _item(bUrl, 'b-old'),
        _item(cUrl, 'c-old'),
      ]);
      await Hive.box('feeds').put(
        'feedValidators',
        jsonEncode({
          cUrl: {'etag': '"v1"'},
        }),
      );
      server.handlers['/mixed-a.xml'] = (request) =>
          _respond200(request, _rss('A', ['a-new']));
      server.handlers['/mixed-b.xml'] = (request) async {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      };
      server.handlers['/mixed-c.xml'] = (request) async {
        request.response.statusCode = HttpStatus.notModified;
        await request.response.close();
      };
      final providers = _providers(wire: false);
      await _waitUntil(() => providers.feed.items.length == 3);
      providers.feed.update(
        providers.subscriptions,
        providers.settings,
        providers.bookmarks,
      );
      await _waitForRefresh(providers.feed);

      final ids = _persistedItems().map((item) => item.id).toSet();
      expect(ids, containsAll(<String>['a-new', 'b-old', 'c-old']));
      expect(ids, isNot(contains('a-old')));
      providers.feed.dispose();
    },
  );

  // Device test 2026-11-16: the WorkManager isolate and the app's isolate
  // wrote the same Hive box ("Recovering corrupted box", read marks lost).
  test(
    'a background pass that sees the app appear writes nothing',
    () async {
      final url = server.url('/owner-a.xml');
      await _seedSubscriptions([
        FeedSubscription(url: url, name: 'A', category: 'Test'),
      ]);
      await _seedCache([_item(url, 'a-old')]);
      server.handlers['/owner-a.xml'] = (request) =>
          _respond200(request, _rss('A', ['a-new']), etag: 'owner-etag');

      StorageOwner.enterBackground();
      // The app's isolate announces itself while the pass runs.
      final app = ReceivePort();
      ui.IsolateNameServer.registerPortWithName(
        app.sendPort,
        StorageOwner.uiName,
      );
      addTearDown(() {
        app.close();
        StorageOwner.debugReset();
      });

      await runBgFetch();

      expect(server.counts['/owner-a.xml'], 1, reason: 'the fetch may run');
      expect(_persistedItems().map((i) => i.id), ['a-old']);
      expect(Hive.box('feeds').get('feedValidators'), isNull);
    },
  );

  test(
    'background partial failure merges cache instead of deleting failed feed',
    () async {
      final aUrl = server.url('/background-a.xml');
      final bUrl = server.url('/background-b.xml');
      final cUrl = server.url('/background-c.xml');
      await _seedSubscriptions([
        FeedSubscription(url: aUrl, name: 'A', category: 'Test'),
        FeedSubscription(url: bUrl, name: 'B', category: 'Test'),
        FeedSubscription(url: cUrl, name: 'C', category: 'Test'),
      ]);
      await _seedCache([
        _item(aUrl, 'a-old'),
        _item(bUrl, 'b-old'),
        _item(cUrl, 'c-old'),
      ]);
      server.handlers['/background-a.xml'] = (request) =>
          _respond200(request, _rss('A', ['a-new']));
      server.handlers['/background-b.xml'] = (request) async {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      };
      server.handlers['/background-c.xml'] = (request) =>
          _respond200(request, _rss('C', ['c-new']));

      await runBgFetch();

      final ids = _persistedItems().map((item) => item.id).toSet();
      expect(ids, containsAll(<String>['a-new', 'b-old', 'c-new']));
      expect(ids, isNot(contains('a-old')));
      expect(ids, isNot(contains('c-old')));
    },
  );

  test(
    'background fetch rechecks cooldown after pacing and writes its own slot',
    () async {
      final aUrl = server.url('/bg-a.xml');
      final bUrl = server.url('/bg-b.xml');
      await _seedSubscriptions([
        FeedSubscription(url: aUrl, name: 'A', category: 'Test'),
        FeedSubscription(url: bUrl, name: 'B', category: 'Test'),
      ]);
      // A answers slowly with a 429; B sits behind it in the host pacing
      // queue — the default 500ms gap outlives A's 150ms response.
      server.handlers['/bg-a.xml'] = (request) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        request.response.statusCode = HttpStatus.tooManyRequests;
        request.response.headers.set('retry-after', '600');
        await request.response.close();
      };
      server.handlers['/bg-b.xml'] = (request) =>
          _respond200(request, _rss('B', ['b1']));

      await runBgFetch();

      expect(server.counts['/bg-a.xml'], 1);
      // B was eligible when the pass started but the host cooled while
      // it queued — the post-pacing recheck must skip it.
      expect(server.counts['/bg-b.xml'] ?? 0, 0);

      // The cooldown landed in the background isolate's own slot, not
      // the foreground's — the shared register is union-read, per-writer
      // write.
      final bgRaw = Hive.box('feeds').get('feedBackoffUntil.bg');
      expect(bgRaw, isA<String>());
      final bgSnap = jsonDecode(bgRaw as String) as Map<String, dynamic>;
      expect((bgSnap['feeds'] as Map).containsKey(aUrl), isTrue);

      // And a second pass honors the persisted cooldown without a
      // network request at all.
      await runBgFetch();
      expect(server.counts['/bg-a.xml'], 1);
      expect(server.counts['/bg-b.xml'] ?? 0, 0);
    },
  );

  test('a media 429 during background preparation persists to the bg slot '
      'and cools the next pass on the same host', () async {
    // Preparation only runs on unmetered transport — mock wifi.
    const connectivityChannel = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(connectivityChannel, (call) async {
          if (call.method == 'check') return ['wifi'];
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(connectivityChannel, null),
    );

    final aUrl = server.url('/media-feed.xml');
    await _seedSubscriptions([
      FeedSubscription(url: aUrl, name: 'A', category: 'Test'),
    ]);
    server.handlers['/media-feed.xml'] = (request) =>
        _respond200(request, _rss('A', ['a1']));
    server.handlers['/pic.png'] = (request) async {
      request.response.statusCode = HttpStatus.tooManyRequests;
      request.response.headers.set('retry-after', '600');
      await request.response.close();
    };

    // A corrupt foreground slot must not suppress the background
    // isolate's own cooldown write below.
    await Hive.box('feeds').put('feedBackoffUntil', '{not json');

    // A durable record with pending media on the same host — the kind
    // an earlier foreground pass registered.
    final seedPrep = ArticlePreparationService(
      recordStore: ArticleRecordStore.forBox(Hive.box('feeds')),
    );
    await seedPrep.registerArticle(
      _item(aUrl, 'art-1').copyWith(imageUrl: server.url('/pic.png')),
      const {'bookmark'},
    );
    seedPrep.dispose();

    await runBgFetch();
    expect(server.counts['/media-feed.xml'], 1);
    expect(server.counts['/pic.png'] ?? 0, 1);

    // The cooldown learned AFTER the feed phase — by the media 429 —
    // must still land in this isolate's own slot.
    final bgRaw = Hive.box('feeds').get('feedBackoffUntil.bg');
    expect(bgRaw, isA<String>());
    final bgSnap = jsonDecode(bgRaw as String) as Map<String, dynamic>;
    expect((bgSnap['hosts'] as Map).isNotEmpty, isTrue);

    // A fresh pass — a brand-new FeedBackoff hydrated only from Hive —
    // treats the whole host as cooled: no feed request, no media retry.
    await runBgFetch();
    expect(server.counts['/media-feed.xml'], 1);
    expect(server.counts['/pic.png'], 1);
  });

  test('factory reset drops in-memory cooldowns — a later save writes a '
      'clean snapshot', () async {
    final url = server.url('/reset-bo.xml');
    await _seedSubscriptions([
      FeedSubscription(url: url, name: 'R', category: 'Test'),
    ]);
    server.handlers['/reset-bo.xml'] = (request) async {
      request.response.statusCode = HttpStatus.tooManyRequests;
      request.response.headers.set('retry-after', '300');
      await request.response.close();
    };
    final providers = _providers();
    await _waitForRefresh(providers.feed);
    // The cooldown was learned and persisted pre-reset.
    expect(Hive.box('feeds').get('feedBackoffUntil'), isNotNull);

    await providers.feed.factoryReset();
    expect(Hive.box('feeds').get('feedBackoffUntil'), isNull);

    // Same provider, fresh refresh — SubscriptionProvider still holds
    // the subscription in memory; the feed now answers 200.
    server.handlers['/reset-bo.xml'] = (request) =>
        _respond200(request, _rss('R', ['a1']));
    await providers.feed.refreshAll();
    await _waitForRefresh(providers.feed);

    // The feed really fetched (it was not blocked by a resurrected
    // cooldown) and the re-written snapshot is clean of wiped-era
    // records.
    expect(providers.feed.items, isNotEmpty);
    final raw = Hive.box('feeds').get('feedBackoffUntil') as String?;
    final snap = raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
    expect((snap?['hosts'] as Map?)?.isEmpty ?? true, isTrue);
    expect((snap?['feeds'] as Map?)?.isEmpty ?? true, isTrue);
    providers.feed.dispose();
  });

  test('restart without network refresh restores persisted articles', () async {
    final url = server.url('/restart.xml');
    await _seedSubscriptions([
      FeedSubscription(url: url, name: 'Restart', category: 'Test'),
    ]);
    await _seedCache([_item(url, 'offline-article')]);

    final first = _providers(wire: false).feed;
    await _waitUntil(() => first.items.isNotEmpty);
    expect(first.items.single.id, 'offline-article');
    first.dispose();

    final restarted = _providers(wire: false).feed;
    await _waitUntil(() => restarted.items.isNotEmpty);
    expect(restarted.items.single.id, 'offline-article');
    restarted.dispose();
  });

  test(
    'offline cache limit selects the globally newest items across feeds',
    () async {
      // #37: no per-feed fair share — the limit is the newest N unique
      // articles globally, so a busier feed can hold more slots and the
      // oldest candidates drop regardless of source.
      await Hive.box('settings').put('offlineCacheLimit', 6);
      final aUrl = server.url('/fair-a.xml');
      final bUrl = server.url('/fair-b.xml');
      final cUrl = server.url('/fair-c.xml');
      await _seedSubscriptions([
        FeedSubscription(url: aUrl, name: 'A', category: 'Test'),
        FeedSubscription(url: bUrl, name: 'B', category: 'Test'),
        FeedSubscription(url: cUrl, name: 'C', category: 'Test'),
      ]);
      server.handlers['/fair-a.xml'] = (request) =>
          _respond200(request, _rss('A', ['a1', 'a2', 'a3'], hour: 12));
      server.handlers['/fair-b.xml'] = (request) =>
          _respond200(request, _rss('B', ['b1', 'b2'], hour: 11));
      server.handlers['/fair-c.xml'] = (request) =>
          _respond200(request, _rss('C', ['c1', 'c2'], hour: 10));

      final providers = _providers();
      await _waitForRefresh(providers.feed);

      // Seven candidates, six slots: only the globally oldest (c2) drops.
      await providers.feed.idle;
      final records = ArticleRecordStore.forBox(Hive.box('feeds'));
      final members = <String>[
        for (final (url, id) in [
          (aUrl, 'a1'),
          (aUrl, 'a2'),
          (aUrl, 'a3'),
          (bUrl, 'b1'),
          (bUrl, 'b2'),
          (cUrl, 'c1'),
          (cUrl, 'c2'),
        ])
          if ((await records.read(
                ArticleRef(url, id),
              ))?.owners.contains('tempCache') ??
              false)
            id,
      ];
      expect(members, <String>['a1', 'a2', 'a3', 'b1', 'b2', 'c1']);
      // The list snapshot keeps every article on screen regardless.
      expect(_persistedItems(), hasLength(7));
      providers.feed.dispose();
    },
  );

  group('a restart never loses articles a feed still serves', () {
    late String slowUrl;
    late String fastUrl;
    final slowIds = [for (var i = 0; i < 10; i++) 'slow-$i'];
    final fastIds = [for (var i = 0; i < 5; i++) 'fast-$i'];

    setUp(() async {
      // Five fast items plus the slow feed's newest one fill the six temp
      // slots: the slow feed keeps one offline member out of ten.
      await Hive.box('settings').put('offlineCacheLimit', 6);
      slowUrl = server.url('/slow-feed.xml');
      fastUrl = server.url('/fast-feed.xml');
      server.handlers['/slow-feed.xml'] = (request) =>
          _respondConditional(request, _rss('Slow', slowIds, hour: 1));
      server.handlers['/fast-feed.xml'] = (request) =>
          _respondConditional(request, _rss('Fast', fastIds, hour: 12));
      await _seedSubscriptions([
        FeedSubscription(url: slowUrl, name: 'Slow', category: 'Test'),
        FeedSubscription(url: fastUrl, name: 'Fast', category: 'Test'),
      ]);
    });

    List<String> slowShown(FeedProvider feed) => [
      for (final item in feed.items)
        if (item.feedUrl == slowUrl) item.id,
    ];

    test('the cache limit trims offline members, then every feed '
        'answers 304', () async {
      final first = _providers();
      await _waitForStartupRefresh(first.feed);
      expect(slowShown(first.feed), slowIds);
      await first.feed.idle;
      final records = ArticleRecordStore.forBox(Hive.box('feeds'));
      // Offline membership is unchanged: newest six globally.
      expect(
        (await records.read(ArticleRef(slowUrl, 'slow-0')))?.owners,
        contains('tempCache'),
      );
      expect(
        (await records.read(ArticleRef(slowUrl, 'slow-1')))?.owners ??
            const <String>{},
        isNot(contains('tempCache')),
      );
      first.feed.dispose();

      final restarted = _providers();
      await _waitForStartupRefresh(restarted.feed);
      expect(server.counts['/slow-feed.xml'], 2, reason: 'one 304');
      expect(slowShown(restarted.feed), slowIds);
      restarted.feed.dispose();
    });

    test(
      'a snapshot an older version trimmed is not trusted with a 304',
      () async {
        // What 1.6.0 left on disk: the slow feed's one offline member and
        // validators that make the server answer 304.
        await _seedCache([
          for (final id in fastIds) _item(fastUrl, id),
          _item(slowUrl, 'slow-0'),
        ]);
        await Hive.box('feeds').put(
          'feedValidators',
          jsonEncode({
            slowUrl: {'etag': '"v1"'},
            fastUrl: {'etag': '"v1"'},
          }),
        );
        final providers = _providers();
        await _waitForStartupRefresh(providers.feed);
        expect(slowShown(providers.feed), slowIds);
        await providers.feed.idle;
        providers.feed.dispose();

        // Healed once: the next start may use 304s again.
        final restarted = _providers();
        await _waitForStartupRefresh(restarted.feed);
        expect(slowShown(restarted.feed), slowIds);
        expect(server.counts['/slow-feed.xml'], 2);
        restarted.feed.dispose();
      },
    );

    test('a background pass persists whole feeds too', () async {
      await runBgFetch();
      final ids = _persistedItems().map((item) => item.id).toSet();
      expect(ids, containsAll([...slowIds, ...fastIds]));

      final providers = _providers();
      await _waitForStartupRefresh(providers.feed);
      expect(server.counts['/slow-feed.xml'], 2, reason: 'one 304');
      expect(slowShown(providers.feed), slowIds);
      providers.feed.dispose();
    });
  });

  test(
    'hasFeedUrl rejects canonical duplicates and surfaces legacy dupes',
    () async {
      final subs = SubscriptionProvider();
      expect(await subs.addFeed('https://x.com/feed', 'A', 'T'), isTrue);
      // Scheme/host case, default port, and trailing slash all canonicalize
      // to the stored URL → rejected as an already-subscribed feed.
      expect(subs.hasFeedUrl('HTTPS://X.COM/feed/'), isTrue);
      expect(await subs.addFeed('https://x.com/feed/', 'B', 'T'), isFalse);
      expect(subs.subscriptions, hasLength(1));

      // A different path is genuinely different.
      expect(await subs.addFeed('https://x.com/other', 'C', 'T'), isTrue);

      // Legacy dupes seeded directly still surface via duplicateFeedUrls.
      await _seedSubscriptions([
        FeedSubscription(url: 'https://x.com/feed', name: 'A', category: 'T'),
        FeedSubscription(url: 'https://x.com/feed/', name: 'B', category: 'T'),
      ]);
      final seeded = SubscriptionProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(seeded.duplicateFeedUrls, {'https://x.com/feed/'});
    },
  );

  test(
    'category add/rename blocks case-variant twins and silent merges',
    () async {
      final subs = SubscriptionProvider();
      await subs.addFeed('https://x.com/a', 'A', 'News');
      await subs.addFeed('https://x.com/b', 'B', 'Sports');

      // Case-variant add → refused, no twin folder.
      expect(await subs.addCategory('news'), isFalse);
      expect(await subs.addCategory('  NEWS  '), isFalse);
      expect(await subs.addCategory('Tech'), isTrue);

      // Rename onto an existing category (any case) → refused: silent
      // merge would also clobber the target's icon.
      expect(await subs.renameCategory('Sports', 'news'), isFalse);
      expect(subs.categories, contains('Sports'));
      expect(subs.subscriptions[1].category, 'Sports');

      // Renaming to the same category stays a no-op success.
      expect(await subs.renameCategory('Sports', 'Sports'), isTrue);
      expect(await subs.renameCategory('Sports', 'sports'), isTrue);
      expect(subs.subscriptions[1].category, 'sports');

      // Renaming to a fresh name works.
      expect(await subs.renameCategory('sports', 'Athletics'), isTrue);
      expect(subs.categories, contains('Athletics'));
      expect(subs.categories, isNot(contains('sports')));
    },
  );

  test(
    'editSubscription rejects invalid URLs and canonical duplicates',
    () async {
      final subs = SubscriptionProvider();
      await subs.addFeed('https://x.com/a', 'A', 'T');
      await subs.addFeed('https://x.com/b', 'B', 'T');

      // Invalid URL format → rejected, subscription unchanged.
      expect(
        await subs.editSubscription('https://x.com/a', 'not a url', 'A'),
        isFalse,
      );
      expect(subs.subscriptions.first.url, 'https://x.com/a');

      // Canonical collision with another subscription → rejected.
      expect(
        await subs.editSubscription('https://x.com/a', 'HTTPS://X.COM/b/', 'A'),
        isFalse,
      );
      expect(subs.subscriptions.first.url, 'https://x.com/a');

      // Renaming to itself (canonical match with own URL) stays allowed.
      expect(
        await subs.editSubscription(
          'https://x.com/a',
          'https://x.com/a/',
          'A2',
        ),
        isTrue,
      );
      expect(subs.subscriptions.first.name, 'A2');

      // A genuinely new URL succeeds.
      expect(
        await subs.editSubscription(
          'https://x.com/a/',
          'https://x.com/c',
          'A2',
        ),
        isTrue,
      );
      expect(subs.subscriptions.first.url, 'https://x.com/c');
    },
  );

  test(
    'failed feed records a persisted error that clears on recovery',
    () async {
      final url = server.url('/flaky.xml');
      var fail = true;
      server.handlers['/flaky.xml'] = (request) async {
        if (fail) {
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
        } else {
          await _respond200(request, _rss('Flaky', ['ok-1']));
        }
      };
      await _seedSubscriptions([
        FeedSubscription(url: url, name: 'Flaky', category: 'Test'),
      ]);

      final providers = _providers();
      await _waitForRefresh(providers.feed);

      // Recorded error keeps the real cause (HTTP 500), not a flattened
      // "could not fetch" message — the action sheet shows this text.
      expect(providers.feed.feedErrorFor(url), contains('500'));
      // Persisted so a restart still shows the feed as unhealthy.
      expect(
        (Hive.box('feeds').get('feedErrors') as Map).containsKey(url),
        isTrue,
      );

      fail = false;
      await providers.feed.refreshAll();
      await _waitForRefresh(providers.feed);
      expect(providers.feed.feedErrorFor(url), isNull);
      expect(
        (Hive.box('feeds').get('feedErrors') as Map).containsKey(url),
        isFalse,
      );
      providers.feed.dispose();
    },
  );

  test('a read mark made before the startup load finishes survives the '
      'load, a refresh and a restart', () async {
    final url = server.url('/early-reads.xml');
    final ids = [for (var i = 0; i < 30; i++) 'early-$i'];
    server.handlers['/early-reads.xml'] = (request) =>
        _respondConditional(request, _rss('Early', ids));
    await _seedSubscriptions([
      FeedSubscription(url: url, name: 'Early', category: 'Test'),
    ]);
    // A big snapshot keeps the compute() decode busy, plus a persisted mark
    // and an unresolved legacy id the load binds.
    await _seedCache([for (final id in ids) _item(url, id)]);
    await Hive.box('feeds').put('readItemIds', ['early-29']);
    await Hive.box('feeds').put('readItemRefs', {
      'version': 1,
      'refs': [ReadState.keyOf(url, 'early-28')],
      'pendingLegacy': ['early-29'],
    });

    final providers = _providers();
    // Opened while cachedItemsJson is still being decoded.
    await providers.feed.markAsRead(_item(url, 'early-0'));
    await providers.feed.markAsRead(_item(url, 'early-1'));
    await _waitForRefresh(providers.feed);
    await providers.feed.flushReadStates();
    await providers.feed.idle;
    providers.feed.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final restarted = _providers();
    await _waitForRefresh(restarted.feed);
    final read = {
      for (final item in restarted.feed.items)
        if (restarted.feed.isRead(item)) item.id,
    };
    expect(read, {'early-0', 'early-1', 'early-28', 'early-29'});
    restarted.feed.dispose();
  });

  test('an item keeps its read-mark identity through the cache round trip', () {
    final parsed = FeedService.parseFeedBody((
      bodyBytes: utf8.encode(_rss('Early', ['guid-1'])),
      category: 'Test',
      url: 'https://example.test/feed',
      contentType: 'application/rss+xml',
    )).single;
    final reloaded = FeedItem.fromJson(
      jsonDecode(jsonEncode(parsed.toJson())) as Map<String, dynamic>,
    );
    expect((reloaded.feedUrl, reloaded.id), (parsed.feedUrl, parsed.id));
  });

  test('a feed failure is recorded as a reason code; an empty feed is '
      'noted without failing the pass', () async {
    final gone = server.url('/gone-feed.xml');
    final page = server.url('/a-page/');
    final empty = server.url('/empty-feed.xml');
    final healthy = server.url('/healthy-feed.xml');
    server.handlers['/gone-feed.xml'] = (request) async {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    };
    server.handlers['/a-page/'] = (request) async {
      request.response.headers.contentType = ContentType.html;
      request.response.write('<html><body>hi</body></html>');
      await request.response.close();
    };
    server.handlers['/empty-feed.xml'] = (request) =>
        _respond200(request, _rss('Empty', const []));
    server.handlers['/healthy-feed.xml'] = (request) =>
        _respond200(request, _rss('Healthy', ['h1']));
    await _seedSubscriptions([
      for (final url in [gone, page, empty, healthy])
        FeedSubscription(url: url, name: url, category: 'Test'),
    ]);

    final providers = _providers();
    await _waitForRefresh(providers.feed);
    expect(providers.feed.feedErrorFor(gone), 'gone');
    expect(providers.feed.feedErrorFor(page), 'notFeed');
    expect(providers.feed.feedErrorFor(empty), 'empty');
    expect(providers.feed.feedErrorFor(healthy), isNull);
    providers.feed.dispose();

    // Only the empty feed left: the pass itself succeeded.
    await _seedSubscriptions([
      FeedSubscription(url: empty, name: 'Empty', category: 'Test'),
    ]);
    final again = _providers();
    await _waitForRefresh(again.feed);
    expect(again.feed.feedErrorFor(empty), 'empty');
    expect(again.feed.refreshProgress.value.phase, RefreshPhase.completed);
    again.feed.dispose();
  });

  test(
    '429 response backs the feed off — no refetch until Retry-After passes',
    () async {
      final url = server.url('/rate.xml');
      server.handlers['/rate.xml'] = (request) async {
        request.response.statusCode = HttpStatus.tooManyRequests;
        request.response.headers.set('retry-after', '1');
        await request.response.close();
      };
      await _seedSubscriptions([
        FeedSubscription(url: url, name: 'Rate', category: 'Test'),
      ]);

      final providers = _providers();
      await _waitForRefresh(providers.feed);
      expect(server.counts['/rate.xml'], 1);
      expect(providers.feed.feedErrorFor(url), contains('429'));

      // Backoff active — an immediate second refresh must not hit the server.
      await providers.feed.refreshAll();
      await _waitForRefresh(providers.feed);
      expect(server.counts['/rate.xml'], 1);
      // The stored error survives the skipped pass — the feed still reads
      // as unhealthy instead of flipping to a phantom "all good".
      expect(providers.feed.feedErrorFor(url), contains('429'));

      // Once the server-issued wait elapses the feed is fetched again.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await providers.feed.refreshAll();
      await _waitForRefresh(providers.feed);
      expect(server.counts['/rate.xml'], 2);
      providers.feed.dispose();
    },
  );

  test('a persisted cooldown survives into a fresh refresher', () async {
    // Foreground records a 429; the background isolate — which builds
    // its own FeedRefresher — must honor the same deadline via Hive.
    final url = server.url('/rate.xml');
    server.handlers['/rate.xml'] = (request) async {
      request.response.statusCode = HttpStatus.tooManyRequests;
      request.response.headers.set('retry-after', '60');
      await request.response.close();
    };
    await _seedSubscriptions([
      FeedSubscription(url: url, name: 'Rate', category: 'Test'),
    ]);

    final providers = _providers();
    await _waitForRefresh(providers.feed);
    expect(server.counts['/rate.xml'], 1);
    providers.feed.dispose();

    final persisted = Hive.box('feeds').get('feedBackoffUntil');
    expect(persisted, isNotNull);

    // A brand-new refresher — stand-in for the background isolate —
    // loads the persisted deadline and skips the fetch entirely.
    final backoff = FeedBackoff()
      ..load((jsonDecode(persisted as String) as Map).cast<String, dynamic>());
    final refresher = FeedRefresher(
      feedService: FeedService(),
      observedArticleStore: ObservedArticleStore.forBox(Hive.box('feeds')),
      backoff: backoff,
    );
    final sub = FeedSubscription(url: url, name: 'Rate', category: 'Test');
    final result = await refresher.refresh(
      subscriptions: [sub],
      existingItems: const [],
      validators: const {},
      bookmarkedItems: const [],
      redirects: const {},
    );
    expect(server.counts['/rate.xml'], 1);
    expect(result.unprovenUrls, contains(url));
  });

  test('refresh reports per-feed progress with accurate counters', () async {
    // Two healthy feeds, one 404 — progress must advance once per feed and
    // land on exact totals instead of an ambiguous boolean.
    server.handlers['/ok-a.xml'] = (request) async =>
        _respond200(request, _rss('A', ['a1']));
    server.handlers['/ok-b.xml'] = (request) async =>
        _respond200(request, _rss('B', ['b1']));
    // '/gone.xml' intentionally has no handler — the server answers 404.

    final subs = [
      FeedSubscription(
        url: server.url('/ok-a.xml'),
        name: 'A',
        category: 'Test',
      ),
      FeedSubscription(
        url: server.url('/ok-b.xml'),
        name: 'B',
        category: 'Test',
      ),
      FeedSubscription(
        url: server.url('/gone.xml'),
        name: 'G',
        category: 'Test',
      ),
    ];

    final refresher = FeedRefresher(
      feedService: FeedService(),
      observedArticleStore: ObservedArticleStore.forBox(Hive.box('feeds')),
      hostGap: Duration.zero,
    );

    final snapshots = <({int completed, int succeeded, int failed})>[];
    var lastTotal = 0;
    var lastInFlight = -1;
    final result = await refresher.refresh(
      subscriptions: subs,
      existingItems: const [],
      validators: const {},
      bookmarkedItems: const [],
      redirects: const {},
      onProgress:
          ({
            required total,
            required completed,
            required succeeded,
            required failed,
            required skipped,
            required inFlight,
          }) {
            snapshots.add((
              completed: completed,
              succeeded: succeeded,
              failed: failed,
            ));
            lastTotal = total;
            lastInFlight = inFlight;
          },
    );

    // Emissions fire on dispatch and on settle, so there is more than one
    // per feed — what matters is monotonic counters and exact final tallies.
    expect(snapshots, isNotEmpty);
    for (var i = 1; i < snapshots.length; i++) {
      expect(
        snapshots[i].completed,
        greaterThanOrEqualTo(snapshots[i - 1].completed),
      );
    }
    expect(snapshots.last.completed, 3);
    expect(snapshots.last.succeeded, 2);
    expect(snapshots.last.failed, 1);
    expect(lastTotal, 3);
    expect(lastInFlight, 0);
    expect(result.feedErrors.keys, contains(server.url('/gone.xml')));
  });

  test('a 429 on one feed cools sibling feeds on the same host', () async {
    // A second loopback server stands in for an unrelated authority —
    // its different port means a different origin.
    final other = await _FeedServer.start();
    addTearDown(other.close);
    other.handlers['/ok.xml'] = (request) async =>
        _respond200(request, _rss('C', ['c1']));

    for (final path in ['/rl-a.xml', '/rl-b.xml']) {
      server.handlers[path] = (request) async {
        request.response.statusCode = HttpStatus.tooManyRequests;
        request.response.headers.set('retry-after', '60');
        await request.response.close();
      };
    }
    final subs = [
      FeedSubscription(
        url: server.url('/rl-a.xml'),
        name: 'A',
        category: 'Test',
      ),
      FeedSubscription(
        url: server.url('/rl-b.xml'),
        name: 'B',
        category: 'Test',
      ),
      FeedSubscription(url: other.url('/ok.xml'), name: 'C', category: 'Test'),
    ];

    final refresher = FeedRefresher(
      feedService: FeedService(),
      observedArticleStore: ObservedArticleStore.forBox(Hive.box('feeds')),
      hostGap: Duration.zero,
    );
    Future<FeedRefreshResult> pass() => refresher.refresh(
      subscriptions: subs,
      existingItems: const [],
      validators: const {},
      bookmarkedItems: const [],
      redirects: const {},
    );

    await pass();
    expect(server.counts['/rl-a.xml'], 1);
    expect(server.counts['/rl-b.xml'], 1);
    expect(other.counts['/ok.xml'], 1);

    // Pass two: the host-level cooldown skips A and B — the unrelated
    // authority stays fetchable.
    final second = await pass();
    expect(server.counts['/rl-a.xml'], 1);
    expect(server.counts['/rl-b.xml'], 1);
    expect(other.counts['/ok.xml'], 2);
    expect(
      second.unprovenUrls,
      containsAll([server.url('/rl-a.xml'), server.url('/rl-b.xml')]),
    );
  });

  test(
    'a sibling queued in the pacer rechecks cooldown after the wait',
    () async {
      // Feed A answers slowly with a 429; feed B passed the pre-check and
      // is waiting its pacing turn on the same host. When A's response
      // lands the host cools down — B must re-verify eligibility before
      // its request goes out, not rely on a check made before the wait.
      server.handlers['/slow-a.xml'] = (request) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        request.response.statusCode = HttpStatus.tooManyRequests;
        request.response.headers.set('retry-after', '60');
        await request.response.close();
      };
      server.handlers['/rl-b.xml'] = (request) async {
        request.response.statusCode = HttpStatus.tooManyRequests;
        request.response.headers.set('retry-after', '60');
        await request.response.close();
      };
      final subs = [
        FeedSubscription(
          url: server.url('/slow-a.xml'),
          name: 'A',
          category: 'Test',
        ),
        FeedSubscription(
          url: server.url('/rl-b.xml'),
          name: 'B',
          category: 'Test',
        ),
      ];
      // Pacing gap deliberately longer than A's response time so B's
      // slot only opens after the 429 is already recorded.
      final refresher = FeedRefresher(
        feedService: FeedService(),
        observedArticleStore: ObservedArticleStore.forBox(Hive.box('feeds')),
        hostPacer: HostPacer(minGap: const Duration(milliseconds: 400)),
      );

      final result = await refresher.refresh(
        subscriptions: subs,
        existingItems: const [],
        validators: const {},
        bookmarkedItems: const [],
        redirects: const {},
      );

      expect(server.counts['/slow-a.xml'], 1);
      // B never reached the network — the host cooled while it waited.
      expect(server.counts['/rl-b.xml'] ?? 0, 0);
      expect(result.unprovenUrls, contains(server.url('/rl-b.xml')));
    },
  );

  test('subscriptions on the same host are fetch-paced', () async {
    final hitTimes = <String, List<DateTime>>{};
    void paced(String path) {
      server.handlers[path] = (request) async {
        (hitTimes[path] ??= []).add(DateTime.now());
        await _respond200(request, _rss(path, ['i-$path']));
      };
    }

    paced('/s1.xml');
    paced('/s2.xml');
    paced('/s3.xml');
    final subs = [
      FeedSubscription(
        url: server.url('/s1.xml'),
        name: 'S1',
        category: 'Test',
      ),
      FeedSubscription(
        url: server.url('/s2.xml'),
        name: 'S2',
        category: 'Test',
      ),
      FeedSubscription(
        url: server.url('/s3.xml'),
        name: 'S3',
        category: 'Test',
      ),
    ];

    final refresher = FeedRefresher(
      feedService: FeedService(),
      observedArticleStore: ObservedArticleStore.forBox(Hive.box('feeds')),
      hostGap: const Duration(milliseconds: 300),
    );
    await refresher.refresh(
      subscriptions: subs,
      existingItems: const [],
      validators: const {},
      bookmarkedItems: const [],
      redirects: const {},
    );

    // All three share one authority — hits must be spread by ~300ms.
    final all = hitTimes.values.expand((t) => t).toList()..sort();
    expect(all, hasLength(3));
    expect(
      all.last.difference(all.first),
      greaterThanOrEqualTo(const Duration(milliseconds: 550)),
    );
  });

  test('connectivity-only failure does not flag the feed', () async {
    // Bind then close a port so connecting yields a refused socket — the same
    // connectivity class as airplane mode, not a dead feed.
    final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close(force: true);
    final url = 'http://127.0.0.1:$port/dead.xml';
    await _seedSubscriptions([
      FeedSubscription(url: url, name: 'Dead', category: 'Test'),
    ]);

    final providers = _providers();
    await _waitForRefresh(providers.feed);

    // Whole pass offline → the failure proves nothing → no error recorded.
    expect(providers.feed.feedErrorFor(url), isNull);
    providers.feed.dispose();
  });

  test('offline pass does not stamp lastSyncTime (issue #27)', () async {
    // Only a dead feed → the whole pass fails connectivity → no stamp.
    final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final deadPort = probe.port;
    await probe.close(force: true);
    final deadUrl = 'http://127.0.0.1:$deadPort/dead.xml';
    await _seedSubscriptions([
      FeedSubscription(url: deadUrl, name: 'Dead', category: 'T'),
    ]);

    final providers = _providers();
    await _waitForRefresh(providers.feed);
    expect(providers.feed.lastSyncTime, isNull);

    // Swap in a live feed → an online pass must stamp.
    final liveUrl = server.url('/live.xml');
    server.handlers['/live.xml'] = (r) => _respond200(r, _rss('Live', ['l1']));
    await _seedSubscriptions([
      FeedSubscription(url: liveUrl, name: 'Live', category: 'T'),
    ]);
    providers.feed.dispose();

    final providers2 = _providers();
    await _waitForRefresh(providers2.feed);
    expect(providers2.feed.lastSyncTime, isNotNull);
    providers2.feed.dispose();
  });

  test(
    'factory reset during an in-flight refresh voids the whole apply phase',
    () async {
      final url = server.url('/reset-mid-fetch.xml');
      final requested = Completer<void>();
      final release = Completer<void>();
      server.handlers['/reset-mid-fetch.xml'] = (request) async {
        if (!requested.isCompleted) requested.complete();
        await release.future;
        await _respond200(request, _rss('F', ['a1']));
      };
      await _seedSubscriptions([
        FeedSubscription(url: url, name: 'F', category: 'Test'),
      ]);
      final providers = _providers(); // update() kicks the initial refresh
      await requested.future; // the fetch is in flight, response pending

      // The reset completes while the network response is still pending —
      // everything the refresh would apply belongs to the wiped era (#40).
      final wiped = await providers.feed.factoryReset();
      expect(wiped, isTrue);

      release.complete();
      await _waitForRefresh(providers.feed);

      // Voided apply: no items, no snapshot, no validators — the wiped
      // box stays wiped.
      expect(providers.feed.items, isEmpty);
      expect(readListSnapshot(Hive.box('feeds')), isNull);
      expect(Hive.box('feeds').get('feedValidators'), isNull);
      providers.feed.dispose();
    },
  );

  test(
    'factory reset during add-subscription voids the whole transaction',
    () async {
      final url = server.url('/reset-mid-add.xml');
      final requested = Completer<void>();
      final release = Completer<void>();
      server.handlers['/reset-mid-add.xml'] = (request) async {
        if (!requested.isCompleted) requested.complete();
        await release.future;
        await _respond200(request, _rss('F', ['a1']));
      };
      // No seed — the gated handler must only see the add's fetch, so
      // nothing else may trigger a refresh that would park on `release`.
      final providers = _providers();

      final addFuture = providers.feed.addSubscriptionAndRefresh(
        url,
        'New',
        'Test',
      );
      await requested.future; // the authoritative fetch is in flight

      await providers.feed.factoryReset();
      release.complete();

      expect(await addFuture, isFalse);
      expect(providers.subscriptions.hasFeedUrl(url), isFalse);
      expect(providers.feed.items, isEmpty);
      expect(readListSnapshot(Hive.box('feeds')), isNull);
      providers.feed.dispose();
    },
  );

  test('un-bookmark strips the durable bookmark owner', () async {
    final store = ArticleRecordStore.forBox(Hive.box('feeds'));
    final url = server.url('/bm-strip.xml');
    final item = _item(url, 'b1');
    await store.write(
      ArticleRecord(id: 'b1', feedUrl: url, owners: const {'bookmark'}),
    );

    final bookmarks = BookmarkProvider();
    bookmarks.toggleBookmark(item); // add
    await _waitUntil(() => bookmarks.isBookmarked('b1'));
    bookmarks.toggleBookmark(item); // remove → owner strip is unawaited
    final deadline = DateTime.now().add(const Duration(seconds: 4));
    ArticleRecord? record;
    do {
      record = await store.read(ArticleRef.of(item));
      if (record == null || !record.owners.contains('bookmark')) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    } while (DateTime.now().isBefore(deadline));
    expect(record?.owners ?? const <String>{}, isNot(contains('bookmark')));
  });

  group('S6 offline status wiring', () {
    ArticlePreparationService newPrep() => ArticlePreparationService(
      recordStore: ArticleRecordStore.forBox(Hive.box('feeds')),
      mediaStore: ArticleMediaStore(),
      // Deterministic: no real network for extraction or media.
      extractFullText: (_) async => const FullTextResult.failed(),
    );

    test('status map reports loaded only after the first read', () async {
      final providers = _providers(wire: false);
      final prep = newPrep();
      providers.feed.dispose();
      final feed = FeedProvider(preparation: prep);
      expect(feed.articleStatusesLoaded, isFalse);
      feed.update(
        providers.subscriptions,
        providers.settings,
        providers.bookmarks,
      );
      await _waitUntil(() => feed.articleStatusesLoaded);
      feed.dispose();
    });

    test(
      'a committed bookmark claim refreshes the status map on its own',
      () async {
        final prep = newPrep();
        final providers = _providers(wire: false);
        providers.feed.dispose();
        final bookmarks = BookmarkProvider(preparation: prep);
        final feed = FeedProvider(preparation: prep);
        feed.update(providers.subscriptions, providers.settings, bookmarks);
        // Mirror what ChangeNotifierProxyProvider does in the app: every
        // upstream notify re-runs update(), where the claimVersion diff
        // picks up landed claim mutations.
        bookmarks.addListener(
          () => feed.update(
            providers.subscriptions,
            providers.settings,
            bookmarks,
          ),
        );
        await _waitUntil(() => feed.articleStatusesLoaded);

        // The register+prepare chain is unawaited inside toggleBookmark —
        // the claimVersion bump is what must carry the fresh label into
        // the feed's status map (#41 ordering).
        final saved = _item(server.url('/f.xml'), 'st1');
        bookmarks.toggleBookmark(saved);
        await _waitUntil(() => feed.articleStatus(saved) != null);
        expect(feed.articleStatus(saved)!.hasBookmark, isTrue);
        feed.dispose();
      },
    );

    // Web acceptance: right after a backup restore every restored row read
    // "Could not save" until the records registered after the commit had
    // landed and the status map had been read again.
    for (final commits in [true, false]) {
      test('a restored bookmark reads "could not save" only once settled '
          '(restore ${commits ? 'commits' : 'rolls back'})', () async {
        final prep = newPrep();
        final providers = _providers(wire: false);
        providers.feed.dispose();
        final bookmarks = BookmarkProvider(preparation: prep);
        final feed = FeedProvider(preparation: prep);
        feed.update(providers.subscriptions, providers.settings, bookmarks);
        void wire() =>
            feed.update(providers.subscriptions, providers.settings, bookmarks);
        bookmarks.addListener(wire);
        await _waitUntil(() => feed.articleStatusesLoaded);

        final restored = _item(server.url('/f.xml'), 'restored1');
        bool couldNotSave() =>
            bookmarks.isBookmarked(restored.id, feedUrl: restored.feedUrl) &&
            feed.articleStatusSettled(restored) &&
            feed.articleStatus(restored) == null;
        final falseFailures = <String>[];
        final commit = Completer<bool>();
        void watch() {
          if (!commit.isCompleted && couldNotSave()) {
            falseFailures.add('before the commit');
          }
        }

        feed.addListener(watch);
        bookmarks.addListener(watch);
        await bookmarks.restoreBookmarks([
          restored,
        ], registerAfter: commit.future);
        watch();
        // Status reads that ran meanwhile must not settle the row either.
        await feed.refreshArticleStatuses();
        watch();
        expect(falseFailures, isEmpty);

        commit.complete(commits);
        if (commits) {
          await _waitUntil(() => feed.articleStatus(restored) != null);
          expect(feed.articleStatus(restored)!.hasBookmark, isTrue);
          expect(couldNotSave(), isFalse);
        } else {
          // Nothing registers: the bookmark has no durable record, and
          // the row must say so once that is known.
          await _waitUntil(couldNotSave);
        }
        feed.removeListener(watch);
        bookmarks.removeListener(watch);
        bookmarks.removeListener(wire);
        feed.dispose();
      });
    }

    test('retrySaveArticle keeps the feed full-text preference', () async {
      // Per-feed fullTextEnabled=false with global extraction ON — the
      // retry path must not silently re-arm extraction (#41).
      await Hive.box('settings').put('autoFullText', true);
      final url = server.url('/save-pref.xml');
      await _seedSubscriptions([
        FeedSubscription(
          url: url,
          name: 'Pref',
          category: 'Test',
          fullTextEnabled: false,
        ),
      ]);
      final prep = newPrep();
      final providers = _providers(wire: false);
      providers.feed.dispose();
      final bookmarks = BookmarkProvider(preparation: prep);
      final feed = FeedProvider(preparation: prep);
      feed.update(providers.subscriptions, providers.settings, bookmarks);
      await _waitUntil(() => feed.articleStatusesLoaded);

      final item = _item(url, 'rs1');
      bookmarks.toggleBookmark(item);
      await _waitUntil(() => bookmarks.isBookmarked('rs1'));
      await feed.retrySaveArticle(item.copyWith(isBookmarked: true));

      final record = await ArticleRecordStore.forBox(
        Hive.box('feeds'),
      ).read(ArticleRef.of(item));
      expect(record, isNotNull);
      expect(
        record!.bodyState,
        MediaState.ready,
        reason:
            'fullText=false settles the RSS body — a dropped preference '
            'would leave extraction intent pending',
      );
      feed.dispose();
    });

    test('bookmark save honors the feed full-text preference', () async {
      // The SAVE path must respect the same tri-state the retry path does:
      // fullTextFor=false → the RSS body settles, no extraction armed.
      final prep = newPrep();
      final providers = _providers(wire: false);
      providers.feed.dispose();
      final bookmarks = BookmarkProvider(
        preparation: prep,
        fullTextFor: (_) => false,
      );
      final feed = FeedProvider(preparation: prep);
      feed.update(providers.subscriptions, providers.settings, bookmarks);
      bookmarks.addListener(
        () =>
            feed.update(providers.subscriptions, providers.settings, bookmarks),
      );
      await _waitUntil(() => feed.articleStatusesLoaded);

      final saved = _item(server.url('/f.xml'), 'pf1');
      bookmarks.toggleBookmark(saved);
      // The claim lands async; the status map appearing proves the record
      // committed (status derives only from durable records).
      await _waitUntil(() => feed.articleStatus(saved) != null);
      final record = await ArticleRecordStore.forBox(
        Hive.box('feeds'),
      ).read(ArticleRef.of(saved));
      expect(record!.bodyState, MediaState.ready);
      feed.dispose();
    });
  });
}

/// Holds the first feed claim until [release] completes.
class _PausingClaims extends ObservedArticleStore {
  _PausingClaims(super.box) : super.forBox();
  final claiming = Completer<void>();
  final release = Completer<void>();

  @override
  Future<ObservedClaimResult> claimFeedBatch({
    required String feedUrl,
    String observationEpoch = 'legacy-v1',
    required Iterable<FeedItem> items,
    bool allowInitialization = true,
    DateTime? observedAt,
    bool Function()? claimCheck,
    LifecycleTicket? ticket,
  }) async {
    if (!claiming.isCompleted && feedUrl.contains('added-during-reset')) {
      claiming.complete();
      await release.future;
    }
    return super.claimFeedBatch(
      feedUrl: feedUrl,
      observationEpoch: observationEpoch,
      items: items,
      allowInitialization: allowInitialization,
      observedAt: observedAt,
      claimCheck: claimCheck,
      ticket: ticket,
    );
  }
}
