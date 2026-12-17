import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:provider/provider.dart';

import 'package:ice_cream_rss_reader/l10n/app_localizations.dart';
import 'package:ice_cream_rss_reader/providers/bookmark_provider.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/screens/home_screen.dart';

/// Android's predictive back sends the back gesture to the app only while
/// the framework says it handles back; otherwise the system closes the app.
/// An open drawer must claim back, and back must close it — on device the
/// app quit with the drawer open (usability test, 2026-11-16).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  final handlesBack = <bool>[];
  var systemPops = 0;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('home_back');
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
    await Hive.openBox('feeds');
    await Hive.openBox('bookmarks');
    final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (call) async => call.method == 'check' ? <String>['wifi'] : null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        handlesBack.add(call.arguments as bool);
      }
      if (call.method == 'SystemNavigator.pop') systemPops++;
      return null;
    });
  });

  tearDownAll(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Widget wrapHome() => MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
      ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
      ChangeNotifierProvider(create: (_) => BookmarkProvider()),
      ChangeNotifierProxyProvider3<
        SubscriptionProvider,
        SettingsProvider,
        BookmarkProvider,
        FeedProvider
      >(
        create: (_) => FeedProvider(),
        update: (_, sub, settings, bm, feed) =>
            (feed ?? FeedProvider())..update(sub, settings, bm),
      ),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const HomeScreen(),
    ),
  );

  testWidgets('an open drawer claims back, and back closes it', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(wrapHome());
    await tester.pumpAndSettle();
    handlesBack.clear();

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(handlesBack, isNotEmpty);
    expect(handlesBack.last, isTrue, reason: 'system would close the app');

    // The back gesture the framework now receives closes the drawer only.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    // With the drawer closed the home screen leaves back to the system.
    expect(handlesBack.last, isFalse);
  });

  testWidgets('closing the drawer by tapping outside hands back over', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(wrapHome());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(handlesBack.last, isTrue);

    await tester.tapAt(const Offset(780, 300)); // The scrim.
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(handlesBack.last, isFalse);
  });

  // A title that returns while its fade-out still runs put two children
  // with one key into the switcher (red error screen, 2026-11-16).
  testWidgets('opening and closing search quickly never breaks the title', (
    tester,
  ) async {
    await tester.pumpWidget(wrapHome());
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('Open search'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byTooltip('Close search'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('My Feeds'), findsOneWidget);
  });

  // D-5: back with search open left the app (device acceptance, 2026-12-17).
  // The keyboard takes the first back itself (Android IME); the app's back
  // closes search, and only the next back leaves the app.
  testWidgets('open search claims back, and back closes it (D-5)', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(wrapHome());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open search'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('searchField')), findsOneWidget);
    expect(handlesBack.last, isTrue, reason: 'system would close the app');

    await tester.enterText(find.byKey(const ValueKey('searchField')), 'abc');
    await tester.pumpAndSettle();
    final feeds = Provider.of<FeedProvider>(
      tester.element(find.byType(HomeScreen)),
      listen: false,
    );
    expect(feeds.searchQuery, 'abc');

    final pops = systemPops;
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('searchField')), findsNothing);
    expect(find.text('My Feeds'), findsOneWidget);
    expect(feeds.searchQuery, isEmpty, reason: 'results are left');
    expect(systemPops, pops, reason: 'the app stays');
    expect(handlesBack.last, isFalse);

    // The next back is the system's: the app leaves as before.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(systemPops, pops + 1);
  });

  testWidgets('back closes the drawer before search (D-5)', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(wrapHome());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(find.byKey(const ValueKey('searchField')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('searchField')), findsNothing);
    expect(handlesBack.last, isFalse);
  });

  testWidgets('search opened and closed by back again and again (D-5)', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(wrapHome());
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('Open search'));
      await tester.pumpAndSettle();
      expect(handlesBack.last, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('searchField')), findsNothing);
      expect(handlesBack.last, isFalse);
    }
  });

  testWidgets('on another tab back stays the system\'s, as before (D-5)', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(wrapHome());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bookmarks').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('searchField')), findsNothing);
    expect(handlesBack.last, isFalse);
  });
}
