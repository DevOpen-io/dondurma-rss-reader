import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/feed_item.dart';
import 'article_identity.dart';
import 'bounded_regex_matcher.dart';
import 'feed_decisions.dart';

/// Runs the full feed filtering pipeline in the documented order:
/// runtime sheet filter → selected category → selected feed → text search →
/// keyword exclusion → cross-feed link dedup ([dedupe]). Pure — the caller
/// applies read/bookmark decoration and caches the result.
Iterable<FeedItem> applyFeedFilters({
  required Iterable<FeedItem> items,
  required bool Function(FeedItem item) isRead,
  required String? selectedCategory,
  required String? selectedFeedUrl,
  required String searchQuery,
  required String readFilter,
  required Set<String> filterCategories,
  required List<String> globalKeywords,
  required Map<String, List<String>> feedKeywordsMap,
  Map<String, List<String>> feedOnlyKeywordsMap = const {},
  bool dedupe = true,
}) {
  Iterable<FeedItem> filtered = items;

  // Runtime sheet filter (read status + multi-category, AND) — replaces the
  // old unread-only step, same position in the documented pipeline order.
  if (readFilter != 'all' || filterCategories.isNotEmpty) {
    filtered = filtered.where(
      (i) => feedPassesRuntimeFilter(
        isRead: isRead(i),
        category: i.category,
        readFilter: readFilter,
        categories: filterCategories,
      ),
    );
  }

  if (selectedCategory != null) {
    filtered = filtered.where((i) => i.category == selectedCategory);
  }
  if (selectedFeedUrl != null) {
    filtered = filtered.where((i) => i.feedUrl == selectedFeedUrl);
  }
  if (searchQuery.isNotEmpty) {
    final query = searchQuery.toLowerCase();
    filtered = filtered.where(
      (i) =>
          i.title.toLowerCase().contains(query) ||
          i.description.toLowerCase().contains(query) ||
          i.siteName.toLowerCase().contains(query),
    );
  }

  // Keyword filtering — compile regex patterns once for the entire pass
  if (globalKeywords.isNotEmpty ||
      feedKeywordsMap.isNotEmpty ||
      feedOnlyKeywordsMap.isNotEmpty) {
    filtered = _applyKeywordFilters(
      filtered,
      globalKeywords: globalKeywords,
      feedKeywordsMap: feedKeywordsMap,
      feedOnlyKeywordsMap: feedOnlyKeywordsMap,
    );
  }

  // Cross-feed dedup: the same article reachable through two subscriptions
  // (e.g. an outlet's "News" vs "World" feed) shows once. Runs last so an
  // excluded duplicate never consumes another copy's dedup slot.
  return dedupe ? deduplicateByLink(filtered) : filtered;
}

/// Legacy offline-membership dedup key: the normalized absolute
/// http(s) link when usable, otherwise the legacy global archive ID.
/// Display instances use source-local fallback identities below.
String dedupeKey({required String? link, required String id}) =>
    usableArticleLink(link) ?? id;

/// The normalized absolute http(s) link that identifies an article across
/// feeds, or null when [link] cannot.
String? usableArticleLink(String? link) {
  var key = ArticleIdentity.normalizeArticleUrl(link);
  if (key != null) {
    final uri = Uri.tryParse(key);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      key = null;
    }
  }
  return key;
}

/// Drops duplicate article links globally; without a usable link only
/// duplicates within the same source can be identified safely.
Iterable<FeedItem> deduplicateByLink(Iterable<FeedItem> items) sync* {
  final seen = <Object>{};
  for (final item in items) {
    if (seen.add(articleKey(item))) yield item;
  }
}

/// What makes two rows the same article: the Google News story, else the
/// usable link, else the source instance.
Object articleKey(FeedItem item) => _articleKeys[item] ??= _articleKeyOf(item);

/// [FeedItem] is immutable, so its key is computed once per instance — a
/// filter pass over an unchanged list does no URL parsing.
final _articleKeys = Expando<Object>('articleKey');

