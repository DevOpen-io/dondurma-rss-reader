import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';
import 'package:sqlite3/sqlite3.dart';

/// Phase 5 A/B/C: the authoritative backend is what is on disk, never a
/// silent fallback; a database this build cannot vouch for is never
/// replaced; a reset clears every backend state.
void main() {
  late Directory dir;
  String base() => '${dir.path}/feeds.hive';
  File v3() => File('${base()}.article-archive.v3.json');
  File v3log() => File('${v3().path}.log');
  File db() => File('${base()}$indexedArchiveSuffix');
  const feed = 'https://identity.test/feed';
  ArticleRef ref(String id) => ArticleRef(feed, id);

  ArticleRecordStore journal({Future<void> Function()? wipeLeftovers}) =>
      ArticleRecordStore(
        KernelLockedArchivePersistence(stateFile: v3()),
        wipeLeftovers: wipeLeftovers,
      );

  /// What `forBox` builds, with the build flag as a parameter.
  ArticleRecordStore select({required bool flag}) =>
      ArticleRecordStore.selecting(
        IndexedArchive(path: db().path),
        journal: ({wipeLeftovers}) => journal(wipeLeftovers: wipeLeftovers),
        journalBase: v3().path,
        probe: probeIndexedArchive(db().path),
        wipeLeftovers: () => deleteIndexedLeftovers(db().path),
        migrationAllowed: flag,
      );

  ArticleRecordStore migrating() => ArticleRecordStore.migratingTo(
    IndexedArchive(path: db().path),
    journal: journal(),
    journalBase: v3().path,
  );

  ArticleRecord record(int i) => ArticleRecord(
    id: 'id$i',
    feedUrl: feed,
    title: 'Title $i',
    body: 'Body $i',
    owners: const {'bookmark'},
    generation: 1,
  );

  /// A database at the archive path that this build must not touch.
  void plantDatabase({required int version, bool activated = true}) {
    final d = sqlite3.open(db().path);
    d.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT NOT NULL)');
    d.execute('CREATE TABLE records(key TEXT PRIMARY KEY, meta TEXT)');
    d.execute('CREATE TABLE bodies(key TEXT PRIMARY KEY, body TEXT)');
    d.execute('CREATE TABLE seen(key TEXT PRIMARY KEY, at TEXT)');
    d.execute('CREATE TABLE quarantine(key TEXT PRIMARY KEY, record TEXT)');
    d.execute("INSERT INTO records VALUES('precious', 'user data')");
    if (activated) d.execute("INSERT INTO meta VALUES('activated', '1')");
    d.execute('PRAGMA user_version=$version');
    d.close();
  }

  /// The planted database, unchanged.
  void expectPlantedIntact(int version) {
    final d = sqlite3.open(db().path, mode: OpenMode.readOnly);
    try {
      expect(d.select('PRAGMA user_version').first.values.first, version);
      expect(
        d.select("SELECT meta FROM records WHERE key = 'precious'"),
        hasLength(1),
      );
    } finally {
      d.close();
    }
  }

  setUp(() => dir = Directory.systemTemp.createTempSync('backend_identity_'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('a database this build cannot vouch for is never replaced', () {
    test('a newer schema, journal already gone: writes fail, the database '
        'stays', () async {
      plantDatabase(version: 2);
      final s = migrating();
      expect(await s.write(record(1)), StoreWriteResult.failed);
      expect(await s.listRecords(), isEmpty);
      expectPlantedIntact(2);
      expect(v3().existsSync(), isFalse);
    });

    test('the supported schema but never activated: not replaced', () async {
      plantDatabase(version: IndexedArchive.schemaVersion, activated: false);
      final s = migrating();
      expect(await s.write(record(1)), StoreWriteResult.failed);
      expectPlantedIntact(IndexedArchive.schemaVersion);
    });

    test('not a database at all: not replaced, no journal started', () async {
      db().writeAsStringSync('these are not SQLite pages ' * 200);
      final before = db().readAsBytesSync();
      final s = migrating();
      expect(await s.write(record(1)), StoreWriteResult.failed);
      expect(db().readAsBytesSync(), before);
      expect(v3().existsSync(), isFalse);
    });

    test(
      'an empty file with WAL data beside it: unknown, not absent',
      () async {
        plantDatabase(version: IndexedArchive.schemaVersion);
        final wal = File('${db().path}-wal')..writeAsStringSync('frames' * 100);
        db().writeAsBytesSync(const []);
        final s = migrating();
        expect(await s.write(record(1)), StoreWriteResult.failed);
        expect(wal.existsSync(), isTrue);
        expect(db().lengthSync(), 0);
      },
    );

    test('the failure is latched: a newer schema is classified once per '
        'store, not on every call', () async {
      plantDatabase(version: 2);
      final s = migrating();
      for (var i = 0; i < 3; i++) {
        expect(await s.write(record(i)), StoreWriteResult.failed);
      }
      expect(await s.availability(), ArchiveAvailability.unavailable);
      expectPlantedIntact(2);
    });
  });

  group('backend selection follows the disk, not the flag', () {
    test('journal-only installation, flag off: the journal', () async {
      final j = journal();
      expect(await j.write(record(1)), StoreWriteResult.applied);
      final s = select(flag: false);
      expect(s.backend, 'journal');
      expect((await s.read(ref('id1')))?.title, 'Title 1');
      expect(db().existsSync(), isFalse);
    });

    test('flag on: the journal migrates; a later build with the flag off '
        'keeps the database and never starts an empty journal', () async {
      expect(await journal().write(record(1)), StoreWriteResult.applied);
      final on = select(flag: true);
      expect(on.backend, 'indexed');
      expect((await on.read(ref('id1')))?.title, 'Title 1');
      expect(v3().existsSync(), isFalse);

      final off = select(flag: false);
      expect(off.backend, 'indexed');
      expect((await off.read(ref('id1')))?.title, 'Title 1');
      expect(await off.write(record(2)), StoreWriteResult.applied);
      expect(v3().existsSync(), isFalse, reason: 'no second writer');
      expect(v3log().existsSync(), isFalse);

      final onAgain = select(flag: true);
      expect((await onAgain.read(ref('id2')))?.title, 'Title 2');
    });

    test('flag off with an unsupported database: fails closed, no journal '
        'fallback', () async {
      plantDatabase(version: 7);
      final s = select(flag: false);
      expect(s.backend, 'indexed');
      expect(await s.write(record(1)), StoreWriteResult.failed);
      expect(v3().existsSync(), isFalse);
      expectPlantedIntact(7);
    });

    test('a journal written next to the active database (an older app that '
        'cannot read it) is kept aside, never deleted', () async {
      expect(await journal().write(record(1)), StoreWriteResult.applied);
      final on = select(flag: true);
      expect((await on.read(ref('id1')))?.title, 'Title 1');
      // The older app: no SQLite, so a fresh journal with its own write.
      expect(await journal().write(record(9)), StoreWriteResult.applied);
      final orphanSource = v3().readAsStringSync();

      final again = select(flag: true);
      expect((await again.read(ref('id1')))?.title, 'Title 1');
      expect(v3().existsSync(), isFalse);
      final kept = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('.v3.json.orphan-'))
          .where((f) => !f.path.contains('.log.orphan-'))
          .toList();
      expect(kept, hasLength(1));
      expect(kept.single.readAsStringSync(), orphanSource);
      // No handle left open on the journal files: on Windows an open one
      // blocks their rename (a generator stopped early leaked the log's).
      if (Platform.isLinux) {
        String target(FileSystemEntity fd) {
          try {
            return Link(fd.path).targetSync();
          } catch (_) {
            return '';
          }
        }

        final open = Directory('/proc/self/fd')
            .listSync()
            .map(target)
            .where((t) => t.contains('.article-archive.v3.json'));
        expect(open, isEmpty);
      }
    });

    test('a recorded permanent migration failure keeps the journal '
        'authoritative on later launches', () async {
      // A log without a snapshot: damage, never migrated.
      v3log().writeAsStringSync('frames without their snapshot');
      final first = select(flag: true);
      expect(first.backend, 'indexed');
      expect(await first.write(record(1)), StoreWriteResult.failed);
      expect(await first.availability(), ArchiveAvailability.unavailable);
      expect(db().existsSync(), isFalse);
      expect(File('${db().path}.migration-failed').existsSync(), isTrue);
      expect(v3log().readAsStringSync(), 'frames without their snapshot');

      final later = select(flag: true);
      expect(later.backend, 'journal');
    });
  });

  group('factory reset under every backend state', () {
    Future<void> expectFreshAfterReset(ArticleRecordStore s) async {
      expect(await s.wipeAll(), isTrue);
      final fresh = select(flag: false);
      expect(fresh.backend, 'indexed');
      expect(await fresh.listRecords(), isEmpty);
      expect(await fresh.write(record(5)), StoreWriteResult.applied);
      for (final f in dir.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        expect(name.contains('.orphan-'), isFalse, reason: name);
        expect(name.contains('.migrating'), isFalse, reason: name);
        expect(name.contains('.migration-failed'), isFalse, reason: name);
      }
    }

    test('active database', () async {
      expect(await journal().write(record(1)), StoreWriteResult.applied);
      final s = select(flag: true);
      expect((await s.read(ref('id1'))), isNotNull);
      await expectFreshAfterReset(s);
      expect(await select(flag: true).read(ref('id1')), isNull);
    });

    test('unsupported database', () async {
      plantDatabase(version: 3);
      final s = select(flag: false);
      expect(await s.write(record(1)), StoreWriteResult.failed);
      await expectFreshAfterReset(s);
    });

    test('corrupt database with a WAL beside it', () async {
      db().writeAsStringSync('garbage' * 1000);
      File('${db().path}-wal').writeAsStringSync('stale frames' * 100);
      final s = select(flag: false);
      await expectFreshAfterReset(s);
      final wal = File('${db().path}-wal');
      if (wal.existsSync()) {
        expect(latin1.decode(wal.readAsBytesSync()), isNot(contains('stale')));
      }
    });

    test('flag off after activation, an orphaned journal beside it', () async {
      expect(await journal().write(record(1)), StoreWriteResult.applied);
      expect(await select(flag: true).read(ref('id1')), isNotNull);
      expect(await journal().write(record(9)), StoreWriteResult.applied);
      final s = select(flag: false);
      expect(await s.read(ref('id1')), isNotNull);
      await expectFreshAfterReset(s);
    });

    test('a failed migration (journal-backed build) also drops what the '
        'indexed build left', () async {
      v3log().writeAsStringSync('frames without their snapshot');
      expect(
        await select(flag: true).write(record(1)),
        StoreWriteResult.failed,
      );
      File('${db().path}.migrating').writeAsStringSync('half a copy');
      final s = select(flag: true);
      expect(s.backend, 'journal');
      expect(await s.wipeAll(), isTrue);
      expect(File('${db().path}.migrating').existsSync(), isFalse);
      expect(File('${db().path}.migration-failed').existsSync(), isFalse);
    });
  });
}
