import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:flex_color_scheme/flex_color_scheme.dart' show FlexScheme;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:adblocker_webview/adblocker_webview.dart';
import 'package:workmanager/workmanager.dart';
import 'package:home_widget/home_widget.dart' hide callbackDispatcher;
import 'l10n/app_localizations.dart';
import 'l10n/supported_languages.dart';
import 'providers/feed_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/subscription_provider.dart';
import 'providers/bookmark_provider.dart';
import 'theme/app_fonts.dart';
import 'theme/app_theme.dart';
import 'package:flutter/gestures.dart';
import 'router/app_router.dart';
import 'services/app_icon_service.dart';
import 'services/app_lifecycle_gate.dart';
import 'services/article_preparation_service.dart';
import 'services/article_record_store.dart';
import 'services/background_fetch_service.dart';
import 'services/desktop_window_service.dart';
import 'services/feed_backoff.dart';
import 'services/feed_cache_policy.dart';
import 'services/notification_service.dart';
import 'services/restore_journal.dart';
import 'screens/restore_recovery_screen.dart';
import 'services/shared_links.dart';
import 'services/widget_update_service.dart';
import 'models/feed_item.dart';
import 'utils/app_toast.dart';
import 'services/storage_owner.dart';
import 'utils/host_pacer.dart';
import 'utils/platform_caps.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

/// Custom scroll behavior that uses iOS-style bouncing physics on all
/// platforms and enables mouse/trackpad drag for desktop.
class PremiumScrollBehavior extends MaterialScrollBehavior {
  const PremiumScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
  };
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  if (PlatformCaps.isDesktop) {
    // One process per storage: a second instance exits before it opens it.
    await claimAppStorageOrExit();
    await windowManager.ensureInitialized();
  }
  if (PlatformCaps.supportsHomeWidget) {
    WidgetUpdateService.initialize();
  }
  // One Hive writer per process: a background task that holds the boxes
  // finishes first, later ones hand their pass to this isolate.
  if (!kIsWeb) await StorageOwner.claimForUi();
  await Hive.initFlutter();
  await Hive.openBox('settings');
  await Hive.openBox('feeds');
  await Hive.openBox('bookmarks');
  // Before any box is read: an interrupted factory reset finishes first,
  // and a restore cut short by process death is rolled back.
  await installAppLifecycleGate();
  // An interrupted restore is rolled back before anything reads or writes
  // the boxes. When that cannot be done (Phase 4 B.1) the app does not
  // start writable: a later rollback would erase whatever it wrote. A
  // minimal recovery screen offers a retry instead.
  startAppAfterRecovery = _startApp;
  final recovery = await RestoreJournal.recover();
  if (recovery.blocksStartup) {
    showRestoreRecovery(recovery);
    return;
  }
  await _startApp();
}

var _servicesStarted = false;

/// Everything after a resolved restore record: one-time services, then the
/// app. Called again (app only) after an in-app recovery.
Future<void> _startApp() async {
  if (_servicesStarted) {
    _runMainApp();
    return;
  }
  _servicesStarted = true;
  await _migrateHiveBoxes();
  await NotificationService.instance.init();

  NotificationService.instance.onArticleTapped.listen((payload) {
    try {
      final json = jsonDecode(payload) as Map<String, dynamic>;
      final item = FeedItem.fromJson(json);
      appRouter.push(
        '/article',
        extra: {
          'items': [item],
          'initialIndex': 0,
        },
      );
    } catch (e) {
      debugPrint('Failed to navigate from notification tap: $e');
    }
  });

  // Links shared from other apps (Android share sheet) → "Add feed".
  if (PlatformCaps.isAndroid) unawaited(SharedLinks.listen());

  await _initBackgroundFetch();

  if (PlatformCaps.isDesktop) {
    final windowService = DesktopWindowService.instance;
    await windowService.queryDisplays();
    await windowService.init(box: Hive.box('settings'));
  }

  // Ağır işleri arka plana fırlatıyoruz
  _initHeavyServicesInBackground();

  _runMainApp();

  if (PlatformCaps.supportsHomeWidget) unawaited(_listenForWidgetTaps());
}

/// Home screen widget tap → open the tapped article inside the app. Listens
/// once the app is on screen: a route pushed earlier is lost. A tap during
/// startup waits in the activity's intent (AppActivity.onNewIntent).
Future<void> _listenForWidgetTaps() async {
  await WidgetsBinding.instance.endOfFrame;
  HomeWidget.widgetClicked.listen(_openArticleFromWidget);
  _openArticleFromWidget(await HomeWidget.initiallyLaunchedFromHomeWidget());
}

