// Phase 4 E.2/J: storage candidates measured with EQUIVALENT operations in
// ONE kind of process (flutter test, host JIT), one (variant, size) per
// process so RSS figures are per run. Synthetic data only
// (storage_scaling_bench_test.dart's dataset: realistic bodies, half
// Turkish, ownership, media manifests).
//
//   BENCH_VARIANT=sqlite BENCH_SIZES=10000 BENCH_OUT=out.json \
//     flutter test tool/benchmarks/phase4_storage_compare_test.dart
//
// Variants: journal (current hardened journal), journal_lazy (journal of
// metadata + one durable file per body: candidate B, bounded prototype),
// sqlite (metadata and body tables, candidate C), sqlite_files (SQLite
// metadata + one durable file per body, candidate E). Drift (candidate D)
// is measured in its own package (tool/prototypes/drift_bench).
//
// Durability is the same everywhere: every acknowledged write is fsynced
// (journal: append + fsync; SQLite: WAL + synchronous=FULL; body files:
// temp + fsync + rename + directory fsync).
//
// Operations measured the same way for every variant:
// - first_page: open, then the 50 newest records' metadata.
// - all_metadata: every record's metadata (the journal can only produce
//   whole records: it is reported as is, and named so).
// - all_with_bodies: every record with its body (the equivalent full
//   materialization).
// - cold_lookup: a fresh instance reads one record with its body.
// - warm_meta: one record's metadata, warm (x200).
// - body: one body, warm (x50).
// - update_meta / update_body / batch20: durable writes.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/lifecycle_mutex.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';
import 'package:sqlite3/sqlite3.dart';

import 'storage_scaling_bench_test.dart'
    show StallProbe, bodyFor, recordFor, refOf;

final _env = Platform.environment;