Object _articleKeyOf(FeedItem item) =>
    _googleNewsStoryKey(item) ??
    usableArticleLink(item.link) ??
    (item.feedUrl, item.id);

/// Google News lists one story syndicated by several outlets as separate
/// items: each has its own `news.google.com/rss/articles/<id>` link, and the
/// titles differ only in the " - Publisher" suffix. Such copies share this
/// key: the headline without that suffix and the UTC day of publication, so
/// a recurring headline ("Stock market today") on another day stays apart.
/// Display-level only; durable identity stays [ArticleRef].
(String, int, int, int)? _googleNewsStoryKey(FeedItem item) {
  final date = item.pubDate?.toUtc();
  if (date == null) return null;
  final uri = Uri.tryParse(item.link);
  if (uri == null || uri.host.toLowerCase() != 'news.google.com') return null;
  final title = item.title;
  final cut = title.lastIndexOf(' - ');
  final headline = (cut > 0 ? title.substring(0, cut) : title)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();
  if (headline.isEmpty) return null;
  return (headline, date.year, date.month, date.day);
}

/// One keyword rule as typed (#69): a whole word or phrase, `/regex/` for
/// a regular expression, either after `title:` to look at the title only.
/// Matching ignores case.
class KeywordRule {
  KeywordRule._(
    this._pattern,
    this._titleOnly, {
    bool budgeted = false,
    String? asciiWord,
  }) : _budgeted = budgeted,
       _asciiWord = asciiWord;

  final RegExp _pattern;
  final bool _titleOnly;

  /// The lowercased word of a plain rule that is all ASCII: matched by
  /// [_scan] instead of [_pattern], with the same result (proven against
  /// the RegExp engine for every code point in the tests).
  final String? _asciiWord;

  /// Matched by [BoundedRegexMatcher] under a time budget instead of
  /// directly (see [_needsBudget]).
  final bool _budgeted;

  static const _titlePrefix = 'title:';

  /// Text beyond this is not searched: a long summary must not make a rule
  /// expensive, and titles are far shorter.
  static const _maxText = 1000;

  // Rules are compiled once per text, not on every filter pass.
  static final _compiled = <String, KeywordRule?>{};

