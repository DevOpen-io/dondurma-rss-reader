// Process-kill harness for the indexed-archive migration (Phase 4 G.3),
// driven by tool/crash/run_migration_kill_loop.sh. MIGRATE_MODE:
// - seed: a fresh v3 archive (snapshot + log) and its expected contents;
// - kill: start the migration and SIGKILL this process after
//   MIGRATE_KILL_MS milliseconds;
// - verify: open the store (finishing the migration) and compare with the
//   expected contents; prints `MIGRATE_VERIFY ok` or `MIGRATE_VERIFY FAIL`.
// Synthetic data only.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

const feed = 'https://kill.test/feed';

/// Key order does not matter: maps are compared with sorted keys.
Object? canonical(Object? v) => switch (v) {
  Map() => {
    for (final k in (v.keys.map((k) => '$k').toList()..sort()))
      k: canonical(v[k]),
  },
  List() => [for (final e in v) canonical(e)],
  _ => v,
};

Future<Map<String, Object?>> contents(ArticleRecordStore s) async {
  final gc = await s.listRecordsForGc();
  if (!gc.clean) return {'unclean': true};
  final records = <String, Object?>{};
  for (final r in gc.records) {
    final ref = ArticleRef(r.feedUrl, r.id);
    records[ref.key] = (await s.read(ref))!.toJson();
  }
  return {
    'records': records,
    'seen': {
      for (final e in (await s.allFirstSeen()).entries)
        e.key.key: e.value.toIso8601String(),
    },
    'epoch': await s.currentEpoch(),
  };
}

void main() {
  test('migration kill harness', () async {
    final dir = Platform.environment['MIGRATE_DIR']!;
    final mode = Platform.environment['MIGRATE_MODE']!;
    final v3 = File('$dir/feeds.hive.article-archive.v3.json');
    ArticleRecordStore journal({int? compactAfter}) => ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: v3),
      compactAfterLogBytes: compactAfter,
    );
    ArticleRecordStore indexed() => ArticleRecordStore.migratingTo(
      IndexedArchive(path: '$dir/feeds.hive.article-archive.db'),
      journal: journal(),
      journalBase: v3.path,
    );
    switch (mode) {
      case 'seed':
        final j = journal(compactAfter: 1 << 40);
        await j.mutateMany(
          [for (var i = 0; i < 2000; i++) ArticleRef(feed, 'id$i')],
          (ref, _) => ArticleRecord(
            id: ref.id,
            feedUrl: feed,
            title: 'T ${ref.id}',
            body: 'gövde ${ref.id} ${'x' * 3000}',
            owners: const {'bookmark'},
          ),
        );
        await journal(
          compactAfter: 0,
        ).recordFirstSeen(ArticleRef(feed, 'id1'), DateTime.utc(2026));
        for (var i = 0; i < 50; i++) {
          await j.mutate(
            ArticleRef(feed, 'id$i'),
            (c) => c!.copyWith(attempts: i % 4),
          );
        }
        File(
          '$dir/expected.json',
        ).writeAsStringSync(jsonEncode(canonical(await contents(journal()))));
      case 'kill':
        final ms = int.parse(Platform.environment['MIGRATE_KILL_MS']!);
        final store = indexed();
        store.listRecords().ignore();
        await Future<void>.delayed(Duration(milliseconds: ms));
        Process.killPid(pid, ProcessSignal.sigkill);
        await Future<void>.delayed(const Duration(seconds: 30));
      case 'verify':
        final expected = File('$dir/expected.json').readAsStringSync();
        final got = jsonEncode(canonical(await contents(indexed())));
        final left =
            v3.existsSync() ||
            File('${v3.path}.log').existsSync() ||
            File('$dir/feeds.hive.article-archive.db.migrating').existsSync();
        stdout.writeln(
          got == expected && !left
              ? 'MIGRATE_VERIFY ok'
              : 'MIGRATE_VERIFY FAIL same=${got == expected} leftovers=$left',
        );
    }
  }, timeout: Timeout.none);
}
