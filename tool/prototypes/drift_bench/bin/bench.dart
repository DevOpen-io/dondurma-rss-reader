// Candidate D: SQLite through Drift, the same operations, dataset and
// durability as tool/benchmarks/phase4_storage_compare_test.dart's
// SqliteCandidate. Runs as a plain Dart process (this package does not
// depend on Flutter), so absolute RSS differs from the flutter test runs:
// compare the deltas. Synthetic data only.
//
//   dart run bin/bench.dart <dir> <n> <out.json> [background]
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift_bench/archive_db.dart';

int bodyLength(int i) {
  final rnd = Random(i * 7919 + 17);
  final u1 = 1.0 - rnd.nextDouble();
  final u2 = rnd.nextDouble();
  final z = sqrt(-2 * log(u1)) * cos(2 * pi * u2);
  return exp(log(16384) + 0.6 * z).round().clamp(4096, 65536);
}

const _en = ['the', 'reader', 'offline', 'article', 'privacy', 'river', //
  'mountain', 'signal', 'quiet', 'garden', 'harbor', 'lantern', 'meadow',
  'local'];
const _tr = ['ve', 'bir', 'için', 'çevrimdışı', 'gizlilik', 'ağaç', 'şehir',
  'güneş', 'yağmur', 'öğrenci', 'kütüphane', 'ılık', 'dağ', 'haber'];

/// Same algorithm as storage_scaling_bench_test.dart's bodyFor.
String bodyFor(int i, {int salt = 0}) {
  final target = bodyLength(i);
  final rnd = Random(i * 104729 + salt * 15485863 + 3);
  final words = i.isEven ? _tr : _en;
  final sb = StringBuffer('<article><h2>Article $i</h2><p>');
  var sentence = 0;
  while (sb.length < target) {
    sb
      ..write(words[rnd.nextInt(words.length)])
      ..write(rnd.nextInt(1000).toRadixString(36))
      ..write(' ');
    if (rnd.nextInt(12) == 0) {
      sb.write('. ');
      if (++sentence % 6 == 0) sb.write('</p>\n<p>');
      if (rnd.nextInt(10) == 0) {
        sb.write('<a href="https://site${i % 200}.example/x/$sentence">link</a> ');
      }
    }
  }
  return sb.toString().substring(0, target);
}

String keyOf(int i) =>
    jsonEncode(['https://feed${i % 200}.example/rss', 'id-$i']);

/// ArticleRecord.toJson's fields for recordFor(i), without the body.
Map<String, Object?> metaFor(int i) => {
  'id': 'id-$i',
  'feedUrl': 'https://feed${i % 200}.example/rss',
  'link': 'https://site${i % 200}.example/post/$i',
  'title': 'Article $i',
  'siteName': 'Site ${i % 200}',
  'bodyState': 'ready',
  'bodySource': 'extracted',
  'publishedAt':
      DateTime.utc(2026, 1, 1).add(Duration(minutes: i)).toIso8601String(),
  'savedAt':
      DateTime.utc(2026, 6, 1).add(Duration(minutes: i)).toIso8601String(),
  'imageUrls': ['https://cdn.example/img/$i.jpg'],
  'media': {
    'https://cdn.example/img/$i.jpg': {
      'file': 'm/$i.jpg',
      'byteSize': 40000,
      'state': 'ready',
      'attempts': 0,
    },
  },
  'owners': [i.isEven ? 'bookmark' : 'tempCache'],
  'generation': 1,
  'tombstoned': false,
  'attempts': 0,
};

Map<String, Object?> stats(List<int> v) {
  final s = [...v]..sort();
  int q(double p) => s[min(s.length - 1, max(0, (p * s.length).ceil() - 1))];
  return {
    'n': s.length,
    'median_us': q(.5),
    'p95_us': q(.95),
    'p99_us': q(.99),
    'max_us': s.last,
    'iqr_us': q(.75) - q(.25),
  };
}

