// Phase 4 H: growth of feeds.hive under GENUINE list changes. 100 refresh
// cycles, each replacing ~10% of a 1,000-article list snapshot (the
// app's `cachedItemsJson`) plus the small keys a pass writes. Options:
// - hive_default: today's code (Hive compacts after >60 overwritten
//   values and >15% of entries);
// - hive_compact_3x: the same, plus an explicit compaction when the box
//   file exceeds 3x the live snapshot (checked after each snapshot write);
// - separate_file: the snapshot in its own file, replaced atomically
//   (temp + fsync + rename), outside Hive.
// Measured: box/file size per cycle, bytes the process wrote to disk
// (/proc/self/io write_bytes), time to open the box after the run, UI
// stall of each cycle's writes. Synthetic data only.
//
//   BENCH_OPTION=hive_default BENCH_OUT=out.json \
//     flutter test tool/benchmarks/phase4_hive_growth_bench_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/feed_cache_policy.dart';

import 'storage_scaling_bench_test.dart' show StallProbe;

int _writeBytes() {
  for (final line in File('/proc/self/io').readAsLinesSync()) {
    if (line.startsWith('write_bytes:')) {
      return int.parse(line.split(':')[1].trim());
    }
  }
  return -1;
}

void main() {
  final env = Platform.environment;
  final option = env['BENCH_OPTION'] ?? 'hive_default';
  final cycles = int.parse(env['BENCH_CYCLES'] ?? '100');
  final root = Directory(env['BENCH_ROOT'] ?? '.dart_tool/storage_bench');

  test('$option over $cycles genuine refreshes', () async {
    final dir = Directory('${root.path}/phase4_hive_$option');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    Hive.init(dir.path);
    final box = await Hive.openBox('feeds');
    final rnd = Random(11);
    const words = ['haber', 'reader', 'offline', 'güneş', 'ofertas', 'river'];
    String text(int n) => [
      for (var i = 0; i < n; i++) words[rnd.nextInt(words.length)],
    ].join(' ');
    FeedItem item(int id) => FeedItem(
      id: 'a$id',
      siteName: 'Feed ${id % 5}',
      title: 'Article $id ${text(8)}',
      description: text(40),
      content: '<p>${text(600)}</p>',
      link: 'https://site.example/$id',
      pubDate: DateTime.utc(2026, 1, 1).add(Duration(minutes: id)),
      feedUrl: 'https://f${id % 5}.example/feed',
    );
    var items = [for (var i = 0; i < 1000; i++) item(i)];
    var nextId = 1000;
    final snapshotFile = File('${dir.path}/feeds.list-snapshot.json');
    final boxFile = File('${dir.path}/feeds.hive');

    Future<void> writeSnapshot(String encoded) async {
      switch (option) {
        case 'separate_file':
          final temp = File('${snapshotFile.path}.tmp');
          await temp.writeAsString(encoded, flush: true);
          await temp.rename(snapshotFile.path);
        default:
          await putListSnapshot(box, encoded);
          if (option == 'hive_compact_3x' &&
              boxFile.lengthSync() > 3 * encoded.length) {
            await box.compact();
          }
      }
    }

    final sizes = <int>[];
    final stalls = <int>[];
    final written0 = _writeBytes();
    var snapshotBytes = 0;
    for (var c = 0; c < cycles; c++) {
      // A genuine refresh: ~10% of the articles are new.
      items = [
        for (var k = 0; k < 100; k++) item(nextId++),
        ...items.take(900),
      ];
      final encoded = jsonEncode([for (final i in items) i.toJson()]);
      snapshotBytes = encoded.length;
      final stall = StallProbe()..start();
      await writeSnapshot(encoded);
      // The small keys a pass writes too.
      await box.put('feedErrors', {'https://f1.example/feed': c % 3});
      await box.put('readItemRefs', {
        'version': 1,
        'refs': [for (var r = 0; r < 50; r++) '["f","a${c * 50 + r}"]'],
      });
      stalls.add(stall.stop());
      sizes.add(
        (option == 'separate_file' ? snapshotFile.lengthSync() : 0) +
            boxFile.lengthSync(),
      );
    }
    final written = _writeBytes() - written0;
    await box.close();
    Process.runSync('sync', const []);
    final sw = Stopwatch()..start();
    final reopened = await Hive.openBox('feeds');
    final listed = option == 'separate_file'
        ? await snapshotFile.readAsString()
        : reopened.get('cachedItemsJson') as String;
    final openUs = sw.elapsedMicroseconds;
    expect(listed.length, snapshotBytes);
    await reopened.close();
    stalls.sort();
    final result = {
      'option': option,
      'cycles': cycles,
      'live_snapshot_bytes': snapshotBytes,
      'final_bytes': sizes.last,
      'max_bytes': sizes.reduce(max),
      'sizes_bytes': sizes,
      'disk_write_bytes': written,
      'write_amplification': written / (snapshotBytes * cycles),
      'open_and_read_us': openUs,
      'cycle_ui_stall_median_us': stalls[stalls.length ~/ 2],
      'cycle_ui_stall_p95_us': stalls[(stalls.length * .95).floor()],
      'cycle_ui_stall_max_us': stalls.last,
    };
    dir.deleteSync(recursive: true);
    final out = env['BENCH_OUT'];
    if (out != null) {
      File(
        out,
      ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(result));
    }
    // ignore: avoid_print
    print(jsonEncode({...result}..remove('sizes_bytes')));
  }, timeout: Timeout.none);
}
