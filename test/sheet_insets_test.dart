import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/widgets/adaptive_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Android's three-button bar lies over an edge-to-edge app: a sheet's
/// buttons must end above it (#84).
void main() {
  const navBar = 48.0;

  Future<void> open(WidgetTester tester, Widget sheet, {double keyboard = 0}) {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = const FakeViewPadding(bottom: navBar);
    tester.view.padding = FakeViewPadding(bottom: keyboard > 0 ? 0 : navBar);
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    return () async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAdaptiveSheet<void>(context, sheet),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }();
  }

  final question = ActionSheet(
    title: const Text('Mark all as read'),
    actions: [FilledButton(onPressed: () {}, child: const Text('OK'))],
  );

  testWidgets('the buttons of a sheet end above the navigation bar', (
    tester,
  ) async {
    await open(tester, question);
    expect(
      tester.getRect(find.byType(FilledButton)).bottom,
      moreOrLessEquals(800 - navBar - 16),
    );
  });

  testWidgets('with the keyboard open they end right above the keyboard', (
    tester,
  ) async {
    await open(tester, question, keyboard: 300);
    expect(
      tester.getRect(find.byType(FilledButton)).bottom,
      moreOrLessEquals(800 - 300 - 16),
    );
  });

  testWidgets('a sheet that keeps clear of the bar itself is not lifted '
      'twice', (tester) async {
    await open(
      tester,
      Builder(
        builder: (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewPaddingOf(context).bottom,
          ),
          child: SafeArea(
            top: false,
            child: FilledButton(onPressed: () {}, child: const Text('OK')),
          ),
        ),
      ),
    );
    expect(
      tester.getRect(find.byType(FilledButton)).bottom,
      moreOrLessEquals(800 - navBar),
    );
  });
}
