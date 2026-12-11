// Phase 4 G/J: duration and memory of migrating a journaled (v3) archive to
// the indexed archive, with verification. One size per process.
//
//   BENCH_SIZES=10000 BENCH_OUT=out.json \
//     flutter test tool/benchmarks/phase4_migration_bench_test.dart
//
// Phase 5 B: BENCH_MODIFIED=<count> adds a log on top of the snapshot that
// rewrites that many records (new body, more attempts) — the touched-record
// verification holds those in memory. BENCH_PHASE=seed / migrate run the
// two halves in separate processes, so maxRss is the migration's alone;
// temporary disk use is sampled every 20 ms during the migration.
//
// Host VM, JIT; synthetic data (storage_scaling_bench_test.dart's
// dataset). The migration runs on the archive's worker isolate, in this
// process: maxRss covers it.
import 'dart:convert';
import 'dart:io';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';

import 'storage_scaling_bench_test.dart'
    show StallProbe, recordFor, refOf, seedCurrent;

/// A log of generation 1 over the snapshot: [modified] records rewritten.
void seedLog(File log, int modified) {
  final out = log.openSync(mode: FileMode.write)
    ..writeFromSync(journalHeader(1));
  for (var i = 0; i < modified; i++) {
    final r = recordFor(i);
    final changed = {
      ...r.toJson(),
      'body': '${r.body ?? ''} edited ${'güncellendi ' * 40}',
      'attempts': r.attempts + 1,
    };
    out.writeFromSync(
      encodeJournalFrame({
        'r': {refOf(i).key: changed},
      }),
    );
  }
  out.closeSync();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final n = int.parse(env['BENCH_SIZES'] ?? '1000');
  final root = Directory(env['BENCH_ROOT'] ?? '.dart_tool/storage_bench');
  final modified = int.parse(env['BENCH_MODIFIED'] ?? '0');
  final phase = env['BENCH_PHASE'] ?? 'both';

  test('migrate $n records', () async {
    final dir = Directory('${root.path}/phase4_migrate_${n}_$modified');
    final v3 = File('${dir.path}/feeds.hive.article-archive.v3.json');
    final log = File('${v3.path}.log');
    if (phase != 'migrate') {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
      seedCurrent(v3, n, generation: 1);
      if (modified > 0) seedLog(log, modified);
      Process.runSync('sync', const []);
      if (phase == 'seed') return;
    }
    final sourceBytes =
        v3.lengthSync() + (log.existsSync() ? log.lengthSync() : 0);
    var peakDirBytes = 0;
    void sampleDisk() {
      var total = 0;
      for (final e in dir.listSync()) {
        if (e is File) {
          try {
            total += e.lengthSync();
          } catch (_) {}
        }
      }
      if (total > peakDirBytes) peakDirBytes = total;
    }

    sampleDisk();
    final sampler = Timer.periodic(
      const Duration(milliseconds: 20),
      (_) => sampleDisk(),
    );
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
    sampler.cancel();
    expect(result, 'migrated');
    final listed = await archive.listRecords();
    expect(listed.records, hasLength(n));
    final entry = {
      'records': n,
      'modified_in_log': modified,
      'source_bytes': sourceBytes,
      'peak_directory_bytes_sampled': peakDirBytes,
      'database_bytes': File(archive.path).lengthSync(),
      'migrate_with_verification_us': us,
      'ui_stall_us': stallUs,
      'rss_before': rssBefore,
      'max_rss_before': maxBefore,
      'max_rss_after': ProcessInfo.maxRss,
      'rss_after': ProcessInfo.currentRss,
      'mode': 'flutter test (host VM, JIT), phase=$phase',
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