void _runMainApp() {
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) {
            final settings = SettingsProvider();
            // Hive and the launcher icon agree before Settings shows it;
            // macOS puts the Dock icon back.
            unawaited(settings.syncAppIcon(AppIconService.instance));
            return settings;
          },
        ),
        ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
        Provider<HostPacer>(create: (_) => HostPacer()),
        Provider<FeedBackoff>(create: (_) => FeedBackoff()),
        Provider<ArticlePreparationService>(
          create: (ctx) => ArticlePreparationService(
            recordStore: ArticleRecordStore.of(Hive.box('feeds')),
            hostPacer: ctx.read<HostPacer>(),
            backoff: ctx.read<FeedBackoff>(),
          ),
          dispose: (_, service) => service.dispose(),
        ),
        ChangeNotifierProvider(
          create: (ctx) => BookmarkProvider(
            preparation: ctx.read<ArticlePreparationService>(),
            // Evaluated at save time — the same per-feed tri-state +
            // global fallback the membership pass uses (#41 consistency).
            fullTextFor: (feedUrl) => ctx
                .read<SubscriptionProvider>()
                .effectiveFullText(
                  feedUrl,
                  autoFullText: ctx.read<SettingsProvider>().autoFullText,
                ),
          ),
        ),
        ChangeNotifierProxyProvider3<
          SubscriptionProvider,
          SettingsProvider,
          BookmarkProvider,
          FeedProvider
        >(
          create: (ctx) => FeedProvider(
            preparation: ctx.read<ArticlePreparationService>(),
            hostPacer: ctx.read<HostPacer>(),
            backoff: ctx.read<FeedBackoff>(),
          ),
          // `create` runs first, so update always receives the instance.
          update: (ctx, subscription, settings, bookmark, feed) =>
              feed!..update(subscription, settings, bookmark),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

/// Initializes WorkManager and schedules the periodic background fetch when
/// background sync is enabled. Unlike the previous foreground service, this
/// shows NO persistent notification while it runs.
///
/// Mobile only — `workmanager` has no Windows/Linux implementation and its
/// macOS path is unverified. Desktop refresh runs through FeedProvider's
/// in-process timer while the app is open.
Future<void> _initBackgroundFetch() async {
  if (!PlatformCaps.supportsBackgroundScheduler) return;
  await Workmanager().initialize(callbackDispatcher);

  final bool syncEnabled = Hive.box(
    'settings',
  ).get('syncBackground', defaultValue: true);
  if (syncEnabled) {
    await registerBgFetch();
  } else {
    await Workmanager().cancelByUniqueName('rss_bg_fetch');
  }
}

void _initHeavyServicesInBackground() {
  if (PlatformCaps.usesNotificationPermissionPrompt) {
    NotificationService.instance.requestPermission().catchError((e) {
      debugPrint('Notification permission error: $e');
      return false;
    });
  }

  if (!PlatformCaps.supportsAdBlockWebView) return;
  AdBlockerWebviewController.instance
      .initialize(
        FilterConfig(filterTypes: [FilterType.easyList, FilterType.adGuard]),
      )
      .then((_) {
        debugPrint('🚀 AdBlocker initialized successfully in background.');
      })
      .catchError((e) {
        debugPrint('❌ AdBlocker initialization failed: $e');
      });
}

/// One-time migration: move feed and bookmark keys from the legacy
/// 'settings' box into their dedicated boxes.
Future<void> _migrateHiveBoxes() async {
  final settingsBox = Hive.box('settings');
  final feedsBox = Hive.box('feeds');
  final bookmarksBox = Hive.box('bookmarks');

  // Skip if migration already happened
  if (settingsBox.get('_boxesMigrated', defaultValue: false) == true) return;

  // Keys that belong in the 'feeds' box
  const feedKeys = [
    'subscriptions',
    'custom_categories',
    'cachedItemsJson',
    'readItemIds',
  ];

  // Keys that belong in the 'bookmarks' box
  const bookmarkKeys = ['bookmarkedItemsJson', 'bookmarkedItemIds'];

  for (final key in feedKeys) {
    final value = settingsBox.get(key);
    if (value != null) {
      await feedsBox.put(key, value);
      await settingsBox.delete(key);
    }
  }

  for (final key in bookmarkKeys) {
    final value = settingsBox.get(key);
    if (value != null) {
      await bookmarksBox.put(key, value);
      await settingsBox.delete(key);
    }
  }

  await settingsBox.put('_boxesMigrated', true);
}

/// Opens the article referenced by a home-widget launch [uri]
/// (`homewidget://article?id=<id>`) by looking the item up in the local cache.
void _openArticleFromWidget(Uri? uri) {
  final id = uri?.queryParameters['id'];
  if (id == null || id.isEmpty) return;
  final item = _findCachedItemById(id);
  if (item == null) return;
  appRouter.push(
    '/article',
    extra: {
      'items': [item],
      'initialIndex': 0,
    },
  );
}

/// Searches the feed and bookmark caches for an item with [id].
FeedItem? _findCachedItemById(String id) {
  final sources = [
    readListSnapshot(Hive.box('feeds')),
    Hive.box('bookmarks').get('bookmarkedItemsJson') as String?,
  ];
  for (final raw in sources) {
    if (raw == null) continue;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      for (final entry in list) {
        final map = entry as Map<String, dynamic>;
        if (map['id'] == id) return FeedItem.fromJson(map);
      }
    } catch (e) {
      debugPrint('Widget article lookup failed: $e');
    }
  }
  return null;
}

