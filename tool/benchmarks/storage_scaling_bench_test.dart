// Storage scaling benchmark: ArticleRecordStore (one JSON file, bodies
// inline) vs the isolated body-separation prototype, on identical
// deterministic datasets with realistic article-body sizes.
//
// Run one (variant, size) per process so ProcessInfo.maxRss is per run:
//   tool/benchmarks/run_storage_scaling.sh <out-dir> [sizes]
// or directly:
//   BENCH_VARIANT=current BENCH_SIZES=1000 BENCH_OUT=out.json \
//     flutter test tool/benchmarks/storage_scaling_bench_test.dart
//
// Env: BENCH_VARIANT current|proto|journal (default all; after ADR-002
// "current" runs the journal too, behind the old lock-file protocol — the
// pre-journal store is measured from a checkout of the earlier commit), BENCH_SIZES comma list
// (default 100,1000), BENCH_ROOT disk-backed scratch dir (default
// .dart_tool/storage_bench — /tmp is often tmpfs, where flush costs nothing),
// BENCH_OUT JSON output path.
//
// Host VM, JIT (`flutter test`): compares designs on one machine; these are
// not release-mode device numbers.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

import 'prototypes/body_separated_record_store.dart';

final _env = Platform.environment;
final _results = <Map<String, Object?>>[];
final _runInfo = <String, Object?>{};

// ---------------------------------------------------------------- dataset

/// Body length in UTF-16 code units: log-normal, median 16 KiB,
/// sigma 0.6, clipped to [4 KiB, 64 KiB]. Deterministic per record.
int bodyLength(int i) {
  final rnd = Random(i * 7919 + 17);
  final u1 = 1.0 - rnd.nextDouble();
  final u2 = rnd.nextDouble();
  final z = sqrt(-2 * log(u1)) * cos(2 * pi * u2);
  final len = exp(log(16384) + 0.6 * z).round();
  return len.clamp(4096, 65536);
}

const _en = [
  'the', 'reader', 'offline', 'article', 'privacy', 'river', 'mountain', //
  'signal', 'quiet', 'garden', 'harbor', 'lantern', 'meadow', 'local',
];
const _tr = [
  've', 'bir', 'için', 'çevrimdışı', 'gizlilik', 'ağaç', 'şehir', //
  'güneş', 'yağmur', 'öğrenci', 'kütüphane', 'ılık', 'dağ', 'haber',
];

/// Extracted-article-like HTML: paragraphs, headings, links with quoted
/// attributes (escaped in JSON). Even records are Turkish (non-ASCII).
/// [salt] yields a different body of the same length (body-replace op).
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
        sb.write(
          '<a href="https://site${i % 200}.example/x/$sentence">link</a> ',
        );
      }
    }
  }
  return sb.toString().substring(0, target);
}

ArticleRef refOf(int i) =>
    ArticleRef('https://feed${i % 200}.example/rss', 'id-$i');

ArticleRecord recordFor(int i) => ArticleRecord(
  id: 'id-$i',
  feedUrl: 'https://feed${i % 200}.example/rss',
  link: 'https://site${i % 200}.example/post/$i',
  title: 'Article $i',
  siteName: 'Site ${i % 200}',
  body: bodyFor(i),
  bodyState: MediaState.ready,
  bodySource: 'extracted',
  publishedAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: i)),
  savedAt: DateTime.utc(2026, 6, 1).add(Duration(minutes: i)),
  imageUrls: ['https://cdn.example/img/$i.jpg'],
  owners: {i.isEven ? 'bookmark' : 'tempCache'},
  media: {
    'https://cdn.example/img/$i.jpg': MediaEntry(
      file: 'm/$i.jpg',
      byteSize: 40000,
      state: MediaState.ready,
    ),
  },
);