  /// Whether [source] may backtrack for a long time on an unlucky text, so
  /// it must run under a time budget off the UI isolate: it repeats a group
  /// (`+`, `*`, `{n}`, `{n,m}`) holding a quantifier or an alternation at any
  /// depth — `(\w+\s?)+`, `(a|aa)+`, exponential — or it holds more than one
  /// variable quantifier — `a*a*x`, `\d+-\d+`, polynomial. A pattern with
  /// at most one variable quantifier and no such group scans each start
  /// position once and runs directly. Escapes and character classes are
  /// skipped, so `\(a+\)+` and `[(a+)]+` are plain atoms.
  static bool _needsBudget(String source) {
    // Per open group: whether it holds a quantifier or `|` so far.
    final open = <bool>[];
    var variableQuantifiers = 0;
    var i = 0;
    // `{n,}` / `{n,m}` vary; `{n}` repeats a fixed count.
    bool bracesVary(int at) {
      final close = source.indexOf('}', at);
      return close > at && source.substring(at, close).contains(',');
    }

    bool isRepeat(int at) {
      if (at >= source.length) return false;
      final c = source[at];
      if (c == '+' || c == '*') return true;
      // A fixed count of a variable group also multiplies its backtracking.
      return c == '{' && RegExp(r'^\{\d').hasMatch(source.substring(at));
    }

    void markVariable() {
      if (open.isNotEmpty) open[open.length - 1] = true;
    }

    var afterQuantifier = false;
    while (i < source.length) {
      final c = source[i];
      if (c == r'\') {
        i += 2;
        afterQuantifier = false;
        continue;
      }
      if (c == '[') {
        i++;
        if (i < source.length && source[i] == '^') i++;
        if (i < source.length && source[i] == ']') i++;
        while (i < source.length && source[i] != ']') {
          i += source[i] == r'\' ? 2 : 1;
        }
        i++;
        afterQuantifier = false;
        continue;
      }
      if (c == '(') {
        open.add(false);
        i++;
        if (i < source.length && source[i] == '?') {
          // (?:  (?=  (?!  (?<=  (?<!  (?<name>
          i++;
          if (i < source.length && source[i] == '<') {
            final next = i + 1 < source.length ? source[i + 1] : '';
            if (next == '=' || next == '!') {
              i += 2;
            } else {
              final end = source.indexOf('>', i);
              i = end < 0 ? source.length : end + 1;
            }
          } else {
            i++;
          }
        }
        afterQuantifier = false;
        continue;
      }
      if (c == ')') {
        final variable = open.isEmpty ? false : open.removeLast();
        final repeated = isRepeat(i + 1);
        if (repeated && variable) return true;
        if (repeated || variable) markVariable();
        i++;
        afterQuantifier = false;
        continue;
      }
      if (c == '|') {
        markVariable();
      } else if (c == '?' && afterQuantifier) {
        // Lazy modifier of the previous quantifier, not a new one.
        afterQuantifier = false;
        i++;
        continue;
      } else if (c == '*' ||
          c == '+' ||
          c == '?' ||
          (c == '{' && isRepeat(i))) {
        markVariable();
        if (c != '{' || bracesVary(i)) variableQuantifiers++;
        if (c == '{') {
          final close = source.indexOf('}', i);
          i = close < 0 ? source.length : close + 1;
          afterQuantifier = true;
          continue;
        }
        afterQuantifier = true;
        i++;
        continue;
      }
      afterQuantifier = false;
      i++;
    }
    return variableQuantifiers > 1;
  }

  /// Only ASCII punctuation, like `//` (an empty pattern) or `/`: never a
  /// word a reader means, and it would match stray marks in summaries.
  static final _punctuationOnly = RegExp(r'^[!-/:-@\[-`{-~\s]+$');

  /// The compiled rule, or null for an empty, invalid or unsafe one — a
  /// stored rule that does not pass is skipped rather than failing the list.
  static KeywordRule? tryParse(String rule) =>
      _compiled.putIfAbsent(rule, () => _parse(rule));

  static KeywordRule? _parse(String rule) {
    var text = rule.trim();
    var titleOnly = false;
    if (text.toLowerCase().startsWith(_titlePrefix)) {
      titleOnly = true;
      text = text.substring(_titlePrefix.length).trim();
    }
    if (text.isEmpty) return null;
    final RegExp pattern;
    try {
      if (isRegex(text)) {
        final source = text.substring(1, text.length - 1);
        pattern = RegExp(source, caseSensitive: false, unicode: true);
        // A pattern that matches empty text would hide or read everything.
        if (pattern.hasMatch('')) return null;
        if (_needsBudget(source)) {
          return KeywordRule._(pattern, titleOnly, budgeted: true);
        }
      } else {
        if (_punctuationOnly.hasMatch(text)) return null;
        final word = text.toLowerCase();
        // Word edges by Unicode letters and digits: `\b` only knows ASCII,
        // so Turkish or Cyrillic words never matched.
        pattern = RegExp(
          r'(?<![\p{L}\p{N}_])' + RegExp.escape(word) + r'(?![\p{L}\p{N}_])',
          caseSensitive: false,
          unicode: true,
        );
        if (word.codeUnits.every((c) => c < 0x80)) {
          return KeywordRule._(pattern, titleOnly, asciiWord: word);
        }
      }
    } on FormatException {
      return null;
    }
    return KeywordRule._(pattern, titleOnly);
  }

  /// Whether [text] (after an optional `title:`) is written as `/regex/`.
  static bool isRegex(String text) =>
      text.length > 2 && text.startsWith('/') && text.endsWith('/');