Map<String, Object?> _stats(List<int> v) {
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

int _fsyncProbeUs(Directory dir) {
  final f = File('${dir.path}/fsync_probe.bin');
  final r = f.openSync(mode: FileMode.append);
  final s = <int>[];
  for (var i = 0; i < 50; i++) {
    final sw = Stopwatch()..start();
    r.writeFromSync(List.filled(200, 1));
    r.flushSync();
    s.add(sw.elapsedMicroseconds);
  }
  r.closeSync();
  f.deleteSync();
  s.sort();
  return s[25];
}

int _dirBytes(Directory d) => d
    .listSync(recursive: true)
    .whereType<File>()
    .fold(0, (sum, f) => sum + f.lengthSync());

/// What every candidate offers the benchmark.
abstract class Candidate {
  Future<void> seed(int n);
  Future<void> open();
  Future<List<Map<String, Object?>>> firstPage(int limit);
  Future<int> allMetadata();
  Future<int> allWithBodies();
  Future<Map<String, Object?>?> coldLookup(ArticleRef ref);
  Future<Map<String, Object?>?> warmMeta(ArticleRef ref);
  Future<String?> body(ArticleRef ref);
  Future<void> updateMeta(ArticleRef ref, int attempts);
  Future<void> updateBody(ArticleRef ref, String body);
  Future<void> batch(List<ArticleRef> refs, int attempts);
  Future<void> close();
}

Map<String, Object?> _metaOf(Map<String, Object?> record) =>
    {...record}..remove('body');

// ------------------------------------------------------------- journal

class JournalCandidate implements Candidate {
  JournalCandidate(this.dir, {this.lazyBodies = false});
  final Directory dir;
  final bool lazyBodies;
  late ArticleRecordStore store;
  File get file => File('${dir.path}/feeds.hive.article-archive.v3.json');
  Directory get bodies => Directory('${dir.path}/bodies');

  ArticleRecordStore _new() =>
      ArticleRecordStore(KernelLockedArchivePersistence(stateFile: file));

  String _bodyPath(ArticleRef ref) =>
      '${bodies.path}/${ref.key.hashCode.toUnsigned(32)}_${ref.id}.html';

  void _writeBodyDurably(ArticleRef ref, String body) {
    final path = _bodyPath(ref);
    final temp = File('$path.tmp');
    final raf = temp.openSync(mode: FileMode.write);
    raf.writeFromSync(utf8.encode(body));
    raf.flushSync();
    raf.closeSync();
    temp.renameSync(path);
    LifecycleMutexBindings().syncDirectory(bodies.path);
  }

  @override
  Future<void> seed(int n) async {
    bodies.createSync(recursive: true);
    final out = file.openSync(mode: FileMode.write);
    out.writeStringSync(
      '{"gen":1,"schema":${ArticleRecordStore.schemaVersion},"records":{',
    );
    for (var i = 0; i < n; i++) {
      if (i > 0) out.writeStringSync(',');
      final json = recordFor(i).toJson();
      if (lazyBodies) {
        File(_bodyPath(refOf(i))).writeAsStringSync(json['body'] as String);
        json.remove('body');
      }
      out.writeFromSync(
        utf8.encode('${jsonEncode(refOf(i).key)}:${jsonEncode(json)}'),
      );
    }
    out.writeStringSync('},"seen":{},"quarantine":{},"epoch":1}');
    out.closeSync();
    File('${file.path}.log').writeAsBytesSync(
      // header frame of generation 1
      _header(1),
    );
  }

  @override
  Future<void> open() async {
    store = _new();
  }

  @override
  Future<List<Map<String, Object?>>> firstPage(int limit) async {
    final all = await store.listRecords();
    all.sort((a, b) => b.publishedAt!.compareTo(a.publishedAt!));
    return [for (final r in all.take(limit)) _metaOf(r.toJson())];
  }

  @override
  Future<int> allMetadata() async => (await store.listRecords()).length;

  @override
  Future<int> allWithBodies() async {
    final all = await store.listRecords();
    if (!lazyBodies) return all.length;
    var n = 0;
    for (final r in all) {
      File(_bodyPath(ArticleRef(r.feedUrl, r.id))).readAsStringSync();
      n++;
    }
    return n;
  }

  @override
  Future<Map<String, Object?>?> coldLookup(ArticleRef ref) async {
    final r = await _new().read(ref);
    if (r == null) return null;
    final json = r.toJson();
    if (lazyBodies) json['body'] = await body(ref);
    return json;
  }

  @override
  Future<Map<String, Object?>?> warmMeta(ArticleRef ref) async =>
      (await store.read(ref))?.toJson();

  @override
  Future<String?> body(ArticleRef ref) async => lazyBodies
      ? File(_bodyPath(ref)).readAsStringSync()
      : (await store.read(ref))?.body;

  @override
  Future<void> updateMeta(ArticleRef ref, int attempts) async {
    final r = await store.mutate(ref, (c) => c!.copyWith(attempts: attempts));
    if (r != StoreWriteResult.applied) throw StateError('$r');
  }

  @override
  Future<void> updateBody(ArticleRef ref, String body) async {
    if (lazyBodies) {
      // The body file first (durable), then the metadata that points at
      // it: the same two-resource order a real candidate B would need.
      _writeBodyDurably(ref, body);
      await updateMeta(ref, body.length % 5);
      return;
    }
    final r = await store.mutate(ref, (c) => c!.copyWith(body: () => body));
    if (r != StoreWriteResult.applied) throw StateError('$r');
  }

  @override
  Future<void> batch(List<ArticleRef> refs, int attempts) async {
    final r = await store.mutateMany(
      refs,
      (_, c) => c!.copyWith(attempts: attempts),
    );
    if (r != StoreWriteResult.applied) throw StateError('$r');
  }

  @override
  Future<void> close() async {}
}

List<int> _header(int generation) {
  final body = utf8.encode(jsonEncode({'gen': generation}));
  var hash = 0x811c9dc5;
  for (final b in body) {
    hash ^= b;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return [
    (body.length >> 24) & 0xff,
    (body.length >> 16) & 0xff,
    (body.length >> 8) & 0xff,
    body.length & 0xff,
    (hash >> 24) & 0xff,
    (hash >> 16) & 0xff,
    (hash >> 8) & 0xff,
    hash & 0xff,
    ...body,
  ];
}

// -------------------------------------------------------------- sqlite

class SqliteCandidate implements Candidate {
  SqliteCandidate(this.dir, {this.bodyFiles = false});
  final Directory dir;
  final bool bodyFiles;
  Database? db;
  String get path => '${dir.path}/archive.db';
  Directory get bodies => Directory('${dir.path}/bodies');

  static const _meta =
      'key, feed_url, id, title, published_at, generation, tombstoned, '
      'owners, meta';

  Database _open() {
    final d = sqlite3.open(path);
    d.execute('PRAGMA journal_mode=WAL');
    d.execute('PRAGMA synchronous=FULL');
    d.execute('PRAGMA busy_timeout=2000');
    return d;
  }

  String _bodyPath(String key) =>
      '${bodies.path}/${key.hashCode.toUnsigned(32)}.html';

  @override
  Future<void> seed(int n) async {
    if (bodyFiles) bodies.createSync(recursive: true);
    final d = _open();
    d.execute('''
      CREATE TABLE records(
        key TEXT PRIMARY KEY, feed_url TEXT NOT NULL, id TEXT NOT NULL,
        title TEXT, published_at TEXT, generation INTEGER NOT NULL,
        tombstoned INTEGER NOT NULL, owners TEXT NOT NULL, meta TEXT NOT NULL
      ) WITHOUT ROWID;
      CREATE INDEX records_published ON records(published_at DESC);
      CREATE TABLE bodies(key TEXT PRIMARY KEY, body TEXT NOT NULL)
        WITHOUT ROWID;
    ''');
    d.execute('BEGIN');
    final insert = d.prepare('INSERT INTO records VALUES(?,?,?,?,?,?,?,?,?)');
    final insertBody = d.prepare('INSERT INTO bodies VALUES(?,?)');
    for (var i = 0; i < n; i++) {
      final r = recordFor(i);
      final json = r.toJson();
      final body = json.remove('body') as String;
      final key = refOf(i).key;
      insert.execute([
        key,
        r.feedUrl,
        r.id,
        r.title,
        r.publishedAt?.toIso8601String(),
        r.generation,
        0,
        jsonEncode(r.owners.toList()),
        jsonEncode(json),
      ]);
      if (bodyFiles) {
        File(_bodyPath(key)).writeAsStringSync(body);
      } else {
        insertBody.execute([key, body]);
      }
    }
    d.execute('COMMIT');
    insert.close();
    insertBody.close();
    d.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    d.close();
  }

  @override
  Future<void> open() async {
    db = _open();
  }

  Map<String, Object?> _row(Row r) =>
      jsonDecode(r['meta'] as String) as Map<String, Object?>;

  @override
  Future<List<Map<String, Object?>>> firstPage(int limit) async => [
    for (final r in db!.select(
      'SELECT $_meta FROM records WHERE tombstoned = 0 '
      'ORDER BY published_at DESC LIMIT ?',
      [limit],
    ))
      _row(r),
  ];

  @override
  Future<int> allMetadata() async => [
    for (final r in db!.select('SELECT $_meta FROM records')) _row(r),
  ].length;

  @override
  Future<int> allWithBodies() async {
    var n = 0;
    if (bodyFiles) {
      for (final r in db!.select('SELECT $_meta FROM records')) {
        final m = _row(r)
          ..['body'] = File(_bodyPath(r['key'] as String)).readAsStringSync();
        if (m.isNotEmpty) n++;
      }
      return n;
    }
    for (final r in db!.select(
      'SELECT r.meta, b.body FROM records r JOIN bodies b USING(key)',
    )) {
      final m = jsonDecode(r['meta'] as String) as Map<String, Object?>;
      m['body'] = r['body'];
      n++;
    }
    return n;
  }

  @override
  Future<Map<String, Object?>?> coldLookup(ArticleRef ref) async {
    final d = _open();
    try {
      final rows = d.select('SELECT meta FROM records WHERE key = ?', [
        ref.key,
      ]);
      if (rows.isEmpty) return null;
      final m =
          jsonDecode(rows.first['meta'] as String) as Map<String, Object?>;
      m['body'] = bodyFiles
          ? File(_bodyPath(ref.key)).readAsStringSync()
          : d.select('SELECT body FROM bodies WHERE key = ?', [
              ref.key,
            ]).first['body'];
      return m;
    } finally {
      d.close();
    }
  }

  @override
  Future<Map<String, Object?>?> warmMeta(ArticleRef ref) async {
    final rows = db!.select('SELECT meta FROM records WHERE key = ?', [
      ref.key,
    ]);
    return rows.isEmpty ? null : _row(rows.first);
  }

  @override
  Future<String?> body(ArticleRef ref) async => bodyFiles
      ? File(_bodyPath(ref.key)).readAsStringSync()
      : db!.select('SELECT body FROM bodies WHERE key = ?', [
              ref.key,
            ]).first['body']
            as String?;

  void _patchAttempts(Database d, String key, int attempts) {
    final rows = d.select('SELECT meta FROM records WHERE key = ?', [key]);
    final m = jsonDecode(rows.first['meta'] as String) as Map<String, Object?>;
    m['attempts'] = attempts;
    d.execute('UPDATE records SET meta = ? WHERE key = ?', [
      jsonEncode(m),
      key,
    ]);
  }

  @override
  Future<void> updateMeta(ArticleRef ref, int attempts) async {
    final d = db!;
    d.execute('BEGIN IMMEDIATE');
    _patchAttempts(d, ref.key, attempts);
    d.execute('COMMIT');
  }

  @override
  Future<void> updateBody(ArticleRef ref, String body) async {
    if (bodyFiles) {
      final path = _bodyPath(ref.key);
      final temp = File('$path.tmp');
      final raf = temp.openSync(mode: FileMode.write);
      raf.writeFromSync(utf8.encode(body));
      raf.flushSync();
      raf.closeSync();
      temp.renameSync(path);
      LifecycleMutexBindings().syncDirectory(bodies.path);
      await updateMeta(ref, body.length % 5);
      return;
    }
    db!.execute('UPDATE bodies SET body = ? WHERE key = ?', [body, ref.key]);
  }

  @override
  Future<void> batch(List<ArticleRef> refs, int attempts) async {
    final d = db!;
    d.execute('BEGIN IMMEDIATE');
    for (final ref in refs) {
      _patchAttempts(d, ref.key, attempts);
    }
    d.execute('COMMIT');
  }

  @override
  Future<void> close() async => db?.close();
}

// ---------------------------------------------------------------- main

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final variant = _env['BENCH_VARIANT'] ?? 'sqlite';
  final n = int.parse(_env['BENCH_SIZES'] ?? '1000');
  final root = Directory(_env['BENCH_ROOT'] ?? '.dart_tool/storage_bench');

  test('$variant with $n records', () async {
    final rssAtStart = ProcessInfo.currentRss;
    final dir = Directory('${root.path}/phase4_${variant}_$n');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final Candidate c = switch (variant) {
      'journal' => JournalCandidate(dir),
      'journal_lazy' => JournalCandidate(dir, lazyBodies: true),
      'sqlite_files' => SqliteCandidate(dir, bodyFiles: true),
      _ => SqliteCandidate(dir),
    };
    final result = <String, Object?>{
      'variant': variant,
      'records': n,
      'mode': 'flutter test (host VM, JIT)',
      'rss_process_start': rssAtStart,
    };
    try {
      var sw = Stopwatch()..start();
      await c.seed(n);
      result['seed_us'] = sw.elapsedMicroseconds;
      result['disk_bytes'] = _dirBytes(dir);
      Process.runSync('sync', const []);
      result['fsync_probe_median_us'] = _fsyncProbeUs(dir);

      final rssBefore = ProcessInfo.currentRss;
      var stall = StallProbe()..start();
      sw = Stopwatch()..start();
      await c.open();
      final page = await c.firstPage(50);
      result['first_page_us'] = sw.elapsedMicroseconds;
      result['first_page_ui_stall_us'] = stall.stop();
      result['rss_after_first_page_delta'] = ProcessInfo.currentRss - rssBefore;
      expect(page, hasLength(min(50, n)));

      stall = StallProbe()..start();
      sw = Stopwatch()..start();
      expect(await c.allMetadata(), n);
      result['all_metadata_us'] = sw.elapsedMicroseconds;
      result['all_metadata_ui_stall_us'] = stall.stop();
      result['rss_after_all_metadata_delta'] =
          ProcessInfo.currentRss - rssBefore;

      stall = StallProbe()..start();
      sw = Stopwatch()..start();
      expect(await c.allWithBodies(), n);
      result['all_with_bodies_us'] = sw.elapsedMicroseconds;
      result['all_with_bodies_ui_stall_us'] = stall.stop();
      result['rss_after_all_with_bodies_delta'] =
          ProcessInfo.currentRss - rssBefore;

      final probe = refOf(n ~/ 2);
      sw = Stopwatch()..start();
      final cold = await c.coldLookup(probe);
      result['cold_lookup_us'] = sw.elapsedMicroseconds;
      expect(cold?['body'], bodyFor(n ~/ 2));

      final warm = <int>[];
      for (var k = 0; k < 200; k++) {
        sw = Stopwatch()..start();
        await c.warmMeta(refOf((k * 7919) % n));
        warm.add(sw.elapsedMicroseconds);
      }
      result['warm_meta'] = _stats(warm);

      final bodies = <int>[];
      for (var k = 0; k < 50; k++) {
        sw = Stopwatch()..start();
        await c.body(refOf((k * 7919) % n));
        bodies.add(sw.elapsedMicroseconds);
      }
      result['body'] = _stats(bodies);

      final meta = <int>[];
      final metaStall = <int>[];
      for (var k = 0; k < 50; k++) {
        stall = StallProbe()..start();
        sw = Stopwatch()..start();
        await c.updateMeta(refOf((k * 31) % n), k % 5);
        meta.add(sw.elapsedMicroseconds);
        metaStall.add(stall.stop());
      }
      result['update_meta'] = _stats(meta);
      result['update_meta_ui_stall'] = _stats(metaStall);

      final bodyUpdates = <int>[];
      for (var k = 0; k < 20; k++) {
        final i = (k * 131) % n;
        final b = bodyFor(i, salt: 7);
        sw = Stopwatch()..start();
        await c.updateBody(refOf(i), b);
        bodyUpdates.add(sw.elapsedMicroseconds);
      }
      result['update_body'] = _stats(bodyUpdates);

      final batches = <int>[];
      for (var k = 0; k < 10; k++) {
        final refs = [for (var j = 0; j < 20; j++) refOf((k * 97 + j) % n)];
        sw = Stopwatch()..start();
        await c.batch(refs, k % 5);
        batches.add(sw.elapsedMicroseconds);
      }
      result['batch20'] = _stats(batches);

      result['rss_steady'] = ProcessInfo.currentRss;
      result['rss_steady_delta'] = ProcessInfo.currentRss - rssBefore;
      result['max_rss'] = ProcessInfo.maxRss;
      await c.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
    final out = _env['BENCH_OUT'];
    if (out != null) {
      File(
        out,
      ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(result));
    }
    // ignore: avoid_print
    print(jsonEncode(result));
  }, timeout: Timeout.none);
}
