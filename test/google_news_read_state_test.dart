import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/providers/bookmark_provider.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/services/read_state.dart';

const _search = 'https://news.google.com/rss/search?q=site:anandtech.com';
const _other = 'https://news.google.com/rss/search?q=zen';
final _day = DateTime.utc(2026, 11, 16, 9);

/// Google News replaces a story's article id over time: the feed of issue
/// #75 served one forum thread under four ids a month later, none of them
/// the one cached before.
FeedItem _story(
  String id, {
  String title = 'RDNA 5 speculation - AnandTech Forums',
  String feedUrl = _search,
  DateTime? date,
}) => FeedItem(
  id: id,
  siteName: 'Google News',
  title: title,
  description: '',
  category: 'News',
  feedUrl: feedUrl,
  link: 'https://news.google.com/rss/articles/$id?oc=5',
  pubDate: date ?? _day,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    for (final channel in const [
      MethodChannel('dev.fluttercommunity.plus/connectivity'),
      MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
    }
    root = await Directory.systemTemp.createTemp('google-news-read-');
    Hive.init(root.path);
    for (final name in ['feeds', 'settings', 'bookmarks']) {
      await Hive.openBox(name);
    }
  });
  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  /// The app started with [items] in the list, as left by a refresh.
  Future<FeedProvider> start(List<FeedItem> items) async {
    await Hive.box(
      'feeds',
    ).put('cachedItemsJson', jsonEncode([for (final i in items) i.toJson()]));
    final feed = FeedProvider();
    await feed.refreshAll(); // Startup only; no subscriptions, no fetch.
    return feed;
  }

  Future<void> close(FeedProvider feed) async {
    await feed.flushReadStates();
    feed.dispose();
    await feed.idle; // Its cache writes land before the boxes close.
  }

  test('a read story served under a new id stays read (#75)', () async {
    var feed = await start([_story('CBMi1')]);
    await feed.markAsRead(feed.filteredItems.single);
    await close(feed);

    // The old id is gone, then the story is back under two others.
    feed = await start([_story('other', title: 'Something else - X')]);
    await close(feed);
    feed = await start([_story('CBMi2'), _story('CBMi3')]);
    expect(feed.unreadCount(), 0);
    expect(feed.filteredItems.single.isRead, isTrue);
    await close(feed);
  });

  test('a new copy next to the read one does not turn the row unread '
      '(#75)', () async {
    var feed = await start([_story('CBMi1')]);
    await feed.markAsRead(feed.filteredItems.single);
    await close(feed);

    feed = await start([_story('CBMi2'), _story('CBMi1')]);
    expect(feed.unreadCount(feedUrl: _search), 0);
    expect(feed.filteredItems.single.isRead, isTrue);
    await close(feed);
  });

  test('a story read before stories were marked stays read under a new id, '
      'and is taken over only once', () async {
    await Hive.box('feeds').put('readItemRefs', {
      'version': 1,
      'refs': [ReadState.keyOf(_search, 'CBMi1')],
      'pendingLegacy': <String>[],
    });
    var feed = await start([_story('CBMi1'), _story('b', title: 'B - X')]);
    expect(feed.unreadCount(), 1);
    await close(feed);
    feed = await start([_story('CBMi2'), _story('b', title: 'B - X')]);
    expect(feed.unreadCount(), 1);
    expect(feed.isRead(_story('CBMi2')), isTrue);

    // Unread by hand while a copy the view does not hold keeps its mark:
    // the next start does not read the story again.
    await feed.toggleReadStatus(_story('CBMi2').copyWith(isRead: true));
    await close(feed);
    feed = await start([_story('CBMi1'), _story('CBMi3')]);
    expect(feed.isRead(_story('CBMi3')), isFalse);
    await close(feed);
  });

  test('marks of a feed missing from the first list are taken over when it '
      'lands', () async {
    await Hive.box('feeds').put('readItemRefs', {
      'version': 1,
      'refs': [ReadState.keyOf(_search, 'CBMi1')],
      'pendingLegacy': <String>[],
    });
    // The first pass after the update has only another feed so far.
    await close(await start([_story('o1', feedUrl: _other)]));
    await close(await start([_story('CBMi1')]));
    final feed = await start([_story('CBMi2')]);
    expect(feed.isRead(_story('CBMi2')), isTrue);
    await close(feed);
  });

  test('an article set back to unread before the update is not read by a '
      'rule that read its new copy', () async {
    // Exempted by its id only, as earlier versions stored it.
    await Hive.box('feeds').put('readRuleExemptions', [
      [_search, 'CBMi1'],
    ]);
    final settings = SettingsProvider();
    await settings.setGlobalReadKeywords(['speculation']);
    var feed = await start([_story('CBMi2')]);
    feed.update(SubscriptionProvider(), settings, BookmarkProvider());
    expect(feed.isRead(_story('CBMi2')), isTrue, reason: 'the rule');
    await close(feed);

    feed = await start([_story('CBMi1'), _story('CBMi2')]);
    expect(feed.isRead(_story('CBMi1')), isFalse);
    // Read by hand it is read, and so is the story's next id.
    await feed.markAsRead(_story('CBMi1'));
    await close(feed);
    feed = await start([_story('CBMi1'), _story('CBMi3')]);
    expect(feed.isRead(_story('CBMi1')), isTrue);
    expect(feed.isRead(_story('CBMi3')), isTrue);
    await close(feed);
  });

  test('marking the story unread again holds for its next id', () async {
    var feed = await start([_story('CBMi1')]);
    await feed.markAsRead(feed.filteredItems.single);
    await feed.toggleReadStatus(feed.filteredItems.single);
    expect(feed.unreadCount(), 1);
    await close(feed);

    feed = await start([_story('CBMi2')]);
    expect(feed.unreadCount(), 1);
    await close(feed);
  });

  test('a "mark read" rule leaves a story set back to unread alone, under '
      'its next id too', () async {
    final settings = SettingsProvider();
    await settings.setGlobalReadKeywords(['speculation']);
    final subs = SubscriptionProvider();
    final bookmarks = BookmarkProvider();
    var feed = await start([_story('CBMi1')]);
    feed.update(subs, settings, bookmarks);
    expect(feed.isRead(_story('CBMi1')), isTrue, reason: 'the rule');
    await feed.toggleReadStatus(_story('CBMi1').copyWith(isRead: true));
    expect(feed.isRead(_story('CBMi1')), isFalse);
    await close(feed);

    feed = await start([_story('CBMi2'), _story('CBMi3', feedUrl: _other)]);
    feed.update(subs, settings, bookmarks);
    expect(feed.isRead(_story('CBMi2')), isFalse);
    expect(feed.isRead(_story('CBMi3', feedUrl: _other)), isTrue);
    await close(feed);
  });

  test('another day, another feed and another site stay unread', () async {
    var feed = await start([_story('CBMi1')]);
    await feed.markAsRead(feed.filteredItems.single);
    await close(feed);

    feed = await start([
      _story('CBMi2', date: _day.add(const Duration(days: 3))),
      _story('CBMi3', feedUrl: _other),
      _story('p1').copyWith(
        link: 'https://blog.test/p1',
        feedUrl: 'https://blog.test/feed',
      ),
    ]);
    for (final item in feed.items) {
      expect(feed.isRead(item), isFalse, reason: '${item.feedUrl} ${item.id}');
    }
    await close(feed);
  });

  test('pruning keeps the marks of a story still in the list', () {
    final state = ReadState.migrate(legacyIds: const [], stored: null)
      ..mark(_story('CBMi1'), read: true)
      ..mark(_story('gone', title: 'Gone - X'), read: true);
    state.prune(live: [_story('CBMi2')], cap: 1);
    state.bindStories([_story('CBMi2'), _story('gone', title: 'Gone - X')]);
    expect(state.isRead(_story('CBMi2')), isTrue);
    expect(state.isRead(_story('gone', title: 'Gone - X')), isFalse);
  });
}
