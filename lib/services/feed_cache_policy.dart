import 'package:hive_ce/hive.dart';
import 'package:meta/meta.dart' show visibleForTesting;

import 'list_snapshot_file_stub.dart'
    if (dart.library.io) 'list_snapshot_file_io.dart'
    as snapshot_file;

import '../models/feed_item.dart';
import 'feed_date_groups.dart';

/// Set to true beside `cachedItemsJson` by every writer that persists whole
/// feeds. Before it, the snapshot held only the offline cache members, so a
/// low-frequency feed came back trimmed and an HTTP 304 kept it that way.
const String wholeFeedSnapshotKey = 'cachedItemsWholeFeeds';

/// Hive key of the list snapshot before Phase 4 H (and still on the web).
const String legacyListSnapshotKey = 'cachedItemsJson';

/// The whole-feed list snapshot: from its own file where there is a file
/// system, else (web, or not yet moved) from the `feeds` box.
String? readListSnapshot(Box box) =>
    snapshot_file.readListSnapshotFile(box) ??
    box.get(legacyListSnapshotKey) as String?;

final _lastWritten = Expando<String>();

/// Test seam: list snapshot writes so far.
@visibleForTesting
int debugListSnapshotWrites = 0;

/// Persists the whole-feed list snapshot unless it already holds exactly
/// this one; returns whether it wrote.
///
/// Phase 4 H: in the box, every put is appended to `feeds.hive` and Hive
/// compacts only after 60 overwritten values, while a cold start reads the
/// whole file. With genuine list changes the file reached 16.7x the
/// snapshot over 100 refreshes (78.8 MB for a 4.7 MB list). The snapshot
/// now lives in its own file, replaced atomically: one copy on disk. The
/// Hive value is moved there on the first write. An unchanged snapshot is
/// never rewritten.
Future<bool> putListSnapshot(Box box, String encoded) async {
  if (!snapshot_file.listSnapshotFileSupported(box)) {
    if (box.get(wholeFeedSnapshotKey) == true &&
        box.get(legacyListSnapshotKey) == encoded) {
      return false;
    }
    await box.putAll({
      legacyListSnapshotKey: encoded,
      wholeFeedSnapshotKey: true,
    });
    debugListSnapshotWrites++;
    return true;
  }
  final current = _lastWritten[box] ?? snapshot_file.readListSnapshotFile(box);
  final moved = !box.containsKey(legacyListSnapshotKey);
  if (moved && box.get(wholeFeedSnapshotKey) == true && current == encoded) {
    _lastWritten[box] = encoded;
    return false;
  }
  await snapshot_file.writeListSnapshotFile(box, encoded);
  debugListSnapshotWrites++;
  _lastWritten[box] = encoded;
  if (box.get(wholeFeedSnapshotKey) != true) {
    await box.put(wholeFeedSnapshotKey, true);
  }
  if (!moved) await box.delete(legacyListSnapshotKey);
  return true;
}

/// Removes the list snapshot, wherever it is (cache clear, reset).
Future<void> clearListSnapshot(Box box) async {
  _lastWritten[box] = null;
  await snapshot_file.deleteListSnapshotFile(box);
  await box.delete(legacyListSnapshotKey);
}

/// Pure helpers for merging and bounding the durable article cache.
class FeedCachePolicy {
  /// A snapshot written before [wholeFeedSnapshotKey] may hold a fraction of
  /// a feed: its validators must not turn the next fetch into a 304.
  static bool isTrimmedLegacySnapshot({
    required Object? snapshot,
    required Object? wholeFeedMarker,
  }) => snapshot != null && wholeFeedMarker != true;

  /// Shared foreground preview/final merge. Pending, failed and 304 feeds
  /// retain their snapshot; only fresh bodies replace a feed's articles.
  /// Subscription and bookmark inputs are evaluated by the caller at apply time.
  static List<FeedItem> mergeVisibleFeeds({
    required Iterable<FeedItem> existingItems,
    required Map<String, List<FeedItem>> freshItemsByFeed,
    required Iterable<String> subscribedFeedUrls,
    required Iterable<FeedItem> bookmarkedItems,
    required DateTime now,
  }) {
    final merged = mergeFreshFeeds(
      existingItems: existingItems,
      freshItemsByFeed: freshItemsByFeed,
      subscribedFeedUrls: subscribedFeedUrls,
    );
    final seen = <(String, String)>{};
    final items = [
      for (final item in merged)
        if (seen.add((item.feedUrl, item.id))) item,
    ];
    for (final saved in bookmarkedItems) {
      if (seen.add((saved.feedUrl, saved.id))) items.add(saved);
    }
    sortByEffectivePubDateDesc(items, now);
    return items;
  }

  /// Replaces only feeds present in [freshItemsByFeed]. Failed and 304 feeds
  /// are omitted by callers, so their existing articles survive unchanged.
  static List<FeedItem> mergeFreshFeeds({
    required Iterable<FeedItem> existingItems,
    required Map<String, List<FeedItem>> freshItemsByFeed,
    required Iterable<String> subscribedFeedUrls,
  }) {
    final subscribed = subscribedFeedUrls.toSet();
    final groups = <String, List<FeedItem>>{
      for (final url in subscribed) url: <FeedItem>[],
    };
    for (final item in existingItems) {
      groups[item.feedUrl]?.add(item);
    }
    for (final entry in freshItemsByFeed.entries) {
      if (groups.containsKey(entry.key)) {
        groups[entry.key] = List<FeedItem>.of(entry.value);
      }
    }
    final seen = <(String, String)>{};
    return [
      for (final url in subscribed)
        for (final item in groups[url] ?? const <FeedItem>[])
          if (seen.add((item.feedUrl, item.id))) item,
    ];
  }
}
