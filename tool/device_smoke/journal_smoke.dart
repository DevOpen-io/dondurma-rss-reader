// On-device smoke of the journaled article archive (ADR-002), synthetic data
// only, in the app's own cache directory. Prints one `JOURNAL_SMOKE_KV {json}`
// line per result, then `JOURNAL_SMOKE done`, and stays idle.
//
//   flutter run --profile -t tool/device_smoke/journal_smoke.dart -d <device>
//
// Covers what the host tests cannot: AOT, the platform's flock binding, a
// helper isolate (Isolate.run) and the device file system.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

const _feed = 'https://feed.example/rss';

ArticleRecord _record(int i, {int attempts = 0}) => ArticleRecord(
  id: 'id-$i',
  feedUrl: _feed,
  title: 'Article $i',
  body: List.filled(1600, 'word${i % 97} ').join(), // ~16 KB
  owners: const {'tempCache'},
  generation: 1,
  attempts: attempts,
);

class _Stall {
  final _clock = Stopwatch()..start();
  late final Timer _timer;
  int _last = 0;
  int longest = 0;
  _Stall() {
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) => _tick());
  }
  void _tick() {
    final now = _clock.elapsedMicroseconds;
    longest = max(longest, now - _last);
    _last = now;
  }

  int stop() {
    _tick();
    _timer.cancel();
    return longest;
  }
}

