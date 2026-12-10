import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

import 'support/delegating_journal.dart';

/// Phase 4 A.3: recovery of damaged journal files. A checksum failure is
/// not proof that a frame was never committed: whatever could hold an
/// acknowledged mutation is preserved and the archive fails closed.
void main() {
  late Directory dir;
  late File snapshot;
  File log() => File('${snapshot.path}.log');
  const feed = 'https://example.com/feed.xml';
  ArticleRef ref(String id) => ArticleRef(feed, id);
  ArticleRecord record(String id) => ArticleRecord(
    id: id,
    feedUrl: feed,
    title: 'Title $id',
    body: 'Body of $id',
    owners: const {'bookmark'},
  );
  ArticleRecordStore store() =>
      ArticleRecordStore(KernelLockedArchivePersistence(stateFile: snapshot));

  setUp(() {
    dir = Directory.systemTemp.createTempSync('journal_recovery_test_');
    snapshot = File('${dir.path}/feeds.hive.article-archive.v3.json');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// The archive refuses reads and writes and leaves every file as it was.
  Future<void> expectFailsClosed() async {
    final snapshotBefore = snapshot.existsSync()
        ? snapshot.readAsBytesSync()
        : null;
    final logBefore = log().readAsBytesSync();
    final s = store();
    expect(await s.read(ref('a')), isNull);
    expect((await s.listRecordsForGc()).clean, isFalse);
    expect(await s.write(record('z')), StoreWriteResult.failed);
    expect(log().readAsBytesSync(), logBefore);
    if (snapshotBefore == null) {
      expect(snapshot.existsSync(), isFalse);
    } else {
      expect(snapshot.readAsBytesSync(), snapshotBefore);
    }
  }

  Future<void> seed() async {
    final s = store();
    await s.write(record('a'));
    await s.write(record('b'));
  }

  test('a damaged log header with frames behind it fails closed', () async {
    await seed();
    final bytes = log().readAsBytesSync();
    bytes[journalFrameOverhead + 1] ^= 0xff; // inside {"gen":G}
    log().writeAsBytesSync(bytes);
    await expectFailsClosed();
  });

  test('a log of an unsupported format fails closed', () async {
    await seed();
    final bytes = log().readAsBytesSync();
    final header = readJournalHeader(bytes)!;
    final future = encodeJournalFrame({'gen': header.generation, 'v': 2});
    log().writeAsBytesSync([...future, ...bytes.sublist(header.length)]);
    await expectFailsClosed();
  });

  test('a missing snapshot beside a log holding frames fails closed '
      '(no migration over it)', () async {
    await seed();
    snapshot.deleteSync();
    final v2 = File('${dir.path}/feeds.hive.article-archive.v2.json')
      ..writeAsStringSync(
        jsonEncode({
          'schema': 2,
          'records': {ref('old').key: record('old').toJson()},
          'seen': <String, dynamic>{},
          'quarantine': <String, dynamic>{},
          'epoch': 1,
        }),
      );
    final logBefore = log().readAsBytesSync();
    final s = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: snapshot),
      previous: FileObservedArticlePersistence(stateFile: v2),
    );
    expect(await s.read(ref('old')), isNull);
    expect(await s.write(record('z')), StoreWriteResult.failed);
    expect(log().readAsBytesSync(), logBefore);
    expect(snapshot.existsSync(), isFalse);
    expect(v2.readAsStringSync(), contains('Title old'));
  });

  test('a complete final frame failing its checksum fails closed: '
      'it may be an acknowledged frame gone bad', () async {
    await seed();
    final bytes = log().readAsBytesSync();
    bytes[bytes.length - 3] ^= 0xff; // inside the last (acknowledged) frame
    log().writeAsBytesSync(bytes);
    await expectFailsClosed();
  });

  test('a never-written tail (zeros after a crash) is torn and cut', () async {
    await seed();
    final good = log().lengthSync();
    final frame = encodeJournalFrame({
      'r': {ref('c').key: record('c').toJson()},
    });
    // The file grew but the data never reached the disk: zeros, with or
    // without the frame's length header.
    for (final tail in [
      Uint8List(frame.length),
      Uint8List.fromList([
        ...frame.sublist(0, journalFrameOverhead),
        ...Uint8List(frame.length - journalFrameOverhead),
      ]),
    ]) {
      log().writeAsBytesSync(tail, mode: FileMode.append);
      expect((await store().read(ref('a')))?.title, 'Title a');
      expect(await store().write(record('c')), StoreWriteResult.applied);
      expect(await store().read(ref('c')), isNotNull);
      final s = store();
      await s.deleteRecord(ref('c'));
      // Back to the good prefix for the next shape.
      log().writeAsBytesSync(log().readAsBytesSync().sublist(0, good));
    }
  });

  test(
    'a log generation more than one behind the snapshot fails closed',
    () async {
      await seed();
      final bytes = log().readAsBytesSync();
      final header = readJournalHeader(bytes)!;
      final text = snapshot.readAsStringSync();
      snapshot.writeAsStringSync(
        text.replaceFirst(
          '{"gen":${header.generation},',
          '{"gen":${header.generation + 2},',
        ),
      );
      await expectFailsClosed();
    },
  );

  test(
    'a migration that died before emptying v2 retires it next time',
    () async {
      final v2 = File('${dir.path}/feeds.hive.article-archive.v2.json');
      final raw = jsonEncode({
        'schema': 2,
        'records': {ref('old').key: record('old').toJson()},
        'seen': <String, dynamic>{},
        'quarantine': <String, dynamic>{},
        'epoch': 1,
      });
      v2.writeAsStringSync(raw);
      ArticleRecordStore migrating() => ArticleRecordStore(
        KernelLockedArchivePersistence(stateFile: snapshot),
        previous: FileObservedArticlePersistence(stateFile: v2),
      );
      expect(await migrating().read(ref('old')), isNotNull);
      // The process died after publishing v3 but before emptying v2.
      v2.writeAsStringSync(raw);
      final s = migrating();
      expect(await s.write(record('new')), StoreWriteResult.applied);
      expect(await s.read(ref('old')), isNotNull);
      final left = jsonDecode(v2.readAsStringSync()) as Map;
      expect((left['records'] as Map), isEmpty);
    },
  );

  test('a factory reset clears an archive that failed closed', () async {
    await seed();
    final bytes = log().readAsBytesSync();
    bytes[bytes.length - 3] ^= 0xff;
    log().writeAsBytesSync(bytes);
    expect(await store().read(ref('a')), isNull);
    expect(await store().wipeAll(), isTrue);
    final s = store();
    expect(await s.write(record('c')), StoreWriteResult.applied);
    expect(await s.read(ref('c')), isNotNull);
  });

  test('a reset cut between its snapshot and its log leaves a readable '
      'archive, also from a stale or damaged log', () async {
    for (final damage in ['none', 'stale', 'header']) {
      for (final f in dir.listSync()) {
        f.deleteSync(recursive: true);
      }
      await seed();
      final header = readJournalHeader(log().readAsBytesSync())!;
      if (damage == 'stale') {
        // A compaction died after its snapshot: the log is one behind.
        log().writeAsBytesSync(journalHeader(header.generation - 1));
      } else if (damage == 'header') {
        final bytes = log().readAsBytesSync();
        bytes[journalFrameOverhead + 1] ^= 0xff;
        log().writeAsBytesSync(bytes);
      }
      // The process dies after the reset's snapshot, before its log.
      final cut = _CutPublish(
        KernelLockedArchivePersistence(stateFile: snapshot),
      );
      await ArticleRecordStore(cut).wipeAll();
      expect(cut.cut, isTrue, reason: damage);
      final s = store();
      expect(await s.read(ref('a')), isNull, reason: damage);
      expect(
        await s.write(record('c')),
        StoreWriteResult.applied,
        reason: damage,
      );
    }
  });
}

/// Publishes only the snapshot, then fails: a process killed between the
/// two renames of a publication.
class _CutPublish with DelegatingJournal implements ObservedArticlePersistence {
  _CutPublish(this.delegate);
  final KernelLockedArchivePersistence delegate;
  bool cut = false;

  @override
  ObservedArticlePersistence get journalDelegate => delegate;

  @override
  Future<String?> read() => delegate.read();

  @override
  Future<void> write(String value) => delegate.write(value);

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action) =>
      delegate.runExclusive(action);

  @override
  Future<void> publishJournal(String snapshot, Uint8List header) async {
    await delegate.write(snapshot);
    cut = true;
    throw const FileSystemException('killed between the renames');
  }
}
