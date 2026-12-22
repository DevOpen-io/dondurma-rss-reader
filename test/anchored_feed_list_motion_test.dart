import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/widgets/anchored_feed_list.dart';
import 'package:material_ui/material_ui.dart';

/// Rows change in the very frame the finger moves the list (#74): the row
/// geometry on hand is from the last layout, and the frame's movement must
/// not be taken back when the list re-centers on the visible row.
void main() {
  late StateSetter set;
  late List<Object> ids;
  late double rowHeight;
  late List<Object> passed;
  late ScrollController controller;

  Future<void> pumpList(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ids = [for (var i = 0; i < 60; i++) 'a$i'];
    rowHeight = 100;
    passed = [];
    controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            final rows = [...ids];
            return AnchoredFeedList(
              controller: controller,
              rowIds: rows,
              physics: const ClampingScrollPhysics(),
              onArticlesScrolledPast: (indexes) =>
                  passed.addAll([for (final i in indexes) rows[i]]),
              itemBuilder: (_, i) =>
                  SizedBox(height: rowHeight, child: Text('${rows[i]}')),
            );
          },
        ),
      ),
    );
    controller.jumpTo(1050);
    await tester.pump();
  }

  double yOf(WidgetTester tester, String row) =>
      tester.getTopLeft(find.text(row)).dy;

  Future<TestGesture> startDrag(WidgetTester tester, double step) async {
    final gesture = await tester.startGesture(const Offset(200, 300));
    for (var i = 0; i < 3; i++) {
      await gesture.moveBy(Offset(0, step));
      await tester.pump(const Duration(milliseconds: 16));
    }
    return gesture;
  }

  final changes = <String, void Function()>{
    'rows inserted above': () =>
        ids = ['n${ids.length}', 'm${ids.length}', ...ids],
    'a row removed above': () => ids = ids.sublist(1),
    'a page appended': () =>
        ids = [...ids, for (var i = 0; i < 30; i++) 'a${ids.length + i}'],
    'the same rows rebuilt': () => ids = [...ids],
  };
  for (final MapEntry(key: name, value: change) in changes.entries) {
    for (final step in [-20.0, 20.0]) {
      testWidgets('$name while dragging by $step: the row follows the '
          'finger', (tester) async {
        await pumpList(tester);
        final gesture = await startDrag(tester, step);
        // Twice, so the second change starts from a re-centered list whose
        // rows above the center grow the other way.
        for (var round = 0; round < 2; round++) {
          final before = yOf(tester, 'a12');
          await gesture.moveBy(Offset(0, step));
          set(change);
          await tester.pump(const Duration(milliseconds: 16));
          expect(yOf(tester, 'a12'), moreOrLessEquals(before + step));
          await gesture.moveBy(Offset(0, step));
          await tester.pump(const Duration(milliseconds: 16));
          expect(yOf(tester, 'a12'), moreOrLessEquals(before + 2 * step));
        }
        await gesture.up();
        await tester.pumpAndSettle();
      });
    }
  }

  for (final step in [0.0, -20.0, 20.0]) {
    testWidgets('the top visible row lies above the re-centered row, moving '
        'by $step', (tester) async {
      await pumpList(tester);
      set(() => ids = ['n0', ...ids]); // Centers on a10.
      await tester.pump();
      // Rows a8 and a9 come into view above that center, no rebuild between.
      final gesture = await startDrag(tester, 60);
      expect(yOf(tester, 'a9'), greaterThan(0));
      final before = yOf(tester, 'a9');
      if (step != 0) await gesture.moveBy(Offset(0, step));
      set(() => ids = ['n1', ...ids]);
      await tester.pump(const Duration(milliseconds: 16));
      expect(yOf(tester, 'a9'), moreOrLessEquals(before + step));
      await gesture.up();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('without movement a rebuild moves nothing', (tester) async {
    await pumpList(tester);
    for (var round = 0; round < 3; round++) {
      final before = yOf(tester, 'a12');
      set(() => ids = ['n$round', ...ids]);
      await tester.pump();
      expect(yOf(tester, 'a12'), moreOrLessEquals(before));
    }
  });

  testWidgets('a row leaving through the top in the frame rows are inserted '
      'above is reported', (tester) async {
    await pumpList(tester); // a10 half visible, 50 left.
    final gesture = await startDrag(tester, -10);
    // a10 shows its last pixels; this frame takes it out.
    expect(yOf(tester, 'a10') + 100, inInclusiveRange(1, 59));
    await gesture.moveBy(const Offset(0, -70));
    set(() => ids = ['n0', 'n1', ...ids]);
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, -5));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    expect(passed, contains('a10'));
    expect(passed, isNot(contains('n0')));
  });
}
