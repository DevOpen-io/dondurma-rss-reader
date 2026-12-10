// Phase 4 C.5: the cost of matching every regex rule with a variable
// quantifier or backreference in the budgeted worker, against matching it
// synchronously on the calling isolate (the old path for such patterns).
// 10,000 synthetic articles per language (English, Turkish, Spanish).
//
//   BENCH_OUT=out.json flutter test tool/benchmarks/phase4_regex_bench_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/bounded_regex_matcher.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';

import 'storage_scaling_bench_test.dart' show StallProbe;

const _words = {
  'en': ['offline', 'reader', 'deal', 'deals', 'privacy', 'river', 'update'],
  'tr': ['çevrimdışı', 'okuyucu', 'fırsat', 'gizlilik', 'şehir', 'güncelleme'],
  'es': ['sin conexión', 'lector', 'oferta', 'ofertas', 'privacidad', 'río'],
};

/// A title each rule matches, used for every tenth article.
const _hits = {
  'en': '12 deals',
  'tr': 'Fırsat fırsat haberi',
  'es': 'Ofertas de hoy',
};

const _rules = {
  'en': r'/^\d+ (deals|offers)$/',
  'tr': r'/(fırsat)+ haberi/',
  'es': r'/ofertas? de \w+/',
};

void main() {
  final results = <Map<String, Object?>>[];
  tearDownAll(() {
    final out = Platform.environment['BENCH_OUT'];
    if (out != null) {
      File(
        out,
      ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(results));
    }
  });

  for (final lang in _words.keys) {
    test('regex rules, $lang', () async {
      final rnd = Random(lang.hashCode);
      final words = _words[lang]!;
      String sentence(int n) => [
        for (var i = 0; i < n; i++) words[rnd.nextInt(words.length)],
      ].join(' ');
      final texts = [
        for (var i = 0; i < 10000; i++)
          (
            title: i % 10 == 0
                ? _hits[lang]!
                : '${rnd.nextInt(50)} ${sentence(6)}',
            description: sentence(40),
            feedUrl: 'https://f$lang.test/feed',
          ),
      ];
      final rule = _rules[lang]!;
      final source = rule.substring(1, rule.length - 1);
      final regex = RegExp(source, caseSensitive: false, unicode: true);

      // Old path: synchronous on this isolate.
      var stall = StallProbe()..start();
      var sw = Stopwatch()..start();
      var syncHits = 0;
      for (final t in texts) {
        if (regex.hasMatch(t.title) || regex.hasMatch(t.description)) {
          syncHits++;
        }
      }
      final syncUs = sw.elapsedMicroseconds;
      final syncStall = stall.stop();

      // New path: settled in the worker.
      final matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher();
      final excluder = KeywordExcluder(
        globalKeywords: [rule],
        feedKeywordsMap: const {},
      );
      stall = StallProbe()..start();
      sw = Stopwatch()..start();
      await excluder.settle(texts);
      final settleUs = sw.elapsedMicroseconds;
      final settleStall = stall.stop();
      var workerHits = 0;
      for (final t in texts) {
        if (excluder.excludes(
          title: t.title,
          description: t.description,
          feedUrl: t.feedUrl,
        )) {
          workerHits++;
        }
      }
      await matcher.dispose();
      expect(workerHits, syncHits, reason: 'same verdicts');
      final entry = {
        'language': lang,
        'rule': rule,
        'articles': texts.length,
        'matches': syncHits,
        'sync_us': syncUs,
        'sync_ui_stall_us': syncStall,
        'worker_settle_us': settleUs,
        'worker_ui_stall_us': settleStall,
      };
      results.add(entry);
      // ignore: avoid_print
      print(jsonEncode(entry));
    }, timeout: Timeout.none);
  }
}
