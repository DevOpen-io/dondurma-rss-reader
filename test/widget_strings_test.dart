// Widget texts follow the app language: the Dart side saves them with the
// widget data (the native side only falls back to string resources, which
// follow the system language). The language comes from the saved setting,
// so the background refresh (an isolate without a BuildContext) resolves it
// the same way.
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/services/widget_update_service.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final saved = <String, Object?>{};
  final updates = <Object?>[];
  final deviceLocales = WidgetUpdateService.deviceLocales;

  setUp(() async {
    saved.clear();
    updates.clear();
    dir = await Directory.systemTemp.createTemp('widget-strings-');
    Hive.init(dir.path);
    await Hive.openBox('settings');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async {
        final args = call.arguments as Map<Object?, Object?>?;
        if (call.method == 'saveWidgetData') {
          saved[args!['id'] as String] = args['data'];
        } else if (call.method == 'updateWidget') {
          updates.add(args!['qualifiedAndroidName']);
        }
        return true;
      },
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    WidgetUpdateService.deviceLocales = deviceLocales;
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Map<String, dynamic> strings() =>
      jsonDecode(saved['widget_strings'] as String) as Map<String, dynamic>;

  for (final (code, latest, category, empty) in [
    ('en', 'Latest news', 'Category', 'No news yet'),
    ('tr', 'Son Eklenenler', 'Kategori', 'Henüz haber yok'),
    ('es', 'Últimas noticias', 'Categoría', 'Aún no hay noticias'),
  ]) {
    test('the saved app language "$code" names the widgets', () async {
      await Hive.box('settings').put('locale', code);
      await WidgetUpdateService.updateFeedWidgets(const []);
      expect(strings()['latestTitle'], latest);
      expect(strings()['categoryTitle'], category);
      expect(strings()['latestEmpty'], empty);
    });
  }

  test(
    'without a saved language, the first supported device language',
    () async {
      WidgetUpdateService.deviceLocales = () => const [
        Locale('de'),
        Locale('es'),
      ];
      await WidgetUpdateService.updateFeedWidgets(const []);
      expect(strings()['latestTitle'], 'Últimas noticias');
    },
  );

  test('no supported device language falls back to English', () async {
    WidgetUpdateService.deviceLocales = () => const [Locale('de')];
    await WidgetUpdateService.updateFeedWidgets(const []);
    expect(strings()['latestTitle'], 'Latest news');
  });

  test('changing the app language renames the widgets at once', () async {
    await Hive.box('settings').put('locale', 'en');
    final settings = SettingsProvider();
    await settings.setLocale(const Locale('tr'));
    await pumpEventQueue();
    expect(strings()['latestTitle'], 'Son Eklenenler');
    expect(strings()['configTitle'], 'Kategori seç');
    expect(
      updates,
      containsAll([
        'io.devopen.dondurma.widgets.LatestNewsWidgetReceiver',
        'io.devopen.dondurma.widgets.CategoryWidgetReceiver',
      ]),
    );
  });
}
