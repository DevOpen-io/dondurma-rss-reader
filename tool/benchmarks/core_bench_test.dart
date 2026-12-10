// Host benchmarks for storage, filtering and RSS parsing.
//
// Run: tool/benchmarks/run.sh <output.json>
//
// These run under `flutter test` on the host VM (JIT, no device, no UI), so
// they compare commits on one machine; they are not release-mode device
// numbers. Every dataset is generated deterministically.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/services/article_cleanup_service.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_media_store.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/feed_list_filter.dart';
import 'package:ice_cream_rss_reader/services/feed_service.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

const _warmup = 3;
const _runs = 20;

final _results = <Map<String, Object?>>[];

/// Times [body] [_warmup] + [runs] times and records median/p95/p99 (µs).
Future<void> _measure(
  String name,
  Future<void> Function() body, {
  int runs = _runs,
  int warmup = _warmup,
  Map<String, Object?> extra = const {},
}) async {
  for (var i = 0; i < warmup; i++) {
    await body();
  }
  final samples = <int>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    await body();
    samples.add(sw.elapsedMicroseconds);
  }
  samples.sort();
  int pct(double p) =>
      samples[min(samples.length - 1, (p * samples.length).ceil() - 1)];
  _results.add({
    'name': name,
    'runs': runs,
    'warmup': warmup,
    'median_us': pct(0.5),
    'p95_us': pct(0.95),
    'p99_us': pct(0.99),
    'min_us': samples.first,
    'max_rss_bytes': ProcessInfo.maxRss,
    ...extra,
  });
}

String _body(Random rnd, int bytes) {
  const words = [
    'feed',
    'local',
    'reader',
    'offline',
    'article',
    'privacy',
    'river',
    'mountain',
    'signal',
    'quiet',
    'garden',
    'harbor',
    'lantern',
    'meadow',
  ];
  final sb = StringBuffer('<p>');
  while (sb.length < bytes) {
    sb
      ..write(words[rnd.nextInt(words.length)])
      ..write(' ');
  }
  sb.write('</p>');
  return sb.toString();
}

ArticleRecord _record(int i, Random rnd, int bodyBytes) => ArticleRecord(
  id: 'id-$i',
  feedUrl: 'https://feed${i % 200}.example/rss',
  link: 'https://site${i % 200}.example/post/$i',
  title: 'Article $i',
  body: _body(rnd, bodyBytes),
  bodyState: MediaState.ready,
  bodySource: 'extracted',
  owners: {i.isEven ? 'bookmark' : 'tempCache'},
  media: {
    'https://cdn.example/img/$i.jpg': MediaEntry(
      file: 'm/$i.jpg',
      byteSize: 40000,
      state: MediaState.ready,
    ),
  },
);

List<FeedItem> _items(int n) {
  final rnd = Random(7);
  final base = DateTime.utc(2026, 12, 1);
  return [
    for (var i = 0; i < n; i++)
      FeedItem(
        id: 'g-$i',
        siteName: 'Site ${i % 200}',
        title: 'Headline $i about ${i % 3 == 0 ? 'privacy' : 'weather'}',
        description: _body(rnd, 300),
        link:
            'https://site${i % 200}.example/post/${i % (n ~/ 20 + 1) == 0 ? 0 : i}',
        feedUrl: 'https://feed${i % 200}.example/rss',
        category: 'Cat ${i % 12}',
        pubDate: base.subtract(Duration(minutes: i)),
      ),
  ];
}

