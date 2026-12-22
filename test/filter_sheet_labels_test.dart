import 'dart:io';

import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/l10n/app_localizations.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/theme/app_fonts.dart';
import 'package:ice_cream_rss_reader/theme/app_theme.dart';
import 'package:ice_cream_rss_reader/widgets/home/filter_bottom_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'support/real_fonts.dart';

/// "Okunmamış" broke in mid-word on a phone, more so once selected, when
/// the check mark takes its share (#81).
void main() {
  late Directory root;
  setUpAll(() async {
    await loadRealFonts();
    root = Directory.systemTemp.createTempSync('filter-labels');
    Hive.init(root.path);
    for (final name in ['bookmarks', 'feeds', 'settings']) {
      await Hive.openBox(name);
    }
  });
  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  for (final locale in const [Locale('en'), Locale('tr'), Locale('es')]) {
    for (final (width, scale) in [(360.0, 1.0), (412.0, 1.0), (360.0, 1.3)]) {
      testWidgets('read filter labels stay on one line '
          '(${locale.languageCode}, $width, $scale)', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
              ChangeNotifierProvider(create: (_) => FeedProvider()),
            ],
            child: MaterialApp(
              locale: locale,
              theme: AppThemeBuilder.light(FlexScheme.blue, AppFont.outfit),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: FilterBottomSheet(),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final l10n = await AppLocalizations.delegate.load(locale);
        for (final label in [
          l10n.all,
          l10n.filterOptionUnread,
          l10n.filterOptionRead,
        ]) {
          final text = find.descendant(
            of: find.byType(SegmentedButton<String>),
            matching: find.text(label),
          );
          await tester.tap(text);
          await tester.pump(const Duration(milliseconds: 400));
          final paragraph = tester.renderObject<RenderParagraph>(text);
          final lines = paragraph
              .getBoxesForSelection(
                TextSelection(baseOffset: 0, extentOffset: label.length),
              )
              .map((b) => b.top)
              .toSet();
          expect(lines, hasLength(1), reason: label);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
