import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:workmanager/workmanager.dart';

import '../models/feed_item.dart';
import '../models/feed_subscription.dart';
import 'article_identity.dart';
import 'article_preparation_service.dart';
import 'feed_backoff.dart';
import 'feed_schedule.dart';
import 'article_record_store.dart';
import 'temp_cache_membership.dart';
import 'feed_cache_policy.dart';
import 'feed_fetch_metadata.dart';
import 'feed_service.dart';
import '../utils/async_semaphore.dart';
import '../utils/host_pacer.dart';
import 'full_text_extraction_service.dart';
import 'app_lifecycle_gate.dart';
import 'storage_owner.dart';
import 'restore_journal.dart';
import 'notification_delivery_policy.dart';
import 'notification_service.dart';
import 'observed_article_store.dart';
import 'widget_update_service.dart';

/// Unique name of the periodic background fetch task.
const String _bgTaskName = 'rss_bg_fetch';

/// WorkManager dispatcher entry-point. Runs in a background isolate, so it must
/// be a top-level function annotated with @pragma('vm:entry-point').
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // The app is alive in this process: it runs the pass on its own boxes.
    // Opening them here too would corrupt them.
    if (await StorageOwner.handOffToUi()) return true;
    StorageOwner.enterBackground();
    try {
      await Hive.initFlutter();
      await Future.wait([
        Hive.openBox('settings'),
        Hive.openBox('feeds'),
        Hive.openBox('bookmarks'),
      ]);
      // This isolate's gate; an interrupted reset finishes before any read.
      await installAppLifecycleGate();
      // A restore journal means a restore is running in the app (a slow
      // handoff can leave both alive) or was cut short: never roll it back
      // from here, and never read its half-written boxes. The app's next
      // start rolls an interrupted one back; this pass is simply skipped.
      if (RestoreJournal.pending) {
        debugPrint('[WM] restore pending — skipping this pass');
      } else {
        await runBgFetch();
      }
    } catch (e) {
      debugPrint('[WM] task error: $e');
    } finally {
      StorageOwner.leaveBackground();
    }
    // Always report success — a failed fetch shouldn't trigger WorkManager's
    // exponential backoff retry; the next periodic run will try again.
    return true;
  });
}

/// A publication of the background pass: refused once the app's UI
/// isolate has appeared (it owns the boxes then). Checked again after the
/// lifecycle gate is held — waiting for it can take as long as the app
/// waits for this task to let go (both 10 s), and a write starting then
/// would run beside the app's (TH-026).
@visibleForTesting
Future<bool> publishFromBackground(
  LifecycleGate? gate,
  LifecycleTicket? ticket,
  Future<void> Function() action,
) async {
  if (StorageOwner.uiAppeared) return false;
  var ran = false;
  final published = await publishInEra(gate, ticket, () async {
    if (StorageOwner.uiAppeared) return;
    ran = true;
    await action();
  });
  return published && ran;
}

