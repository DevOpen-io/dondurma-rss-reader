// How close list filtering is to the work it cannot avoid.
//
// Run: BENCH_OUT=<file.json> flutter test tool/benchmarks/floor/filter_floor_bench_test.dart
//
// For 10,000 items and the same two keyword rules as core_bench:
//   actual        applyFeedFilters (what the list runs)
//   work_floor    each rule's RegExp tested once on each title + summary —
//                 a keyword filter must look at every text at least once
//   scan_floor    every character of every text read once — the least
//                 any keyword matcher can do
//   touch_floor   reading each item's fields, no matching at all
// Host VM (JIT), 3 warm-ups + 30 runs each.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';

List<FeedItem> _items(int n) {
  final rnd = Random(7);
  const words = ['feed', 'local', 'reader', 'offline', 'privacy', 'river'];
  String body() =>
      List.generate(45, (_) => words[rnd.nextInt(words.length)]).join(' ');
  return [
    for (var i = 0; i < n; i++)
      FeedItem(
        id: 'g-$i',
        siteName: 'Site ${i % 200}',
        title: 'Headline $i about ${i % 3 == 0 ? 'privacy' : 'weather'}',
        description: body(),
        link: 'https://site${i % 200}.example/post/$i',
        feedUrl: 'https://feed${i % 200}.example/rss',
        category: 'Cat ${i % 12}',
      ),
  ];
}

Map<String, Object?> _bench(String name, int Function() body) {
  for (var i = 0; i < 3; i++) {
    body();
  }
  final samples = <int>[];
  var sink = 0;
  for (var i = 0; i < 30; i++) {
    final sw = Stopwatch()..start();
    sink ^= body();
    samples.add(sw.elapsedMicroseconds);
  }
  samples.sort();
  return {
    'name': name,
    'median_us': samples[samples.length ~/ 2],
    'p95_us': samples[(samples.length * 0.95).ceil() - 1],
    'samples_us': samples,
    'sink': sink,
  };
}

void main() {
  test('filter vs its floors, 10,000 items', () {
    final items = _items(10000);
    // 3 warm-ups + 30 runs, each on its own copies of the same items.
    final fresh = [
      for (var k = 0; k < 33; k++)
        [for (final i in items) FeedItem.fromJson(i.toJson())],
    ];
    const rules = ['sponsored', 'giveaway'];
    final compiled = [
      for (final r in rules)
        RegExp(
          r'(?<![\p{L}\p{N}_])' + RegExp.escape(r) + r'(?![\p{L}\p{N}_])',
          caseSensitive: false,
          unicode: true,
        ),
    ];
    final results = [
      _bench(
        'actual_applyFeedFilters',
        () => applyFeedFilters(
          items: items,
          isRead: (_) => false,
          selectedCategory: null,
          selectedFeedUrl: null,
          searchQuery: '',
          readFilter: 'all',
          filterCategories: const {},
          globalKeywords: rules,
          feedKeywordsMap: const {},
        ).length,
      ),
      // Every refresh builds new FeedItem instances: no cached dedup keys.
      _bench(
        'actual_first_pass_fresh_items',
        () => applyFeedFilters(
          items: fresh.removeLast(),
          isRead: (_) => false,
          selectedCategory: null,
          selectedFeedUrl: null,
          searchQuery: '',
          readFilter: 'all',
          filterCategories: const {},
          globalKeywords: rules,
          feedKeywordsMap: const {},
        ).length,
      ),
      // Rules with non-ASCII letters (Turkish) keep the RegExp path.
      for (final (name, set) in const [
        ('actual_turkish_rule_regex_path', ['çekiliş']),
        ('actual_mixed_ascii_and_turkish', ['sponsored', 'çekiliş']),
      ])
        _bench(
          name,
          () => applyFeedFilters(
            items: items,
            isRead: (_) => false,
            selectedCategory: null,
            selectedFeedUrl: null,
            searchQuery: '',
            readFilter: 'all',
            filterCategories: const {},
            globalKeywords: set,
            feedKeywordsMap: const {},
          ).length,
        ),
      _bench('work_floor_regex_each_text_once', () {
        var hits = 0;
        for (final item in items) {
          for (final re in compiled) {
            if (re.hasMatch(item.title) || re.hasMatch(item.description)) {
              hits++;
            }
          }
        }
        return hits;
      }),
      _bench('scan_floor_each_code_unit_once', () {
        // Any keyword matcher must look at every character of every text
        // at least once (a rule can match anywhere).
        var x = 0;
        for (final item in items) {
          final t = item.title;
          for (var i = 0; i < t.length; i++) {
            x ^= t.codeUnitAt(i);
          }
          final d = item.description;
          for (var i = 0; i < d.length; i++) {
            x ^= d.codeUnitAt(i);
          }
        }
        return x;
      }),
      _bench('touch_floor_read_fields', () {
        var n = 0;
        for (final item in items) {
          n += item.title.length + item.description.length;
        }
        return n;
      }),
    ];
    for (final r in results) {
      // ignore: avoid_print
      print('${r['name']}: median ${(r['median_us'] as int) / 1000} ms');
    }
    final out = Platform.environment['BENCH_OUT'];
    if (out != null) {
      File(out).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({'results': results}),
      );
    }
  });
}
