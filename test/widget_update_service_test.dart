import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/widget_update_service.dart';

/// D-3: `home_widget` resolves a bare `androidName` against the application
/// id, so a build with an id suffix (the acceptance build) asked for
/// `io.devopen.dondurma.acceptance.widgets...` and got ClassNotFound. The
/// receivers live in the Kotlin namespace whatever the application id is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('widget updates name the receivers by their full class name', () async {
    final updates = <Map<Object?, Object?>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('home_widget'), (
          call,
        ) async {
          if (call.method == 'updateWidget') {
            updates.add(call.arguments as Map<Object?, Object?>);
          }
          return true;
        });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await WidgetUpdateService.updateFeedWidgets(const []);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(
      {for (final u in updates) u['qualifiedAndroidName']},
      {
        'io.devopen.dondurma.widgets.LatestNewsWidgetReceiver',
        'io.devopen.dondurma.widgets.CategoryWidgetReceiver',
      },
    );
  });
}
