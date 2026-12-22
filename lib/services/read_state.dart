import 'dart:convert';

import '../models/feed_item.dart';
import 'feed_list_filter.dart';

/// Read marks per source instance `(feedUrl, id)`: two feeds sharing a GUID
/// are different articles. Legacy global `readItemIds` stay untouched on
/// disk; each legacy id binds once, to the instances present when it is
/// first seen, so a later source with the same GUID inherits nothing.
///
/// Google News replaces a story's id over time (#75), so reading one marks
/// the story too, per feed; [bindStories] passes that on to new ids.
class ReadState {
  ReadState._(this._refs, this._pending, [Set<String>? storyFeeds])
    : _storyFeeds = storyFeeds ?? {};

  /// [stored] is the persisted `readItemRefs` value; null means first run on
  /// this schema, so every legacy id starts as unresolved history.
  factory ReadState.migrate({
    required Iterable<String> legacyIds,
    required Map<dynamic, dynamic>? stored,
  }) {
    if (stored == null) return ReadState._({}, legacyIds.toSet());
    return ReadState._(
      {
        for (final ref in stored['refs'] as List? ?? const [])
          ?_decode(ref.toString()),
      },
      {
        for (final id in stored['pendingLegacy'] as List? ?? const [])
          id.toString(),
      },
      {for (final url in stored['storyFeeds'] as List? ?? const []) '$url'},
    );
  }

  /// Marks held as records in memory — checked per item on every filter
  /// pass — and JSON-encoded only on disk.
  final Set<(String, String)> _refs;
  final Set<String> _pending;

  /// Google News feeds whose marks from before stories were marked have been
  /// taken over. Once per feed, as a first list can lack some feeds; once
  /// only, as a copy outside the view keeps its own mark when the story is
  /// set back to unread, and must not read it again.
  final Set<String> _storyFeeds;

  /// Typed, collision-free instance key as stored on disk.
  static String keyOf(String feedUrl, String id) => jsonEncode([feedUrl, id]);
  static (String, String) _key(FeedItem item) => (item.feedUrl, item.id);

  /// The mark of [item]'s Google News story, null for any other article.
  /// Stored like an instance mark; the prefix is no id Google News issues.
  static (String, String)? _storyKey(FeedItem item) {
    if (articleKey(item) case final GoogleNewsStory story) {
      final (headline, year, month, day) = story;
      return (item.feedUrl, 'gnews:$year-$month-$day:$headline');
    }
    return null;
  }

  /// Every mark reading [item] sets: its own and its story's.
  static List<(String, String)> refsOf(FeedItem item) => [
    _key(item),
    ?_storyKey(item),
  ];

  static (String, String)? _decode(String stored) {
    try {
      final parts = jsonDecode(stored);
      if (parts is List && parts.length == 2) {
        final [feedUrl, id] = parts;
        if (feedUrl is String && id is String) return (feedUrl, id);
      }
    } on FormatException {
      // Not an instance key — dropped.
    }
    return null;
  }

  Set<String> get pendingLegacy => Set.unmodifiable(_pending);

  bool isRead(FeedItem item) => _refs.contains(_key(item));

  /// Returns whether the state changed.
  bool mark(FeedItem item, {required bool read}) {
    var changed = false;
    for (final ref in refsOf(item)) {
      changed = (read ? _refs.add(ref) : _refs.remove(ref)) || changed;
    }
    return changed;
  }

  /// Every mark as `(feedUrl, id)`.
  Set<(String, String)> get refs => Set.unmodifiable(_refs);

  /// Adds marks by reference — they need not be loaded. Returns whether
  /// anything changed.
  bool markRefs(Iterable<(String, String)> refs) {
    final before = _refs.length;
    _refs.addAll(refs);
    return _refs.length != before;
  }

  /// Binds unresolved legacy ids to the instances of [items]. Every instance
  /// of an id in this batch inherits the mark — that is how they looked
  /// before the migration. Returns whether anything changed.
  bool bindLegacy(Iterable<FeedItem> items) {
    if (_pending.isEmpty) return false;
    final bound = <String>{};
    for (final item in items) {
      if (!_pending.contains(item.id)) continue;
      _refs.add(_key(item));
      bound.add(item.id);
    }
    _pending.removeAll(bound);
    return bound.isNotEmpty;
  }

  /// Marks those of [items] read whose Google News story is, under whatever
  /// id, but for the instances [keepUnread]. Run once per new list, so
  /// [isRead] stays a single lookup. Returns whether anything changed.
  bool bindStories(
    List<FeedItem> items, {
    Set<(String, String)> keepUnread = const {},
  }) {
    final newFeeds = <String>{};
    for (final item in items) {
      if (_storyFeeds.contains(item.feedUrl)) continue;
      final story = _storyKey(item);
      if (story == null) continue;
      newFeeds.add(item.feedUrl);
      if (isRead(item)) _refs.add(story);
    }
    _storyFeeds.addAll(newFeeds);
    var changed = newFeeds.isNotEmpty;
    for (final item in items) {
      if (isRead(item) || keepUnread.contains(_key(item))) continue;
      final story = _storyKey(item);
      if (story == null || !_refs.contains(story)) continue;
      changed = _refs.add(_key(item)) || changed;
    }
    return changed;
  }

  /// Above [cap] marks, keeps only marks of still-reachable [live] items.
  void prune({required Iterable<FeedItem> live, required int cap}) {
    if (_refs.length <= cap) return;
    final keep = {for (final item in live) ...refsOf(item)};
    _refs.removeWhere((ref) => !keep.contains(ref));
  }

  void clear() {
    _refs.clear();
    _pending.clear();
    _storyFeeds.clear();
  }

  Map<String, Object> toStored() => {
    'version': 1,
    'refs': [for (final (feedUrl, id) in _refs) keyOf(feedUrl, id)],
    'pendingLegacy': _pending.toList(),
    'storyFeeds': _storyFeeds.toList(),
  };
}
