import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';

FeedItem _item(
  String id,
  String title, {
  String body = '',
  String feed = 'a',
}) => FeedItem(
  id: id,
  siteName: feed,
  title: title,
  description: body,
  feedUrl: 'https://$feed.test/feed',
  link: 'https://$feed.test/$id',
);

List<String> _ids(Iterable<FeedItem> items) => [for (final i in items) i.id];

Iterable<FeedItem> _filter(
  List<FeedItem> items, {
  List<String> global = const [],
  Map<String, List<String>> feed = const {},
  Map<String, List<String>> only = const {},
}) => applyFeedFilters(
  items: items,
  isRead: (_) => false,
  selectedCategory: null,
  selectedFeedUrl: null,
  searchQuery: '',
  readFilter: 'all',
  filterCategories: const {},
  globalKeywords: global,
  feedKeywordsMap: feed,
  feedOnlyKeywordsMap: only,
);

void main() {
  Future<bool> settledMatches(
    String rule,
    String title, [
    String body = '',
  ]) async {
    final excluder = KeywordExcluder(
      globalKeywords: [rule],
      feedKeywordsMap: const {},
    );
    final text = (title: title, description: body, feedUrl: 'f');
    await excluder.settle([text]);
    return excluder.excludes(title: title, description: body, feedUrl: 'f');
  }

  bool matches(String rule, String title, [String body = '']) =>
      KeywordRule.tryParse(rule)!.matches(title: title, description: body);

  test('plain words match whole words in title or summary, any case', () {
    expect(matches('crypto', 'New Crypto rules'), isTrue);
    expect(matches('crypto', 'Cryptography 101'), isFalse);
    expect(matches('crypto', 'Markets', 'a crypto story'), isTrue);
  });

  test('/regex/ is a case-insensitive regular expression', () async {
    expect(matches(r'/^\[ad\]/', '[AD] Buy now'), isTrue);
    expect(matches(r'/^\[ad\]/', 'Read [ad] later'), isFalse);
    expect(matches('/iphone 1[5-7]/', 'iPhone 16 review'), isTrue);
    // A variable quantifier runs in the worker (Phase 4 C.5): settled.
    expect(await settledMatches('/a{1,3}b/', 'aab'), isTrue);
    expect(await settledMatches('/a{1,3}b/', 'AAB'), isTrue);
    expect(await settledMatches('/a{1,3}b/', 'b'), isFalse);
  });

  test('title: looks at the title only', () {
    expect(matches('title:sponsored', 'Sponsored post'), isTrue);
    expect(matches('title:sponsored', 'News', 'sponsored by X'), isFalse);
    expect(matches('TITLE: /^live/', 'Live: election'), isTrue);
  });

  test('an invalid or empty rule does not compile', () {
    expect(KeywordRule.tryParse('/(unclosed/'), isNull);
    expect(KeywordRule.tryParse('title:'), isNull);
    expect(KeywordRule.tryParse('   '), isNull);
    // An empty pattern, or bare punctuation that is never a word.
    for (final rule in ['//', '/', '://', 'title: //', '...']) {
      expect(KeywordRule.tryParse(rule), isNull, reason: rule);
    }
    expect(KeywordRule.tryParse('C++'), isNotNull);
  });

  test('an invalid stored rule is skipped, the rest still hide', () {
    final items = [_item('1', 'Crypto news'), _item('2', 'Weather')];
    expect(_ids(_filter(items, global: ['/(bad/', 'crypto'])), ['2']);
  });

  test('"only show" keeps the matching articles of that feed alone', () {
    final items = [
      _item('a1', 'Flutter 4 released'),
      _item('a2', 'Company picnic'),
      _item('b1', 'Company picnic', feed: 'b'),
    ];
    final only = {
      'https://a.test/feed': ['flutter', '/dart/'],
    };
    expect(_ids(_filter(items, only: only)), ['a1', 'b1']);
    // Hiding still applies on top of "only show".
    expect(
      _ids(
        _filter(
          items,
          only: only,
          feed: {
            'https://a.test/feed': ['released'],
          },
        ),
      ),
      ['b1'],
    );
    // A list of only invalid rules keeps everything instead of hiding all.
    expect(
      _ids(
        _filter(
          items,
          only: {
            'https://a.test/feed': ['/(bad/'],
          },
        ),
      ),
      ['a1', 'a2', 'b1'],
    );
  });

  test('patterns that match empty text are refused', () {
    for (final rule in ['/.*/', '/a*/', '/x|/', '/^/']) {
      expect(KeywordRule.tryParse(rule), isNull, reason: rule);
    }
    expect(KeywordRule.tryParse(r'/^\d+ (deals|offers)$/'), isNotNull);
  });

  test('patterns that can backtrack are kept and run under a time budget', () {
    // Formerly refused (or accepted and run directly): every one is valid
    // and keeps applying, but off the UI isolate with a per-match budget.
    for (final rule in [
      r'/(\w+\s?)+$/',
      '/(a+)+b/',
      r'/((a+))+$/',
      r'/(?:(a+))+$/',
      r'/(a|aa)+$/',
      r'/(\w|\d)+$/',
      r'/(?:x|y)*z/',
      r'/(a+){2,}b/',
      r'/(a+){12}$/',
      r'/(a|aa){20}$/',
      r'title: /((a+)b?)+$/',
      '/(foo|bar)+/',
      '/(colou?r)+/',
      '/a*a*x/',
      r'/\d+-\d+/',
      r'/\w+\s*\w+x/',
      // Conservative: two quantifiers on disjoint characters cannot blow
      // up, but the classifier does not prove that; the budget costs only
      // a worker round trip.
      r'/\(a+\)+x/',
    ]) {
      final parsed = KeywordRule.tryParse(rule);
      expect(parsed, isNotNull, reason: rule);
      expect(parsed!.debugBudgeted, isTrue, reason: rule);
    }
    // Phase 4 C.5: the old heuristic ran a pattern with one variable
    // quantifier directly, and let backreferences through — `(a*)\1\1b`
    // took 22 ms per 1,000-character text on the UI isolate. Any variable
    // quantifier or backreference now runs under the budget (same
    // verdicts, off the UI isolate).
    for (final rule in [
      r'/^\d+ (deals|offers)$/',
      r'/(sponsored)+ post/',
      r'/[(a+)]+x/',
      r'/a{1,3}b/',
      r'/a+?b/',
      r'/(a*)\1\1b/',
      r'/(?<w>a)\k<w>/',
    ]) {
      final parsed = KeywordRule.tryParse(rule);
      expect(parsed, isNotNull, reason: rule);
      expect(parsed!.debugBudgeted, isTrue, reason: rule);
    }
    // No variable quantifier and no backreference: matched directly.
    for (final rule in [
      r'/(ab)?c/',
      r'/colou?r/',
      r'/x{3}y/',
      r'/[*+]x/',
      r'/\*\+/',
      r'/^(deals|offers)$/',
      'crypto',
      'title: news',
    ]) {
      final parsed = KeywordRule.tryParse(rule);
      expect(parsed, isNotNull, reason: rule);
      expect(parsed!.debugBudgeted, isFalse, reason: rule);
    }
  });

  test('whole words work beyond ASCII', () {
    expect(matches('çay', 'Bir çay molası'), isTrue);
    expect(matches('çay', 'Çaykur haberleri'), isFalse);
    expect(matches('москва', 'Новости: Москва сегодня'), isTrue);
  });

  // D-4, policy in docs/technical-hardening/D4-D5-RESOLUTION-REPORT.md:
  // dotted `i`/`İ` and dotless `ı` are different letters; ASCII `I` is
  // ambiguous (English capital of `i`, Turkish capital of `ı`) and matches
  // both. `/regex/` rules keep the engine's own case folding.
  test('Turkish dotted and dotless I match by the policy (D-4)', () {
    for (final (rule, text) in [
      ('istanbul', 'İSTANBUL'),
      ('istanbul', 'İstanbul'),
      ('istanbul', 'ISTANBUL'),
      ('İstanbul', 'istanbul'),
      ('İstanbul', 'İSTANBUL'),
      ('İstanbul', 'ISTANBUL haberleri'),
      ('İSTANBUL', 'istanbul'),
      ('izmir', 'İZMİR'),
      ('İZMİR', 'izmir'),
      ('ılık', 'ILIK'),
      ('ılık', 'Ilık hava'),
      ('ılık', '(ILIK).'),
      ('ILIK', 'ılık'),
      ('ILIK', 'ilik'),
      ('IĞDIR', 'Iğdır'),
      ('ığdır', 'IĞDIR'),
      ('sınır', 'SINIR'),
      ('info', 'INFO'),
      ('INFO', 'info'),
      ('información', 'INFORMACIÓN'),
      ('río', 'RÍO'),
    ]) {
      expect(matches(rule, text), isTrue, reason: '$rule ~ $text');
      expect(matches(rule, 'x', 'y $text z'), isTrue, reason: '$rule in body');
    }
    for (final (rule, text) in [
      ('ılık', 'ilik'),
      ('ilik', 'ılık'),
      ('sınır', 'sinir'),
      ('sinir', 'sınır'),
      ('info', 'ınfo'),
      ('İzmir', 'ızmır'),
      ('istanbul', 'İstanbullu'),
      ('ilik', 'kemik iliği'),
      ('ılık', 'xILIK'),
      ('ılık', 'ILIKI'),
      ('ılık', 'İILIK'),
    ]) {
      expect(matches(rule, text), isFalse, reason: '$rule !~ $text');
    }
  });

  test('D-4 keeps title-only rules, the scan and regex meaning', () {
    expect(matches('title: istanbul', 'İSTANBUL'), isTrue);
    expect(matches('title: istanbul', 'x', 'İSTANBUL'), isFalse);
    expect(KeywordRule.tryParse('info')!.debugScanned, isTrue);
    expect(KeywordRule.tryParse('ILIK')!.debugScanned, isTrue);
    // A regex keeps the engine's folding; it says `[iİ]` to mean both.
    expect(matches('/istanbul/', 'İSTANBUL'), isFalse);
    expect(matches('/[iİ]stanbul/', 'İSTANBUL'), isTrue);
  });

  test('D-4 applies to global, per-feed and "only show" rules', () {
    final items = [
      _item('1', 'İZMİR haberleri'),
      _item('2', 'Ankara haberleri'),
      _item('3', 'Bugün ILIK bir gün', feed: 'b'),
      _item('4', 'Yağmurlu gün', feed: 'b'),
    ];
    expect(_ids(_filter(items, global: ['izmir'])), ['2', '3', '4']);
    expect(
      _ids(
        _filter(
          items,
          feed: {
            'https://b.test/feed': ['ılık'],
          },
        ),
      ),
      ['1', '2', '4'],
    );
    expect(
      _ids(
        _filter(
          items,
          only: {
            'https://a.test/feed': ['İzmir'],
          },
        ),
      ),
      ['1', '3', '4'],
    );
  });

  test('typed input splits at commas but keeps a pattern whole', () {
    expect(KeywordRule.split('crypto, nft'), ['crypto', 'nft']);
    expect(KeywordRule.split('/a{1,3}b/, word'), ['/a{1,3}b/', 'word']);
    expect(KeywordRule.split('/foo/, /bar/'), ['/foo/', '/bar/']);
    expect(KeywordRule.split('title: /x,y/'), ['title: /x,y/']);
  });
}
