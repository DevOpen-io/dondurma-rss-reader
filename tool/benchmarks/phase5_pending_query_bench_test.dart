// Phase 5 F: the preparation sweep's record read, old (every record's
// metadata into this isolate, filtered here) against new (filtered in the
// indexed archive's worker), on an archive where 1% of records have work.
//
//   BENCH_SIZES=10000 BENCH_OUT=out.json \
//     flutter test tool/benchmarks/phase5_pending_query_bench_test.dart
//
// Host VM, JIT. Medians of 7 runs after 2 warm-ups, alternating old/new.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';

import 'storage_scaling_bench_test.dart' show StallProbe, recordFor, refOf;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final n = int.parse(env['BENCH_SIZES'] ?? '10000');
  final root = Directory(env['BENCH_ROOT'] ?? '.dart_tool/storage_bench');

  test('pending-work read, $n records', () async {
    final dir = Directory('${root.path}/phase5_pending_$n');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final archive = IndexedArchive(path: '${dir.path}/a.db');
    final records = <String, Object?>{};
    for (var i = 0; i < n; i++) {
      var r = recordFor(i);
      // 1%: a media piece still pending.
      if (i % 100 == 0) {
        r = r.copyWith(
          media: {
            for (final e in r.media.entries)
              e.key: e.value.copyWith(state: MediaState.pending),
          },
        );
      }
      records[refOf(i).key] = r.toJson();
    }
    await archive.load(records: records);
    final store = ArticleRecordStore.indexed(archive);

    Future<(int, int, int)> time(Future<int> Function() read) async {
      final stall = StallProbe()..start();
      final sw = Stopwatch()..start();
      final found = await read();
      return (sw.elapsedMicroseconds, stall.stop(), found);
    }

    Future<int> oldWay() async => (await store.listRecords())
        .where((r) => r.media.values.any((e) => e.state == MediaState.pending))
        .length;
    Future<int> newWay() async =>
        (await store.listRecordsWithPendingWork()).length;

    final oldUs = <int>[], newUs = <int>[], oldStall = <int>[];
    final newStall = <int>[];
    for (var run = 0; run < 9; run++) {
      final (ou, os, of) = await time(oldWay);
      final (nu, ns, nf) = await time(newWay);
      expect(nf, of);
      if (run < 2) continue;
      oldUs.add(ou);
      oldStall.add(os);
      newUs.add(nu);
      newStall.add(ns);
    }
    int median(List<int> v) => (List.of(v)..sort())[v.length ~/ 2];
    final entry = {
      'records': n,
      'pending': (await newWay()),
      'old_list_all_then_filter_median_us': median(oldUs),
      'new_worker_filter_median_us': median(newUs),
      'old_longest_ui_gap_median_us': median(oldStall),
      'new_longest_ui_gap_median_us': median(newStall),
      'samples': {'old_us': oldUs, 'new_us': newUs},
      'mode': 'flutter test (host VM, JIT)',
    };
    await archive.close();
    dir.deleteSync(recursive: true);
    final out = env['BENCH_OUT'];
    if (out != null) {
      File(
        out,
      ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(entry));
    }
    // ignore: avoid_print
    print(jsonEncode(entry));
  }, timeout: Timeout.none);
}
