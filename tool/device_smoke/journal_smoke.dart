// On-device smoke of the journaled article archive (ADR-002), synthetic data
// only, in the app's own cache directory. Prints one `JOURNAL_SMOKE {json}`
// line to the log and stays idle.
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

  // 1. One-time migration on first read.
  var stall = _Stall();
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

  // 4. Forced compaction (helper isolate for this size), then a fresh read.
  final compacting = open(compactAfter: 0);
  stall = _Stall();
  sw = Stopwatch()..start();
  await compacting.mutate(
    ArticleRef(_feed, 'id-1'),
    (c) => c!.copyWith(attempts: 99),
  );
  result['compaction_us'] = sw.elapsedMicroseconds;
  result['compaction_stall_us'] = stall.stop();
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

  dir.deleteSync(recursive: true);
  return result;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ColoredBox(color: Color(0xFF000000)));
  unawaited(
    _run().then(
      (r) => debugPrint('JOURNAL_SMOKE ${jsonEncode(r)}'),
      onError: (Object e, StackTrace s) =>
          debugPrint('JOURNAL_SMOKE {"error": ${jsonEncode('$e $s')}}'),
    ),
  );
}
