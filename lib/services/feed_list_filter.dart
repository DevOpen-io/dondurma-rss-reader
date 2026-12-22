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

/// The outlet of a Google News item, from the " - Publisher" ending its
/// title; null for any other article.
String? googleNewsPublisher(FeedItem item) {
  if (Uri.tryParse(item.link)?.host.toLowerCase() != 'news.google.com') {
    return null;
  }
  final cut = item.title.lastIndexOf(' - ');
  final publisher = cut > 0 ? item.title.substring(cut + 3).trim() : '';
  return publisher.isEmpty ? null : publisher;
}

/// A Google News story: headline, then UTC year, month and day.
typedef GoogleNewsStory = (String, int, int, int);

/// Google News lists one story syndicated by several outlets as separate
/// items: each has its own `news.google.com/rss/articles/<id>` link, and the
/// titles differ only in the " - Publisher" suffix. Such copies share this
/// key: the headline without that suffix and the UTC day of publication, so
/// a recurring headline ("Stock market today") on another day stays apart.
/// Read marks follow it within a feed; durable identity stays [ArticleRef].
GoogleNewsStory? _googleNewsStoryKey(FeedItem item) {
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
    bool dotlessI = false,
    RegExp? plainI,
  }) : _budgeted = budgeted,
       _asciiWord = asciiWord,
       _dotlessI = dotlessI,
       _plainI = plainI;

  final RegExp _pattern;
  final bool _titleOnly;

  /// The word of a plain rule that is all ASCII, lowercased except for `I`
  /// (see [_literalSource]): matched by [_scan] instead of [_pattern], with
  /// the same result (proven against the RegExp engine in the tests).
  final String? _asciiWord;

  /// A plain rule with a dotless `ı`: [_pattern] runs on the text with
  /// every `I` replaced by [_anyI], since `ı` must match `I` but not `i`,
  /// and a case-insensitive RegExp cannot tell those two apart.
  final bool _dotlessI;

  /// A quicker RegExp beside [_pattern]. Without [_dotlessI]: its `i`,
  /// `İ` and `I` match only `i` and `I`, the same verdict for text without
  /// `İ` or `ı`, which is then matched by it, since the RegExp engine finds
  /// a plain word faster than a class. With [_dotlessI]: a superset of
  /// [_pattern] on the text as it is, so the text is rewritten only after
  /// it matched.
  final RegExp? _plainI;

  /// Stands for the text's ASCII `I` while a [_dotlessI] rule matches.
  static const _anyI = '\uE000';

  /// Matched by [BoundedRegexMatcher] under a time budget instead of
  /// directly (see [_needsBudget]).
  final bool _budgeted;

  static const _titlePrefix = 'title:';

  /// Text beyond this is not searched: a long summary must not make a rule
  /// expensive, and titles are far shorter.
  static const _maxText = 1000;

  // Rules are compiled once per text, not on every filter pass.
  static final _compiled = <String, KeywordRule?>{};

  /// Whether [source] must run under a time budget off the UI isolate.
  ///
  /// Phase 4 C.5: a complexity heuristic is no proof of safety — the old one
  /// let backreferences through (`(a*)\1\1b`: 22 ms per 1,000-character
  /// text, synchronously, for every article). Now only patterns that cannot
  /// backtrack run directly: no variable quantifier (`*`, `+`, `{n,}`,
  /// `{n,m}`), no fixed count on a group, and no backreference. `?` and a
  /// fixed `{n}` on one atom only multiply the work by a constant. Everything else is matched by the worker; the
  /// verdicts are the same, only where they run changes. Escapes and
  /// character classes are skipped, so `\*` and `[*+]` are plain atoms.
  static bool _needsBudget(String source) {
    var i = 0;
    while (i < source.length) {
      final c = source[i];
      if (c == '\\') {
        if (i + 1 < source.length) {
          final next = source[i + 1];
          // \1-\9 and \k<name> refer back to a captured text.
          if (RegExp(r'[1-9k]').hasMatch(next)) return true;
        }
        i += 2;
        continue;
      }
      if (c == '[') {
        // Skip the class; `]` first inside it is literal.
        i++;
        if (i < source.length && source[i] == '^') i++;
        if (i < source.length && source[i] == ']') i++;
        while (i < source.length && source[i] != ']') {
          i += source[i] == '\\' ? 2 : 1;
        }
        i++;
        continue;
      }
      if (c == '*' || c == '+') return true;
      if (c == '{') {
        final close = source.indexOf('}', i);
        final count = close > i ? source.substring(i, close + 1) : '';
        // `{n,}` / `{n,m}` vary. A fixed `{n}` is safe on one atom only: on
        // a group it multiplies the group's choices, `(a|aa){20}` is 2^20.
        if (RegExp(r'^\{\d+,\d*\}$').hasMatch(count) ||
            (RegExp(r'^\{\d+\}$').hasMatch(count) &&
                i > 0 &&
                source[i - 1] == ')')) {
          return true;
        }
      }
      i++;
    }
    return false;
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
        final dotless = text.contains('ı');
        // Word edges by Unicode letters and digits: `\b` only knows ASCII,
        // so Turkish or Cyrillic words never matched.
        const edge = r'[\p{L}\p{N}_]';
        // [_anyI] stands for a letter.
        const markedEdge = r'[\p{L}\p{N}_\uE000]';
        pattern = RegExp(
          dotless
              ? '(?<!$markedEdge)${_literalSource(text, true)}(?!$markedEdge)'
              : '(?<!$edge)${_literalSource(text, false)}(?!$edge)',
          caseSensitive: false,
          unicode: true,
        );
        if (text.codeUnits.every((c) => c < 0x80)) {
          final word = String.fromCharCodes([
            for (final c in text.codeUnits)
              c >= 0x41 && c <= 0x5a && c != 0x49 ? c + 0x20 : c,
          ]);
          return KeywordRule._(pattern, titleOnly, asciiWord: word);
        }
        if (dotless) {
          return KeywordRule._(
            pattern,
            titleOnly,
            plainI: RegExp(
              '(?<!$edge)${_literalSource(text, false)}(?!$edge)',
              caseSensitive: false,
              unicode: true,
            ),
            dotlessI: true,
          );
        }
        if (!text.contains(RegExp('[iIİ]'))) {
          return KeywordRule._(pattern, titleOnly);
        }
        return KeywordRule._(
          pattern,
          titleOnly,
          plainI: RegExp(
            '(?<!$edge)${_literalSource(text, false, plain: true)}(?!$edge)',
            caseSensitive: false,
            unicode: true,
          ),
        );
      }
    } on FormatException {
      return null;
    }
    return KeywordRule._(pattern, titleOnly);
  }

  /// The RegExp source of a plain rule's [word] (D-4). Case folding alone
  /// never pairs `İ` or `ı` with anything, and lowercasing `İ` gives `i`,
  /// so the four I letters are spelled out: dotted `i`/`İ` match each other
  /// and `I`; dotless `ı` matches `I`; `I` itself, English capital of `i`
  /// and Turkish capital of `ı`, matches all four. With [dotless] the text
  /// has [_anyI] in place of `I`. Every other character is matched as
  /// typed, case ignored.
  static String _literalSource(
    String word,
    bool dotless, {
    bool plain = false,
  }) {
    final anyI = dotless ? _anyI : '';
    final source = StringBuffer();
    for (final rune in word.runes) {
      source.write(switch (rune) {
        0x69 || 0x130 || 0x49 when plain => 'i',
        0x69 || 0x130 => '[iİ$anyI]',
        0x49 => '[iİı$anyI]',
        // Without [dotless], `ı` also takes `i`: a superset (see [_plainI]).
        0x131 => dotless ? '[ı$anyI]' : '[ıI]',
        _ => RegExp.escape(String.fromCharCode(rune)),
      });
    }
    return source.toString();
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
  bool matches({
    required String title,
    required String description,
    Map<VerdictKey, bool>? settled,
  }) {
    final word = _asciiWord;
    if (word != null) {
      return _scan(word, title) || (!_titleOnly && _scan(word, description));
    }
    final plain = _plainI;
    if (plain != null && _dotlessI) {
      bool hit(String s) {
        final text = _capped(s);
        if (!plain.hasMatch(text)) return false;
        return _pattern.hasMatch(
          text.contains('I') ? text.replaceAll('I', _anyI) : text,
        );
      }

      return hit(title) || (!_titleOnly && hit(description));
    }
    if (plain != null) {
      bool hit(String s) {
        final text = _capped(s);
        return (text.contains('İ') || text.contains('ı') ? _pattern : plain)
            .hasMatch(text);
      }

      return hit(title) || (!_titleOnly && hit(description));
    }
    if (!_budgeted) {
      return _pattern.hasMatch(_capped(title)) ||
          (!_titleOnly && _pattern.hasMatch(_capped(description)));
    }
    if (settled != null) {
      final known = settled[_verdictKey(title, description)];
      if (known != null) return known;
    }
    return BoundedRegexMatcher.instance.verdict(
          _pattern.pattern,
          title: _capped(title),
          description: _capped(description),
          titleOnly: _titleOnly,
        ) ??
        false;
  }

  VerdictKey _verdictKey(String title, String description) => (
    _pattern.pattern,
    _capped(title),
    _titleOnly ? null : _capped(description),
  );

  /// The verdict of this budgeted rule, from the worker; fails with
  /// [MatchUnavailable] when it cannot be had.
  Future<bool> _request(String title, String description) =>
      BoundedRegexMatcher.instance.request(
        _pattern.pattern,
        title: _capped(title),
        description: _capped(description),
        titleOnly: _titleOnly,
      );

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
        BoundedRegexMatcher.instance.isBroken(parsed._pattern.pattern)) {
      return KeywordRuleStatus.invalid;
    }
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

  /// Verdicts of budgeted rules this excluder settled: kept here, so a
  /// verdict dropped from the matcher's cache meanwhile still decides.
  Map<VerdictKey, bool>? _settled;

  /// Most worker matches requested at once while settling.
  static const _settleChunk = 1000;

  /// Resolves worker-matched (budgeted) rules for [texts] before a one-shot
  /// decision. Every budgeted rule that could decide each text — "only
  /// show", global and feed rules alike, without the short-circuiting of
  /// [excludes] — is matched, and [excludes] then answers from these
  /// verdicts, never from a pending one read as "no match". Throws
  /// [MatchUnavailable] when a verdict cannot be had: the caller must not
  /// decide then. Callers that re-evaluate on [BoundedRegexMatcher.version]
  /// (the list filter) do not need this; ones that decide once (cache
  /// membership, background passes) do. No cost without budgeted rules.
  Future<void> settle(
    Iterable<({String title, String description, String feedUrl})> texts,
  ) async {
    List<KeywordRule> budgetedOf(_RuleSet? set) => [
      for (final r in set?.rules ?? const <KeywordRule>[])
        if (r._budgeted) r,
    ];
    final global = budgetedOf(_globalRules);
    final any =
        global.isNotEmpty ||
        _feedRulesMap.values.any((s) => budgetedOf(s).isNotEmpty) ||
        _feedOnlyRulesMap.values.any((s) => budgetedOf(s).isNotEmpty);
    if (!any) return;
    final settled = <VerdictKey, bool>{};
    final asked = <VerdictKey>{};
    final pending = <Future<void>>[];
    for (final t in texts) {
      for (final rule in [
        ...global,
        ...budgetedOf(_feedRulesMap[t.feedUrl]),
        ...budgetedOf(_feedOnlyRulesMap[t.feedUrl]),
      ]) {
        final key = rule._verdictKey(t.title, t.description);
        if (!asked.add(key)) continue;
        pending.add(
          rule._request(t.title, t.description).then((v) => settled[key] = v),
        );
        if (pending.length >= _settleChunk) {
          await Future.wait(pending);
          pending.clear();
        }
      }
    }
    await Future.wait(pending);
    _settled = settled;
  }

  /// Whether [title]/[description] match a global or feed-scoped exclusion,
  /// or miss every "only show" rule of their feed.
  bool excludes({
    required String title,
    required String description,
    required String feedUrl,
  }) {
    bool matchesAny(_RuleSet rules) => rules.matchesAny(
      title: title,
      description: description,
      settled: _settled,
    );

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

/// A budgeted rule's verdict identity: pattern, title, and description
/// (null for a title-only rule) — full texts, compared by equality.
typedef VerdictKey = (String, String, String?);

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
      // `I` (kept uppercase in the word) starts where `i` starts, and also
      // at `ı`: its words are under both.
      final key = first == 0x49 ? 0x69 : first;
      (_byFirst[key] ??= []).add(word);
      if (first == 0x49) (_byFirst[0x49] ??= []).add(word);
      _starts[key] = 1;
      if (key >= 0x61 && key <= 0x7a) _starts[key - 0x20] = 1;
    }
    _kelvin = _byFirst[0x6b] != null;
    _longS = _byFirst[0x73] != null;
    _dottedI = _byFirst[0x69] != null;
    _dotlessI = _byFirst[0x49] != null;
    isEmpty = words.isEmpty;
  }

  /// Words by their lowercased first unit; `I` words also under `I`, the
  /// slot of the text's `ı`.
  final _byFirst = List<List<String>?>.filled(0x80, null);

  /// 1 for every ASCII code unit some word starts with, in either case.
  final _starts = Uint8List(0x80);
  late final bool _kelvin;
  late final bool _longS;

  /// Some word starts with `i` or `I`, which `İ` starts too (D-4).
  late final bool _dottedI;

  /// Some word starts with `I`, which `ı` starts too (D-4).
  late final bool _dotlessI;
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
      } else if (unit == 0x130 && _dottedI) {
        first = 0x69;
      } else if (unit == 0x131 && _dotlessI) {
        first = 0x49;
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
      final unit = text.codeUnitAt(i + j);
      final want = word.codeUnitAt(j);
      final folded = KeywordRule._fold(unit);
      if (folded == want) continue;
      // The I letters of [KeywordRule._literalSource]: `i` also takes `İ`;
      // `I` takes `i`, `I`, `İ` and `ı`.
      if (want == 0x69 && unit == 0x130) continue;
      if (want == 0x49 && (folded == 0x69 || unit == 0x130 || unit == 0x131)) {
        continue;
      }
      return false;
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

  bool matchesAny({
    required String title,
    required String description,
    Map<VerdictKey, bool>? settled,
  }) =>
      _anyField.matches(title) ||
      _titleOnly.matches(title) ||
      _anyField.matches(description) ||
      _others.any(
        (r) =>
            r.matches(title: title, description: description, settled: settled),
      );
}
