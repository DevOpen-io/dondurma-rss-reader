import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/services/lifecycle_gate.dart';

/// A refresh refused by the lifecycle gate (a factory reset is between its
/// stages) must not leave the list in its loading state for the session.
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
    root = await Directory.systemTemp.createTemp('refresh-reset-');
    Hive.init(root.path);
    for (final name in ['feeds', 'settings', 'bookmarks']) {
      await Hive.openBox(name);
    }
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  test(
    'a refresh refused during a pending reset clears its loading state',
    () async {
      final gate = MemoryLifecycleGate();
      final feed = FeedProvider(gate: gate)
        ..subscriptionProvider = SubscriptionProvider();
      await gate.beginReset(cleanupStages: const ['wipe']);

      await expectLater(
        feed.refreshAll(),
        throwsA(isA<LifecycleResetPending>()),
      );

      expect(feed.isLoading, isFalse);
      expect(feed.isSyncing, isFalse);
      feed.dispose();
      await feed.idle;
    },
  );
}