Map<String, Object?> datasetStats(int n) {
  final lens = [for (var i = 0; i < n; i++) bodyLength(i)]..sort();
  final total = lens.fold<int>(0, (a, b) => a + b);
  return {
    'records': n,
    'body_len_unit': 'UTF-16 code units',
    'body_len_min': lens.first,
    'body_len_median': lens[lens.length ~/ 2],
    'body_len_mean': (total / n).round(),
    'body_len_p95': lens[min(n - 1, (0.95 * n).ceil() - 1)],
    'body_len_max': lens.last,
    'body_len_total': total,
  };
}

/// Streams a schema-2 state file without holding the dataset in memory.
/// With [generation], writes the journaled (ADR-002) snapshot form: the
/// generation first, and an empty log of that generation beside it.
void seedCurrent(File file, int n, {int? generation}) {
  final out = file.openSync(mode: FileMode.write);
  out.writeStringSync(
    '{${generation == null ? '' : '"gen":$generation,'}'
    '"schema":${ArticleRecordStore.schemaVersion},"records":{',
  );
  for (var i = 0; i < n; i++) {
    if (i > 0) out.writeStringSync(',');
    final r = recordFor(i);
    out.writeFromSync(
      utf8.encode('${jsonEncode(refOf(i).key)}:${jsonEncode(r.toJson())}'),
    );
  }
  out.writeStringSync('},"seen":{},"quarantine":{},"epoch":1}');
  out.closeSync();
  if (generation != null) {
    File('${file.path}.log').writeAsBytesSync(journalHeader(generation));
  }
}

/// Streams the prototype index and writes one body file per record.
void seedProto(BodySeparatedRecordStore store, int n) {
  final out = store.indexFile.openSync(mode: FileMode.write);
  out.writeStringSync(
    '{"schema":${BodySeparatedRecordStore.schemaVersion},"records":{',
  );
  for (var i = 0; i < n; i++) {
    if (i > 0) out.writeStringSync(',');
    final r = recordFor(i);
    final ref = BodySeparatedRecordStore.digest(r.body!);
    final f = store.bodyFile(ref);
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(r.body!);
    out.writeFromSync(
      utf8.encode(
        '${jsonEncode(refOf(i).key)}:'
        '${jsonEncode(BodySeparatedRecordStore.metaJson(r, ref))}',
      ),
    );
  }
  out.writeStringSync('},"seen":{},"quarantine":{},"epoch":1}');
  out.closeSync();
}

int dirBytes(Directory d) {
  if (!d.existsSync()) return 0;
  var total = 0;
  for (final e in d.listSync(recursive: true)) {
    if (e is File) total += e.lengthSync();
  }
  return total;
}

int dirFiles(Directory d) =>
    !d.existsSync() ? 0 : d.listSync(recursive: true).whereType<File>().length;

// ---------------------------------------------------------------- timing

Map<String, Object?> stats(List<int> samples) {
  final s = [...samples]..sort();
  int q(double p) => s[min(s.length - 1, max(0, (p * s.length).ceil() - 1))];
  return {
    'n': s.length,
    'median_us': q(0.5),
    'p95_us': q(0.95),
    'q1_us': q(0.25),
    'q3_us': q(0.75),
    'iqr_us': q(0.75) - q(0.25),
    'min_us': s.first,
    'max_us': s.last,
    'mean_us': (s.reduce((a, b) => a + b) / s.length).round(),
  };
}

/// Longest stretch the calling isolate's event loop could not run a 1 ms
/// timer — the synchronous work an operation puts on that isolate (on the
/// UI isolate: how long the screen would freeze). Timer slack makes the
/// floor ~1 ms; a value near it means no blocking work.
class StallProbe {
  Timer? _timer;
  final _clock = Stopwatch();
  int _last = 0;
  int _longest = 0;

  void start() {
    _clock.start();
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) => _tick());
  }

  void _tick() {
    final now = _clock.elapsedMicroseconds;
    final gap = now - _last;
    if (gap > _longest) _longest = gap;
    _last = now;
  }

  /// Longest gap in µs, including the one still open at stop.
  int stop() {
    _tick();
    _timer?.cancel();
    return _longest;
  }
}

