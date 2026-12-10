import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/restore_journal.dart';
import '../widgets/adaptive_dialog.dart';

/// Starts (or restarts) the app once the restore record is resolved; set by
/// `main`.
Future<void> Function()? startAppAfterRecovery;

/// Replaces the whole UI with the recovery screen: the app must not write
/// its boxes while an interrupted restore is unresolved (Phase 4 B.1).
void showRestoreRecovery(RestoreRecovery state) =>
    runApp(RestoreRecoveryApp(initial: state));

/// Minimal localized app shown instead of the reader while a restore record
/// cannot be resolved. No raw errors or file paths are shown.
class RestoreRecoveryApp extends StatelessWidget {
  const RestoreRecoveryApp({
    super.key,
    required this.initial,
    this.onResolved,
    this.recover = RestoreJournal.recover,
    this.setAside = _setAside,
  });

  final RestoreRecovery initial;

  /// Defaults to [startAppAfterRecovery].
  final Future<void> Function()? onResolved;

  /// The retry; [RestoreJournal.recover].
  final Future<RestoreRecovery> Function() recover;

  /// The explicit "keep current data" choice; returns the state after it.
  final Future<RestoreRecovery> Function() setAside;

  static Future<RestoreRecovery> _setAside() async {
    try {
      await RestoreJournal.setAsideUnreadable();
      return RestoreJournal.pending
          ? RestoreRecovery.failed
          : RestoreRecovery.completed;
    } catch (_) {
      return RestoreRecovery.failed;
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: RestoreRecoveryScreen(
      initial: initial,
      onResolved: onResolved ?? startAppAfterRecovery,
      recover: recover,
      setAside: setAside,
    ),
  );
}

class RestoreRecoveryScreen extends StatefulWidget {
  const RestoreRecoveryScreen({
    super.key,
    required this.initial,
    required this.onResolved,
    required this.recover,
    required this.setAside,
  });

  final RestoreRecovery initial;
  final Future<void> Function()? onResolved;
  final Future<RestoreRecovery> Function() recover;
  final Future<RestoreRecovery> Function() setAside;

  @override
  State<RestoreRecoveryScreen> createState() => _RestoreRecoveryScreenState();
}

class _RestoreRecoveryScreenState extends State<RestoreRecoveryScreen> {
  late RestoreRecovery _state = widget.initial;
  bool _busy = false;

  bool get _unreadable =>
      _state == RestoreRecovery.corrupted ||
      _state == RestoreRecovery.unsupported;

  Future<void> _resolveWith(Future<RestoreRecovery> Function() action) async {
    setState(() => _busy = true);
    final next = await action();
    if (!mounted) return;
    if (!next.blocksStartup) {
      await widget.onResolved?.call();
      return;
    }
    setState(() {
      _state = next;
      _busy = false;
    });
  }

  Future<void> _keepCurrent() async {
    final l10n = AppLocalizations.of(context);
    final ok = await showAdaptiveSheet<bool>(
      context,
      Builder(
        builder: (sheet) => ActionSheet(
          content: Text(l10n.restoreRecoveryKeepConfirm),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(sheet).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(sheet).pop(true),
              child: Text(l10n.restoreRecoveryKeep),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _resolveWith(widget.setAside);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final message = switch (_state) {
      RestoreRecovery.corrupted => l10n.restoreRecoveryCorrupted,
      RestoreRecovery.unsupported => l10n.restoreRecoveryUnsupported,
      RestoreRecovery.storageUnavailable => l10n.restoreRecoveryStorage,
      _ => l10n.restoreRecoveryFailed,
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.restore_page_outlined,
                    size: 48,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.restoreRecoveryTitle,
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    message,
                    style: theme.textTheme.bodyLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _resolveWith(widget.recover),
                    child: Text(l10n.restoreRecoveryRetry),
                  ),
                  if (_unreadable) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _busy ? null : _keepCurrent,
                      child: Text(l10n.restoreRecoveryKeep),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
