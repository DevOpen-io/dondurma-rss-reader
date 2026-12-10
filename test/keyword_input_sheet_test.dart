import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/l10n/app_localizations.dart';
import 'package:ice_cream_rss_reader/services/bounded_regex_matcher.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';
import 'package:ice_cream_rss_reader/widgets/keyword_input_sheet.dart';

void main() {
  testWidgets('a pattern stays whole, an invalid one is refused', (
    tester,
  ) async {
    List<String>? saved;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: KeywordInputSheet(
            title: 'Rules',
            initialKeywords: const [],
            onSave: (k) => saved = k,
            onReset: () {},
          ),
        ),
      ),
    );
    final field = find.byType(TextField);

    await tester.enterText(field, '/(broken/');
    await tester.pump(); // The add button enables on text.
    await tester.tap(find.text('Add Keyword'));
    await tester.pump();
    expect(find.text('This pattern is not valid.'), findsOneWidget);
    expect(find.text('/(broken/'), findsOneWidget, reason: 'kept to fix');

    await tester.enterText(field, 'title: /a{1,3}b/');
    await tester.pump();
    await tester.tap(find.text('Add Keyword'));
    await tester.pump();
    await tester.enterText(field, 'crypto, nft');
    await tester.pump();
    await tester.tap(find.text('Add Keyword'));
    await tester.pump();
    expect(find.text('This pattern is not valid.'), findsNothing);

    // Save with an invalid rule still in the field keeps the sheet open.
    await tester.enterText(field, '/(again/');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(saved, isNull);
    expect(find.text('This pattern is not valid.'), findsOneWidget);

    await tester.enterText(field, '');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(saved, ['title: /a{1,3}b/', 'crypto', 'nft']);
  });

  testWidgets('a saved rule that cannot apply keeps its text, says why and '
      'can be edited or removed', (tester) async {
    final matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
      perMatchBudget: const Duration(milliseconds: 100),
    );
    addTearDown(matcher.dispose);
    // A stored catastrophic rule runs once on the worker and is paused.
    await tester.runAsync(() async {
      KeywordRule.tryParse(
        r'/(a|aa)+$/',
      )!.matches(title: '${'a' * 40}!', description: '');
      await matcher.idle();
    });
    List<String>? saved;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: KeywordInputSheet(
            title: 'Rules',
            initialKeywords: const ['crypto', '/(broken/', r'/(a|aa)+$/'],
            onSave: (k) => saved = k,
            onReset: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_disabled), findsOneWidget);
    expect(
      find.byTooltip(
        "This rule can't be applied. Tap to edit it, or remove it.",
      ),
      findsOneWidget,
    );
    expect(
      find.byTooltip(
        'This pattern took too long and is paused. Tap to simplify it, or '
        'remove it.',
      ),
      findsOneWidget,
    );

    // Tapping the broken rule moves it into the field to be fixed.
    await tester.tap(find.text('/(broken/'));
    await tester.pump();
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, '/(broken/');
    await tester.enterText(field, '/(fixed)/');
    await tester.pump();
    await tester.tap(find.text('Add Keyword'));
    await tester.pump();

    // Saving keeps the paused rule: nothing is dropped silently.
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(saved, ['crypto', r'/(a|aa)+$/', '/(fixed)/']);
  });
}