Uint8List _rss(int items) {
  final rnd = Random(11);
  final sb = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel>'
    '<title>Bench</title><link>https://bench.example/</link>',
  );
  for (var i = 0; i < items; i++) {
    sb.write(
      '<item><title>Item $i &amp; more</title>'
      '<link>https://bench.example/p/$i</link><guid>g-$i</guid>'
      '<pubDate>Tue, 01 Dec 2026 10:${(i % 60).toString().padLeft(2, '0')}:00 GMT</pubDate>'
      '<description><![CDATA[${_body(rnd, 1500)}<img src="/i/$i.png">]]></description>'
      '</item>',
    );
  }
  sb.write('</channel></rss>');
  return Uint8List.fromList(utf8.encode(sb.toString()));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUpAll(() {
    root = Directory.systemTemp.createTempSync('dondurma_bench_');
  });

  tearDownAll(() {
    final out = Platform.environment['BENCH_OUT'];
    final payload = const JsonEncoder.withIndent('  ').convert({
      'dart': Platform.version,
      'os': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'cpus': Platform.numberOfProcessors,
      'mode': 'flutter test (host VM, JIT)',
      'results': _results,
    });
    if (out != null) File(out).writeAsStringSync(payload);
    root.deleteSync(recursive: true);
  });

  for (final n in const [100, 1000, 5000, 10000, 25000]) {
    test('record store with $n records', () async {
      final rnd = Random(n);
      final file = File('${root.path}/state_$n.json');
      ArticleRecordStore open() =>
          ArticleRecordStore(FileObservedArticlePersistence(stateFile: file));
      // Seed through the public API in one state write per record would
      // cost O(n²); write the schema-2 state once instead.
      final records = <String, Object?>{};
      for (var i = 0; i < n; i++) {
        final r = _record(i, rnd, 2048);
        records[ArticleRef(r.feedUrl, r.id).key] = r.toJson();
      }
      file.writeAsStringSync(
        jsonEncode({
          'schema': ArticleRecordStore.schemaVersion,
          'epoch': 1,
          'records': records,
          'seen': <String, Object?>{},
          'quarantine': <String, Object?>{},
        }),
      );
      final size = file.lengthSync();
      final extra = {'records': n, 'state_file_bytes': size};
      final heavy = n >= 10000;
      final runs = heavy ? 5 : _runs;
      final warmup = heavy ? 1 : _warmup;
      final probe = ArticleRef(
        'https://feed${n ~/ 2 % 200}.example/rss',
        'id-${n ~/ 2}',
      );

      await _measure(
        'store.cold_read n=$n',
        () async {
          expect(await open().read(probe), isNotNull);
        },
        runs: runs,
        warmup: warmup,
        extra: extra,
      );

      final warm = open();
      await warm.read(probe);
      await _measure(
        'store.warm_read n=$n',
        () async {
          expect(await warm.read(probe), isNotNull);
        },
        runs: runs,
        warmup: warmup,
        extra: extra,
      );

      var bump = 0;
      await _measure(
        'store.update n=$n',
        () async {
          final r = await warm.mutate(
            probe,
            (c) => c!.copyWith(attempts: ++bump % 5),
          );
          expect(r, StoreWriteResult.applied);
        },
        runs: runs,
        warmup: warmup,
        extra: extra,
      );

      var next = n;
      await _measure(
        'store.insert n=$n',
        () async {
          final r = _record(next++, rnd, 2048);
          expect(await warm.write(r), StoreWriteResult.applied);
        },
        runs: runs,
        warmup: warmup,
        extra: extra,
      );

      await _measure(
        'store.list_records n=$n',
        () async {
          expect((await warm.listRecords()).length, greaterThanOrEqualTo(n));
        },
        runs: runs,
        warmup: warmup,
        extra: extra,
      );

      // The baseline sweep is O(records x state size): beyond 5,000
      // records one baseline pass takes many minutes.
      if (n <= 5000) {
        final cleanup = ArticleCleanupService(
          records: warm,
          media: ArticleMediaStore(root: Directory('${root.path}/media_$n')),
        );
        await _measure(
          'cleanup.sweep_noop n=$n',
          () async {
            // Every record keeps its claim: the pass changes nothing, so this
            // is the steady-state cost paid after each cache save.
            final r = await cleanup.sweep(
              isBookmarked: (ref) => int.parse(ref.id.substring(3)).isEven,
            );
            expect(r.failed, isFalse);
            expect(r.tombstoned, 0);
          },
          runs: heavy ? 3 : 10,
          warmup: 1,
          extra: extra,
        );
      }

      await _measure(
        'store.batch_update_x20 n=$n',
        () async {
          for (var i = 0; i < 20; i++) {
            await warm.mutate(
              ArticleRef('https://feed${i % 200}.example/rss', 'id-$i'),
              (c) => c?.copyWith(attempts: (c.attempts + 1) % 5),
            );
          }
        },
        runs: heavy ? 2 : 5,
        warmup: 1,
        extra: extra,
      );
    }, timeout: const Timeout(Duration(minutes: 20)));
  }

  for (final n in const [1000, 10000, 50000]) {
    test('filter/search over $n items', () async {
      final items = _items(n);
      final read = <String>{for (var i = 0; i < n; i += 3) items[i].id};
      bool isRead(FeedItem i) => read.contains(i.id);
      List<FeedItem> run({String q = '', String readFilter = 'all'}) =>
          applyFeedFilters(
            items: items,
            isRead: isRead,
            selectedCategory: null,
            selectedFeedUrl: null,
            searchQuery: q,
            readFilter: readFilter,
            filterCategories: const {},
            globalKeywords: const ['sponsored', 'giveaway'],
            feedKeywordsMap: const {},
          ).toList();
      final extra = {'items': n};
      await _measure('filter.all n=$n', () async => run(), extra: extra);
      await _measure(
        'filter.unread n=$n',
        () async => run(readFilter: 'unread'),
        extra: extra,
      );
      await _measure(
        'search.query n=$n',
        () async => run(q: 'privacy'),
        extra: extra,
      );
    });
  }

  for (final n in const [50, 500]) {
    test('RSS parse of $n items', () async {
      final bytes = _rss(n);
      await _measure('parse.rss2 items=$n', () async {
        final items = FeedService.parseFeedBody((
          bodyBytes: bytes,
          category: 'Bench',
          url: 'https://bench.example/rss',
          contentType: 'application/rss+xml; charset=utf-8',
        ));
        expect(items, isNotEmpty);
      }, extra: {'items': n, 'bytes': bytes.length});
    });
  }

  for (final n in const [1000, 5000]) {
    test('FeedProvider with $n cached items', () async {
      for (final channel in const [
        MethodChannel('dev.fluttercommunity.plus/connectivity'),
        MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (_) async => null);
      }
      final hiveDir = Directory('${root.path}/hive_$n')..createSync();
      Hive.init(hiveDir.path);
      for (final name in ['feeds', 'settings', 'bookmarks']) {
        await Hive.openBox(name);
      }
      final items = _items(n);
      await Hive.box(
        'feeds',
      ).put('cachedItemsJson', jsonEncode([for (final i in items) i.toJson()]));
      final extra = {'items': n};

      await _measure(
        'provider.cache_load n=$n',
        () async {
          final feed = FeedProvider();
          await feed.refreshAll(); // No subscriptions: startup load only.
          expect(feed.items, hasLength(n));
          feed.dispose();
        },
        runs: 10,
        warmup: 2,
        extra: extra,
      );

      final feed = FeedProvider();
      await feed.refreshAll();
      var notifications = 0;
      feed.addListener(() => notifications++);

      var cursor = 0;
      notifications = 0;
      await _measure('provider.mark_read+filter n=$n', () async {
        await feed.markAsRead(feed.items[cursor++ % n]);
        expect(feed.filteredItems, isNotEmpty);
      }, extra: extra);
      final perMark = notifications / (_runs + _warmup);

      notifications = 0;
      await _measure(
        'provider.mark_read_batch_x200+filter n=$n',
        () async {
          await feed.markItemsAsRead(
            feed.items.skip(cursor).take(200).toList(),
          );
          cursor += 200;
          expect(feed.filteredItems, isNotNull);
        },
        runs: 10,
        warmup: 1,
        extra: extra,
      );
      final perBatch = notifications / 11;

      notifications = 0;
      var q = 0;
      await _measure('provider.search+filter n=$n', () async {
        feed.setSearchQuery((q++).isEven ? 'privacy' : 'weather');
        expect(feed.filteredItems, isNotEmpty);
      }, extra: extra);
      final perSearch = notifications / (_runs + _warmup);
      feed.setSearchQuery('');

      _results.add({
        'name': 'provider.notify_counts n=$n',
        'notify_per_mark_read': perMark,
        'notify_per_batch_mark_read': perBatch,
        'notify_per_search': perSearch,
        ...extra,
      });
      await feed.flushReadStates();
      feed.dispose();
      await Hive.close();
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
