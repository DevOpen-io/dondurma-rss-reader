import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/l10n/app_localizations.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/services/app_icon_service.dart';
import 'package:ice_cream_rss_reader/utils/app_toast.dart';
import 'package:ice_cream_rss_reader/widgets/settings/app_icon_picker.dart';
import 'package:provider/provider.dart';

const _channel = MethodChannel('io.devopen.dondurma/app_icon');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late List<MethodCall> calls;

  void mockPlatform(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) {
          calls.add(call);
          return handler(call);
        });
  }

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('app_icon_picker');
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
  });

  setUp(() async {
    calls = [];
    await Hive.box('settings').clear();
    mockPlatform((_) async => null);
    appToastController.dismiss();
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  });

  Future<SettingsProvider> pumpPicker(WidgetTester tester) async {
    final settings = SettingsProvider();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: [AppIconPicker(service: AppIconService())],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return settings;
  }

  // Hive writes real files, which never finish in fake async time: tap
  // and wait in real time, then draw the result.
  Future<void> tapAndSettle(WidgetTester tester, String label) async {
    await tester.runAsync(() async {
      await tester.tap(find.bySemanticsLabel(label));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  bool isSelected(WidgetTester tester, String label) => tester
      .getSemantics(find.bySemanticsLabel(label))
      .flagsCollection
      .isSelected
      .toBoolOrNull()!;

  testWidgets('shows every icon, the saved one selected', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPicker(tester);

    expect(find.text('App icon'), findsOneWidget);
    for (final name in const [
      'Classic',
      'Disco',
      'Melting',
      'Midnight',
      'Winter',
      'Summer',
      'Breaking news',
      'Pastel',
      'Retro 8-bit',
    ]) {
      expect(find.bySemanticsLabel(name), findsOneWidget, reason: name);
    }
    expect(isSelected(tester, 'Classic'), isTrue);
    expect(isSelected(tester, 'Disco'), isFalse);
    // A screen reader can activate each icon.
    expect(
      tester.getSemantics(find.bySemanticsLabel('Disco')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('tapping an icon asks the platform and selects it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final settings = await pumpPicker(tester);

    await tapAndSettle(tester, 'Winter');

    expect(calls.single.method, 'setIcon');
    expect((calls.single.arguments as Map)['id'], 'winter');
    expect(settings.appIcon, 'winter');
    expect(isSelected(tester, 'Winter'), isTrue);
    expect(isSelected(tester, 'Classic'), isFalse);
    handle.dispose();
  });

  testWidgets('on Android the pick is saved at once and the note says the '
      'icon changes after leaving the app', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final handle = tester.ensureSemantics();
    final settings = await pumpPicker(tester);
    expect(
      find.text(
        'The icon changes after you leave the app; your home screen '
        'may take a moment to show it.',
      ),
      findsOneWidget,
    );

    await tapAndSettle(tester, 'Midnight');

    expect(settings.appIcon, 'midnight');
    expect(Hive.box('settings').get('appIcon'), 'midnight');
    expect(isSelected(tester, 'Midnight'), isTrue);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    handle.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('tapping the selected icon applies it again (after a reset '
      'the launcher may still show a theme)', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPicker(tester);
    await tapAndSettle(tester, 'Classic');
    expect(calls.single.method, 'setIcon');
    expect((calls.single.arguments as Map)['id'], 'default');
    handle.dispose();
  });

  testWidgets('a platform failure reverts the selection and says so', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final reply = Completer<Object?>();
    mockPlatform((_) => reply.future);
    final settings = await pumpPicker(tester);

    await tester.tap(find.bySemanticsLabel('Disco'));
    await tester.pump();
    // Shown as picked while the platform works on it.
    expect(isSelected(tester, 'Disco'), isTrue);

    reply.completeError(PlatformException(code: 'failed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(settings.appIcon, 'default');
    expect(isSelected(tester, 'Classic'), isTrue);
    expect(isSelected(tester, 'Disco'), isFalse);
    expect(appToastController.current?.message, "Couldn't change the app icon");
    expect(appToastController.current?.type, AppToastType.error);
    appToastController.dismiss();
    handle.dispose();
  });

  for (final platform in const [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('hidden on ${platform.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      await pumpPicker(tester);
      expect(find.text('App icon'), findsNothing);
      expect(find.byType(Image), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('hidden on an iOS device without alternate icons', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    mockPlatform((call) async => call.method == 'isSupported' ? false : null);
    await pumpPicker(tester);
    expect(find.text('App icon'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });
}
