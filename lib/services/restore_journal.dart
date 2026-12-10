import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

/// Makes a whole-app restore recoverable across the three Hive boxes it
/// writes.
///
/// [begin] durably records the state the restore may change — the whole
/// `settings` and `bookmarks` boxes and the [feedsKeys] of `feeds` — before
/// the restore writes anything. Removing the record ([commit]) is the
/// restore's commit point. A restore that fails in process rolls back to
/// the record; one cut short by process death leaves the record, and
/// [recover] rolls back at the next start, before anything reads the
/// boxes. Rolling back is idempotent: a crash during it is rolled back
/// again. The result is all or nothing — the restored state, or exactly
/// the state before.
abstract final class RestoreJournal {
  /// The record's key in the `feeds` box.
  static const key = 'restoreJournal';

  /// `feeds` keys a restore writes: folders, subscriptions and read marks.
  static const feedsKeys = [
    'subscriptions',
    'custom_categories',
    'category_icons',
    'category_order',
    'readItemRefs',
  ];

  static const _version = 1;

  static Box get _feeds => Hive.box('feeds');

  /// Whether a restore is in progress or was cut short.
  static bool get pending => _feeds.containsKey(key);

  /// Records the pre-restore state. Completes once it is written; throws —
  /// with nothing changed — when it cannot be, or when an earlier restore
  /// was never resolved ([recover] first).
  static Future<void> begin() async {
    if (pending) {
      throw StateError('An interrupted restore must be recovered first');
    }
    final feeds = _feeds;
    await feeds.put(key, {
      'v': _version,
      'settings': Map<dynamic, dynamic>.of(Hive.box('settings').toMap()),
      'bookmarks': Map<dynamic, dynamic>.of(Hive.box('bookmarks').toMap()),
      'feeds': {
        for (final k in feedsKeys)
          if (feeds.containsKey(k)) k: feeds.get(k),
      },
    });
  }

  /// The commit point: the restored state stands.
  static Future<void> commit() => _feeds.delete(key);

  /// Puts back the recorded state and removes the record. False when there
  /// is nothing to roll back. A record this build cannot read is never
  /// removed or acted on: it throws [RestoreJournalUnreadable] and stays.
  static Future<bool> rollback() async {
    final feeds = _feeds;
    final raw = feeds.get(key);
    if (raw == null) return false;
    final problem = _problemOf(raw);
    if (problem != null) throw RestoreJournalUnreadable(problem);
    raw as Map;
    await debugRollbackHook?.call();
    for (final name in const ['settings', 'bookmarks']) {
      final box = Hive.box(name);
      await box.clear();
      await box.putAll(Map<dynamic, dynamic>.of(raw[name] as Map));
    }
    final before = raw['feeds'] as Map;
    for (final k in feedsKeys) {
      if (before.containsKey(k)) {
        await feeds.put(k, before[k]);
      } else {
        await feeds.delete(k);
      }
    }
    await feeds.delete(key);
    return true;
  }

  /// Why [raw] cannot be rolled back, or null when it can.
  static RestoreRecovery? _problemOf(Object? raw) {
    if (raw is Map && raw['v'] is int && raw['v'] != _version) {
      return RestoreRecovery.unsupported;
    }
    if (raw is! Map ||
        raw['v'] != _version ||
        raw['settings'] is! Map ||
        raw['bookmarks'] is! Map ||
        raw['feeds'] is! Map) {
      return RestoreRecovery.corrupted;
    }
    return null;
  }

  /// Entry-point recovery (UI isolate), after the boxes open and before
  /// anything reads them: rolls back a restore that process death cut
  /// short. Only [RestoreRecovery.none] and [RestoreRecovery.completed]
  /// allow normal startup ([RestoreRecovery.blocksStartup]); otherwise the
  /// record stays and the data must not be written until it is resolved —
  /// a later rollback would erase whatever was written meanwhile.
  static Future<RestoreRecovery> recover() async {
    final Object? raw;
    try {
      if (!pending) return RestoreRecovery.none;
      raw = _feeds.get(key);
    } catch (error) {
      debugPrint('RestoreJournal: storage unavailable');
      return RestoreRecovery.storageUnavailable;
    }
    final problem = _problemOf(raw);
    if (problem != null) {
      debugPrint(
        'RestoreJournal: record kept, cannot be read (${problem.name})',
      );
      return problem;
    }
    try {
      await rollback();
      debugPrint('RestoreJournal: interrupted restore undone');
      return RestoreRecovery.completed;
    } catch (error) {
      // The record stays: a retry, or the next start, tries again.
      debugPrint('RestoreJournal: recovery failed');
      return RestoreRecovery.failed;
    }
  }

  /// How a non-UI isolate must treat the boxes: [RestoreRecovery.pending]
  /// while a record exists (a restore runs in the app, or awaits recovery
  /// there) — never read or write the restored keys then.
  static RestoreRecovery get status {
    try {
      return pending ? RestoreRecovery.pending : RestoreRecovery.none;
    } catch (_) {
      return RestoreRecovery.storageUnavailable;
    }
  }

  /// The user's explicit choice to keep the current data when the record
  /// cannot be read ([RestoreRecovery.corrupted] or
  /// [RestoreRecovery.unsupported]). The record is not deleted: it moves to
  /// a quarantine key (evidence for support, never read by the app) and the
  /// boxes stay exactly as they are. Never called automatically.
  static Future<void> setAsideUnreadable() async {
    final feeds = _feeds;
    final raw = feeds.get(key);
    if (raw == null) return;
    if (_problemOf(raw) == null) {
      throw StateError('A readable record is rolled back, not set aside');
    }
    await feeds.put(
      '$quarantinePrefix${DateTime.now().toUtc().microsecondsSinceEpoch}',
      raw,
    );
    await feeds.delete(key);
  }

  /// Keys under which set-aside records are kept.
  static const quarantinePrefix = 'restoreJournalQuarantine.';
}

/// Outcome of [RestoreJournal.recover] (and [RestoreJournal.status]).
enum RestoreRecovery {
  /// No record: nothing was interrupted.
  none,

  /// An interrupted restore was rolled back; the record is gone.
  completed,

  /// A record exists and this isolate must not touch the restored keys
  /// (non-UI isolates; the app resolves it).
  pending,

  /// The rollback failed (e.g. storage full or unwritable); the record
  /// stays and a retry may succeed.
  failed,

  /// The record cannot be read; it stays (never deleted automatically).
  corrupted,

  /// The record was written by another version of the app; it stays.
  unsupported,

  /// The boxes could not be read at all.
  storageUnavailable;

  /// Normal writable startup is unsafe.
  bool get blocksStartup =>
      this != none && this != completed && this != pending;
}

/// A restore record this build cannot roll back.
class RestoreJournalUnreadable implements Exception {
  const RestoreJournalUnreadable(this.reason);
  final RestoreRecovery reason;
  @override
  String toString() => 'RestoreJournalUnreadable(${reason.name})';
}

/// Test seam: runs before a rollback writes; throwing fails it there.
@visibleForTesting
Future<void> Function()? debugRollbackHook;
