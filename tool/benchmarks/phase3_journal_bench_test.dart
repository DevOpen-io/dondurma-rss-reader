// Phase 3 addendum C + D: background catch-up cost on a reader that holds a
// warm view, and peak disk use of journal maintenance.
//
//   BENCH_SIZES=1000 BENCH_OUT=out.json \
//     flutter test tool/benchmarks/phase3_journal_bench_test.dart
//
// Env: BENCH_SIZES (default 1000), BENCH_FRAMES unseen-frame counts
// (default 100,1000,10000), BENCH_ROOT disk-backed scratch dir (default
// .dart_tool/storage_bench), BENCH_OUT JSON output path.
//
// Host VM, JIT. Synthetic data only (storage_scaling_bench_test.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

import 'storage_scaling_bench_test.dart'
    show StallProbe, bodyFor, refOf, seedCurrent;

final _env = Platform.environment;
final _results = <Map<String, Object?>>[];

void _emit(Map<String, Object?> entry) {
  _results.add(entry);
  // ignore: avoid_print
  print(jsonEncode(entry));
}

/// Largest total size of [dir]'s files seen while [body] runs, sampled
/// from a helper isolate (a sub-millisecond peak can be missed; temp
/// snapshots live for the length of their write, far longer).
Future<({int peak, int samples})> peakDiskDuring(
  Directory dir,
  Future<void> Function() body,
) async {
  final results = ReceivePort();
  final stop = Completer<SendPort>();
  final done = Completer<List<int>>();
  results.listen((message) {
    if (message is SendPort) {
      stop.complete(message);
    } else {
      done.complete((message as List).cast<int>());
    }
  });
  await Isolate.spawn(_sampleDisk, (dir.path, results.sendPort));
  final stopPort = await stop.future;
  await body();
  stopPort.send(null);
  final sample = await done.future;
  results.close();
  return (peak: sample[0], samples: sample[1]);
}

Future<void> _sampleDisk((String, SendPort) args) async {
  final (path, reply) = args;
  final control = ReceivePort();
  reply.send(control.sendPort);
  var stopped = false;
  control.listen((_) => stopped = true);
  var peak = 0;
  var samples = 0;
  while (!stopped) {
    var total = 0;
    try {
      for (final e in Directory(path).listSync()) {
        if (e is File) {
          try {
            total += e.lengthSync();
          } on FileSystemException {
            // Renamed or deleted between list and stat.
          }
        }
      }
    } on FileSystemException {
      // Directory being changed.
    }
    peak = max(peak, total);
    samples++;
    await Future<void>.delayed(Duration.zero);
  }
  reply.send([peak, samples]);
  control.close();
}

int _dirBytes(Directory d) =>
    d.listSync().whereType<File>().fold(0, (sum, f) => sum + f.lengthSync());

/// Decode-only cost of [tail]: frame checks, UTF-8 + JSON decode.
({int us, int frames}) _decodeOnly(Uint8List tail) {
  final sw = Stopwatch()..start();
  var frames = 0;
  readJournalFrames(tail, 0, (_) => frames++);
  return (us: sw.elapsedMicroseconds, frames: frames);
}

Future<void> benchCatchUp(Directory dir, int n, int frames, String kind) async {
  final file = File('${dir.path}/catchup_${kind}_$frames.v3.json');
  seedCurrent(file, n, generation: 1);
  final log = File('${file.path}.log');
  ArticleRecordStore open() => ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: file),
    // The writer must not compact: this measures an unseen suffix of the
    // given length. The bound the default threshold sets is reported.
    compactAfterLogBytes: 1 << 40,
  );
  final reader = open();
  expect(await reader.listRecords(), hasLength(n));
  final writer = open();
  await writer.read(refOf(0));
  final start = log.lengthSync();
  for (var k = 0; k < frames; k++) {
    final i = (k * 7919) % n;
    final StoreWriteResult r;
    switch (kind) {
      case 'meta':
        r = await writer.mutate(
          refOf(i),
          (c) => c!.copyWith(attempts: (c.attempts + 1) % 5),
        );
      case 'body':
        final body = bodyFor(i, salt: k + 1);
        r = await writer.mutate(refOf(i), (c) => c!.copyWith(body: () => body));
      default: // batch of 20 meta patches in one frame
        r = await writer.mutateMany([
          for (var j = 0; j < 20; j++) refOf((i + j * 31) % n),
        ], (_, c) => c!.copyWith(attempts: (c.attempts + 1) % 5));
    }
    expect(r, StoreWriteResult.applied);
  }
  final tail = Uint8List.sublistView(log.readAsBytesSync(), start);
  final decode = _decodeOnly(tail);

  final rssBefore = ProcessInfo.currentRss;
  final stall = StallProbe()..start();
  final sw = Stopwatch()..start();
  final first = await reader.read(refOf(0));
  final readUs = sw.elapsedMicroseconds;
  final list = await reader.listRecords();
  final listUs = sw.elapsedMicroseconds;
  final stallUs = stall.stop();
  final rssAfter = ProcessInfo.currentRss;
  expect(first, isNotNull);
  expect(list, hasLength(n));
  final snapshotBytes = file.lengthSync();
  _emit({
    'name': 'catchup.$kind',
    'records': n,
    'unseen_frames': frames,
    'tail_bytes': tail.length,
    'snapshot_bytes': snapshotBytes,
    'default_threshold_bytes': max(snapshotBytes, 1 << 20),
    'within_default_bound': tail.length <= max(snapshotBytes, 1 << 20),
    'decode_validate_us': decode.us,
    'catch_up_read_us': readUs,
    'time_to_list_us': listUs,
    'ui_stall_us': stallUs,
    'rss_delta_bytes': rssAfter - rssBefore,
    'max_rss_bytes': ProcessInfo.maxRss,
  });
}

