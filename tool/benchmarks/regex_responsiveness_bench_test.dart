// UI-isolate responsiveness while keyword rules filter a list.
//
// Run: BENCH_OUT=<file.json> flutter test tool/benchmarks/regex_responsiveness_bench_test.dart
//
// Measures the longest gap between ticks of a 2 ms timer on the test
// isolate (standing in for the UI isolate) during a filter pass plus a
// settling window, and the pass's own synchronous duration. Uses only APIs
// present before and after the bounded-regex change, so the same file runs
// on both commits. Host VM (JIT); compare commits, not devices.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';

final _results = <Map<String, Object?>>[];

List<FeedItem> _items(int n, String Function(int) title) => [
  for (var i = 0; i < n; i++)
    FeedItem(
      id: '$i',
      siteName: 's',
      title: title(i),
      description: 'plain summary $i',
      feedUrl: 'https://a.test/feed',
      link: 'https://a.test/$i',
    ),
];

Future<void> _measure(
  String name,
  List<FeedItem> items,
  List<String> rules, {
  Duration settle = const Duration(seconds: 3),
}) async {
  var last = DateTime.now();
  var longest = Duration.zero;
  final ticker = Timer.periodic(const Duration(milliseconds: 2), (_) {
    final now = DateTime.now();
    final gap = now.difference(last);
    if (gap > longest) longest = gap;
    last = now;
  });
  await Future<void>.delayed(const Duration(milliseconds: 20));
  List<String> pass() => [
    for (final i in applyFeedFilters(
      items: items,
      isRead: (_) => false,
      selectedCategory: null,
      selectedFeedUrl: null,
      searchQuery: '',
      readFilter: 'all',
      filterCategories: const {},
      globalKeywords: rules,
      feedKeywordsMap: const {},
    ))
      i.id,
  ];
  final sw = Stopwatch()..start();
  final first = pass();
  final syncMs = sw.elapsedMicroseconds / 1000;
  await Future<void>.delayed(settle); // budgeted verdicts land meanwhile
  final settled = pass();
  ticker.cancel();
  _results.add({
    'name': name,
    'items': items.length,
    'rules': rules,
    'first_pass_sync_ms': syncMs,
    'longest_ui_stall_ms': longest.inMicroseconds / 1000,
    'visible_first_pass': first.length,
    'visible_after_settle': settled.length,
  });
}

void main() {
  tearDownAll(() {
    final out = Platform.environment['BENCH_OUT'];
    final payload = const JsonEncoder.withIndent('  ').convert({
      'dart': Platform.version,
      'mode': 'flutter test (host VM, JIT)',
      'results': _results,
    });
    if (out != null) File(out).writeAsStringSync(payload);
  });

  test('legitimate alternation rule over 2,000 items', () async {
    await _measure(
      'alternation_2000',
      _items(2000, (i) => i.isEven ? 'foo news $i' : 'other $i'),
      const ['/(foo|bar)+ news/'],
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('polynomial rule over 40 long titles', () async {
    // \w+\s*\w+x on 300-character runs: ~0.1 s per title synchronously.
    await _measure(
      'polynomial_40x300',
      _items(40, (i) => '${'a' * 300}!'),
      const [r'/\w+\s*\w+x/'],
    );
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('plain words over 20,000 items (direct path, unchanged)', () async {
    await _measure(
      'plain_words_20000',
      _items(20000, (i) => 'headline $i about weather'),
      const ['sponsored', 'giveaway'],
      settle: const Duration(milliseconds: 200),
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
