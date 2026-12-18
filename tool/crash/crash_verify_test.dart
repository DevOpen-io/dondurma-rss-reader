// Verifier for the process-kill loop: every id the killed writer printed as
// acknowledged must be readable, and the archive must open and accept a
// write. Prints `VERIFY ok <n>` or `VERIFY FAIL <reason>`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

void main() {
  test('verify after kill', () async {
    final dir = Platform.environment['CRASH_DIR']!;
    final acks = File(Platform.environment['CRASH_ACKS']!)
        .readAsLinesSync()
        .where((l) => l.startsWith('ACK '))
        .expand((l) => l.substring(4).trim().split(' '))
        .toSet();
    final store = Platform.environment['CRASH_BACKEND'] == 'sqlite'
        ? ArticleRecordStore.indexed(
            IndexedArchive(path: '$dir/feeds.hive.article-archive.db'),
          )
        : ArticleRecordStore(
            KernelLockedArchivePersistence(
              stateFile: File('$dir/feeds.hive.article-archive.v3.json'),
            ),
          );
    final gc = await store.listRecordsForGc();
    if (!gc.clean) {
      stdout.writeln('VERIFY FAIL archive failed closed');
      return;
    }
    final have = {for (final r in gc.records) r.id};
    final missing = acks.difference(have);
    if (missing.isNotEmpty) {
      stdout.writeln(
        'VERIFY FAIL missing ${missing.length}: ${missing.take(5)}',
      );
      return;
    }
    final w = await store.write(
      ArticleRecord(id: 'verify', feedUrl: 'https://crash.example/feed'),
    );
    if (w != StoreWriteResult.applied) {
      stdout.writeln('VERIFY FAIL write after recovery: $w');
      return;
    }
    await store.deleteRecord(
      ArticleRef('https://crash.example/feed', 'verify'),
    );
    stdout.writeln(
      'VERIFY ok ${acks.length} acknowledged, ${have.length} present',
    );
  }, timeout: Timeout.none);
}
