// Writer for the process-kill loop (tool/crash/run_kill_loop.sh): writes
// to the archive in CRASH_DIR forever and prints `ACK <id>` after each
// acknowledged write (single records, batches, body updates, compaction)
// to CRASH_ACKS with an unbuffered write: the line is in the kernel's page
// cache before the next write starts, so SIGKILL cannot lose it.
// It is killed with SIGKILL at a random moment. Synthetic data only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

const feed = 'https://crash.example/feed';

void main() {
  test('write until killed', () async {
    final dir = Platform.environment['CRASH_DIR']!;
    final start = int.parse(Platform.environment['CRASH_START'] ?? '0');
    final acks = File(
      Platform.environment['CRASH_ACKS']!,
    ).openSync(mode: FileMode.append);
    void ack(String ids) => acks.writeStringSync('ACK $ids\n');
    // CRASH_BACKEND=sqlite (Phase 5 L): the same writes on the indexed
    // archive, ordinary mutation paths (not the migration).
    final store = Platform.environment['CRASH_BACKEND'] == 'sqlite'
        ? ArticleRecordStore.indexed(
            IndexedArchive(path: '$dir/feeds.hive.article-archive.db'),
          )
        : ArticleRecordStore(
            KernelLockedArchivePersistence(
              stateFile: File('$dir/feeds.hive.article-archive.v3.json'),
            ),
            // Small threshold: compactions happen often, so kills land in
            // them.
            compactAfterLogBytes: 64 * 1024,
          );
    for (var i = start; ; i++) {
      final StoreWriteResult r;
      if (i % 5 == 0) {
        r = await store.mutateMany(
          [for (var k = 0; k < 4; k++) ArticleRef(feed, 'b$i-$k')],
          (ref, _) => ArticleRecord(
            id: ref.id,
            feedUrl: feed,
            body: 'batch body ${ref.id} ' * 40,
            owners: const {'bookmark'},
          ),
        );
        if (r == StoreWriteResult.applied) {
          stdout.writeln(
            'ACK ${[for (var k = 0; k < 4; k++) 'b$i-$k'].join(' ')}',
          );
        }
      } else {
        r = await store.write(
          ArticleRecord(
            id: 'r$i',
            feedUrl: feed,
            body: 'body $i ' * (20 + i % 200),
            owners: const {'tempCache'},
          ),
        );
        if (r == StoreWriteResult.applied) ack('r$i');
      }
    }
  }, timeout: Timeout.none);
}
