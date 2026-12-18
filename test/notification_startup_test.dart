// D-6: on iOS and macOS the plugin's `initialize` answers only after the
// user has answered the permission prompt when it is asked to request
// permissions. `_startApp` awaits `init()` before `runApp`, so the first
// launch must not depend on that answer.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/notification_service.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <MethodCall>[];
  // Never answered, like a prompt nobody has tapped yet.
  final unanswered = Completer<bool>();

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) {
          calls.add(call);
          final args = call.arguments;
          switch (call.method) {
            case 'initialize':
              final asks =
                  args is Map &&
                  (args['requestAlertPermission'] == true ||
                      args['requestSoundPermission'] == true ||
                      args['requestBadgePermission'] == true);
              return asks ? unanswered.future : Future.value(true);
            case 'requestPermissions':
              return Future.value(false); // the user said no
            default:
              return Future.value(null);
          }
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('iOS: init does not wait for the permission prompt', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();

    var done = false;
    unawaited(NotificationService.instance.init().then((_) => done = true));
    await pumpEventQueue();

    expect(done, isTrue, reason: 'startup must not await the prompt');
    expect(NotificationService.instance.isSupported, isTrue);
    expect(calls.where((c) => c.method == 'requestPermissions'), isEmpty);
  });

  test('iOS: permission is asked once, and a refusal is reported', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    await NotificationService.instance.init();
    calls.clear();

    expect(await NotificationService.instance.requestPermission(), isFalse);
    expect(calls.map((c) => c.method), ['requestPermissions']);
  });

  test('macOS: permission is asked through the macOS plugin', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    MacOSFlutterLocalNotificationsPlugin.registerWith();
    await NotificationService.instance.init();
    calls.clear();

    expect(await NotificationService.instance.requestPermission(), isFalse);
    expect(calls.map((c) => c.method), ['requestPermissions']);
  });
}