/// Times [body] [warmup] + [runs] times; records every sample (µs, in run
/// order), summary stats and RSS around the series. [extra] may be a
/// callback evaluated after the runs (e.g. bytes written).
Future<void> measure(
  String name,
  Future<void> Function(int run) body, {
  required int runs,
  required int warmup,
  Map<String, Object?> Function()? extra,
}) async {
  for (var i = 0; i < warmup; i++) {
    await body(-1 - i);
  }
  final rssBefore = ProcessInfo.currentRss;
  final samples = <int>[];
  final stalls = <int>[];
  for (var i = 0; i < runs; i++) {
    final stall = StallProbe()..start();
    final sw = Stopwatch()..start();
    await body(i);
    samples.add(sw.elapsedMicroseconds);
    stalls.add(stall.stop());
  }
  final rssAfter = ProcessInfo.currentRss;
  final entry = <String, Object?>{
    'name': name,
    ..._runInfo,
    'warmup': warmup,
    ...stats(samples),
    'samples_us': samples,
    'stall_max_us': stalls.reduce(max),
    'stall_median_us': ([...stalls]..sort())[stalls.length ~/ 2],
    'stall_samples_us': stalls,
    'current_rss_before': rssBefore,
    'current_rss_after': rssAfter,
    'current_rss_delta': rssAfter - rssBefore,
    'max_rss': ProcessInfo.maxRss,
    ...?extra?.call(),
  };
  _results.add(entry);
  // ignore: avoid_print
  print(
    '$name: median ${(entry['median_us'] as int) / 1000} ms, '
    'p95 ${(entry['p95_us'] as int) / 1000} ms, '
    'max ${(entry['max_us'] as int) / 1000} ms, '
    'longest UI-isolate stall ${(entry['stall_max_us'] as int) / 1000} ms '
    '(n=$runs)',
  );
}

/// Synchronous main-isolate work on [file]'s text, each step timed alone:
/// UTF-8 decode (inside readAsString), jsonDecode, jsonEncode, UTF-8 encode
/// (inside writeAsString). These block the isolate they run on.
Future<void> measureSyncCodec(String prefix, File file, int runs) async {
  final bytes = file.readAsBytesSync();
  final text = utf8.decode(bytes);
  final decoded = jsonDecode(text);
  final encoded = jsonEncode(decoded);
  await measure(
    '$prefix.sync.utf8_decode',
    (_) async => utf8.decode(bytes),
    runs: runs,
    warmup: 1,
  );
  await measure(
    '$prefix.sync.json_decode',
    (_) async => jsonDecode(text),
    runs: runs,
    warmup: 1,
  );
  await measure(
    '$prefix.sync.json_encode',
    (_) async => jsonEncode(decoded),
    runs: runs,
    warmup: 1,
  );
  await measure(
    '$prefix.sync.utf8_encode',
    (_) async => utf8.encode(encoded),
    runs: runs,
    warmup: 1,
    extra: () => {'file_bytes': bytes.length},
  );
}

({int runs, int warmup, int heavyRuns}) plan(int n) => switch (n) {
  <= 1000 => (runs: 20, warmup: 3, heavyRuns: 10),
  <= 5000 => (runs: 10, warmup: 2, heavyRuns: 5),
  <= 10000 => (runs: 5, warmup: 1, heavyRuns: 3),
  _ => (runs: 3, warmup: 1, heavyRuns: 2),
};

List<ArticleRef> batchRefs(int n) => [
  for (var k = 0; k < 20; k++) refOf((k * (n ~/ 20) + 1) % n),
];

// ---------------------------------------------------------------- variants