/// Registers the periodic background fetch task. Idempotent — `keep` policy
/// means re-registering on every launch never resets an existing schedule.
Future<void> registerBgFetch() async {
  await Workmanager().registerPeriodicTask(
    _bgTaskName,
    _bgTaskName,
    frequency: const Duration(minutes: 15),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}

/// Fetches all subscribed feeds and fires a notification for new articles.
///
/// Safe to call from both the foreground service isolate and the main isolate
/// (Hive handles re-initialization and already-open boxes gracefully).
Future<void> runBgFetch() async {
  try {
    // The task's lifecycle ticket is captured before any input is read or
    // request sent: everything it publishes later belongs to this era, and
    // a reset in between turns those publications into no-ops.
    final gate = LifecycleGate.current;
    final LifecycleTicket? ticket;
    try {
      ticket = await gate?.beginWork();
    } on LifecycleResetPending {
      debugPrint('[BG] reset pending — skipping this pass');
      return;
    }
    // The app opened mid-pass: it owns the boxes now, this pass writes
    // nothing more.
    Future<bool> publish(Future<void> Function() action) =>
        publishFromBackground(gate, ticket, action);

    await Hive.initFlutter();
    await Future.wait([
      Hive.openBox('settings'),
      Hive.openBox('feeds'),
      Hive.openBox('bookmarks'),
    ]);
    await NotificationService.instance.init();

    final settingsBox = Hive.box('settings');
    final feedsBox = Hive.box('feeds');
    // Write fences captured with the inputs, not after HTTP: an epoch read
    // late would license old responses into a newer era.
    final cacheEpoch = feedsBox.get(tempCacheEpochKey);
    final records = ArticleRecordStore.of(feedsBox);
    final recordEpoch = await records.currentEpoch();
    // Read-only in this isolate — bookmark ids exclude articles from temp
    // slots so a saved article never consumes a transient one (#37).
    final bookmarksBox = Hive.box('bookmarks');
    final bookmarkedIds =
        (bookmarksBox.get('bookmarkedItemIds') as List<dynamic>?)
            ?.cast<String>()
            .toSet() ??
        const <String>{};
    // Bookmarked articles ride the transient snapshot uncounted — including
    // ones whose feeds are no longer subscribed, which the merge below would
    // otherwise evict (#37).
    var bookmarkedItems = const <FeedItem>[];
    try {
      bookmarkedItems = <FeedItem>[
        for (final entry
            in (jsonDecode(
                  bookmarksBox.get('bookmarkedItemsJson') as String? ?? '[]',
                )
                as List<dynamic>))
          FeedItem.fromJson(entry as Map<String, dynamic>),
      ];
    } catch (_) {
      // Malformed persisted bookmarks degrade to none rather than failing
      // the whole background pass.
    }

    debugPrint('[BG] task started');

    // Delivery settings never short-circuit observation/synchronization.
    final bool notificationsEnabled = settingsBox.get(
      'notificationsEnabled',
      defaultValue: true,
    );
    final String digestMode = settingsBox.get(
      'digestMode',
      defaultValue: 'instant',
    );
    final bool quietHoursEnabled = settingsBox.get(
      'quietHoursEnabled',
      defaultValue: true,
    );
    final int quietStart = settingsBox.get('quietHoursStart', defaultValue: 22);
    final int quietEnd = settingsBox.get('quietHoursEnd', defaultValue: 7);

    // Read subscriptions
    final String? subsData = feedsBox.get('subscriptions');
    if (subsData == null) return;
    final List<dynamic> subsList = jsonDecode(subsData);
    final subscriptions = subsList
        .map((e) => FeedSubscription.fromJson(e))
        .toList();
    if (subscriptions.isEmpty) return;

    // Feed URLs where notifications are muted
    final mutedUrls = subscriptions
        .where((s) => !s.notificationsEnabled)
        .map((s) => s.url)
        .toSet();

    // Fetch all feeds — at learned redirect URLs when the foreground learned
    // one, so background passes skip the 301 hop too.
    final redirects = FeedFetchMetadata.loadRedirects(feedsBox);
    // Shared cooldown policy — deadlines written by the foreground refresher
    // are honored here, and limits hit here are persisted back so the next
    // foreground pass does not re-hammer a rate-limited feed either.
    final backoff = FeedBackoff()..loadSlots(feedsBox);
    final schedule = FeedSchedule()..loadSlots(feedsBox);
    final validators = <String, dynamic>{};
    try {
      // An older version's trimmed snapshot: fetch every feed in full once.
      final trimmedSnapshot = FeedCachePolicy.isTrimmedLegacySnapshot(
        snapshot: readListSnapshot(feedsBox),
        wholeFeedMarker: feedsBox.get(wholeFeedSnapshotKey),
      );
      if (!trimmedSnapshot) {
        validators.addAll(FeedFetchMetadata.loadValidators(feedsBox));
      }
    } catch (_) {}

    final feedService = FeedService();
    // Same bounded concurrency as the foreground refresher — an unbounded
    // fan-out on constrained devices trips TCP resets and rate limiters.
    // The pacer additionally serializes same-host fetches: several
    // subreddits must not burst reddit.com even within the cap. This
    // isolate owns its schedule; cross-isolate coordination is carried
    // by the persisted `feedBackoffUntil` cooldowns.
    final semaphore = AsyncSemaphore(5);
    final pacer = HostPacer();
    final results = await Future.wait(
      subscriptions.map((sub) async {
        // A feed inside its cooldown, or whose own refresh interval is not
        // up (#68), keeps its durable articles — the merge only replaces
        // feeds with an authoritative fresh response anyway.
        if (backoff.isBackedOff(
              sub.url,
              DateTime.now(),
              fetchUrl: redirects[sub.url],
            ) ||
            !schedule.isDue(sub, DateTime.now())) {
          return (
            subscription: sub,
            items: <FeedItem>[],
            succeeded: false,
            fresh: false,
            allowInitialization: false,
          );
        }
        await semaphore.acquire();
        final fetchUrl = redirects[sub.url] ?? sub.url;
        try {
          await pacer.pace(fetchUrl);
          // Recheck after the queue wait: a same-host sibling may have
          // learned a 429 while this request waited its turn — a spacing
          // gap alone does not mean the previous request finished.
          if (backoff.isBackedOff(
            sub.url,
            DateTime.now(),
            fetchUrl: fetchUrl,
          )) {
            return (
              subscription: sub,
              items: <FeedItem>[],
              succeeded: false,
              fresh: false,
              allowInitialization: false,
            );
          }
          final v = validators[sub.url];
          final result = await feedService.fetchFeed(
            fetchUrl,
            sub.category,
            etag: v?['etag'] as String?,
            lastModified: v?['lastModified'] as String?,
          );
          backoff.recordSuccess(sub.url);
          schedule.recordFetch(sub.url, DateTime.now());
          if (result.etag != null || result.lastModified != null) {
            validators[sub.url] = {
              'etag': result.etag,
              'lastModified': result.lastModified,
            };
          } else if (!result.notModified) {
            validators.remove(sub.url);
          }
          return (
            subscription: sub,
            items: fetchUrl == sub.url
                ? result.items
                // Re-tag learned-URL items to canonical — the merge below is
                // keyed by subscription URL.
                : result.items
                      .map((i) => i.copyWith(feedUrl: sub.url))
                      .toList(),
            succeeded: true,
            fresh: !result.notModified,
            allowInitialization: !result.notModified,
          );
        } catch (e) {
          debugPrint('[BG] fetch failed for ${sub.url}: $e');
          backoff.recordFailure(sub.url, e, DateTime.now(), fetchUrl: fetchUrl);
          return (
            subscription: sub,
            items: <FeedItem>[],
            succeeded: false,
            fresh: false,
            allowInitialization: false,
          );
        } finally {
          semaphore.release();
        }
      }),
    );
    feedService.dispose();
    await publish(() async {
      await FeedFetchMetadata.saveValidators(feedsBox, validators);
      await backoff.saveSlot(feedsBox, FeedBackoff.backgroundSlot);
      await schedule.saveSlot(
        feedsBox,
        FeedSchedule.backgroundSlot,
        subscriptions.map((s) => s.url),
      );
    }).catchError((_) => false);

    final allItems = results.expand((result) => result.items).toList();
    debugPrint('[BG] fetched ${allItems.length} items total');

    final observedStore = ObservedArticleStore.forBox(feedsBox);
    final claimedItems = <FeedItem>[];
    for (final result in results) {
      if (!result.succeeded) continue;
      final claim = await observedStore.claimFeedBatch(
        feedUrl: result.subscription.url,
        observationEpoch: result.subscription.notificationEpoch,
        items: result.items,
        allowInitialization: result.allowInitialization,
        ticket: ticket,
      );
      claimedItems.addAll(claim.claimedItems);
    }

    // Replace only feeds with an authoritative fresh response. Failed and 304
    // feeds retain their durable articles.
    final freshItemsByFeed = <String, List<FeedItem>>{
      for (final result in results)
        if (result.succeeded && result.fresh)
          result.subscription.url: result.items,
    };
    if (freshItemsByFeed.isNotEmpty) {
      final merged = FeedCachePolicy.mergeFreshFeeds(
        existingItems: _readBgCache(feedsBox),
        freshItemsByFeed: freshItemsByFeed,
        subscribedFeedUrls: subscriptions.map((sub) => sub.url),
      );
      final persisted = await _persistBgCache(
        feedsBox,
        records,
        settingsBox,
        merged,
        subscriptions,
        bookmarkedIds,
        bookmarkedItems,
        pacer,
        backoff,
        cacheEpoch: cacheEpoch,
        recordEpoch: recordEpoch,
        publish: publish,
      );
      if (persisted != null) {
        await WidgetUpdateService.updateFeedWidgets(persisted);
      }
    }

    final newItems = NotificationDeliveryPolicy.eligibleItems(
      claimedItems: claimedItems,
      notificationsEnabled: notificationsEnabled,
      digestMode: digestMode,
      quietHoursEnabled: quietHoursEnabled,
      quietHoursStart: quietStart,
      quietHoursEnd: quietEnd,
      mutedFeedUrls: mutedUrls,
    );

    // Deliver claimed notifications BEFORE any long-running work — a task
    // killed mid-preparation must not lose articles the durable claim already
    // marked as delivered.
    debugPrint('[BG] ${newItems.length} new items, sending notification');
    if (newItems.isNotEmpty) {
      // Sort newest-first so the notification headline and its tap target are
      // the most recent article — `allItems` arrives in feed-iteration order,
      // not by date, so `.first` would otherwise be an arbitrary new item.
      newItems.sort((a, b) => b.pubDate!.compareTo(a.pubDate!));

      final latestJson = jsonEncode(newItems.first.toJson());
      await NotificationService.instance.showNewArticlesNotification(
        newItems: newItems,
        latestItemJson: latestJson,
      );
    }

    // Permitted background opportunity: prepare durable offline work, but
    // only when the current transport is unmetered — Workmanager's plain
    // `connected` constraint does not distinguish transport cost. Progress is
    // durable, so a task killed mid-sweep simply resumes next time.
    final connectivity = await Connectivity().checkConnectivity();
    // A task whose era ended has no business starting new downloads.
    if (ArticlePreparationService.unmeteredNetwork(connectivity) &&
        await publish(() async {})) {
      // Inside this isolate all same-host traffic shares one schedule
      // and one cooldown policy — feed fetches above, article
      // extraction, and media downloads. (Extraction is a singleton
      // here, so its pacer/backoff are assigned, not injected.)
      FullTextExtractionService.instance.pacer = pacer;
      FullTextExtractionService.instance.backoff = backoff;
      final preparation = ArticlePreparationService(
        recordStore: records,
        hostPacer: pacer,
        backoff: backoff,
      );
      try {
        await preparation.preparePending(unmetered: true);
      } finally {
        preparation.dispose();
        // Page/media 429s during the sweep recorded new host cooldowns
        // in memory — persist them to this isolate's slot before the
        // task ends, merging both slots first so a concurrent
        // foreground write isn't dropped.
        await publish(() async {
          // A malformed foreground slot is skipped, never suppressing this
          // write — the prep-learned cooldown would be lost.
          await backoff.saveSlot(feedsBox, FeedBackoff.backgroundSlot);
        }).catchError((_) => false);
      }
    }
  } catch (e) {
    debugPrint('Background fetch error: $e');
  }
}

/// Recomputes temp membership and persists the transient snapshot under the
/// same contract as the foreground (#37): global newest-N unique,
/// non-bookmarked, keyword-clean members; bookmarked items ride along
/// uncounted so they stay browsable offline. Returns null when the task's
/// era ended before the snapshot could publish.
Future<List<FeedItem>?> _persistBgCache(
  Box feedsBox,
  ArticleRecordStore store,
  Box settingsBox,
  List<FeedItem> items,
  List<FeedSubscription> subscriptions,
  Set<String> bookmarkedIds,
  List<FeedItem> bookmarkedItems,
  HostPacer pacer,
  FeedBackoff backoff, {
  required Object? cacheEpoch,
  required int recordEpoch,
  required Future<bool> Function(Future<void> Function()) publish,
}) async {
  final int limit = settingsBox.get('offlineCacheLimit', defaultValue: 50);
  final autoFullText = settingsBox.get('autoFullText', defaultValue: false);
  final globalKeywords =
      (settingsBox.get('globalExcludedKeywords') as List<dynamic>?)
          ?.cast<String>() ??
      const <String>[];

  final preparation = ArticlePreparationService(
    recordStore: store,
    hostPacer: pacer,
    backoff: backoff,
  );
  final membership = TempCacheMembership(
    records: store,
    preparation: preparation,
  );
  // [cacheEpoch] fences against a foreground cache wipe: the key changes
  // under clearCache/factoryReset (the foreground's in-memory generation
  // can't reach here). [recordEpoch] fences every record mutation this
  // isolate issues, so a reset landing mid-pass rejects them all. Both were
  // captured before the task's HTTP started.

  // Bookmark verdict per instance: saved snapshots, plus legacy ID-only
  // memberships (no source recorded) for any instance of that id.
  final bookmarkedRefs = {for (final b in bookmarkedItems) ArticleRef.of(b)};
  final snapshotIds = {for (final b in bookmarkedItems) b.id};
  final legacyOnly = {
    for (final id in bookmarkedIds)
      if (!snapshotIds.contains(id)) ArticleIdentity.normalizeItemId(id) ?? id,
  };
  bool isBookmarked(ArticleRef ref) =>
      bookmarkedRefs.contains(ref) || legacyOnly.contains(ref.id);

  try {
    await membership.reconcile(
      items: items,
      isBookmarked: isBookmarked,
      subscribedFeedUrls: subscriptions.map((s) => s.url),
      globalKeywords: globalKeywords,
      feedKeywordsMap: {
        for (final sub in subscriptions)
          if (sub.excludedKeywords.isNotEmpty) sub.url: sub.excludedKeywords,
      },
      feedOnlyKeywordsMap: {
        for (final sub in subscriptions)
          if (sub.onlyKeywords.isNotEmpty) sub.url: sub.onlyKeywords,
      },
      limit: limit,
      fullTextFor: (feedUrl) => effectiveFullTextFor(
        subscriptions,
        feedUrl,
        autoFullText: autoFullText,
      ),
      epoch: recordEpoch,
    );
    // Same lifecycle hygiene as the foreground pass — dropped members'
    // bytes are collected here too. The bookmark reconcile is deliberately
    // NOT run here: this isolate's bookmarkedIds is stale at box-open
    // granularity, and a wrongly-stripped live claim loses user data while
    // a wrongly-kept stale one self-heals on the next foreground sweep.
    await preparation.sweepCleanup();
  } finally {
    preparation.dispose();
  }

  // Snapshot = the whole fresh merge, not just the offline members, plus
  // bookmarked articles the merge dropped (unsubscribed feeds): the next
  // start rebuilds the list from it and a 304 keeps what was saved (#37).
  final inMerge = items.map((e) => (e.feedUrl, e.id)).toSet();
  final snapshot = [
    ...items,
    for (final item in bookmarkedItems)
      if (inMerge.add((item.feedUrl, item.id))) item,
  ];
  // Two fences before the snapshot write: the persisted cache epoch is a
  // best-effort check (this isolate's box view may be stale), so the
  // record lifecycle epoch — always a fresh disk read — is the real one.
  // A mismatch means a clear/reset landed mid-task: return EMPTY, not the
  // wiped-era snapshot — the caller publishes this to the widget and must
  // not resurrect articles the reset just removed. The put publishes under
  // the task's lifecycle ticket; a stale ticket returns null (no publish).
  List<FeedItem>? published;
  await publish(() async {
    if (feedsBox.get(tempCacheEpochKey) != cacheEpoch ||
        await store.currentEpoch() != recordEpoch) {
      published = const <FeedItem>[];
      return;
    }
    final maps = snapshot.map((e) => e.toJson()).toList();
    await putListSnapshot(feedsBox, jsonEncode(maps));
    published = snapshot;
  });
  return published;
}

List<FeedItem> _readBgCache(Box feedsBox) {
  final raw = readListSnapshot(feedsBox);
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((entry) => FeedItem.fromJson(entry as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return const [];
  }
}
