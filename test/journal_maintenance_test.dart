import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/lifecycle_mutex.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

import 'support/delegating_journal.dart';

/// Phase 3 addendum D: maintenance disk-space safety and leftovers of
/// interrupted maintenance.
void main() {
  late Directory dir;
  late File snapshot;
  File log() => File('${snapshot.path}.log');
  const feed = 'https://example.com/feed.xml';
  ArticleRef ref(String id) => ArticleRef(feed, id);
  ArticleRecord record(String id, {String body = 'b'}) => ArticleRecord(
    id: id,
    feedUrl: feed,
    body: body,
    owners: const {'bookmark'},
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('journal_maintenance_test_');
    snapshot = File('${dir.path}/feeds.hive.article-archive.v3.json');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('the free-space query reports this volume (not queried on Apple)', () {
    final bindings = LifecycleMutexBindings();
    if (Platform.isMacOS || Platform.isIOS) {
      // statvfs is a required-reason API there; no privacy manifest
      // declares it, so the native side does not call it.
      expect(
        () => bindings.freeBytes(dir.path),
        throwsA(isA<FileSystemException>()),
      );
    } else {
      expect(bindings.freeBytes(dir.path), greaterThan(0));
    }
  });

  test('compaction without room is refused, retried only after more log, '
      'and no write is lost', () async {
    var free = 0;
    final journal = _CountingCompactions(
      KernelLockedArchivePersistence(
        stateFile: snapshot,
        freeSpace: (_) => free,
      ),
    );
    final store = ArticleRecordStore(journal, compactAfterLogBytes: 1024);
    await store.write(record('seed'));
    final snapshotBefore = snapshot.readAsBytesSync();
    // ~10 KiB per write: far past the threshold, but no room to compact.
    // (The same log bytes as before in a tenth of the durable appends:
    // each one is flushed, and 1 KiB writes outlasted the test timeout on
    // a slow Windows runner disk.)
    for (var i = 0; i < 20; i++) {
      expect(
        await store.write(record('r$i', body: 'x' * 10000)),
        StoreWriteResult.applied,
      );
    }
    expect(snapshot.readAsBytesSync(), snapshotBefore);
    // Without the backoff every one of the 20 writes would retry.
    expect(journal.compactions, lessThanOrEqualTo(2));
    expect((await ArticleRecordStore(journal).listRecords()), hasLength(21));

    free = 1 << 40;
    for (
      var i = 0;
      i < 120 && snapshot.lengthSync() == snapshotBefore.length;
      i++
    ) {
      await store.write(record('more$i', body: 'y' * 10000));
    }
    expect(snapshot.lengthSync(), greaterThan(snapshotBefore.length));
    expect(
      await ArticleRecordStore(
        KernelLockedArchivePersistence(stateFile: snapshot),
      ).read(ref('r19')),
      isNotNull,
    );
  });

  test('migration without room leaves the old archive and retries', () async {
    final v2 = File('${dir.path}/feeds.hive.article-archive.v2.json');
    v2.writeAsStringSync(
      jsonEncode({
        'schema': 2,
        'records': {ref('old').key: record('old').toJson()},
        'seen': <String, dynamic>{},
        'quarantine': <String, dynamic>{},
        'epoch': 3,
      }),
    );
    final v2Before = v2.readAsStringSync();
    var free = 0;
    ArticleRecordStore migrating() => ArticleRecordStore(
      KernelLockedArchivePersistence(
        stateFile: snapshot,
        freeSpace: (_) => free,
      ),
      previous: FileObservedArticlePersistence(stateFile: v2),
    );
    expect(await migrating().read(ref('old')), isNull);
    expect(v2.readAsStringSync(), v2Before);
    expect(snapshot.existsSync(), isFalse);
    free = 1 << 40;
    expect(await migrating().read(ref('old')), isNotNull);
  });

  test('temporaries of a dead maintenance run are removed under the lock; '
      'other files are not', () async {
    await ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: snapshot),
    ).write(record('a'));
    final orphans = [
      File('${snapshot.path}.tmp.1765300000000000-123456'),
      File('${snapshot.path}.log.tmp.1765300000000000-99'),
      File('${snapshot.path}.tmp.1765300000000000-4-77'),
    ];
    final keep = [
      File('${dir.path}/feeds.hive.article-archive.v2.json.tmp.1-2'),
      File('${snapshot.path}.tmp.not-a-token'),
      File('${dir.path}/unrelated.tmp.1-2'),
    ];
    for (final f in [...orphans, ...keep]) {
      f.writeAsStringSync('leftover');
    }
    final store = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: snapshot),
    );
    expect(await store.write(record('b')), StoreWriteResult.applied);
    for (final f in orphans) {
      expect(f.existsSync(), isFalse, reason: f.path);
    }
    for (final f in keep) {
      expect(f.existsSync(), isTrue, reason: f.path);
    }
    expect(await store.read(ref('a')), isNotNull);
    expect(log().existsSync(), isTrue);
  });
}

class _CountingCompactions
    with DelegatingJournal
    implements ObservedArticlePersistence {
  _CountingCompactions(this.delegate);
  final KernelLockedArchivePersistence delegate;
  int compactions = 0;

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
  Future<({int snapshotBytes, int logLength})> compactJournal({
    required int schema,
    required int generation,
  }) {
    compactions++;
    return super.compactJournal(schema: schema, generation: generation);
  }
}
