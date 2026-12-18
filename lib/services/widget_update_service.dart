import 'dart:convert';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';
import 'package:home_widget/home_widget.dart';

import '../l10n/app_localizations.dart';
import '../l10n/supported_languages.dart';
import '../models/feed_item.dart';
import '../utils/platform_caps.dart';

/// Saves app data into HomeWidget shared storage so Android/iOS home screen
/// widgets can read and display the latest state.
///
/// `home_widget` has no desktop implementation — all entry points no-op
/// there so callers never need their own platform check.
class WidgetUpdateService {
  static const _appGroupId = 'group.io.devopen.dondurma';
  static bool _initialized = false;

  static void initialize() {
    if (!PlatformCaps.supportsHomeWidget) return;
    HomeWidget.setAppGroupId(_appGroupId);
    _initialized = true;
  }

  /// Updates the feed-based widgets (Latest, Category).
  /// The Kotlin package of the widget receivers (`namespace` in
  /// android/app/build.gradle.kts), not the application id.
  static const _androidWidgets = 'io.devopen.dondurma.widgets';

  static Future<void> updateFeedWidgets(List<FeedItem> allItems) async {
    if (!PlatformCaps.supportsHomeWidget) return;
    if (!_initialized) initialize();
    try {
      final sorted = allItems.toList()
        ..sort((a, b) {
          if (a.pubDate == null) return 1;
          if (b.pubDate == null) return -1;
          return b.pubDate!.compareTo(a.pubDate!);
        });

      await Future.wait([
        _saveLatest(sorted),
        _saveCategory(sorted),
        _saveStrings(),
      ]);
      await _updateWidgets();
    } catch (e) {
      debugPrint('WidgetUpdateService.updateFeedWidgets: $e');
    }
  }

  /// Re-labels the widgets after the app language changed; their articles
  /// stay as they are until the next refresh.
  static Future<void> updateWidgetLanguage() async {
    if (!PlatformCaps.supportsHomeWidget) return;
    try {
      if (!_initialized) {
        await HomeWidget.setAppGroupId(_appGroupId);
        _initialized = true;
      }
      await _saveStrings();
      await _updateWidgets();
    } catch (e) {
      debugPrint('WidgetUpdateService.updateWidgetLanguage: $e');
    }
  }

  static Future<void> _updateWidgets() => Future.wait([
    // Full class names: a bare name is resolved against the application
    // id, which an id suffix (the acceptance build) changes (D-3).
    HomeWidget.updateWidget(
      qualifiedAndroidName: '$_androidWidgets.LatestNewsWidgetReceiver',
      iOSName: 'LatestNewsWidget',
    ),
    HomeWidget.updateWidget(
      qualifiedAndroidName: '$_androidWidgets.CategoryWidgetReceiver',
      iOSName: 'CategoryWidget',
    ),
  ]);

  /// Device languages, first preferred first. A seam for tests: the
  /// background isolate has no WidgetsBinding, so this reads dart:ui.
  @visibleForTesting
  static List<Locale> Function() deviceLocales = () =>
      PlatformDispatcher.instance.locales;

  /// The app language: the saved choice, else the first supported device
  /// language, else English (SettingsProvider's rule). Read from the
  /// settings box, not a BuildContext, so the background refresh — an
  /// isolate without UI — labels the widgets the same way.
  static Locale _appLocale() {
    final supported = {
      for (final l in supportedAppLanguages) l.locale.languageCode: l.locale,
    };
    final saved = Hive.isBoxOpen('settings')
        ? Hive.box('settings').get('locale')
        : null;
    if (saved is String && supported.containsKey(saved)) {
      return supported[saved]!;
    }
    for (final device in deviceLocales()) {
      final match = supported[device.languageCode];
      if (match != null) return match;
    }
    return const Locale('en');
  }

  /// Widget texts in the app language. The native widgets fall back to
  /// their string resources (the system language) until this is written.
  static Future<void> _saveStrings() {
    final l10n = lookupAppLocalizations(_appLocale());
    return HomeWidget.saveWidgetData<String>(
      'widget_strings',
      jsonEncode({
        'latestTitle': l10n.widgetLatestTitle,
        'categoryTitle': l10n.widgetCategoryTitle,
        'latestEmpty': l10n.widgetLatestEmpty,
        'categoryEmpty': l10n.widgetCategoryEmpty,
        'configTitle': l10n.widgetConfigTitle,
        'configPrompt': l10n.widgetConfigPrompt,
        'configNoCategories': l10n.widgetConfigNoCategories,
        'configOk': l10n.widgetConfigOk,
      }),
    );
  }

  static Future<void> _saveLatest(List<FeedItem> sorted) async {
    final items = sorted.take(50).map(_toMap).toList();
    await HomeWidget.saveWidgetData<String>('widget_latest', jsonEncode(items));
  }

  /// Writes per-category article buckets so the native category widget can
  /// render whichever category the user picked at configuration time. Empty
  /// input writes empty keys — early-returning here would leave the last
  /// pre-wipe categories visible on the home screen (#40).
  static Future<void> _saveCategory(List<FeedItem> sorted) async {
    final byCategory = <String, List<Map<String, String>>>{};
    for (final item in sorted) {
      if (item.category == 'Uncategorized') continue;
      final bucket = byCategory.putIfAbsent(item.category, () => []);
      if (bucket.length < 50) bucket.add(_toMap(item));
    }
    await HomeWidget.saveWidgetData<String>(
      'widget_category_list',
      jsonEncode(byCategory.keys.toList()),
    );
    await HomeWidget.saveWidgetData<String>(
      'widget_category_data',
      jsonEncode(byCategory),
    );
  }

  static Map<String, String> _toMap(FeedItem item) => {
    'id': item.id,
    'title': item.title,
    'siteName': item.siteName,
    'timeAgo': _formatTime(item.pubDate),
    'link': item.link,
  };

  static String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.isNegative || diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return '${dt.month}/${dt.day}';
  }
}
