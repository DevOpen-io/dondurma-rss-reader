import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/l10n/app_localizations_en.dart';
import 'package:ice_cream_rss_reader/screens/restore_recovery_screen.dart';
import 'package:ice_cream_rss_reader/services/restore_journal.dart';

/// Phase 4 B.1/B.2: the startup recovery screen shown instead of the app
/// while a restore record is unresolved. The storage behind the buttons is
/// covered by restore_transaction_test; here the actions are fakes.
void main() {
  final l10n = AppLocalizationsEn();

  testWidgets('a damaged record: retry keeps the screen; keeping the current '
      'data needs a confirmation, then starts the app', (tester) async {
    var started = 0;
    var retries = 0;
    var setAside = 0;
    await tester.pumpWidget(
      RestoreRecoveryApp(
        initial: RestoreRecovery.corrupted,
        onResolved: () async => started++,
        recover: () async {
          retries++;
          return RestoreRecovery.corrupted;
        },
        setAside: () async {
          setAside++;
          return RestoreRecovery.completed;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.restoreRecoveryTitle), findsOneWidget);
    expect(find.text(l10n.restoreRecoveryCorrupted), findsOneWidget);

    await tester.tap(find.text(l10n.restoreRecoveryRetry));
    await tester.pumpAndSettle();
    expect((retries, started), (1, 0));

    await tester.tap(find.text(l10n.restoreRecoveryKeep));
    await tester.pumpAndSettle();
    expect(find.text(l10n.restoreRecoveryKeepConfirm), findsOneWidget);
    await tester.tap(find.text(l10n.cancel));
    await tester.pumpAndSettle();
    expect((setAside, started), (0, 0));

    await tester.tap(find.text(l10n.restoreRecoveryKeep));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.restoreRecoveryKeep).last);
    await tester.pumpAndSettle();
    expect((setAside, started), (1, 1));
  });

  testWidgets('a failed rollback offers only a retry; a successful retry '
      'starts the app', (tester) async {
    var started = 0;
    await tester.pumpWidget(
      RestoreRecoveryApp(
        initial: RestoreRecovery.failed,
        onResolved: () async => started++,
        recover: () async => RestoreRecovery.completed,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.restoreRecoveryFailed), findsOneWidget);
    expect(find.text(l10n.restoreRecoveryKeep), findsNothing);
    await tester.tap(find.text(l10n.restoreRecoveryRetry));
    await tester.pumpAndSettle();
    expect(started, 1);
  });

  testWidgets('unreadable storage says so, and nothing more', (tester) async {
    await tester.pumpWidget(
      RestoreRecoveryApp(
        initial: RestoreRecovery.storageUnavailable,
        onResolved: () async {},
        recover: () async => RestoreRecovery.storageUnavailable,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.restoreRecoveryStorage), findsOneWidget);
    expect(find.text(l10n.restoreRecoveryKeep), findsNothing);
  });
}