Future<Map<String, Object?>> _run() async {
  final dir = Directory('${Directory.systemTemp.path}/journal_smoke');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  final v3 = File('${dir.path}/feeds.hive.article-archive.v3.json');
  final v2 = File('${dir.path}/feeds.hive.article-archive.v2.json');
  const n = 1000;
  v2.writeAsStringSync(
    jsonEncode({
      'schema': 2,
      'records': {
        for (var i = 0; i < n; i++)
          ArticleRef(_feed, 'id-$i').key: _record(i).toJson(),
      },
      'seen': <String, dynamic>{},
      'quarantine': <String, dynamic>{},
      'epoch': 1,
    }),
  );
  final result = <String, Object?>{'records': n, 'v2_bytes': v2.lengthSync()};

  ArticleRecordStore open({int? compactAfter}) => ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: v3),
    previous: FileObservedArticlePersistence(stateFile: v2),
    compactAfterLogBytes: compactAfter,
  );

  // 0. Baseline: the UI isolate's longest stall while the app only
  // starts (first frame), then idle after the first frame — any storage
  // stall below is read against these.
  var stall = _Stall();
  await WidgetsBinding.instance.endOfFrame;
  result['startup_first_frame_stall_us'] = stall.stop();
  stall = _Stall();
  await Future<void>.delayed(const Duration(milliseconds: 500));
  result['idle_500ms_stall_us'] = stall.stop();
  // When start-up activity of the process ends: consecutive idle windows.
  final idle = <int>[];
  for (var w = 0; w < 8; w++) {
    stall = _Stall();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    idle.add(stall.stop());
  }
  result['idle_windows_stall_us'] = idle;

  // 1. One-time migration on first read.
  stall = _Stall();
  var sw = Stopwatch()..start();
  final store = open();
  final first = await store.read(ArticleRef(_feed, 'id-500'));
  result['migrate_first_read_us'] = sw.elapsedMicroseconds;
  result['migrate_stall_us'] = stall.stop();
  result['migrated_ok'] = first?.title == 'Article 500';
  result['v2_emptied'] =
      ((jsonDecode(v2.readAsStringSync()) as Map)['records'] as Map).isEmpty;

  // 2. Single updates.
  final times = <int>[];
  final stalls = <int>[];
  for (var k = 0; k < 30; k++) {
    stall = _Stall();
    sw = Stopwatch()..start();
    final r = await store.mutate(
      ArticleRef(_feed, 'id-${k % n}'),
      (c) => c!.copyWith(attempts: c.attempts + 1),
    );
    times.add(sw.elapsedMicroseconds);
    stalls.add(stall.stop());
    if (r != StoreWriteResult.applied) result['update_failed'] = k;
  }
  times.sort();
  stalls.sort();
  result['update_median_us'] = times[times.length ~/ 2];
  result['update_max_us'] = times.last;
  result['update_stall_median_us'] = stalls[stalls.length ~/ 2];
  result['update_stall_max_us'] = stalls.last;

  // 3. Another isolate writing at the same time (kernel lock in-process).
  final path = v3.path;
  final other = Isolate.run(() async {
    final s = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: File(path)),
    );
    var ok = 0;
    for (var i = 0; i < 40; i++) {
      if (await s.write(
            ArticleRecord(id: 'iso-$i', feedUrl: _feed, generation: 1),
          ) ==
          StoreWriteResult.applied) {
        ok++;
      }
    }
    return ok;
  });
  var mainOk = 0;
  for (var i = 0; i < 40; i++) {
    if (await store.write(
          ArticleRecord(id: 'main-$i', feedUrl: _feed, generation: 1),
        ) ==
        StoreWriteResult.applied) {
      mainOk++;
    }
  }
  result['isolate_writes_ok'] = await other;
  result['main_writes_ok'] = mainOk;
  result['records_after_concurrent'] = (await open().listRecords()).length;

  // 4. Forced compaction (helper isolate for this size), five times, then
  // a fresh read.
  final compacting = open(compactAfter: 0);
  final compactions = <int>[];
  final compactionStalls = <int>[];
  for (var k = 0; k < 5; k++) {
    stall = _Stall();
    sw = Stopwatch()..start();
    await compacting.mutate(
      ArticleRef(_feed, 'id-1'),
      (c) => c!.copyWith(attempts: 95 + k),
    );
    compactions.add(sw.elapsedMicroseconds);
    compactionStalls.add(stall.stop());
  }
  result['compaction_us'] = compactions;
  result['compaction_stall_us'] = compactionStalls;
  final fresh = open();
  result['after_compaction_records'] = (await fresh.listRecords()).length;
  result['after_compaction_attempts'] = (await fresh.read(
    ArticleRef(_feed, 'id-1'),
  ))?.attempts;

  // 5. Cold read of the compacted archive.
  stall = _Stall();
  sw = Stopwatch()..start();
  await open().read(ArticleRef(_feed, 'id-2'));
  result['cold_read_us'] = sw.elapsedMicroseconds;
  result['cold_read_stall_us'] = stall.stop();

  // Phase 3. 6. Control: a helper isolate that only allocates (no storage,
  // a one-int result). A UI stall here comes from the isolate group's
  // shared heap (GC), not from any work on the UI isolate.
  stall = _Stall();
  sw = Stopwatch()..start();
  final allocated = await Isolate.run(() {
    final keep = <Map<String, Object?>>[];
    for (var i = 0; i < 300000; i++) {
      keep.add({
        'id': 'x$i',
        'title': 'Article $i',
        'n': i,
        'list': [i, i],
      });
    }
    return keep.length;
  });
  result['gc_control_alloc_items'] = allocated;
  result['gc_control_us'] = sw.elapsedMicroseconds;
  result['gc_control_stall_us'] = stall.stop();

  // 6b. Control: the compaction's CPU/memory shape without storage — decode
  // and re-encode the archive's JSON text in a helper isolate, one int back.
  final text = File(path).readAsStringSync();
  stall = _Stall();
  sw = Stopwatch()..start();
  final encodedLength = await Isolate.run(
    () => jsonEncode(jsonDecode(text)).length,
  );
  result['json_control_bytes'] = encodedLength;
  result['json_control_us'] = sw.elapsedMicroseconds;
  result['json_control_stall_us'] = stall.stop();
  // 6c. The same decode alone, without the encode.
  stall = _Stall();
  sw = Stopwatch()..start();
  await Isolate.run(() => (jsonDecode(text) as Map).length);
  result['decode_control_us'] = sw.elapsedMicroseconds;
  result['decode_control_stall_us'] = stall.stop();

  // 6e. Control: only file I/O — write the same 11 MB with flush and
  // rename it, in a helper isolate, no storage code and no JSON.
  final bytes = utf8.encode(text);
  final ioPath = '${dir.path}/io_control.bin';
  stall = _Stall();
  sw = Stopwatch()..start();
  await Isolate.run(() async {
    final temp = File('$ioPath.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(ioPath);
  });
  result['io_control_us'] = sw.elapsedMicroseconds;
  result['io_control_stall_us'] = stall.stop();
  // 6f. The same write from this isolate (async I/O).
  stall = _Stall();
  sw = Stopwatch()..start();
  await File('$ioPath.2').writeAsBytes(bytes, flush: true);
  result['io_main_us'] = sw.elapsedMicroseconds;
  result['io_main_stall_us'] = stall.stop();

  // 6d. Warm reads (reader lock: two opens + flock per read).
  final warm = <int>[];
  for (var k = 0; k < 50; k++) {
    sw = Stopwatch()..start();
    await store.read(ArticleRef(_feed, 'id-${k % n}'));
    warm.add(sw.elapsedMicroseconds);
  }
  warm.sort();
  result['warm_read_median_us'] = warm[warm.length ~/ 2];

  // 7. Catch-up of a long unseen suffix written by another isolate
  // (1,000 body updates, ~16 MB): folded off the UI isolate.
  final reader = open();
  await reader.read(ArticleRef(_feed, 'id-0'));
  await Isolate.run(() async {
    final s = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: File(path)),
      compactAfterLogBytes: 1 << 40,
    );
    for (var k = 0; k < 1000; k++) {
      final i = (k * 7) % n;
      final body = List.filled(1600, 'edit$k ').join();
      await s.mutate(
        ArticleRef(_feed, 'id-$i'),
        (c) => c!.copyWith(body: () => body),
      );
    }
  });
  result['catchup_tail_bytes'] = File('$path.log').lengthSync();
  stall = _Stall();
  sw = Stopwatch()..start();
  final caught = await reader.read(ArticleRef(_feed, 'id-${(999 * 7) % n}'));
  result['catchup_us'] = sw.elapsedMicroseconds;
  result['catchup_stall_us'] = stall.stop();
  result['catchup_ok'] = caught?.body?.startsWith('edit999 ') ?? false;

  // 8. A writer isolate while this isolate reads back to back.
  var stop = false;
  var reads = 0;
  final readers = [
    for (var r = 0; r < 4; r++)
      () async {
        final s = open();
        while (!stop) {
          await s.read(ArticleRef(_feed, 'id-${reads % n}'));
          reads++;
        }
      }(),
  ];
  final writes = await Isolate.run(() async {
    final s = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: File(path)),
    );
    final out = <int>[];
    for (var k = 0; k < 50; k++) {
      final w = Stopwatch()..start();
      final r = await s.mutate(
        ArticleRef(_feed, 'id-$k'),
        (c) => c!.copyWith(attempts: c.attempts + 1),
      );
      out.add(r == StoreWriteResult.applied ? w.elapsedMicroseconds : -1);
    }
    return out;
  });
  stop = true;
  await Future.wait(readers);
  final ok = writes.where((v) => v >= 0).toList()..sort();
  result['starve_reads'] = reads;
  result['starve_write_failures'] = writes.length - ok.length;
  if (ok.isNotEmpty) {
    result['starve_write_median_us'] = ok[ok.length ~/ 2];
    result['starve_write_max_us'] = ok.last;
  }

  dir.deleteSync(recursive: true);
  return result;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ColoredBox(color: Color(0xFF000000)));
  unawaited(
    _run().then(
      (r) {
        // logcat cuts long lines: one entry per line, then an end marker.
        for (final MapEntry(:key, :value) in r.entries) {
          debugPrint('JOURNAL_SMOKE_KV ${jsonEncode({key: value})}');
        }
        debugPrint('JOURNAL_SMOKE done');
      },
      onError: (Object e, StackTrace s) =>
          debugPrint('JOURNAL_SMOKE {"error": ${jsonEncode('$e $s')}}'),
    ),
  );
}
