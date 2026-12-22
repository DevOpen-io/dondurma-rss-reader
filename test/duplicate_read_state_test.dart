import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';

const _shared = 'https://outlet.test/story';

FeedItem _item(String feed, String category, {String? link, String id = 'x'}) =>
    FeedItem(
      id: id,
      siteName: feed,
      title: 'Title $id',
      description: '',
      category: category,
      feedUrl: 'https://$feed.test/feed',
      link: link ?? 'https://$feed.test/$id',
      pubDate: DateTime.now(),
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
    root = await Directory.systemTemp.createTemp('duplicate-read-');
    Hive.init(root.path);
    for (final name in ['feeds', 'settings', 'bookmarks']) {
      await Hive.openBox(name);
    }
    await Hive.box('feeds').put(
      'cachedItemsJson',
      jsonEncode([
        _item('a', 'News', link: _shared).toJson(),
        _item('b', 'World', link: _shared).toJson(),
        _item('b', 'World', id: 'w').toJson(),
      ]),
    );
  });
  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<FeedProvider> load() async {
    final feed = FeedProvider();
    await feed.refreshAll(); // Startup only; no subscriptions, no fetch.
    return feed;
  }

  bool readIn(FeedProvider feed, String feedName) =>
      feed.isRead(_item(feedName, '', link: _shared));

  test('badges count an article carried by two feeds once', () async {
    final feed = await load();
    expect(feed.unreadCount(), 2, reason: 'the shared story and w');
    expect(feed.unreadCount(category: 'News'), 1);
    expect(feed.unreadCount(category: 'World'), 2);
    feed.dispose();
  });

  test('opening the shown copy reads the copy the view hides; unread '
      'brings both back', () async {
    final feed = await load();
    final shown = feed.filteredItems.firstWhere((i) => i.link == _shared);

    await feed.markAsRead(shown);
    expect(readIn(feed, 'a'), isTrue);
    expect(readIn(feed, 'b'), isTrue);
    expect(feed.unreadCount(), 1);
    feed.applySheetFilter(readFilter: 'unread', categories: {});
    expect([for (final i in feed.filteredItems) i.id], ['w']);

    feed.applySheetFilter(readFilter: 'all', categories: {});
    await feed.toggleReadStatus(
      feed.filteredItems.firstWhere((i) => i.link == _shared),
    );
    expect(readIn(feed, 'a'), isFalse);
    expect(readIn(feed, 'b'), isFalse);
    feed.dispose();
  });

  test('read inside one folder, the other folder keeps its copy; the All '
      'row stays the first copy and reads unread while a copy is', () async {
    final feed = await load();
    feed.selectCategory('News');
    await feed.markAsRead(feed.filteredItems.single);
    expect(readIn(feed, 'a'), isTrue);
    expect(readIn(feed, 'b'), isFalse);
    expect(feed.unreadCount(category: 'World'), 2);

    feed.selectCategory(null);
    final row = feed.filteredItems.firstWhere((i) => i.link == _shared);
    expect(row.feedUrl, 'https://a.test/feed', reason: 'the row never swaps');
    expect(row.isRead, isFalse, reason: 'the World copy is unread');
    expect(feed.unreadCount(), 2);

    // Opening the row now reads the World copy too; the row stays put.
    await feed.markAsRead(row);
    final after = feed.filteredItems.firstWhere((i) => i.link == _shared);
    expect(after.feedUrl, row.feedUrl);
    expect(after.isRead, isTrue);
    expect(readIn(feed, 'b'), isTrue);
    feed.dispose();
  });

  test('an article opened from outside the view changes only itself', () async {
    final feed = await load();
    feed.selectCategory('World'); // Home shows World; Bookmarks opens News.
    await feed.markAsRead(_item('a', 'News', link: _shared));
    expect(readIn(feed, 'a'), isTrue);
    expect(readIn(feed, 'b'), isFalse);
    expect(feed.unreadCount(category: 'World'), 2);
    feed.dispose();
  });

  // The list opens at its head when this changes (#80), so filtering, which
  // moves the folder into the sheet's categories, must not change it.
  test('the list scope follows folders and feeds, not filters', () async {
    final feed = await load();
    final all = feed.listScope;
    feed.selectCategory('News');
    final news = feed.listScope;
    expect(news, isNot(all));
    feed.selectCategory('News');
    expect(feed.listScope, news, reason: 'the folder already shown');
    feed.applySheetFilter(readFilter: 'all', categories: {'News'});
    feed.setSearchQuery('x');
    expect(feed.listScope, news);
    feed.selectFeed('https://a.test/feed');
    expect(feed.listScope, isNot(news));
    feed.dispose();
  });

  test('a feed carrying one link twice counts it once', () async {
    await Hive.box('feeds').put(
      'cachedItemsJson',
      jsonEncode([
        _item('a', 'News', link: _shared).toJson(),
        _item('a', 'News', link: _shared, id: 'x2').toJson(),
      ]),
    );
    final feed = await load();
    expect(feed.filteredItems, hasLength(1));
    expect(feed.unreadCount(feedUrl: 'https://a.test/feed'), 1);
    feed.dispose();
  });

  test('a Google News story syndicated twice is one row; reading it reads '
      'the hidden copy', () async {
    const feedUrl = 'https://news.google.com/rss/search?q=bitcoin';
    final at = DateTime.utc(2026, 11, 16, 1, 51);
    FeedItem copy(String id, String publisher, DateTime date) => FeedItem(
      id: id,
      siteName: '"bitcoin" - Google News',
      title: 'Galaxy Digital Says Buy Bitcoin - $publisher',
      description: '',
      category: 'News',
      feedUrl: feedUrl,
      link: 'https://news.google.com/rss/articles/$id?oc=5',
      pubDate: date,
    );
    await Hive.box('feeds').put(
      'cachedItemsJson',
      jsonEncode([
        copy('CBMi1', 'Yahoo Finance', at).toJson(),
        copy(
          'CBMi2',
          'The Motley Fool',
          at.subtract(const Duration(minutes: 40)),
        ).toJson(),
      ]),
    );
    final feed = await load();
    expect(feed.filteredItems, hasLength(1));
    expect(feed.unreadCount(), 1);

    await feed.markAsRead(feed.filteredItems.single);
    expect(feed.unreadCount(), 0);
    feed.applySheetFilter(readFilter: 'unread', categories: {});
    expect(feed.filteredItems, isEmpty);
    feed.dispose();
  });

  test('a bookmark row toggles what it shows, its own copy', () async {
    final feed = await load();
    feed.selectCategory('News');
    await feed.markAsRead(feed.filteredItems.single); // a read, b unread.
    feed.selectCategory(null);

    // The bookmarks list shows copy a as read and offers "mark unread".
    final bookmarkRow = _item(
      'a',
      'News',
      link: _shared,
    ).copyWith(isRead: true);
    await feed.toggleReadStatus(bookmarkRow);

    expect(readIn(feed, 'a'), isFalse);
    feed.dispose();
  });
}