Future<void> benchCurrent(Directory dir, int n) async {
  final file = File('${dir.path}/state.v2.json');
  seedCurrent(file, n);
  final p = plan(n);
  final probeIndex = n ~/ 2;
  final probe = refOf(probeIndex);
  ArticleRecordStore open() =>
      ArticleRecordStore(FileObservedArticlePersistence(stateFile: file));
  Map<String, Object?> written() => {
    'bytes_written_per_op': file.lengthSync(),
    'state_file_bytes': file.lengthSync(),
  };
  _results.add({
    'name': 'current.layout n=$n',
    ..._runInfo,
    'state_file_bytes': file.lengthSync(),
    'files': 1,
    'current_rss_after_seed': ProcessInfo.currentRss,
  });

  final check = await open().read(probe);
  expect(check?.body, bodyFor(probeIndex), reason: 'dataset sanity');

  await measure(
    'current.cold_read n=$n',
    (_) async {
      expect((await open().read(probe))?.body, isNotNull);
    },
    runs: p.heavyRuns,
    warmup: 1,
  );

  final store = open();
  await store.read(probe);
  await measure(
    'current.warm_read n=$n',
    (_) async {
      expect((await store.read(probe))?.body, isNotNull);
    },
    runs: p.runs,
    warmup: p.warmup,
  );

  var bump = 0;
  await measure(
    'current.update_meta n=$n',
    (_) async {
      final r = await store.mutate(
        probe,
        (c) => c!.copyWith(attempts: ++bump % 5),
      );
      expect(r, StoreWriteResult.applied);
    },
    runs: p.runs,
    warmup: p.warmup,
    extra: written,
  );

  await measure(
    'current.update_body n=$n',
    (run) async {
      final body = bodyFor(probeIndex, salt: run + 10);
      final r = await store.mutate(probe, (c) => c!.copyWith(body: () => body));
      expect(r, StoreWriteResult.applied);
    },
    runs: p.runs,
    warmup: p.warmup,
    extra: written,
  );

  final refs = batchRefs(n);
  await measure(
    'current.batch_meta_x20 n=$n',
    (_) async {
      final r = await store.mutateMany(
        refs,
        (_, c) => c!.copyWith(attempts: (c.attempts + 1) % 5),
      );
      expect(r, StoreWriteResult.applied);
    },
    runs: p.heavyRuns,
    warmup: 1,
    extra: written,
  );

  await measure(
    'current.list_records n=$n',
    (_) async {
      expect(await store.listRecords(), hasLength(n));
    },
    runs: p.heavyRuns,
    warmup: 1,
  );

  await measureSyncCodec('current n=$n', file, p.heavyRuns);
}