  /// Splits typed input into rules at commas, keeping a `/pattern/` whole
  /// even when it holds commas (`/a{1,3}/, word` is two rules).
  static List<String> split(String input) {
    final rules = <String>[];
    var pending = '';
    for (final piece in input.split(',')) {
      pending = pending.isEmpty ? piece : '$pending,$piece';
      final bare = pending.trim().replaceFirst(
        RegExp(r'^title:\s*', caseSensitive: false),
        '',
      );
      // An opened pattern waits for its closing slash.
      if (bare.startsWith('/') && !isRegex(bare)) continue;
      if (pending.trim().isNotEmpty) rules.add(pending.trim());
      pending = '';
    }
    if (pending.trim().isNotEmpty) rules.add(pending.trim());
    return rules;
  }

  /// Whether the rule matches. A budgeted rule answers from
  /// [BoundedRegexMatcher]: false while its verdict is pending (it is then
  /// queued, and the matcher's `version` changes when it lands) and while
  /// the rule is paused as too slow.
  bool matches({required String title, required String description}) {
    final word = _asciiWord;
    if (word != null) {
      return _scan(word, title) || (!_titleOnly && _scan(word, description));
    }
    if (!_budgeted) {
      return _pattern.hasMatch(_capped(title)) ||
          (!_titleOnly && _pattern.hasMatch(_capped(description)));
    }
    return BoundedRegexMatcher.instance.verdict(
          _pattern.pattern,
          title: _capped(title),
          description: _capped(description),
          titleOnly: _titleOnly,
        ) ??
        false;
  }

  @visibleForTesting
  bool get debugBudgeted => _budgeted;

  /// Whether this rule is matched by the ASCII scan, not its RegExp.
  @visibleForTesting
  bool get debugScanned => _asciiWord != null;

  @visibleForTesting
  static int debugFold(int codeUnit) => _fold(codeUnit);

  /// How a stored [rule] behaves now: whether it applies, cannot apply
  /// (does not compile, matches empty text, punctuation only) or is paused
  /// because one of its matches ran past the time budget. The rule text is
  /// kept either way; the user edits or removes it.
  static KeywordRuleStatus statusOf(String rule) {
    final parsed = tryParse(rule);
    if (parsed == null) return KeywordRuleStatus.invalid;
    if (parsed._budgeted &&
        BoundedRegexMatcher.instance.isTooSlow(parsed._pattern.pattern)) {
      return KeywordRuleStatus.tooSlow;
    }
    return KeywordRuleStatus.active;
  }

  static String _capped(String text) =>
      text.length <= _maxText ? text : text.substring(0, _maxText);

  static bool _scan(String word, String text) =>
      _WordScan([word]).matches(text);

  /// The ASCII character [unit] equals when case is ignored, else -1. Only
  /// two non-ASCII characters fold to ASCII: KELVIN SIGN to `k` and LATIN
  /// SMALL LETTER LONG S to `s`.
  static int _fold(int unit) {
    if (unit < 0x80) {
      return unit >= 0x41 && unit <= 0x5a ? unit + 0x20 : unit;
    }
    if (unit == 0x212a) return 0x6b;
    if (unit == 0x17f) return 0x73;
    return -1;
  }

  static int _codePointBefore(String text, int index) {
    final low = text.codeUnitAt(index - 1);
    if (low >= 0xdc00 && low <= 0xdfff && index >= 2) {
      final high = text.codeUnitAt(index - 2);
      if (high >= 0xd800 && high <= 0xdbff) {
        return 0x10000 + ((high - 0xd800) << 10) + (low - 0xdc00);
      }
    }
    return low;
  }