Future<void> main(List<String> args) async {
  final dir = Directory('${args[0]}/drift_${args[1]}');
  final n = int.parse(args[1]);
  final background = args.length > 3 && args[3] == 'background';
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  final path = '${dir.path}/archive.db';
  final result = <String, Object?>{
    'variant': background ? 'drift_background' : 'drift',
    'records': n,
    'mode': 'dart run (host VM, JIT)',
    'rss_process_start': ProcessInfo.currentRss,
  };

  var sw = Stopwatch()..start();
  var db = ArchiveDb.open(path, background: background);
  await db.transaction(() async {
    await db.batch((b) {
      for (var i = 0; i < n; i++) {
        final m = metaFor(i);
        b.insert(
          db.records,
          RecordsCompanion.insert(
            key: keyOf(i),
            feedUrl: m['feedUrl'] as String,
            id: m['id'] as String,
            title: Value(m['title'] as String),
            publishedAt: Value(m['publishedAt'] as String),
            generation: 1,
            tombstoned: false,
            owners: jsonEncode(m['owners']),
            meta: jsonEncode(m),
          ),
        );
        b.insert(db.bodies, BodiesCompanion.insert(key: keyOf(i), body: bodyFor(i)));
      }
    });
  });
  await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
  await db.close();
  result['seed_us'] = sw.elapsedMicroseconds;
  result['disk_bytes'] = dir
      .listSync()
      .whereType<File>()
      .fold<int>(0, (s, f) => s + f.lengthSync());
  Process.runSync('sync', const []);

  final rssBefore = ProcessInfo.currentRss;
  sw = Stopwatch()..start();
  db = ArchiveDb.open(path, background: background);
  final page = await (db.select(db.records)
        ..where((r) => r.tombstoned.equals(false))
        ..orderBy([(r) => OrderingTerm.desc(r.publishedAt)])
        ..limit(50))
      .get();
  final pageMeta = [for (final r in page) jsonDecode(r.meta)];
  result['first_page_us'] = sw.elapsedMicroseconds;
  result['rss_after_first_page_delta'] = ProcessInfo.currentRss - rssBefore;
  if (pageMeta.length != min(50, n)) throw StateError('page');

  sw = Stopwatch()..start();
  final all = [
    for (final r in await db.select(db.records).get()) jsonDecode(r.meta),
  ];
  result['all_metadata_us'] = sw.elapsedMicroseconds;
  if (all.length != n) throw StateError('all');
  result['rss_after_all_metadata_delta'] = ProcessInfo.currentRss - rssBefore;

  sw = Stopwatch()..start();
  final joined = await db
      .select(db.records)
      .join([innerJoin(db.bodies, db.bodies.key.equalsExp(db.records.key))])
      .get();
  var withBodies = 0;
  for (final row in joined) {
    final m = jsonDecode(row.readTable(db.records).meta) as Map;
    m['body'] = row.readTable(db.bodies).body;
    withBodies++;
  }
  result['all_with_bodies_us'] = sw.elapsedMicroseconds;
  if (withBodies != n) throw StateError('bodies');
  result['rss_after_all_with_bodies_delta'] =
      ProcessInfo.currentRss - rssBefore;

  final probe = keyOf(n ~/ 2);
  sw = Stopwatch()..start();
  final coldDb = ArchiveDb.open(path, background: background);
  final coldRow = await (coldDb.select(
    coldDb.records,
  )..where((r) => r.key.equals(probe))).getSingle();
  final coldBody = await (coldDb.select(
    coldDb.bodies,
  )..where((b) => b.key.equals(probe))).getSingle();
  jsonDecode(coldRow.meta);
  result['cold_lookup_us'] = sw.elapsedMicroseconds;
  await coldDb.close();
  if (coldBody.body != bodyFor(n ~/ 2)) throw StateError('cold');

  final warm = <int>[];
  for (var k = 0; k < 200; k++) {
    final key = keyOf((k * 7919) % n);
    sw = Stopwatch()..start();
    final row = await (db.select(
      db.records,
    )..where((r) => r.key.equals(key))).getSingle();
    jsonDecode(row.meta);
    warm.add(sw.elapsedMicroseconds);
  }
  result['warm_meta'] = stats(warm);

  final bodies = <int>[];
  for (var k = 0; k < 50; k++) {
    final key = keyOf((k * 7919) % n);
    sw = Stopwatch()..start();
    await (db.select(db.bodies)..where((b) => b.key.equals(key))).getSingle();
    bodies.add(sw.elapsedMicroseconds);
  }
  result['body'] = stats(bodies);

  Future<void> patchAttempts(String key, int attempts) async {
    final row = await (db.select(
      db.records,
    )..where((r) => r.key.equals(key))).getSingle();
    final m = jsonDecode(row.meta) as Map<String, Object?>;
    m['attempts'] = attempts;
    await (db.update(db.records)..where((r) => r.key.equals(key))).write(
      RecordsCompanion(meta: Value(jsonEncode(m))),
    );
  }

  final meta = <int>[];
  for (var k = 0; k < 50; k++) {
    sw = Stopwatch()..start();
    await db.transaction(() => patchAttempts(keyOf((k * 31) % n), k % 5));
    meta.add(sw.elapsedMicroseconds);
  }
  result['update_meta'] = stats(meta);

  final bodyUpdates = <int>[];
  for (var k = 0; k < 20; k++) {
    final i = (k * 131) % n;
    final b = bodyFor(i, salt: 7);
    sw = Stopwatch()..start();
    await (db.update(db.bodies)..where((r) => r.key.equals(keyOf(i)))).write(
      BodiesCompanion(body: Value(b)),
    );
    bodyUpdates.add(sw.elapsedMicroseconds);
  }
  result['update_body'] = stats(bodyUpdates);

  final batches = <int>[];
  for (var k = 0; k < 10; k++) {
    sw = Stopwatch()..start();
    await db.transaction(() async {
      for (var j = 0; j < 20; j++) {
        await patchAttempts(keyOf((k * 97 + j) % n), k % 5);
      }
    });
    batches.add(sw.elapsedMicroseconds);
  }
  result['batch20'] = stats(batches);

  result['rss_steady'] = ProcessInfo.currentRss;
  result['rss_steady_delta'] = ProcessInfo.currentRss - rssBefore;
  result['max_rss'] = ProcessInfo.maxRss;
  await db.close();
  dir.deleteSync(recursive: true);
  File(args[2]).writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert(result),
  );
  // ignore: avoid_print
  print(jsonEncode(result));
}