Future<void> benchProto(Directory dir, int n) async {
  final store0 = BodySeparatedRecordStore(dir);
  seedProto(store0, n);
  final p = plan(n);
  final probeIndex = n ~/ 2;
  final probe = refOf(probeIndex);
  final index = store0.indexFile;
  BodySeparatedRecordStore open() => BodySeparatedRecordStore(dir);
  _results.add({
    'name': 'proto.layout n=$n',
    ..._runInfo,
    'index_file_bytes': index.lengthSync(),
    'body_files': dirFiles(store0.bodyDir),
    'body_files_bytes': dirBytes(store0.bodyDir),
    'current_rss_after_seed': ProcessInfo.currentRss,
  });

  final check = await open().read(probe);
  expect(check?.body, bodyFor(probeIndex), reason: 'dataset sanity');
  final expected = recordFor(probeIndex).toJson();
  expect(check!.toJson(), expected, reason: 'same record as current store');

  await measure(
    'proto.cold_read n=$n',
    (_) async {
      expect((await open().read(probe))?.body, isNotNull);
    },
    runs: p.heavyRuns,
    warmup: 1,
  );

  final store = open();
  await store.read(probe);
  await measure(
    'proto.warm_read n=$n',
    (_) async {
      expect((await store.read(probe))?.body, isNotNull);
    },
    runs: p.runs,
    warmup: p.warmup,
  );

  var bump = 0;
  await measure(
    'proto.update_meta n=$n',
    (_) async {
      final r = await store.mutate(
        probe,
        (c) => c!.copyWith(attempts: ++bump % 5),
      );
      expect(r, StoreWriteResult.applied);
    },
    runs: p.runs,
    warmup: p.warmup,
    extra: () => {
      'bytes_written_per_op': index.lengthSync(),
      'index_file_bytes': index.lengthSync(),
    },
  );

  var lastBody = 0;
  await measure(
    'proto.update_body n=$n',
    (run) async {
      final body = bodyFor(probeIndex, salt: run + 10);
      lastBody = utf8.encode(body).length;
      final r = await store.mutate(probe, (c) => c!.copyWith(body: () => body));
      expect(r, StoreWriteResult.applied);
    },
    runs: p.runs,
    warmup: p.warmup,
    extra: () => {
      'bytes_written_per_op': index.lengthSync() + lastBody,
      'index_file_bytes': index.lengthSync(),
      'body_file_bytes': lastBody,
      'note': 'old body files stay on disk (no GC in prototype)',
    },
  );

  final refs = batchRefs(n);
  await measure(
    'proto.batch_meta_x20 n=$n',
    (_) async {
      final r = await store.mutateMany(
        refs,
        (_, c) => c!.copyWith(attempts: (c.attempts + 1) % 5),
      );
      expect(r, StoreWriteResult.applied);
    },
    runs: p.heavyRuns,
    warmup: 1,
    extra: () => {'bytes_written_per_op': index.lengthSync()},
  );

  await measure(
    'proto.list_metadata n=$n',
    (_) async {
      expect(await store.listMetadata(), hasLength(n));
    },
    runs: p.heavyRuns,
    warmup: 1,
  );

  if (n > 25000) {
    // Every body resident at once: ~2 bytes x mean 19k code units per
    // record (Turkish bodies are two-byte strings) — over 2 GB from 50k.
    _results.add({
      'name': 'proto.list_records_with_bodies n=$n',
      ..._runInfo,
      'skipped': 'all bodies resident would exceed ~2 GB RAM',
    });
  } else {
    await measure(
      'proto.list_records_with_bodies n=$n',
      (_) async {
        expect(await store.listRecords(), hasLength(n));
      },
      runs: p.heavyRuns,
      warmup: 1,
    );
  }

  await measureSyncCodec('proto n=$n', index, p.heavyRuns);
}

