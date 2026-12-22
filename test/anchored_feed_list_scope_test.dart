import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/widgets/anchored_feed_list.dart';
import 'package:material_ui/material_ui.dart';

/// Another folder, feed or saved search is another list: it opens at its
/// newest article, not where the previous one was left (#80).
void main() {
  late StateSetter set;
  late List<Object> ids;
  late Object scope;

  Future<void> pumpList(WidgetTester tester) async {
    ids = [for (var i = 0; i < 60; i++) 'a$i'];
    scope = 'A';
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            final rows = [...ids];
            return AnchoredFeedList(
              rowIds: rows,
              scope: scope,
              itemBuilder: (_, i) =>
                  SizedBox(height: 100, child: Text('${rows[i]}')),
            );
          },
        ),
      ),
    );
    await tester.drag(find.byType(Scrollable), const Offset(0, -2000));
    await tester.pumpAndSettle();
  }

  double yOf(WidgetTester tester, String row) =>
      tester.getTopLeft(find.text(row)).dy;

  testWidgets('a new scope with other articles opens at its head', (
    tester,
  ) async {
    await pumpList(tester);
    set(() {
      scope = 'B';
      ids = [for (var i = 0; i < 40; i++) 'b$i'];
    });
    await tester.pump();
    expect(yOf(tester, 'b0'), 0);
    await tester.pumpAndSettle();
    expect(yOf(tester, 'b0'), 0);
  });

  testWidgets('also when an article on screen is in both', (tester) async {
    await pumpList(tester);
    expect(find.text('a22'), findsOneWidget);
    set(() {
      scope = 'B';
      ids = [for (var i = 0; i < 60; i += 2) 'a$i'];
    });
    await tester.pumpAndSettle();
    expect(yOf(tester, 'a0'), 0);
  });

  testWidgets('also mid-fling', (tester) async {
    await pumpList(tester);
    await tester.fling(find.byType(Scrollable), const Offset(0, -300), 3000);
    await tester.pump(const Duration(milliseconds: 50));
    set(() {
      scope = 'B';
      ids = [for (var i = 0; i < 60; i++) 'b$i'];
    });
    await tester.pumpAndSettle();
    expect(yOf(tester, 'b0'), 0);
  });

  testWidgets('the same scope keeps the reading place', (tester) async {
    await pumpList(tester);
    final before = yOf(tester, 'a22');
    set(() => ids = ['n0', 'n1', ...ids]);
    await tester.pumpAndSettle();
    expect(yOf(tester, 'a22'), before);
  });
}
