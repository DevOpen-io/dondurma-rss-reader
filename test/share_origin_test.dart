import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/utils/share_actions.dart';
import 'package:material_ui/material_ui.dart';

/// share_plus refuses to open on an iPad without a popover anchor (#83).
void main() {
  testWidgets('sharing an article anchors the sheet', (tester) async {
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(share, (
      call,
    ) async {
      calls.add(call);
      return 'dev.fluttercommunity.plus/share/dismissed';
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        share,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => shareArticleLink(
              context,
              FeedItem(
                id: '1',
                siteName: 'S',
                title: 'T',
                description: '',
                link: 'https://a.test/1',
              ),
            ),
            child: const Text('share'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('share'));
    await tester.pump();
    final args = calls.single.arguments as Map;
    expect(args['originWidth'], greaterThan(0));
    expect(args['originHeight'], greaterThan(0));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
