import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/utils/app_toast.dart';
import 'package:ice_cream_rss_reader/l10n/app_localizations.dart';
import 'package:ice_cream_rss_reader/providers/bookmark_provider.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/screens/settings_screen.dart';
import 'package:provider/provider.dart';

/// Phase 4 N: the cache-clear outcome the settings screen reports.
// Settings keeps an indeterminate indicator alive, so pumpAndSettle never
// returns; pump a bounded number of frames instead.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('settings_factory_reset');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tempDir.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('home_widget'),
          (_) async => true,
        );
    for (final channel in const [
      MethodChannel('dev.fluttercommunity.plus/connectivity'),
      MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
    }
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
    await Hive.openBox('feeds');
    await Hive.openBox('bookmarks');
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  });

  for (final cleared in [false, true]) {
    testWidgets(
      'clearing the cache reports ${cleared ? 'success' : 'a failure'}'
      ' as it really ended',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        tester.view.physicalSize = const Size(800, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        appToastController.dismiss();

        await tester.runAsync(() async {
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(create: (_) => SettingsProvider()),
                ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
                ChangeNotifierProvider(create: (_) => BookmarkProvider()),
                ChangeNotifierProvider<FeedProvider>(
                  create: (_) => _ClearResult(cleared),
                ),
              ],
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const Scaffold(body: SettingsScreen()),
              ),
            ),
          );
        });
        await settle(tester);
        final l10n = AppLocalizations.of(
          tester.element(find.byType(SettingsScreen)),
        );
        await tester.runAsync(() async {
          await tester.tap(find.text(l10n.clearCache).first);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await settle(tester);
        debugDefaultTargetPlatformOverride = null;

        expect(
          appToastController.current?.message,
          cleared ? l10n.cacheClearedSuccess : l10n.cacheClearFailed,
        );
        expect(
          appToastController.current?.type,
          cleared ? AppToastType.success : AppToastType.error,
        );
        appToastController.dismiss();
      },
    );
  }
}

/// The outcome under test, without touching storage.
class _ClearResult extends FeedProvider {
  _ClearResult(this.result);
  final bool result;

  @override
  Future<bool> clearCache() async => result;
}
