// D-4: the cost of plain (non-regex) keyword rules on the display path,
// before and after the Turkish I policy. 10,000 synthetic articles per
// language (English, Turkish, Spanish), one rule list per language with
// ASCII words (the scan) and non-ASCII words (the RegExp).
//
//   BENCH_OUT=out.json flutter test tool/benchmarks/keyword_literal_bench_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';

const _words = {
  'en': [
    'offline',
    'reader',
    'deal',
    'privacy',
    'river',
    'update',
    'it is',
    'IT',
  ],
  'tr': ['çevrimdışı', 'okuyucu', 'fırsat', 'İzmir', 'şehir', 'ılıman', 'ISI'],
  // Turkish text no rule matches, before or after D-4: the miss path.
  'tr-miss': ['çevrimdışı', 'okuyucu', 'fırsat', 'İzmir', 'şehir', 'ılıman'],
  'es': [
    'sin conexión',
    'lector',
    'oferta',
    'privacidad',
    'río',
    'índice',
    'ÍNDICE',
  ],
};

/// A title the rules match, used for every tenth article.
const _hits = {
  'en': 'New crypto rules',
  'tr': 'İSTANBUL trafiği',
  'es': 'Más INFORMACIÓN hoy',
};

const _rules = {
  'en': ['sponsored', 'crypto', 'ILLINOIS', 'bitcoin', 'nft'],
  'tr': ['reklam', 'istanbul', 'İZMİR', 'ılık', 'sponsorlu'],
  'tr-miss': ['reklam', 'istanbul', 'İSKELE', 'ılgaz', 'sponsorlu', 'kiş'],
  'es': ['patrocinado', 'información', 'IRIS', 'oferta especial', 'cripto'],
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
    test('plain keyword rules, $lang', () {
      final rnd = Random(lang.codeUnits.fold<int>(0, (a, b) => a * 31 + b));
      final words = _words[lang]!;
      String sentence(int n) => [
        for (var i = 0; i < n; i++)
          rnd.nextInt(4) == 0
              ? words[rnd.nextInt(words.length)].toUpperCase()
              : words[rnd.nextInt(words.length)],
      ].join(' ');
      final texts = [
        for (var i = 0; i < 10000; i++)
          (
            title: i % 10 == 0 && _hits[lang] != null
                ? _hits[lang]!
                : sentence(8),
            description: sentence(60),
            feedUrl: 'f',
          ),
      ];
      final excluder = KeywordExcluder(
        globalKeywords: _rules[lang]!,
        feedKeywordsMap: const {},
      );
      final runs = <int>[];
      var hits = 0;
      for (var run = 0; run < 7; run++) {
        hits = 0;
        final sw = Stopwatch()..start();
        for (final t in texts) {
          if (excluder.excludes(
            title: t.title,
            description: t.description,
            feedUrl: t.feedUrl,
          )) {
            hits++;
          }
        }
        runs.add(sw.elapsedMicroseconds);
      }
      runs.sort();
      final entry = {
        'language': lang,
        'rules': _rules[lang],
        'articles': texts.length,
        'matches': hits,
        'median_us': runs[runs.length ~/ 2],
        'min_us': runs.first,
        'runs_us': runs,
      };
      results.add(entry);
      // ignore: avoid_print
      print(jsonEncode(entry));
    }, timeout: Timeout.none);
  }
}
