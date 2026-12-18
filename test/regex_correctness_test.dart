import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/bounded_regex_matcher.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';

/// Phase 4 C: verdict identity, complete settlement, bounded resources and
/// worker reliability of worker-matched keyword rules.
void main() {
  late BoundedRegexMatcher matcher;

  setUp(() {
    matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
      perMatchBudget: const Duration(milliseconds: 150),
    );
  });

  tearDown(() => matcher.dispose());

  /// Two different strings of one length with one String.hashCode.
  (String, String) collision() {
    final seen = <int, String>{};
    for (var i = 0; ; i++) {
      final text = 'text-${i.toRadixString(36).padLeft(8, '0')}';
      final other = seen[text.hashCode];
      if (other != null && other != text && other.length == text.length) {
        return (other, text);
      }
      seen[text.hashCode] = text;
    }
  }

  group('C.1 verdict identity', () {
    test('texts with equal length and hash never share a verdict', () async {
      final (a, b) = collision();
      expect(a.hashCode, b.hashCode);
      expect(a.length, b.length);
      expect(a, isNot(b));
      // A pattern matching exactly one of them, with a variable quantifier
      // so that it is worker-matched.
      final pattern = '^${RegExp.escape(a)}x*\$';
      expect(
        await matcher.request(
          pattern,
          title: a,
          description: '',
          titleOnly: true,
        ),
        isTrue,
      );
      // The old key (length:hashCode) answered `true` here from the cache.
      expect(
        matcher.verdict(pattern, title: b, description: '', titleOnly: true),
        isNull,
      );
      expect(
        await matcher.request(
          pattern,
          title: b,
          description: '',
          titleOnly: true,
        ),
        isFalse,
      );
    });
  });

  group('C.2 complete settlement', () {
    ({String title, String description, String feedUrl}) text(String t) =>
        (title: t, description: '', feedUrl: 'https://f.test/feed');

    test(
      'a pending "only show" rule does not cut the global rules out',
      () async {
        // Both worker-matched. Before: settle read the pending "only show"
        // verdict as no match, decided "excluded" at once and never queued the
        // global rule; the decision after settling then read that one pending.
        final excluder = KeywordExcluder(
          globalKeywords: const ['/sp+am/'],
          feedKeywordsMap: const {},
          feedOnlyKeywordsMap: const {
            'https://f.test/feed': ['/ke+p/'],
          },
        );
        final t = text('keep spam');
        await excluder.settle([t]);
        expect(
          excluder.excludes(
            title: t.title,
            description: t.description,
            feedUrl: t.feedUrl,
          ),
          isTrue,
        );
        final kept = text('keep this');
        final other = KeywordExcluder(
          globalKeywords: const ['/sp+am/'],
          feedKeywordsMap: const {},
          feedOnlyKeywordsMap: const {
            'https://f.test/feed': ['/ke+p/'],
          },
        );
        await other.settle([kept]);
        expect(
          other.excludes(
            title: kept.title,
            description: '',
            feedUrl: kept.feedUrl,
          ),
          isFalse,
        );
      },
    );

    test(
      'verdicts evicted from the cache during settlement still decide',
      () async {
        await matcher.dispose();
        matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
          cacheCapacity: 3,
        );
        final excluder = KeywordExcluder(
          globalKeywords: const ['/ne+dle/', '/ha+y/'],
          feedKeywordsMap: const {},
        );
        final texts = [
          for (var i = 0; i < 200; i++)
            text(i % 7 == 0 ? 'needle $i' : (i % 5 == 0 ? 'hay $i' : 'x $i')),
        ];
        await excluder.settle(texts);
        expect(matcher.debugCacheSize, lessThanOrEqualTo(3));
        for (var i = 0; i < 200; i++) {
          expect(
            excluder.excludes(
              title: texts[i].title,
              description: '',
              feedUrl: texts[i].feedUrl,
            ),
            i % 7 == 0 || i % 5 == 0,
            reason: texts[i].title,
          );
        }
      },
    );

    test('mixed literal and worker rules, title-only and feed rules', () async {
      final excluder = KeywordExcluder(
        globalKeywords: const ['crypto', 'title: /bre+aking/'],
        feedKeywordsMap: const {
          'https://f.test/feed': ['/de+al/'],
        },
      );
      final cases = {
        'crypto news': true,
        'breaking: storm': true,
        'deal of the day': true,
        'calm weather': false,
      };
      await excluder.settle([for (final t in cases.keys) text(t)]);
      for (final MapEntry(:key, :value) in cases.entries) {
        expect(
          excluder.excludes(
            title: key,
            description: '',
            feedUrl: 'https://f.test/feed',
          ),
          value,
          reason: key,
        );
      }
      // Title-only: a body match does not count.
      final body = KeywordExcluder(
        globalKeywords: const ['title: /bre+aking/'],
        feedKeywordsMap: const {},
      );
      final t = (
        title: 'Weather',
        description: 'breaking',
        feedUrl: 'https://f.test/feed',
      );
      await body.settle([t]);
      expect(
        body.excludes(
          title: t.title,
          description: t.description,
          feedUrl: t.feedUrl,
        ),
        isFalse,
      );
    });

    test(
      'a rule too slow to match is paused, and settlement still ends',
      () async {
        final excluder = KeywordExcluder(
          globalKeywords: const [r'/(a|aa)+$/'],
          feedKeywordsMap: const {},
        );
        final evil = text('${'a' * 60}!');
        await excluder.settle([evil]).timeout(const Duration(seconds: 20));
        expect(KeywordRule.statusOf(r'/(a|aa)+$/'), KeywordRuleStatus.tooSlow);
        expect(
          excluder.excludes(
            title: evil.title,
            description: '',
            feedUrl: evil.feedUrl,
          ),
          isFalse,
        );
      },
    );

    test('a disposed matcher fails settlement: no decision is made', () async {
      final excluder = KeywordExcluder(
        globalKeywords: const ['/z+z/'],
        feedKeywordsMap: const {},
      );
      final settling = excluder.settle([
        for (var i = 0; i < 50; i++) text('zz $i'),
      ]);
      final failed = expectLater(settling, throwsA(isA<MatchUnavailable>()));
      await matcher.dispose();
      await failed;
    });
  });

  group('C.3 bounded resources', () {
    test(
      'the queue is bounded; requests wait for room and all complete',
      () async {
        await matcher.dispose();
        matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
          maxQueued: 50,
          maxBatch: 10,
        );
        // Display lookups beyond the bound are not queued.
        for (var i = 0; i < 200; i++) {
          matcher.verdict(
            'q+',
            title: 'q $i',
            description: '',
            titleOnly: true,
          );
        }
        expect(matcher.debugQueued, lessThanOrEqualTo(50));
        final results = await Future.wait([
          for (var i = 0; i < 300; i++)
            matcher.request(
              'r+$i',
              title: 'r$i',
              description: '',
              titleOnly: true,
            ),
        ]).timeout(const Duration(seconds: 30));
        expect(results, everyElement(isTrue));
        await matcher.idle();
      },
    );
  });

  group('C.4 worker reliability', () {
    test('a worker that cannot start fails requests explicitly', () async {
      await matcher.dispose();
      matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
        debugSpawn: (_) async => throw StateError('no isolates (injected)'),
      );
      await expectLater(
        matcher.request('a+', title: 'a', description: '', titleOnly: true),
        throwsA(isA<MatchUnavailable>()),
      );
      await matcher.idle().timeout(const Duration(seconds: 5));
    });

    test('a worker that never answers its start times out', () async {
      await matcher.dispose();
      matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
        startTimeout: const Duration(milliseconds: 200),
        debugSpawn: (results) => Isolate.spawn(_silent, results),
      );
      await expectLater(
        matcher
            .request('a+', title: 'a', description: '', titleOnly: true)
            .timeout(const Duration(seconds: 10)),
        throwsA(isA<MatchUnavailable>()),
      );
    });

    test('a pattern that kills the worker is marked broken; the rest of the '
        'batch is still answered', () async {
      final broken = matcher.request(
        '(',
        title: 'x',
        description: '',
        titleOnly: true,
      );
      final fine = matcher.request(
        'f+',
        title: 'ff',
        description: '',
        titleOnly: true,
      );
      expect(await broken.timeout(const Duration(seconds: 10)), isFalse);
      expect(await fine.timeout(const Duration(seconds: 10)), isTrue);
      expect(matcher.isBroken('('), isTrue);
    });

    test('disposal while the worker starts leaves no worker behind', () async {
      await matcher.dispose();
      final started = Completer<void>();
      matcher = BoundedRegexMatcher.instance = BoundedRegexMatcher(
        debugSpawn: (results) async {
          started.complete();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          return Isolate.spawn(_answering, results);
        },
      );
      final pending = matcher.request(
        'a+',
        title: 'a',
        description: '',
        titleOnly: true,
      );
      final failed = expectLater(pending, throwsA(isA<MatchUnavailable>()));
      await started.future;
      await matcher.dispose();
      await failed;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(matcher.debugHasWorker, isFalse);
    });
  });
}

/// Starts but never sends its command port.
void _silent(SendPort _) {}

/// A real worker body: answers every match `true`.
void _answering(SendPort results) {
  final commands = ReceivePort();
  results.send(commands.sendPort);
  commands.listen((message) {
    final [batch, _, jobs as List] = message as List<Object?>;
    for (final _ in jobs) {
      results.send([batch, true]);
    }
  });
}