/// The production store after ADR-002: snapshot + append log, kernel lock.
Future<void> benchJournal(Directory dir, int n) async {
  final file = File('${dir.path}/state.v3.json');
  final log = File('${file.path}.log');
  seedCurrent(file, n, generation: 1);
  final p = plan(n);
  final probeIndex = n ~/ 2;
  final probe = refOf(probeIndex);
  ArticleRecordStore open({int? compactAfter}) => ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: file),
    compactAfterLogBytes: compactAfter,
  );
  var logBefore = 0;
  Map<String, Object?> appended() => {
    'log_bytes': log.lengthSync(),
    'snapshot_bytes': file.lengthSync(),
  };
  _results.add({
    'name': 'journal.layout n=$n',
    ..._runInfo,
    'state_file_bytes': file.lengthSync(),
    'files': 2,
    'current_rss_after_seed': ProcessInfo.currentRss,
  });

  // One-time first launch after the update: derive v3 from a v2 archive.
  {
    final v2 = File('${dir.path}/state.v2.json');
    seedCurrent(v2, n);
    final v2Bytes = v2.readAsBytesSync();
    final samples = <int>[];
    final stalls = <int>[];
    for (var run = 0; run < p.heavyRuns; run++) {
      final target = File('${dir.path}/migrated.v3.json');
      for (final f in [target, File('${target.path}.log')]) {
        if (f.existsSync()) f.deleteSync();
      }
      v2.writeAsBytesSync(v2Bytes);
      final migrating = ArticleRecordStore(
        KernelLockedArchivePersistence(stateFile: target),
        previous: FileObservedArticlePersistence(stateFile: v2),
      );
      final stall = StallProbe()..start();
      final sw = Stopwatch()..start();
      expect((await migrating.read(probe))?.body, isNotNull);
      samples.add(sw.elapsedMicroseconds);
      stalls.add(stall.stop());
    }
    _results.add({
      'name': 'journal.migrate_from_v2_first_read n=$n',
      ..._runInfo,
      ...stats(samples),
      'samples_us': samples,
      'stall_max_us': stalls.reduce(max),
      'stall_median_us': ([...stalls]..sort())[stalls.length ~/ 2],
      'stall_samples_us': stalls,
      'v2_bytes': v2Bytes.length,
    });
    // ignore: avoid_print
    print(
      'journal.migrate_from_v2_first_read n=$n: median '
      '${stats(samples)['median_us'] as int} us, longest UI-isolate stall '
      '${stalls.reduce(max)} us',
    );
  }

  final check = await open().read(probe);
  expect(check?.body, bodyFor(probeIndex), reason: 'dataset sanity');
  expect(
    check!.toJson(),
    recordFor(probeIndex).toJson(),
    reason: 'same record as current store',
  );

  await measure(
    'journal.cold_read n=$n',
    (_) async {
      expect((await open().read(probe))?.body, isNotNull);
    },
    runs: p.heavyRuns,
    warmup: 1,
  );

  final store = open();
  await store.read(probe);
  await measure(
    'journal.warm_read n=$n',
    (_) async {
      expect((await store.read(probe))?.body, isNotNull);
    },
    runs: p.runs,
    warmup: p.warmup,
  );

  var bump = 0;
  logBefore = log.lengthSync();
  await measure(
    'journal.update_meta n=$n',
    (_) async {
      final r = await store.mutate(
        probe,
        (c) => c!.copyWith(attempts: ++bump % 5),
      );
      expect(r, StoreWriteResult.applied);
    },
    runs: p.runs,
    warmup: p.warmup,
    extra: () => {
      ...appended(),
      'bytes_written_per_op':
          (log.lengthSync() - logBefore) ~/ (p.runs + p.warmup),
    },
  );

  logBefore = log.lengthSync();
  await measure(
    'journal.update_body n=$n',
    (run) async {
      final body = bodyFor(probeIndex, salt: run + 10);
      final r = await store.mutate(probe, (c) => c!.copyWith(body: () => body));
      expect(r, StoreWriteResult.applied);
    },
    runs: p.runs,
    warmup: p.warmup,
    extra: () => {
      ...appended(),
      'bytes_written_per_op':
          (log.lengthSync() - logBefore) ~/ (p.runs + p.warmup),
    },
  );

  final refs = batchRefs(n);
  await measure(
    'journal.batch_meta_x20 n=$n',
    (_) async {
      final r = await store.mutateMany(
        refs,
        (_, c) => c!.copyWith(attempts: (c.attempts + 1) % 5),
      );
      expect(r, StoreWriteResult.applied);
    },
    runs: p.heavyRuns,
    warmup: 1,
    extra: appended,
  );

  await measure(
    'journal.list_records n=$n',
    (_) async {
      expect(await store.listRecords(), hasLength(n));
    },
    runs: p.heavyRuns,
    warmup: 1,
  );

  // The largest real batch: a cleanup pass flipping the bookmark claim of
  // up to 300 records (patches only: no body is rewritten).
  final many = [for (var k = 0; k < min(300, n); k++) refOf(k)];
  await measure(
    'journal.batch_owner_x${many.length} n=$n',
    (_) async {
      final r = await store.mutateMany(many, (_, c) {
        final owners = {...c!.owners};
        owners.contains('bookmark')
            ? owners.remove('bookmark')
            : owners.add('bookmark');
        return c.copyWith(owners: owners);
      });
      expect(r, StoreWriteResult.applied);
    },
    runs: p.heavyRuns,
    warmup: 1,
    extra: appended,
  );

  // Where a single update's time goes, step by step on the same files.
  final persistence = KernelLockedArchivePersistence(stateFile: file);
  await measure(
    'journal.step.lock_acquire_release n=$n',
    (_) async => persistence.runExclusive(() async {}),
    runs: p.runs,
    warmup: p.warmup,
  );
  await measure(
    'journal.step.read_snapshot_generation n=$n',
    (_) async => persistence.readSnapshotGeneration(),
    runs: p.runs,
    warmup: p.warmup,
  );
  await measure(
    'journal.step.read_log_tail n=$n',
    (_) async => persistence.readLogTail(log.lengthSync()),
    runs: p.runs,
    warmup: p.warmup,
  );
  final frame = encodeJournalFrame({
    'p': {
      probe.key: {'attempts': 1},
    },
  });
  await measure(
    'journal.step.append_flush n=$n',
    (_) async => persistence.appendLog(frame),
    runs: p.runs,
    warmup: p.warmup,
  );
  await store.read(probe); // the store catches up with the raw appends

  // The amortized cost: a mutation that also folds the log into a new
  // snapshot (threshold 0 forces it on every mutation).
  final compacting = open(compactAfter: 0);
  await compacting.read(probe);
  await measure(
    'journal.update_meta_with_compaction n=$n',
    (_) async {
      final r = await compacting.mutate(
        probe,
        (c) => c!.copyWith(attempts: ++bump % 5),
      );
      expect(r, StoreWriteResult.applied);
    },
    runs: p.heavyRuns,
    warmup: 1,
    extra: appended,
  );
  expect(
    (await open().read(probe))!.attempts,
    bump % 5,
    reason: 'every write survived compaction',
  );
}

