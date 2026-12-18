import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/models/feed_subscription.dart';
import 'package:ice_cream_rss_reader/providers/bookmark_provider.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/services/bounded_regex_matcher.dart';
import 'package:ice_cream_rss_reader/services/feed_service.dart';

const _feed = 'https://a.test/feed';

FeedItem _item(String id, String title) => FeedItem(
  id: id,
  siteName: 'A',
  title: title,
  description: '',
  feedUrl: _feed,
  link: 'https://a.test/$id',
  pubDate: DateTime.now(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    for (final channel in const [
      MethodChannel('dev.fluttercommunity.plus/connectivity'),
      MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      // Refresh ends by updating the home-screen widgets.
      MethodChannel('home_widget'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
    }
    root = await Directory.systemTemp.createTemp('read-rules-');
    Hive.init(root.path);
    for (final name in ['feeds', 'settings', 'bookmarks']) {
      await Hive.openBox(name);
    }
    await Hive.box('feeds').put(
      'subscriptions',
      jsonEncode([
        FeedSubscription(url: _feed, name: 'A', category: 'News').toJson(),
      ]),
    );
    await Hive.box('feeds').put(
      'cachedItemsJson',
      jsonEncode([
        _item('ad', '[AD] Buy this').toJson(),
        _item('flutter', 'Flutter 4 released').toJson(),
        _item('weather', 'Weather today').toJson(),
      ]),
    );
  });
  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  test('mark-read rules mark matching articles; changing them applies at '
      'once; "only show" narrows the feed', () async {
    final settings = SettingsProvider();
    await settings.setGlobalReadKeywords([r'/^\[ad\]/']);
    final subs = SubscriptionProvider();
    final bookmarks = BookmarkProvider();
    final feed = FeedProvider(
      // Every refresh fails offline-free: cached articles stay.
      feedService: FeedService(
        client: MockClient((_) async => http.Response('', 404)),
      ),
    );
    feed.update(subs, settings, bookmarks);
    await feed.refreshAll();
    bool read(String id) => feed.isRead(_item(id, ''));

    expect(read('ad'), isTrue);
    expect(read('flutter'), isFalse);
    expect(read('weather'), isFalse);

    await settings.setGlobalReadKeywords([r'/^\[ad\]/', 'weather']);
    feed.update(subs, settings, bookmarks);
    expect(read('weather'), isTrue, reason: 'applied without a refresh');

    // Set back to unread by hand: no rule reads it again, not on the next
    // pass and not after a restart.
    await feed.toggleReadStatus(_item('ad', '').copyWith(isRead: true));
    expect(read('ad'), isFalse);
    await feed.refreshAll();
    expect(read('ad'), isFalse);

    await subs.editSubscription(_feed, _feed, 'A', onlyKeywords: ['flutter']);
    feed.update(subs, settings, bookmarks);
    expect([for (final i in feed.filteredItems) i.id], ['flutter']);
    // Badges count what the lists show: the unread ad is hidden now.
    expect(feed.unreadCount(), 1);
    expect(feed.unreadCount(feedUrl: _feed), 1);

    await settings.setGlobalExcludedKeywords(['flutter']);
    feed.update(subs, settings, bookmarks);
    expect(feed.unreadCount(), 0, reason: 'hide rules count too');

    // Rule-driven marks and the cache saves of both refreshes are queued
    // writes: they must land before tearDown deletes the boxes.
    await feed.flushReadStates();
    feed.dispose();
    await feed.idle;
  });

  test('budgeted rules hide and mark read once their verdicts land', () async {
    final matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher();
    addTearDown(matcher.dispose);
    final settings = SettingsProvider();
    // Both run on the worker: a repeated alternation group.
    await settings.setGlobalReadKeywords(['/(weather|forecast)+/']);
    await settings.setGlobalExcludedKeywords([r'/(\[ad\]\s?)+/']);
    final subs = SubscriptionProvider();
    final bookmarks = BookmarkProvider();
    final feed = FeedProvider(
      feedService: FeedService(
        client: MockClient((_) async => http.Response('', 404)),
      ),
    );
    feed.update(subs, settings, bookmarks);
    await feed.refreshAll();
    bool read(String id) => feed.isRead(_item(id, ''));
    List<String> shown() => [for (final i in feed.filteredItems) i.id];

    // The pending state (nothing hidden yet) is covered in
    // bounded_regex_matcher_test; here verdicts may land during refresh.
    await matcher.idle();
    await Future<void>.delayed(Duration.zero); // the batched notification

    expect(shown(), isNot(contains('ad')));
    expect(shown(), containsAll(['flutter', 'weather']));
    expect(read('weather'), isTrue);
    expect(read('flutter'), isFalse);
    // Badges count what the list shows: the hidden ad is not counted.
    expect(feed.unreadCount(), 1);

    // A new budgeted rule: the badge is computed in the same tick, while
    // its verdicts are still pending (the ad counts), and must follow the
    // verdicts once they land.
    await settings.setGlobalExcludedKeywords([r'/(\[ad\]\s?)+buy/']);
    feed.update(subs, settings, bookmarks);
    expect(feed.unreadCount(), 2, reason: 'pending verdict reads as no match');
    await matcher.idle();
    await Future<void>.delayed(Duration.zero);
    expect(feed.unreadCount(), 1);
    // The verdict applied a mark-read rule: its batched write must land
    // before tearDown deletes the boxes.
    await feed.flushReadStates();
    feed.dispose();
    await feed.idle;
  });
}
