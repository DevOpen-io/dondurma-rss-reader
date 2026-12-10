// Phase 4 G/J: duration and memory of migrating a journaled (v3) archive to
// the indexed archive, with verification. One size per process.
//
//   BENCH_SIZES=10000 BENCH_OUT=out.json \
//     flutter test tool/benchmarks/phase4_migration_bench_test.dart
//
// Host VM, JIT; synthetic data (storage_scaling_bench_test.dart's
// dataset). The migration runs on the archive's worker isolate, in this
// process: maxRss covers it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';

import 'storage_scaling_bench_test.dart' show StallProbe, seedCurrent;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final n = int.parse(env['BENCH_SIZES'] ?? '1000');
  final root = Directory(env['BENCH_ROOT'] ?? '.dart_tool/storage_bench');

  test('migrate $n records', () async {
    final dir = Directory('${root.path}/phase4_migrate_$n');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final v3 = File('${dir.path}/feeds.hive.article-archive.v3.json');
    seedCurrent(v3, n, generation: 1);
    final sourceBytes = v3.lengthSync();
    Process.runSync('sync', const []);
    final archive = IndexedArchive(
      path: '${dir.path}/feeds.hive.article-archive.db',
    );
    final rssBefore = ProcessInfo.currentRss;
    final maxBefore = ProcessInfo.maxRss;
    final stall = StallProbe()..start();
    final sw = Stopwatch()..start();
    final result = await archive.migrateFrom(
      snapshotPath: v3.path,
      logPath: '${v3.path}.log',
      lockPath: '${v3.path}.flock',
    );
    final us = sw.elapsedMicroseconds;
    final stallUs = stall.stop();
    expect(result, 'migrated');
    final listed = await archive.listRecords();
    expect(listed.records, hasLength(n));
    final entry = {
      'records': n,
      'source_bytes': sourceBytes,
      'database_bytes': File(archive.path).lengthSync(),
      'migrate_with_verification_us': us,
      'ui_stall_us': stallUs,
      'rss_before': rssBefore,
      'max_rss_before': maxBefore,
      'max_rss_after': ProcessInfo.maxRss,
      'rss_after': ProcessInfo.currentRss,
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