/// Root widget that wires theme, locale, and router configuration.
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A WorkManager pass while the app lives runs here, on this isolate's
    // boxes, as an automatic refresh (notifications included).
    final feed = context.read<FeedProvider>();
    StorageOwner.onBackgroundTick = feed.refreshAll;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Desktop window close: write batched read marks before the process
  /// ends — a close may not pass through a paused lifecycle state.
  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await context.read<FeedProvider>().flushReadStates();
    return AppExitResponse.exit;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final feed = context.read<FeedProvider>();
    if (state == AppLifecycleState.detached && !kIsWeb) {
      // Batched read marks first, while this isolate still owns the boxes
      // (TH-025); the flush in the branch below then finds nothing left.
      unawaited(StorageOwner.releaseUiAfter(feed.flushReadStates));
    }
    if (state == AppLifecycleState.resumed) {
      // Announce again: a detached that did not end the isolate must not
      // leave background tasks writing beside it.
      if (!kIsWeb) unawaited(StorageOwner.claimForUi(maxWait: Duration.zero));
      // Back in the foreground (launcher or notification tap): restart the
      // auto-refresh timer and pull fresh feeds so the user sees current news
      // instead of the stale cache. The refresh is throttled in the provider.
      feed.resumeAutoRefresh();
      feed.maybeRefreshOnResume();
    } else {
      // Leaving the foreground: write batched read marks before the OS may
      // end the process.
      unawaited(feed.flushReadStates());
      if (state == AppLifecycleState.paused) {
        // Stop the foreground polling loop so it doesn't drain battery/data
        // while away — WorkManager handles background fetching.
        feed.pauseAutoRefresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Watch only the settings MaterialApp actually uses, so unrelated
    // settings changes (search history, quiet hours…) don't rebuild the app
    // root and re-run theme construction.
    final flexScheme = context.select<SettingsProvider, FlexScheme>(
      (s) => s.flexScheme,
    );
    final themeMode = context.select<SettingsProvider, ThemeMode>(
      (s) => s.themeMode,
    );
    final locale = context.select<SettingsProvider, Locale>((s) => s.locale);
    final appFont = context.select<SettingsProvider, AppFont>(
      (s) => s.appFont,
    );

    return MaterialApp.router(
      onGenerateTitle: (ctx) => AppLocalizations.of(ctx).appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppThemeBuilder.light(flexScheme, appFont),
      darkTheme: AppThemeBuilder.dark(flexScheme, appFont),
      themeMode: themeMode,
      scrollBehavior: const PremiumScrollBehavior(),
      locale: locale,
      supportedLocales: supportedAppLanguages
          .map((l) => l.locale)
          .toList(growable: false),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      routerConfig: appRouter,
      builder: (context, child) => AppToastHost(
        // skeletonizer still reads the legacy Material theme.
        // ignore: deprecated_member_use
        child: MaterialUiCompatibilityBridge(
          child: _LifecycleProtectionNotice(
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// Says once per launch, when the lifecycle gate could not open, why
/// refreshing and offline saving are paused (they fail closed until it
/// opens).
class _LifecycleProtectionNotice extends StatefulWidget {
  const _LifecycleProtectionNotice({required this.child});
  final Widget child;

  @override
  State<_LifecycleProtectionNotice> createState() =>
      _LifecycleProtectionNoticeState();
}

class _LifecycleProtectionNoticeState
    extends State<_LifecycleProtectionNotice> {
  @override
  void initState() {
    super.initState();
    if (!lifecycleProtectionUnavailable) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showAppToast(
        AppLocalizations.of(context).lifecycleProtectionUnavailable,
        type: AppToastType.error,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
