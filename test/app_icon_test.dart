import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/services/app_icon_service.dart';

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
    tempDir = Directory.systemTemp.createTempSync('app_icon');
    Hive.init(tempDir.path);
    await Hive.openBox('settings');
  });

  setUp(() async {
    calls = [];
    await Hive.box('settings').clear();
    mockPlatform((_) async => null);
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  tearDownAll(() async {
    await Hive.close();
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  });

  test('the default icon is the classic one; a saved choice survives a '
      'restart', () async {
    expect(SettingsProvider().appIcon, 'default');
    final ok = await SettingsProvider().changeAppIcon(
      'disco',
      AppIconService(),
    );
    expect(ok, isTrue);
    expect(SettingsProvider().appIcon, 'disco');
  });

  test('an unknown saved id falls back to the default', () async {
    await Hive.box('settings').put('appIcon', 'gone_theme');
    expect(SettingsProvider().appIcon, 'default');
  });

  test('changing the icon asks the platform with every id, then keeps the '
      'choice', () async {
    final settings = SettingsProvider();
    expect(await settings.changeAppIcon('winter', AppIconService()), isTrue);
    expect(calls.single.method, 'setIcon');
    expect(calls.single.arguments, {'id': 'winter', 'ids': appIconIds});
    expect(settings.appIcon, 'winter');
    expect(Hive.box('settings').get('appIcon'), 'winter');
  });

  test('a platform error keeps the old icon and stores nothing', () async {
    final settings = SettingsProvider();
    await settings.changeAppIcon('pastel', AppIconService());
    mockPlatform((_) async => throw PlatformException(code: 'failed'));
    expect(await settings.changeAppIcon('summer', AppIconService()), isFalse);
    expect(settings.appIcon, 'pastel');
    expect(Hive.box('settings').get('appIcon'), 'pastel');
  });

  test('a missing native side counts as a failure', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
    final settings = SettingsProvider();
    expect(await settings.changeAppIcon('disco', AppIconService()), isFalse);
    expect(settings.appIcon, 'default');
  });

  test('unknown ids never reach the platform', () async {
    final settings = SettingsProvider();
    expect(await settings.changeAppIcon('nope', AppIconService()), isFalse);
    expect(calls, isEmpty);
  });

  test('the icon is not part of a backup', () {
    expect(SettingsProvider().backupValues().containsKey('appIcon'), isFalse);
  });

  group('support', () {
    test('Android and macOS support it; Windows, Linux do not', () async {
      for (final (platform, expected) in const [
        (TargetPlatform.android, true),
        (TargetPlatform.macOS, true),
        (TargetPlatform.windows, false),
        (TargetPlatform.linux, false),
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          await AppIconService().isSupported(),
          expected,
          reason: '$platform',
        );
      }
      expect(calls, isEmpty);
    });

    test('iOS asks the device', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      mockPlatform((call) async => call.method == 'isSupported' ? false : null);
      expect(await AppIconService().isSupported(), isFalse);
      mockPlatform((call) async => call.method == 'isSupported' ? true : null);
      expect(await AppIconService().isSupported(), isTrue);
    });
  });

  group('launch sync', () {
    test('on Android/iOS the icon the system shows wins over Hive', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      mockPlatform(
        (call) async => call.method == 'currentIcon' ? 'midnight' : null,
      );
      final settings = SettingsProvider();
      await settings.syncAppIcon(AppIconService());
      expect(settings.appIcon, 'midnight');
      expect(Hive.box('settings').get('appIcon'), 'midnight');
      expect(calls.map((c) => c.method), ['currentIcon']);
    });

    test('on Android a saved choice the launcher does not show yet is '
        'handed to the platform again (killed before it went to the '
        'background); Hive keeps it', () async {
      await Hive.box('settings').put('appIcon', 'disco');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      mockPlatform(
        (call) async => call.method == 'currentIcon' ? 'default' : null,
      );
      final settings = SettingsProvider();
      await settings.syncAppIcon(AppIconService());
      expect(calls.map((c) => c.method), ['currentIcon', 'setIcon']);
      expect(calls.last.arguments, {'id': 'disco', 'ids': appIconIds});
      expect(settings.appIcon, 'disco');
      expect(Hive.box('settings').get('appIcon'), 'disco');
    });

    test(
      'on Android a choice the launcher already shows is left alone',
      () async {
        await Hive.box('settings').put('appIcon', 'winter');
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        mockPlatform(
          (call) async => call.method == 'currentIcon' ? 'winter' : null,
        );
        await SettingsProvider().syncAppIcon(AppIconService());
        expect(calls.map((c) => c.method), ['currentIcon']);
      },
    );

    test('on Android with nothing saved (a reset) the launcher icon is '
        'adopted', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      mockPlatform(
        (call) async => call.method == 'currentIcon' ? 'summer' : null,
      );
      final settings = SettingsProvider();
      await settings.syncAppIcon(AppIconService());
      expect(calls.map((c) => c.method), ['currentIcon']);
      expect(settings.appIcon, 'summer');
      expect(Hive.box('settings').get('appIcon'), 'summer');
    });

    test('on Android a refused re-apply keeps the saved choice', () async {
      await Hive.box('settings').put('appIcon', 'pastel');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      mockPlatform(
        (call) async => call.method == 'currentIcon'
            ? 'default'
            : throw PlatformException(code: 'failed'),
      );
      final settings = SettingsProvider();
      await settings.syncAppIcon(AppIconService());
      expect(settings.appIcon, 'pastel');
      expect(Hive.box('settings').get('appIcon'), 'pastel');
    });

    test('macOS applies the saved Dock icon again', () async {
      await Hive.box('settings').put('appIcon', 'retro_8bit');
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await SettingsProvider().syncAppIcon(AppIconService());
      expect(calls.single.method, 'setIcon');
      expect((calls.single.arguments as Map)['id'], 'retro_8bit');
    });

    test('macOS with the default icon does nothing', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await SettingsProvider().syncAppIcon(AppIconService());
      expect(calls, isEmpty);
    });

    test(
      'unsupported platforms and platform errors leave the setting',
      () async {
        await Hive.box('settings').put('appIcon', 'disco');
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        final settings = SettingsProvider();
        await settings.syncAppIcon(AppIconService());
        expect(calls, isEmpty);
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        mockPlatform((_) async => throw PlatformException(code: 'x'));
        await settings.syncAppIcon(AppIconService());
        expect(settings.appIcon, 'disco');
      },
    );
  });
}
