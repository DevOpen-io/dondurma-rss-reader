import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

import 'article_media_store.dart';
import 'article_record_store.dart';
import 'feed_cache_policy.dart';
import 'lifecycle_gate.dart';
import 'observed_article_store.dart';
import 'temp_cache_membership.dart';

/// Factory reset as a journaled lifecycle transaction. The reset intent is
/// durable before any personal data is deleted; each stage is idempotent and
/// acknowledged; an interrupted reset is finished by [recover] at the next
/// start, before any provider or background task reads storage.
abstract final class AppResetService {
  static const bookmarks = 'bookmarks';
  static const subscriptions = 'subscriptions';
  static const feeds = 'feeds';
  static const settings = 'settings';

  /// The full app reset, in the settings-screen order.
  static const allStages = [bookmarks, subscriptions, feeds, settings];

  /// [start] reporting only whether the reset completed.
  static Future<bool> run(
    LifecycleGate? gate,
    List<(String, Future<void> Function())> stages,
  ) async => await start(gate, stages) == ResetOutcome.completed;

  /// Runs [stages] (name → action) under [gate] as one journaled reset.
  ///
  /// [onStarted] runs once the reset intent is durable and before the
  /// first stage deletes anything — callers drop their in-memory state
  /// there, never earlier: when the reset cannot even begin (the gate is
  /// unavailable, the journal cannot be written), nothing was deleted and
  /// [ResetOutcome.notStarted] tells the caller to keep everything as it
  /// is. A stage that fails after the start leaves the reset
  /// [ResetOutcome.pending]: new work stays blocked and [recover] finishes
  /// it at the next start. Ungated (null, unit tests) runs the stages in
  /// order; a failure there is reported as pending.
  static Future<ResetOutcome> start(
    LifecycleGate? gate,
    List<(String, Future<void> Function())> stages, {
    void Function()? onStarted,
  }) async {
    if (gate == null) {
      onStarted?.call();
      try {
        for (final (_, action) in stages) {
          await action();
        }
        return ResetOutcome.completed;
      } catch (error) {
        debugPrint('AppResetService: reset stage failed: $error');
        return ResetOutcome.pending;
      }
    }
    final names = [for (final (name, _) in stages) name];
    LifecycleReset reset;
    try {
      reset = await gate.beginReset(cleanupStages: names);
    } on LifecycleUnavailable catch (error) {
      debugPrint('AppResetService: reset could not start: $error');
      return ResetOutcome.notStarted;
    } on LifecycleResetPending {
      // An earlier reset never finished: complete it, then start this one.
      // Its stages may already have deleted data, so a failure from here
      // on is never reported as "nothing deleted".
      try {
        await recover(gate);
        reset = await gate.beginReset(cleanupStages: names);
      } catch (error) {
        debugPrint('AppResetService: earlier reset still pending: $error');
        return ResetOutcome.pending;
      }
    } catch (error) {
      debugPrint('AppResetService: reset could not start: $error');
      return ResetOutcome.notStarted;
    }
    onStarted?.call();
    try {
      for (final (name, action) in stages) {
        await gate.performCleanupStage(reset, name, action);
      }
      await gate.completeReset(reset);
      return ResetOutcome.completed;
    } catch (error) {
      debugPrint('AppResetService: reset left pending: $error');
      return ResetOutcome.pending;
    }
  }

  /// The settings-screen factory reset: every stage's disk cleanup, with the
  /// feed provider's own storage stage (its injected stores) for [feeds].
  static List<(String, Future<void> Function())> appStages({
    required Future<void> Function() feedStorage,
  }) {
    final disk = diskStages();
    return [
      for (final name in allStages)
        (name, name == feeds ? feedStorage : disk[name]!),
    ];
  }

  /// Finishes an interrupted reset with provider-free disk cleanup. Call at
  /// every entry point after Hive boxes open and before they are read.
  static Future<void> recover(LifecycleGate gate) =>
      gate.recoverPendingReset(cleanupStages: diskStages());

  /// Provider-free, idempotent disk cleanup for every stage name ever used.
  static Map<String, Future<void> Function()> diskStages() => {
    bookmarks: () => Hive.box('bookmarks').clear(),
    subscriptions: () => Hive.box('feeds').delete('subscriptions'),
    feeds: wipeFeedStorage,
    settings: () => Hive.box('settings').clear(),
  };

  /// Feed-side storage: cache box, durable records, observation history and
  /// the managed media pool. Throws when a sidecar wipe fails, so the stage
  /// is retried instead of acknowledged.
  static Future<void> wipeFeedStorage({ObservedArticleStore? observed}) async {
    final box = Hive.box('feeds');
    Future<void> bumpCacheEpoch() => box.put(
      tempCacheEpochKey,
      DateTime.now().toUtc().microsecondsSinceEpoch,
    );
    await bumpCacheEpoch(); // fence bg writers before the wipe…
    await box.clear();
    // The list snapshot lives in its own file (Phase 4 H).
    await clearListSnapshot(box);
    await bumpCacheEpoch(); // …and after — clear() erased the first bump.
    final archived = await ArticleRecordStore.of(box).wipeAll();
    final history = await (observed ?? ObservedArticleStore.forBox(box))
        .wipeAll();
    // Web has no file system, so no managed media pool exists there.
    if (!kIsWeb) await ArticleMediaStore().deleteAllManaged();
    if (!archived || !history) {
      throw StateError('Feed sidecar wipe failed');
    }
  }
}

/// How a factory reset ended; see [AppResetService.start].
enum ResetOutcome {
  /// Every stage ran and the reset is acknowledged.
  completed,

  /// The reset began (its intent is durable) but a stage failed; it stays
  /// pending, blocks new work and is finished at the next start.
  pending,

  /// The reset could not begin; nothing was deleted.
  notStarted,
}
