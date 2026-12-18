// Child process for restore_transaction_test: runs a whole-app restore on
// the boxes in $RESTORE_KILL_ROOT and kills its own process with SIGKILL at
// the step named by $RESTORE_KILL_AT, leaving storage exactly as process
// death would. Not a *_test.dart file: it only runs when spawned.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/models/feed_subscription.dart';
import 'package:ice_cream_rss_reader/providers/bookmark_provider.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/services/app_backup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('restore, killed mid-way', () async {
    for (final channel in const [
      MethodChannel('dev.fluttercommunity.plus/connectivity'),
      MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      MethodChannel('home_widget'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
    }
    final root = Platform.environment['RESTORE_KILL_ROOT']!;
    final killAt = Platform.environment['RESTORE_KILL_AT']!;
    Hive.init(root);
    for (final name in ['feeds', 'settings', 'bookmarks']) {
      await Hive.openBox(name);
    }
    final feed = FeedProvider();
    await feed.refreshAll();
    debugRestoreStepHook = (step) async {
      if (step.name == killAt) Process.killPid(pid, ProcessSignal.sigkill);
    };
    await restoreAppBackup(
      jsonEncode({
        'format': AppBackup.format,
        'version': AppBackup.version,
        'settings': {'fontSize': 'xl'},
        'subscriptions': [
          FeedSubscription(
            url: 'https://b.test/feed',
            name: 'B',
            category: 'Science',
          ).toJson(),
        ],
        'bookmarks': [
          FeedItem(
            id: 'g1',
            siteName: 'S',
            title: 'T',
            description: '',
            link: 'https://site.test/g1',
            feedUrl: 'https://b.test/feed',
          ).toJson(),
        ],
      }),
      settings: SettingsProvider(),
      subscriptions: SubscriptionProvider(),
      bookmarks: BookmarkProvider(),
      feed: feed,
    );
    fail('the process should have been killed at $killAt');
  });
}
