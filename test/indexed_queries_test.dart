import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

/// Phase 5 F: the targeted queries return the same records on both
/// archives; the indexed one filters in its worker.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('indexed_queries_'));
  tearDown(() => dir.deleteSync(recursive: true));

  MediaEntry media(String url, MediaState state) => MediaEntry(
    file: 'f-${url.hashCode}',
    byteSize: 1,
    state: state,
  );

  /// Every combination the pending-work filter distinguishes.
  List<ArticleRecord> records() {
    final out = <ArticleRecord>[];
    var i = 0;
    for (final tombstoned in [false, true]) {
      for (final owners in [<String>{}, {'bookmark'}, {'tempCache'}]) {
        for (final body in MediaState.values) {
          for (final link in ['', 'https://q.test/a$i']) {
            for (final pieces in [
              <MediaState>[],
              [MediaState.ready],
              [MediaState.gone],
              [MediaState.ready, MediaState.failed],
              [MediaState.pending],
            ]) {
              i++;
              out.add(
                ArticleRecord(
                  id: 'r$i',
                  feedUrl: 'https://q.test/feed',
                  link: link,
                  title: i % 3 == 0 ? 'Shared title' : 'Title $i',
                  bodyState: body,
                  owners: owners,
                  tombstoned: tombstoned,
                  generation: 1,
                  media: {
                    for (final (k, s) in pieces.indexed)
                      'https://img.test/$i/$k': media(
                        'https://img.test/$i/$k',
                        s,
                      ),
                  },
                ),
              );
            }
          }
        }
      }
    }
    return out;
  }

  test('pending work and title queries agree across archives', () async {
    final journal = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: File('${dir.path}/j.json')),
    );
    final indexed = ArticleRecordStore.indexed(
      IndexedArchive(path: '${dir.path}/i.db'),
    );
    final all = records();
    for (final r in all) {
      expect(await journal.write(r), StoreWriteResult.applied);
      expect(await indexed.write(r), StoreWriteResult.applied);
    }
    Set<String> ids(List<ArticleRecord> list) => {for (final r in list) r.id};

    final pendingJ = ids(await journal.listRecordsWithPendingWork());
    final pendingI = ids(await indexed.listRecordsWithPendingWork());
    expect(pendingI, pendingJ);
    expect(pendingJ, isNotEmpty);
    expect(pendingJ.length, lessThan(all.length));

    final titledJ = ids(await journal.listRecordsTitled('Shared title'));
    final titledI = ids(await indexed.listRecordsTitled('Shared title'));
    expect(titledI, titledJ);
    expect(titledJ, isNotEmpty);
  });
}
