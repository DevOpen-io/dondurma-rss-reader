import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:ice_cream_rss_reader/services/feed_cache_policy.dart';

/// Phase 3 addendum F (cold start): Hive appends every put and compacts the
/// box only after 60 overwritten values, and a cold start reads the whole
/// file. Rewriting an unchanged multi-megabyte list snapshot on every
/// refresh grew `feeds.hive` by the snapshot's size per pass (measured on
/// the emulator: 5.5 MB per launch, 61 MB before Hive compacted it, list
/// usable 1,111 ms vs 522 ms at 5.5 MB).
void main() {
  late Directory dir;
  late Box box;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('feed_snapshot_write_test_');
    Hive.init(dir.path);
    box = await Hive.openBox('feeds');
  });

  tearDown(() async {
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  int fileBytes() => File('${dir.path}/feeds.hive').lengthSync();

  test('an unchanged snapshot is not written again', () async {
    final snapshot = 'x' * 200000;
    expect(await putListSnapshot(box, snapshot), isTrue);
    final size = fileBytes();
    for (var i = 0; i < 5; i++) {
      expect(await putListSnapshot(box, snapshot), isFalse);
    }
    expect(fileBytes(), size);
    expect(box.get('cachedItemsJson'), snapshot);
    expect(box.get(wholeFeedSnapshotKey), isTrue);
  });

  test('a changed snapshot, or a missing marker, is written', () async {
    await putListSnapshot(box, 'a' * 1000);
    expect(await putListSnapshot(box, 'b' * 1000), isTrue);
    expect(box.get('cachedItemsJson'), 'b' * 1000);
    await box.delete(wholeFeedSnapshotKey);
    expect(await putListSnapshot(box, 'b' * 1000), isTrue);
    expect(box.get(wholeFeedSnapshotKey), isTrue);
  });
}
