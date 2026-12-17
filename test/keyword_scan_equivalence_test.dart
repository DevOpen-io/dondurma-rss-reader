import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';

/// The ASCII keyword scan must answer exactly what the rule's RegExp
/// answers. The RegExp engine is the reference: these tests derive its
/// behaviour instead of assuming Unicode case-folding rules.
void main() {
  // The D-4 policy: `i`/`İ` match each other and `I`; `I` matches all four
  // I letters; everything else folds as the engine folds it.
  RegExp reference(String word) => RegExp(
    r'(?<![\p{L}\p{N}_])' +
        [
          for (final r in word.runes)
            switch (r) {
              0x69 || 0x130 => '[iİ]',
              0x49 => '[iİı]',
              _ => RegExp.escape(String.fromCharCode(r).toLowerCase()),
            },
        ].join() +
        r'(?![\p{L}\p{N}_])',
    caseSensitive: false,
    unicode: true,
  );

  // Before D-4: the lowercased word as typed.
  RegExp before(String word) => RegExp(
    r'(?<![\p{L}\p{N}_])' +
        RegExp.escape(word.toLowerCase()) +
        r'(?![\p{L}\p{N}_])',
    caseSensitive: false,
    unicode: true,
  );

  String capped(String text) =>
      text.length <= 1000 ? text : text.substring(0, 1000);

  test('case folding agrees with the RegExp engine for every code point', () {
    final all = StringBuffer();
    final codePoints = <int>[];
    for (var cp = 0; cp <= 0x10ffff; cp++) {
      if (cp >= 0xd800 && cp <= 0xdfff) continue;
      all.writeCharCode(cp);
      codePoints.add(cp);
    }
    final text = all.toString();
    // Code point index of each code-unit offset where a code point starts.
    final indexAt = <int, int>{};
    var offset = 0;
    for (var k = 0; k < codePoints.length; k++) {
      indexAt[offset] = k;
      offset += codePoints[k] > 0xffff ? 2 : 1;
    }
    var checked = 0;
    for (var c = 0; c < 0x80; c++) {
      final matched = {
        for (final m in RegExp(
          RegExp.escape(String.fromCharCode(c)),
          caseSensitive: false,
          unicode: true,
        ).allMatches(text))
          codePoints[indexAt[m.start]!],
      };
      final folded = KeywordRule.debugFold(c);
      final expected = {
        for (final cp in codePoints)
          if (cp <= 0xffff && KeywordRule.debugFold(cp) == folded) cp,
      };
      expect(matched, expected, reason: 'ASCII ${c.toRadixString(16)}');
      checked++;
    }
    expect(checked, 128);
  });

  test('plain ASCII rules use the scan; others keep the RegExp', () {
    expect(KeywordRule.tryParse('Sponsored')!.debugScanned, isTrue);
    expect(KeywordRule.tryParse('title: c++ news')!.debugScanned, isTrue);
    expect(KeywordRule.tryParse('çevrimdışı')!.debugScanned, isFalse);
    expect(KeywordRule.tryParse('/spons.red/')!.debugScanned, isFalse);
  });

  test('matches like the RegExp on 300,000 adversarial texts', () {
    final rnd = Random(20261210);
    const alphabet = [
      'a', 'b', 'k', 'K', 'K', 's', 'S', 'ſ', 'i', 'I', //
      'İ', 'ı', '_', '1', '٣', ' ', '-', '.', '+', 'é', 'ß', //
      'ͅ', 'а', '😀', '\ud83d', '\ude00', ' ', '\t', 'x',
    ];
    const words = [
      'k', 's', 'a', 'ab', 'ka', 'sk', 'a b', 'a-b', 'k1', '1', 'b_', //
      'c++', 'xs', 'is', 'Kas', 'SKA', 'a.b', 'ss', 'I', 'iI', 'Is', 'kI', //
    ];
    var hits = 0;
    for (var n = 0; n < 300000; n++) {
      final word = words[rnd.nextInt(words.length)];
      final rule = KeywordRule.tryParse(word)!;
      expect(rule.debugScanned, isTrue);
      final length = rnd.nextInt(8) == 0
          ? 990 + rnd.nextInt(20)
          : rnd.nextInt(12);
      final sb = StringBuffer();
      while (sb.length < length) {
        if (rnd.nextInt(6) == 0) {
          sb.write(rnd.nextBool() ? word.toUpperCase() : word);
        } else {
          sb.write(alphabet[rnd.nextInt(alphabet.length)]);
        }
      }
      final text = sb.toString();
      final expected = reference(word).hasMatch(capped(text));
      if (expected) hits++;
      expect(
        rule.matches(title: text, description: ''),
        expected,
        reason: 'word ${word.codeUnits} text ${text.codeUnits}',
      );
    }
    // Both outcomes are well represented.
    expect(hits, inInclusiveRange(30000, 270000));
  });

  test('a rule list matches like its RegExps, title-only rules included', () {
    final rnd = Random(7);
    const alphabet = [
      'a', 'b', 'k', 'K', '\u212a', 's', '\u017f', 'İ', 'ı', '_', '1', //
      ' ', '-', 'é', '😀', '\ud83d', 'x', 'i', 'I',
    ];
    const words = [
      'k', 's', 'ab', 'ka', 'sk', 'a b', 'x1', 'bs', 'kk', 'is', 'Ik', 'I', //
    ];
    for (var n = 0; n < 100000; n++) {
      final rules = [
        for (var r = 1 + rnd.nextInt(4); r > 0; r--)
          '${rnd.nextBool() ? 'title: ' : ''}${words[rnd.nextInt(words.length)]}',
      ];
      String text() {
        final length = rnd.nextInt(10) == 0
            ? 995 + rnd.nextInt(10)
            : rnd.nextInt(14);
        final sb = StringBuffer();
        while (sb.length < length) {
          sb.write(
            rnd.nextInt(5) == 0
                ? words[rnd.nextInt(words.length)].toUpperCase()
                : alphabet[rnd.nextInt(alphabet.length)],
          );
        }
        return sb.toString();
      }

      final title = text();
      final description = text();
      final expected = rules.any((rule) {
        final titleOnly = rule.startsWith('title: ');
        final re = reference(rule.replaceFirst('title: ', ''));
        return re.hasMatch(capped(title)) ||
            (!titleOnly && re.hasMatch(capped(description)));
      });
      final excluder = KeywordExcluder(
        globalKeywords: rules,
        feedKeywordsMap: const {},
      );
      expect(
        excluder.excludes(title: title, description: description, feedUrl: 'f'),
        expected,
        reason: '$rules ${title.codeUnits} ${description.codeUnits}',
      );
    }
  });

  test('without İ or ı on either side, verdicts are the old ones (D-4)', () {
    final rnd = Random(4);
    const alphabet = [
      'a', 'i', 'I', 'k', 'K', 's', 'n', 'é', 'É', 'ß', 'ş', 'Ş', 'ç', //
      'Ç', 'ñ', 'Ñ', 'í', 'Í', ' ', '-', '_', '1', '😀', 'x',
    ];
    const words = [
      'in', 'IN', 'is', 'kiss', 'ñi', 'ÍNDICE', 'índice', 'şiş', 'ŞIŞ', //
      'çay', 'Iks', 'ski', 'a b', 'niña', 'NIÑA',
    ];
    var hits = 0;
    for (var n = 0; n < 200000; n++) {
      final word = words[rnd.nextInt(words.length)];
      if (word.contains('İ') || word.contains('ı')) continue;
      final rule = KeywordRule.tryParse(word)!;
      final sb = StringBuffer();
      final length = rnd.nextInt(14);
      while (sb.length < length) {
        sb.write(
          rnd.nextInt(5) == 0
              ? (rnd.nextBool() ? word.toUpperCase() : word)
              : alphabet[rnd.nextInt(alphabet.length)],
        );
      }
      final text = sb.toString();
      if (text.contains('İ') || text.contains('ı')) continue;
      final expected = before(word).hasMatch(text);
      if (expected) hits++;
      expect(
        rule.matches(title: text, description: ''),
        expected,
        reason: 'word $word text $text',
      );
    }
    expect(hits, inInclusiveRange(10000, 190000));
  });

  test('non-ASCII rules with I letters match like the policy RegExp', () {
    final rnd = Random(130);
    const alphabet = [
      'i', 'I', 'İ', 'ı', 'n', 'ó', 'Ó', 'z', 'ç', 'Ç', 'e', ' ', '-', //
      '😀', 'x', 'k',
    ];
    const words = [
      'información', 'İzmir', 'İZMİR', 'çiçek', 'Içe', 'niçó', 'İ', //
      'iç', 'zİn',
    ];
    var hits = 0;
    for (var n = 0; n < 200000; n++) {
      final word = words[rnd.nextInt(words.length)];
      final rule = KeywordRule.tryParse(word)!;
      expect(rule.debugScanned, isFalse);
      final sb = StringBuffer();
      final length = rnd.nextInt(16);
      while (sb.length < length) {
        sb.write(
          rnd.nextInt(5) == 0
              ? (rnd.nextBool() ? word.toUpperCase() : word.toLowerCase())
              : alphabet[rnd.nextInt(alphabet.length)],
        );
      }
      final text = sb.toString();
      final expected = reference(word).hasMatch(text);
      if (expected) hits++;
      expect(
        rule.matches(title: 'x', description: text),
        expected,
        reason: 'word $word text $text',
      );
    }
    expect(hits, inInclusiveRange(10000, 190000));
  });

  test('rules with dotless ı match like a letter-by-letter reference', () {
    // The policy stated letter by letter, no RegExp built from the rule.
    const dotted = {0x69, 0x130};
    bool same(int rule, int text) {
      if (rule == 0x49 || text == 0x49) {
        return {0x49, 0x69, 0x130, 0x131}.contains(rule == 0x49 ? text : rule);
      }
      if (rule == 0x131 || text == 0x131) return rule == text;
      if (dotted.contains(rule) || dotted.contains(text)) {
        return dotted.contains(rule) && dotted.contains(text);
      }
      return RegExp(
        RegExp.escape(String.fromCharCode(rule)),
        caseSensitive: false,
        unicode: true,
      ).hasMatch(String.fromCharCode(text));
    }

    final letter = RegExp(r'^[\p{L}\p{N}_]$', unicode: true);
    bool reference(String word, String text) {
      final w = word.runes.toList();
      final t = text.runes.toList();
      for (var i = 0; i + w.length <= t.length; i++) {
        var ok = true;
        for (var j = 0; j < w.length && ok; j++) {
          ok = same(w[j], t[i + j]);
        }
        if (!ok) continue;
        if (i > 0 && letter.hasMatch(String.fromCharCode(t[i - 1]))) continue;
        if (i + w.length < t.length &&
            letter.hasMatch(String.fromCharCode(t[i + w.length]))) {
          continue;
        }
        return true;
      }
      return false;
    }

    final rnd = Random(131);
    const alphabet = [
      'i', 'I', 'İ', 'ı', 'l', 'L', 'k', 'K', 'ğ', 'Ğ', ' ', '-', 'x', //
      '\uE000', '😀',
    ];
    const words = ['ılık', 'ILIK', 'Ilık', 'ığdır', 'kı', 'ıi', 'Iı', 'ı'];
    var hits = 0;
    for (var n = 0; n < 100000; n++) {
      final word = words[rnd.nextInt(words.length)];
      final rule = KeywordRule.tryParse(word)!;
      final sb = StringBuffer();
      final length = rnd.nextInt(12);
      while (sb.length < length) {
        sb.write(
          rnd.nextInt(4) == 0
              ? (rnd.nextBool() ? word.toUpperCase() : word)
              : alphabet[rnd.nextInt(alphabet.length)],
        );
      }
      final text = sb.toString();
      // A real U+E000 in the text reads as `I`: excluded from the check.
      if (text.contains('\uE000') && word.contains('ı')) continue;
      final expected = reference(word, text);
      if (expected) hits++;
      expect(
        rule.matches(title: text, description: ''),
        expected,
        reason: 'word $word text ${text.runes.toList()}',
      );
    }
    expect(hits, inInclusiveRange(5000, 95000));
  });
}
