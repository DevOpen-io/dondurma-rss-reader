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
  /// is nothing to roll back. A record this version cannot read is logged
  /// and removed without touching the boxes — it holds nothing usable, and
  /// the current data stays as it is.
  static Future<bool> rollback() async {
    final feeds = _feeds;
    final raw = feeds.get(key);
    if (raw == null) return false;
    if (raw is! Map ||
        raw['v'] != _version ||
        raw['settings'] is! Map ||
        raw['bookmarks'] is! Map ||
        raw['feeds'] is! Map) {
      debugPrint('RestoreJournal: unreadable record dropped; data unchanged');
      await feeds.delete(key);
      return false;
    }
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

  /// Entry-point recovery (UI and background isolates), after the boxes
  /// open and before anything reads them: rolls back a restore that
  /// process death cut short. Returns whether it rolled one back.
  static Future<bool> recover() async {
    if (!pending) return false;
    try {
      final rolledBack = await rollback();
      if (rolledBack) debugPrint('RestoreJournal: interrupted restore undone');
      return rolledBack;
    } catch (error) {
      // The record stays: the next start tries again.
      debugPrint('RestoreJournal: recovery failed, will retry: $error');
      return false;
    }
  }
}