Future<void> benchDisk(Directory root, int n) async {
  // Migration: v2 → v3 snapshot + log.
  final mdir = Directory('${root.path}/migrate')..createSync(recursive: true);
  final v2 = File('${mdir.path}/state.v2.json');
  seedCurrent(v2, n);
  final v2Bytes = v2.lengthSync();
  final target = File('${mdir.path}/state.v3.json');
  final migrating = ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: target),
    previous: FileObservedArticlePersistence(stateFile: v2),
  );
  final migration = await peakDiskDuring(mdir, () async {
    expect(await migrating.listRecords(), hasLength(n));
  });
  _emit({
    'name': 'disk.migration',
    'records': n,
    'before_bytes': v2Bytes,
    'peak_bytes': migration.peak,
    'after_bytes': _dirBytes(mdir),
    'samples': migration.samples,
  });

  // Compaction: snapshot + a log at the default threshold.
  final cdir = Directory('${root.path}/compact')..createSync(recursive: true);
  final file = File('${cdir.path}/state.v3.json');
  seedCurrent(file, n, generation: 1);
  final writer = ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: file),
    compactAfterLogBytes: 1 << 40,
  );
  final snapshotBytes = file.lengthSync();
  // Body updates until the log reaches the snapshot's size (the default
  // threshold): the largest log a compaction folds.
  var k = 0;
  while (File('${file.path}.log').lengthSync() < max(snapshotBytes, 1 << 20)) {
    final i = (k * 7919) % n;
    final body = bodyFor(i, salt: ++k);
    await writer.mutate(refOf(i), (c) => c!.copyWith(body: () => body));
  }
  final beforeCompaction = _dirBytes(cdir);
  final compacting = ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: file),
    compactAfterLogBytes: 0,
  );
  final compaction = await peakDiskDuring(cdir, () async {
    await compacting.mutate(
      refOf(0),
      (c) => c!.copyWith(attempts: (c.attempts + 1) % 5),
    );
  });
  _emit({
    'name': 'disk.compaction',
    'records': n,
    'snapshot_bytes_before': snapshotBytes,
    'log_bytes_before': File('${file.path}.log').lengthSync() == 0
        ? null
        : beforeCompaction - snapshotBytes,
    'before_bytes': beforeCompaction,
    'peak_bytes': compaction.peak,
    'after_bytes': _dirBytes(cdir),
    'samples': compaction.samples,
  });

  // Interrupted maintenance: a compaction killed after writing its temp
  // snapshot, before the rename, leaves the temp behind.
  final orphan = File('${file.path}.tmp.1-1');
  orphan.writeAsBytesSync(file.readAsBytesSync());
  final withOrphan = _dirBytes(cdir);
  final recovering = ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: file),
  );
  final recovery = await peakDiskDuring(cdir, () async {
    expect(await recovering.listRecords(), hasLength(n));
    await recovering.mutate(
      refOf(1),
      (c) => c!.copyWith(attempts: (c.attempts + 1) % 5),
    );
  });
  _emit({
    'name': 'disk.recovery_after_interrupted_compaction',
    'records': n,
    'orphan_bytes': orphan.existsSync() ? orphan.lengthSync() : 0,
    'orphan_removed': !orphan.existsSync(),
    'before_bytes': withOrphan,
    'peak_bytes': recovery.peak,
    'after_bytes': _dirBytes(cdir),
  });
}

