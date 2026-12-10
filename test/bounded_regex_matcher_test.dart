import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/bounded_regex_matcher.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';

FeedItem _item(String id, String title, {String body = ''}) => FeedItem(
  id: id,
  siteName: 'a',
  title: title,
  description: body,
  feedUrl: 'https://a.test/feed',
  link: 'https://a.test/$id',
);

List<String> _visible(List<FeedItem> items, List<String> rules) => [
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

/// Records the longest gap between ticks of a 2 ms timer on this isolate
/// while [body] runs — a synchronous regexp stuck on this isolate would
/// show up as a gap as long as the regexp ran.
Future<Duration> _longestStall(Future<void> Function() body) async {
  var last = DateTime.now();
  var longest = Duration.zero;
  final timer = Timer.periodic(const Duration(milliseconds: 2), (_) {
    final now = DateTime.now();
    final gap = now.difference(last);
    if (gap > longest) longest = gap;
    last = now;
  });
  await body();
  timer.cancel();
  return longest;
}

void main() {
  late BoundedRegexMatcher matcher;

  setUp(() {
    matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
      perMatchBudget: const Duration(milliseconds: 150),
    );
  });

  tearDown(() => matcher.dispose());

  test('legitimate budgeted rules answer after the worker runs', () async {
    final items = [
      _item('1', 'foo news'),
      _item('2', 'barbar today'),
      _item('3', 'nothing here'),
      _item('4', 'Colour of the sky'),
      _item('5', 'Bir çay molası'),
    ];
    const rules = ['/(foo|bar)+/', '/(colou?r)+/', '/(çay|kahve)+/'];

    // First pass: verdicts are pending, nothing is hidden yet.
    expect(_visible(items, rules), ['1', '2', '3', '4', '5']);
    await matcher.idle();
    expect(_visible(items, rules), ['3']);
    expect(matcher.debugHasWorker, isTrue);
    for (final rule in rules) {
      expect(KeywordRule.statusOf(rule), KeywordRuleStatus.active);
    }
  });

  test('a catastrophic rule is paused without blocking this isolate; the '
      'other rules of the batch still answer', () async {
    final items = [
      _item('evil', '${'a' * 40}!'),
      _item('foo', 'foo news'),
      _item('plain', 'plain'),
    ];
    const rules = [r'/(a|aa)+$/', '/(foo|bar)+/'];

    _visible(items, rules);
    final stall = await _longestStall(matcher.idle);

    expect(KeywordRule.statusOf(r'/(a|aa)+$/'), KeywordRuleStatus.tooSlow);
    expect(KeywordRule.statusOf('/(foo|bar)+/'), KeywordRuleStatus.active);
    // The paused rule hides nothing; the healthy one still applies.
    expect(_visible(items, rules), ['evil', 'plain']);
    // The match ran (and was killed) on the worker: this isolate's timer
    // kept ticking (the budget is 150 ms; the match alone would take
    // years).
    expect(stall, lessThan(const Duration(milliseconds: 120)));
  });

  test('a polynomial rule runs while fast and is paused once a text makes '
      'it slow', () async {
    // a*a*x: quadratic-plus backtracking on long runs of "a".
    final short = [_item('s', 'aaax')];
    expect(_visible(short, const ['/a*a*x/']), ['s']);
    await matcher.idle();
    expect(_visible(short, const ['/a*a*x/']), isEmpty);
    expect(KeywordRule.statusOf('/a*a*x/'), KeywordRuleStatus.active);

    final long = [_item('l', '${'a' * 1000}!')];
    _visible(long, const [r'/\w*\w*\w*x/']);
    await matcher.idle();
    expect(KeywordRule.statusOf(r'/\w*\w*\w*x/'), KeywordRuleStatus.tooSlow);
  });

  test('a stored rule that cannot compile keeps its text and reads as '
      'invalid', () {
    for (final rule in ['/(unclosed/', '/.*/', '//', '  ']) {
      expect(KeywordRule.statusOf(rule), KeywordRuleStatus.invalid);
    }
    // Direct rules are active and never touch the worker.
    expect(KeywordRule.statusOf('crypto'), KeywordRuleStatus.active);
    expect(matcher.debugHasWorker, isFalse);
  });

  test('thousands of items are answered in one batch', () async {
    final items = [
      for (var i = 0; i < 5000; i++)
        _item('$i', i.isEven ? 'foo $i' : 'item $i', body: 'body $i'),
    ];
    final sw = Stopwatch()..start();
    _visible(items, const ['/(foo|bar)+/']);
    await matcher.idle();
    final visible = _visible(items, const ['/(foo|bar)+/']);
    expect(visible, hasLength(2500));
    expect(visible.every((id) => int.parse(id).isOdd), isTrue);
    expect(sw.elapsed, lessThan(const Duration(seconds: 10)));
  });

  test('a rule added while a batch runs is answered after it', () async {
    final items = [_item('1', 'foo'), _item('2', 'baz')];
    _visible(items, const ['/(foo|bar)+/']);
    // Not idle yet: the first batch is in flight.
    _visible(items, const ['/(baz|qux)+/']);
    await matcher.idle();
    expect(_visible(items, const ['/(foo|bar)+/', '/(baz|qux)+/']), isEmpty);
  });

  test('verdicts notify listeners once per burst', () async {
    var notified = 0;
    matcher.version.addListener(() => notified++);
    _visible(
      [for (var i = 0; i < 50; i++) _item('$i', 'foo $i')],
      const ['/(foo|bar)+/'],
    );
    await matcher.idle();
    await Future<void>.delayed(Duration.zero);
    expect(notified, 1);
  });

  test('dispose stops the worker and drops pending work', () async {
    _visible([_item('evil', '${'a' * 40}!')], const [r'/(a|aa)+$/']);
    // Wait until the match is actually running on the worker.
    while (!matcher.debugHasWorker) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    final idle = matcher.idle();
    await matcher.dispose();
    await idle; // completes instead of waiting for the stuck match
    expect(matcher.debugHasWorker, isFalse);
    expect(
      matcher.verdict(
        '(foo|bar)+',
        title: 'foo',
        description: '',
        titleOnly: false,
      ),
      isNull,
    );
  });

  test('the verdict cache is bounded', () async {
    await matcher.dispose();
    matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
      cacheCapacity: 100,
    );
    _visible(
      [for (var i = 0; i < 300; i++) _item('$i', 'foo $i')],
      const ['/(foo|bar)+/'],
    );
    await matcher.idle();
    expect(matcher.debugCacheSize, lessThanOrEqualTo(100));
  });
}
