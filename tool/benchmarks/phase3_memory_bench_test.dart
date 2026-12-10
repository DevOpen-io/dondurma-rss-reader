// Phase 3 addendum E: the journaled archive's memory and lifecycle cost at
// scale, the same operations as the isolated SQLite comparison (see
// PHASE3-REVISED-FINAL-REPORT.md §E). One size per process:
//
//   BENCH_SIZES=25000 BENCH_OUT=out.json \
//     flutter test tool/benchmarks/phase3_memory_bench_test.dart
//
// Host VM, JIT; synthetic data (storage_scaling_bench_test.dart).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

import 'storage_scaling_bench_test.dart'
    show StallProbe, bodyFor, bodyLength, refOf, seedCurrent;

Map<String, int> _stats(List<int> v) {
  final s = [...v]..sort();
  return {
    'median_us': s[s.length ~/ 2],
    'p95_us': s[min(s.length - 1, (s.length * .95).floor())],
    'max_us': s.last,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final n = int.parse(env['BENCH_SIZES'] ?? '1000');
  final root = Directory(env['BENCH_ROOT'] ?? '.dart_tool/storage_bench');

  test('journal lifecycle at $n records', () async {
    final dir = Directory('${root.path}/phase3_mem_$n');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file = File('${dir.path}/feeds.hive.article-archive.v3.json');
    final result = <String, Object?>{'variant': 'journal', 'records': n};
    try {
      var sw = Stopwatch()..start();
      seedCurrent(file, n, generation: 1);
      result['seed_us'] = sw.elapsedMicroseconds;
      result['disk_bytes'] =
          file.lengthSync() + File('${file.path}.log').lengthSync();
      // Seeding left tens of MB dirty: flush them so later fsyncs measure
      // the store, not the seed (the SQLite run does the same).
      Process.runSync('sync', const []);
      ArticleRecordStore open() =>
          ArticleRecordStore(KernelLockedArchivePersistence(stateFile: file));

      // Cold: first usable list (the journal has no metadata-only read:
      // the list decodes whole records, bodies included).
      final rssBefore = ProcessInfo.currentRss;
      final stall = StallProbe()..start();
      sw = Stopwatch()..start();
      final store = open();
      final list = await store.listRecords();
      result['cold_list_us'] = sw.elapsedMicroseconds;
      result['cold_list_stall_us'] = stall.stop();
      result['list_rows'] = list.length;
      result['rss_after_list_delta'] = ProcessInfo.currentRss - rssBefore;

      sw = Stopwatch()..start();
      final cold = await open().read(refOf(n ~/ 2));
      result['cold_lookup_us'] = sw.elapsedMicroseconds;
      expect(cold?.body?.length, bodyLength(n ~/ 2));

      final warm = <int>[];
      for (var k = 0; k < 200; k++) {
        sw = Stopwatch()..start();
        await store.read(refOf((k * 7919) % n));
        warm.add(sw.elapsedMicroseconds);
      }
      result['warm_lookup'] = _stats(warm);
      // A lookup returns the body too: body fetch is the same read.
      result['body_fetch'] = result['warm_lookup'];

      final updates = <int>[];
      for (var k = 0; k < 50; k++) {
        sw = Stopwatch()..start();
        final r = await store.mutate(
          refOf((k * 31) % n),
          (c) => c!.copyWith(attempts: k % 5),
        );
        updates.add(sw.elapsedMicroseconds);
        expect(r, StoreWriteResult.applied);
      }
      result['update_meta'] = _stats(updates);

      final bodyUpdates = <int>[];
      for (var k = 0; k < 20; k++) {
        final i = (k * 131) % n;
        final body = bodyFor(i, salt: 9);
        sw = Stopwatch()..start();
        await store.mutate(refOf(i), (c) => c!.copyWith(body: () => body));
        bodyUpdates.add(sw.elapsedMicroseconds);
      }
      result['update_body'] = _stats(bodyUpdates);

      // Maintenance: the compaction a log at the threshold triggers.
      final compacting = ArticleRecordStore(
        KernelLockedArchivePersistence(stateFile: file),
        compactAfterLogBytes: 0,
      );
      await compacting.read(refOf(0));
      final cstall = StallProbe()..start();
      sw = Stopwatch()..start();
      await compacting.mutate(
        refOf(1),
        (c) => c!.copyWith(attempts: (c.attempts + 1) % 5),
      );
      result['compaction_us'] = sw.elapsedMicroseconds;
      result['compaction_stall_us'] = cstall.stop();

      result['rss_steady'] = ProcessInfo.currentRss;
      result['max_rss'] = ProcessInfo.maxRss;
    } finally {
      dir.deleteSync(recursive: true);
    }
    final out = env['BENCH_OUT'];
    if (out != null) {
      File(
        out,
      ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(result));
    }
    // ignore: avoid_print
    print(jsonEncode(result));
  }, timeout: Timeout.none);
}