  /// The code point at [index] of the first [limit] code units — a pair cut
  /// by the limit is a lone surrogate, as in the capped text.
  static int _codePointAt(String text, int index, int limit) {
    final high = text.codeUnitAt(index);
    if (high >= 0xd800 && high <= 0xdbff && index + 1 < limit) {
      final low = text.codeUnitAt(index + 1);
      if (low >= 0xdc00 && low <= 0xdfff) {
        return 0x10000 + ((high - 0xd800) << 10) + (low - 0xdc00);
      }
    }
    return high;
  }

  static final _wordChar = RegExp(
    r'^[\p{L}\p{N}_]$',
    caseSensitive: false,
    unicode: true,
  );
  static final _asciiWordChars = [
    for (var c = 0; c < 0x80; c++) _wordChar.hasMatch(String.fromCharCode(c)),
  ];

  /// The edge test of [_pattern], with its flags: ASCII from a table built
  /// by the same RegExp, anything else asked of it.
  static bool _isWordChar(int codePoint) => codePoint < 0x80
      ? _asciiWordChars[codePoint]
      : _wordChar.hasMatch(String.fromCharCode(codePoint));
}

/// Pre-compiled permanent keyword exclusion (global + per-feed), usable
/// outside the display pipeline — e.g. when cache candidates come from
/// durable records rather than live [FeedItem]s (#37).
class KeywordExcluder {
  KeywordExcluder({
    required List<String> globalKeywords,
    required Map<String, List<String>> feedKeywordsMap,
    Map<String, List<String>> feedOnlyKeywordsMap = const {},
  }) : _globalRules = _compile(globalKeywords),
       _feedRulesMap = {
         for (final e in feedKeywordsMap.entries) e.key: _compile(e.value),
       },
       _feedOnlyRulesMap = {
         for (final e in feedOnlyKeywordsMap.entries)
           if (_compile(e.value) case final rules when !rules.isEmpty)
             e.key: rules,
       };

  static _RuleSet _compile(List<String> keywords) =>
      _RuleSet([for (final kw in keywords) ?KeywordRule.tryParse(kw)]);

  final _RuleSet _globalRules;
  final Map<String, _RuleSet> _feedRulesMap;
  final Map<String, _RuleSet> _feedOnlyRulesMap;

  /// Resolves worker-matched (budgeted) rules for [texts] before a one-shot
  /// decision: queues their matches and waits for the verdicts, so that
  /// [excludes] then answers from settled verdicts instead of reading a
  /// pending one as "no match". Callers that re-evaluate on
  /// [BoundedRegexMatcher.version] (the list filter) do not need this; ones
  /// that decide once (cache membership, background passes) do. No cost
  /// without budgeted rules.
  Future<void> settle(
    Iterable<({String title, String description, String feedUrl})> texts,
  ) async {
    final budgeted = [
      ..._globalRules.rules,
      for (final set in _feedRulesMap.values) ...set.rules,
      for (final set in _feedOnlyRulesMap.values) ...set.rules,
    ].any((r) => r._budgeted);
    if (!budgeted) return;
    for (final t in texts) {
      excludes(title: t.title, description: t.description, feedUrl: t.feedUrl);
    }
    await BoundedRegexMatcher.instance.idle();
  }

  /// Whether [title]/[description] match a global or feed-scoped exclusion,
  /// or miss every "only show" rule of their feed.
  bool excludes({
    required String title,
    required String description,
    required String feedUrl,
  }) {
    bool matchesAny(_RuleSet rules) =>
        rules.matchesAny(title: title, description: description);

    final only = _feedOnlyRulesMap[feedUrl];
    if (only != null && !matchesAny(only)) return true;
    final feedRules = _feedRulesMap[feedUrl];
    return (!_globalRules.isEmpty && matchesAny(_globalRules)) ||
        (feedRules != null && matchesAny(feedRules));
  }
}

