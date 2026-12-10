import 'dart:async';

/// In-process isolation of a whole-app restore (Phase 4 B.3).
///
/// A restore rolls the `settings` and `bookmarks` boxes and the restored
/// `feeds` keys back to their pre-restore record when it fails. Anything
/// else written to them meanwhile would be erased by that rollback, so no
/// incompatible work may run during a restore:
/// - automatic writers (refresh passes and their timers, membership and
///   list snapshot writes, cache clear, factory reset, a second restore)
///   check [active] and do not start;
/// - work already running is drained first ([run]'s `quiesce`);
/// - the UI blocks interaction for the duration (a modal progress sheet).
///
/// The background isolate never runs while a restore record exists
/// (`RestoreJournal.status`). This lock is in-memory and process-local by
/// design: it guards one UI isolate's work, never a file, so it cannot
/// deadlock with the storage locks.
abstract final class RestoreCoordinator {
  static Completer<void>? _running;

  /// A restore is running in this isolate.
  static bool get active => _running != null;

  /// Runs [body] as the only restore: drains running work ([quiesce])
  /// after marking the restore active (so nothing new starts), then runs
  /// [body]. Throws [RestoreBusy] when a restore already runs.
  static Future<T> run<T>({
    required Future<void> Function() quiesce,
    required Future<T> Function() body,
  }) async {
    if (_running != null) throw const RestoreBusy();
    final running = _running = Completer<void>();
    try {
      await quiesce();
      return await body();
    } finally {
      _running = null;
      running.complete();
    }
  }
}

/// Refused: a restore is already running.
class RestoreBusy implements Exception {
  const RestoreBusy();
  @override
  String toString() => 'RestoreBusy';
}
