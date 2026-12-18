import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:ice_cream_rss_reader/services/feed_cache_policy.dart';

/// Phase 3 F / Phase 4 H: the whole-feed list snapshot and `feeds.hive`.
/// Hive appends every put and compacts only after 60 overwritten values,
/// while a cold start reads the whole file: rewriting an unchanged list grew
/// it per launch (Phase 3), and genuine changes still grew it to 16.7x the
/// list over 100 refreshes (Phase 4). The snapshot now lives in its own
/// file, replaced atomically.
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

  File snapshotFile() => File('${dir.path}/feeds.hive.list-snapshot.json');
  int boxBytes() => File('${dir.path}/feeds.hive').lengthSync();

  test(
    'the snapshot is a file of its own, not a value in feeds.hive',
    () async {
      final snapshot = 'x' * 200000;
      expect(await putListSnapshot(box, snapshot), isTrue);
      expect(snapshotFile().readAsStringSync(), snapshot);
      expect(box.containsKey(legacyListSnapshotKey), isFalse);
      expect(box.get(wholeFeedSnapshotKey), isTrue);
      expect(readListSnapshot(box), snapshot);
      expect(boxBytes(), lessThan(10000));
    },
  );

  test('an unchanged snapshot is not written again', () async {
    final snapshot = 'y' * 200000;
    await putListSnapshot(box, snapshot);
    final modified = snapshotFile().lastModifiedSync();
    for (var i = 0; i < 5; i++) {
      expect(await putListSnapshot(box, snapshot), isFalse);
    }
    expect(snapshotFile().lastModifiedSync(), modified);
  });

  test('genuine changes do not grow feeds.hive', () async {
    await putListSnapshot(box, 'a' * 100000);
    final start = boxBytes();
    for (var i = 0; i < 30; i++) {
      expect(await putListSnapshot(box, '$i${'b' * 100000}'), isTrue);
    }
    expect(boxBytes(), start);
    expect(snapshotFile().lengthSync(), lessThan(100100));
    expect(readListSnapshot(box), startsWith('29'));
  });

  test(
    'a snapshot still in the box is read, then moved on the next write',
    () async {
      await box.put(legacyListSnapshotKey, '[1]');
      expect(readListSnapshot(box), '[1]');
      expect(await putListSnapshot(box, '[2]'), isTrue);
      expect(box.containsKey(legacyListSnapshotKey), isFalse);
      expect(readListSnapshot(box), '[2]');
      // Even an identical list moves out of the box.
      await box.put(legacyListSnapshotKey, '[3]');
      await box.put(wholeFeedSnapshotKey, true);
      expect(await putListSnapshot(box, '[2]'), isTrue);
      expect(box.containsKey(legacyListSnapshotKey), isFalse);
    },
  );

  test('a missing marker is written', () async {
    await putListSnapshot(box, '[1]');
    await box.delete(wholeFeedSnapshotKey);
    expect(await putListSnapshot(box, '[1]'), isTrue);
    expect(box.get(wholeFeedSnapshotKey), isTrue);
  });

  test('clearing removes the snapshot wherever it is', () async {
    await putListSnapshot(box, '[1]');
    await box.put(legacyListSnapshotKey, '[old]');
    await clearListSnapshot(box);
    expect(snapshotFile().existsSync(), isFalse);
    expect(box.containsKey(legacyListSnapshotKey), isFalse);
    expect(readListSnapshot(box), isNull);
    // And a later write of the same list is a write, not a skip.
    expect(await putListSnapshot(box, '[1]'), isTrue);
  });

  test('a clear during an in-flight write waits for it and wins', () async {
    for (var i = 0; i < 20; i++) {
      final writing = putListSnapshot(box, '$i${'z' * 300000}');
      final clearing = clearListSnapshot(box);
      await Future.wait([writing, clearing]);
      expect(readListSnapshot(box), isNull, reason: 'round $i');
      expect(snapshotFile().existsSync(), isFalse);
      expect(File('${snapshotFile().path}.tmp').existsSync(), isFalse);
    }
  });
}