Iterable<FeedItem> _applyKeywordFilters(
  Iterable<FeedItem> filtered, {
  required List<String> globalKeywords,
  required Map<String, List<String>> feedKeywordsMap,
  required Map<String, List<String>> feedOnlyKeywordsMap,
}) {
  final excluder = KeywordExcluder(
    globalKeywords: globalKeywords,
    feedKeywordsMap: feedKeywordsMap,
    feedOnlyKeywordsMap: feedOnlyKeywordsMap,
  );
  return filtered.where(
    (item) => !excluder.excludes(
      title: item.title,
      description: item.description,
      feedUrl: item.feedUrl,
    ),
  );
}

/// See [KeywordRule.statusOf].
enum KeywordRuleStatus { active, invalid, tooSlow }

/// Plain ASCII words matched in one pass over a text: each code unit is
/// read once and looked up by its case-folded value, so the cost does not
/// grow with the number of words. Answers what each word's [KeywordRule]
/// RegExp answers (see [KeywordRule._scan]).
class _WordScan {
  _WordScan(Iterable<String> words) {
    for (final word in words) {
      final first = word.codeUnitAt(0);
      (_byFirst[first] ??= []).add(word);
      _starts[first] = 1;
      if (first >= 0x61 && first <= 0x7a) _starts[first - 0x20] = 1;
    }
    _kelvin = _byFirst[0x6b] != null;
    _longS = _byFirst[0x73] != null;
    isEmpty = words.isEmpty;
  }

  final _byFirst = List<List<String>?>.filled(0x80, null);

  /// 1 for every ASCII code unit some word starts with, in either case.
  final _starts = Uint8List(0x80);
  late final bool _kelvin;
  late final bool _longS;
  late final bool isEmpty;

  bool matches(String text) {
    if (isEmpty) return false;
    final limit = text.length <= KeywordRule._maxText
        ? text.length
        : KeywordRule._maxText;
    final starts = _starts;
    for (var i = 0; i < limit; i++) {
      final unit = text.codeUnitAt(i);
      final int first;
      if (unit < 0x80) {
        if (starts[unit] == 0) continue;
        first = unit >= 0x41 && unit <= 0x5a ? unit + 0x20 : unit;
      } else if (unit == 0x212a && _kelvin) {
        first = 0x6b;
      } else if (unit == 0x17f && _longS) {
        first = 0x73;
      } else {
        continue;
      }
      for (final word in _byFirst[first]!) {
        if (_at(word, text, i, limit)) return true;
      }
    }
    return false;
  }

  static bool _at(String word, String text, int i, int limit) {
    final end = i + word.length;
    if (end > limit) return false;
    for (var j = 1; j < word.length; j++) {
      if (KeywordRule._fold(text.codeUnitAt(i + j)) != word.codeUnitAt(j)) {
        return false;
      }
    }
    if (i > 0 &&
        KeywordRule._isWordChar(KeywordRule._codePointBefore(text, i))) {
      return false;
    }
    return end >= limit ||
        !KeywordRule._isWordChar(KeywordRule._codePointAt(text, end, limit));
  }
}

/// A rule list as matched by [KeywordExcluder]: its plain ASCII rules in
/// one [_WordScan] per field, the rest one by one.
class _RuleSet {
  _RuleSet(List<KeywordRule> rules)
    : _anyField = _WordScan([
        for (final r in rules)
          if (r._asciiWord case final word? when !r._titleOnly) word,
      ]),
      _titleOnly = _WordScan([
        for (final r in rules)
          if (r._asciiWord case final word? when r._titleOnly) word,
      ]),
      _others = [
        for (final r in rules)
          if (r._asciiWord == null) r,
      ],
      rules = rules;

  final List<KeywordRule> rules;
  final _WordScan _anyField;
  final _WordScan _titleOnly;
  final List<KeywordRule> _others;

  bool get isEmpty => rules.isEmpty;

  bool matchesAny({required String title, required String description}) =>
      _anyField.matches(title) ||
      _titleOnly.matches(title) ||
      _anyField.matches(description) ||
      _others.any((r) => r.matches(title: title, description: description));
}