/// A writer in another isolate while [readers] loops on this isolate read
/// back to back (each read takes the shared kernel lock): how long the
/// writer waits, and whether it ever times out.
Future<void> benchWriterUnderReaders(Directory dir, int n, int readers) async {
  final file = File('${dir.path}/starve_$readers.v3.json');
  seedCurrent(file, n, generation: 1);
  final stores = [
    for (var i = 0; i < readers; i++)
      ArticleRecordStore(KernelLockedArchivePersistence(stateFile: file)),
  ];
  for (final s in stores) {
    await s.read(refOf(0));
  }
  var stop = false;
  var reads = 0;
  final loops = [
    for (final s in stores)
      () async {
        while (!stop) {
          await s.read(refOf(reads % n));
          reads++;
        }
      }(),
  ];
  final path = file.path;
  final samples = await Isolate.run(() async {
    final writer = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: File(path)),
    );
    await writer.read(refOf(0));
    final out = <int>[];
    for (var k = 0; k < 100; k++) {
      final sw = Stopwatch()..start();
      final r = await writer.mutate(
        refOf(k),
        (c) => c!.copyWith(attempts: (c.attempts + 1) % 5),
      );
      out.add(r == StoreWriteResult.applied ? sw.elapsedMicroseconds : -1);
    }
    return out;
  });
  stop = true;
  await Future.wait(loops);
  final ok = samples.where((v) => v >= 0).toList()..sort();
  _emit({
    'name': 'writer_under_reader_burst',
    'records': n,
    'reader_loops': readers,
    'reads_during': reads,
    'writes': samples.length,
    'write_failures': samples.length - ok.length,
    'write_median_us': ok[ok.length ~/ 2],
    'write_p95_us': ok[(ok.length * 0.95).floor().clamp(0, ok.length - 1)],
    'write_max_us': ok.last,
  });
}

/// The converse: a writer isolate writing back to back while this isolate
/// reads in a loop. How far behind the last acknowledged write does the
/// warm reader's view fall, and does it catch up once writes stop?
Future<void> benchReaderUnderWriter(Directory dir, int n) async {
  final file = File('${dir.path}/lag.v3.json');
  seedCurrent(file, n, generation: 1);
  final reader = ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: file),
  );
  await reader.read(refOf(0));
  final path = file.path;
  const writes = 300;
  final progress = ReceivePort();
  var acknowledged = 0;
  progress.listen((v) => acknowledged = v as int);
  final send = progress.sendPort;
  final done = Isolate.run(() async {
    final w = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: File(path)),
    );
    for (var k = 1; k <= writes; k++) {
      await w.mutate(refOf(0), (c) => c!.copyWith(attempts: k));
      send.send(k);
    }
  });
  var finished = false;
  unawaited(done.then((_) => finished = true));
  final lags = <int>[];
  var reads = 0;
  while (!finished) {
    final seen = (await reader.read(refOf(0)))!.attempts;
    lags.add(max(0, acknowledged - seen));
    reads++;
    await Future<void>.delayed(Duration.zero);
  }
  await done;
  final after = (await reader.read(refOf(0)))!.attempts;
  progress.close();
  lags.sort();
  _emit({
    'name': 'reader_under_writer_burst',
    'records': n,
    'writes': writes,
    'reads': reads,
    'lag_writes_median': lags[lags.length ~/ 2],
    'lag_writes_p95': lags[(lags.length * .95).floor()],
    'lag_writes_max': lags.last,
    'reads_behind': lags.where((v) => v > 0).length,
    'first_read_after_burst_sees_last': after == writes,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sizes = (_env['BENCH_SIZES'] ?? '1000')
      .split(',')
      .map((s) => int.parse(s.trim()))
      .toList();
  final frameCounts = (_env['BENCH_FRAMES'] ?? '100,1000,10000')
      .split(',')
      .map((s) => int.parse(s.trim()))
      .toList();
  final root = Directory(_env['BENCH_ROOT'] ?? '.dart_tool/storage_bench');

  tearDownAll(() {
    final out = _env['BENCH_OUT'];
    if (out == null) return;
    File(out).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'dart': Platform.version,
        'os': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
        'cpus': Platform.numberOfProcessors,
        'mode': 'flutter test (host VM, JIT)',
        'results': _results,
      }),
    );
  });

  for (final n in sizes) {
    for (final kind in const ['meta', 'batch20', 'body']) {
      for (final frames in frameCounts) {
        // 10k body frames are a 160 MB log — far past any threshold.
        if (kind == 'body' && frames > 1000) continue;
        test('catch-up $kind x$frames on $n records', () async {
          final dir = Directory('${root.path}/phase3_$n')
            ..createSync(recursive: true);
          try {
            await benchCatchUp(dir, n, frames, kind);
          } finally {
            dir.deleteSync(recursive: true);
          }
        }, timeout: Timeout.none);
      }
    }
    for (final readers in const [1, 4]) {
      test('writer under $readers reader loops on $n records', () async {
        final dir = Directory('${root.path}/phase3_starve_$n')
          ..createSync(recursive: true);
        try {
          await benchWriterUnderReaders(dir, n, readers);
        } finally {
          dir.deleteSync(recursive: true);
        }
      }, timeout: Timeout.none);
    }
    test('reader under a writer burst on $n records', () async {
      final dir = Directory('${root.path}/phase3_lag_$n')
        ..createSync(recursive: true);
      try {
        await benchReaderUnderWriter(dir, n);
      } finally {
        dir.deleteSync(recursive: true);
      }
    }, timeout: Timeout.none);
    test('disk peaks on $n records', () async {
      final dir = Directory('${root.path}/phase3_disk_$n')
        ..createSync(recursive: true);
      try {
        await benchDisk(dir, n);
      } finally {
        dir.deleteSync(recursive: true);
      }
    }, timeout: Timeout.none);
  }
}