// ---------------------------------------------------------------- main

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sizes = (_env['BENCH_SIZES'] ?? '100,1000')
      .split(',')
      .map((s) => int.parse(s.trim()))
      .toList();
  final variants = switch (_env['BENCH_VARIANT']) {
    'current' => const ['current'],
    'proto' => const ['proto'],
    'journal' => const ['journal'],
    _ => const ['current', 'proto', 'journal'],
  };
  final root = Directory(_env['BENCH_ROOT'] ?? '.dart_tool/storage_bench');
  final rssAtStart = ProcessInfo.currentRss;

  tearDownAll(() {
    String fsType = 'unknown';
    try {
      final r = Process.runSync('findmnt', [
        '-no',
        'FSTYPE,OPTIONS',
        '-T',
        root.absolute.path,
      ]);
      fsType = (r.stdout as String).trim();
    } catch (_) {}
    final payload = const JsonEncoder.withIndent('  ').convert({
      'dart': Platform.version,
      'os': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'cpus': Platform.numberOfProcessors,
      'mode': 'flutter test (host VM, JIT)',
      'bench_root_fs': fsType,
      'variants': variants,
      'sizes': sizes,
      'current_rss_at_start': rssAtStart,
      'max_rss_at_end': ProcessInfo.maxRss,
      'datasets': [for (final n in sizes) datasetStats(n)],
      'results': _results,
    });
    final out = _env['BENCH_OUT'];
    if (out != null) File(out).writeAsStringSync(payload);
  });

  for (final n in sizes) {
    for (final variant in variants) {
      test('$variant store with $n records', () async {
        final dir = Directory('${root.path}/${variant}_$n');
        if (dir.existsSync()) dir.deleteSync(recursive: true);
        dir.createSync(recursive: true);
        _runInfo
          ..clear()
          ..addAll({'variant': variant, 'records': n});
        try {
          if (variant == 'current' &&
              n > 10000 &&
              _env['BENCH_FORCE_CURRENT'] != '1') {
            // Measured: 10k 214 MB, 2.4 s per mutation; 25k (forced) 537 MB,
            // store ops peak 6.1 GB, 6.2 s. Both grow linearly with the file.
            _results.add({
              'name': 'current.skipped n=$n',
              ..._runInfo,
              'skipped':
                  'single-file store far over ~2 GB RAM (store ops peak 6.1 GB '
                  'at 25k, linear); set BENCH_FORCE_CURRENT=1 to run anyway',
            });
          } else if (variant == 'current') {
            await benchCurrent(dir, n);
          } else if (variant == 'journal') {
            await benchJournal(dir, n);
          } else {
            await benchProto(dir, n);
          }
        } finally {
          dir.deleteSync(recursive: true);
        }
      }, timeout: Timeout.none);
    }
  }
}
