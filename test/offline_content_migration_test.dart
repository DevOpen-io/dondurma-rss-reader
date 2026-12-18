import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_media_store.dart';
import 'package:ice_cream_rss_reader/services/article_preparation_service.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/full_text_extraction_service.dart';
import 'package:ice_cream_rss_reader/services/indexed_archive.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

/// Journal → SQLite with what the record tests leave out: full text the
/// preparation pass extracted and the offline images it downloaded into
/// the permanent media pool. The migration moves records only; the files
/// stay where they are, so the risk is a manifest that comes out of the
/// migration different and a cleanup pass that then deletes them.
void main() {
  late Directory dir;
  String base() => '${dir.path}/feeds.hive';
  File v3() => File('${base()}.article-archive.v3.json');
  File db() => File('${base()}.article-archive.db');
  Directory mediaDir() => Directory('${dir.path}/offline_media');
  const feed = 'https://offline.test/feed.xml';
  ArticleRef ref(String id) => ArticleRef(feed, id);

  ArticleRecordStore journal() => ArticleRecordStore(
    KernelLockedArchivePersistence(stateFile: v3()),
    previous: FileObservedArticlePersistence(
      stateFile: File('${base()}.article-archive.v2.json'),
    ),
  );

  ArticleRecordStore indexed() => ArticleRecordStore.migratingTo(
    IndexedArchive(path: db().path),
    journal: journal(),
    journalBase: v3().path,
  );

  List<int> imageBytes(String url) => [
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, // PNG signature
    ...utf8.encode(url * 40),
  ];

  // Durable: bookmarked, full text and images. Temporary: offline cache
  // members. One image is shared by both kinds.
  const bookmarked = ['b0', 'b1', 'b2'];
  const temporary = ['t0', 't1'];
  const shared = 'https://img.offline.test/shared.png';
  String image(String id) => 'https://img.offline.test/$id.png';
  String inline(String id) => 'https://img.offline.test/$id-inline.png';

  FeedItem item(String id) => FeedItem(
    id: id,
    siteName: 'Offline',
    title: 'Makale $id — çevrimdışı',
    description: 'özet $id',
    link: 'https://offline.test/article/$id',
    imageUrl: image(id),
    content: '<p>RSS özeti $id</p><img src="$shared">',
    feedUrl: feed,
  );

  String fullText(String id) =>
      '<article><h1>Tam metin $id</h1>'
      '<p>${'Çevrimdışı okunacak paragraf $id. ' * 30}</p>'
      '<img src="${inline(id)}"></article>';

  ArticlePreparationService preparation(
    ArticleRecordStore store, {
    required bool online,
  }) => ArticlePreparationService(
    recordStore: store,
    mediaStore: ArticleMediaStore(root: mediaDir()),
    client: http_testing.MockClient((request) async {
      if (!online) {
        throw const SocketException('offline');
      }
      return http.Response.bytes(imageBytes(request.url.toString()), 200);
    }),
    extractFullText: (url) async {
      if (!online) return const FullTextResult.failed();
      return FullTextResult.extracted(
        fullText(Uri.parse(url).pathSegments.last),
      );
    },
    minHostGap: Duration.zero,
  );

  /// Every pool file by name, with its full content.
  Map<String, String> poolFiles() => {
    for (final f in mediaDir().listSync().whereType<File>())
      f.uri.pathSegments.last: base64Encode(f.readAsBytesSync()),
  };

  /// Body, its state and the media manifest of every live record, plus
  /// every pool file's content: what the reader shows offline.
  Future<Map<String, Object?>> offlineView(ArticleRecordStore store) async {
    final gc = await store.listRecordsForGc();
    expect(gc.clean, isTrue);
    final records = <String, Object?>{};
    for (final listed in gc.records) {
      final r = (await store.read(ArticleRef(listed.feedUrl, listed.id)))!;
      records[listed.id] = {
        'owners': (r.owners.toList()..sort()),
        'tombstoned': r.tombstoned,
        'body': r.body,
        'bodyState': r.bodyState.name,
        'media': {
          for (final e in r.media.entries)
            e.key: [e.value.file, e.value.byteSize, e.value.state.name],
        },
      };
    }
    return {'records': records, 'files': poolFiles()};
  }

  /// Every file older than the cleanup grace period, so the sweep below
  /// decides on references alone.
  void ageAllFiles() {
    final old = DateTime.now().subtract(const Duration(hours: 1));
    for (final f in mediaDir().listSync().whereType<File>()) {
      f.setLastModifiedSync(old);
    }
  }

  /// What the article screen needs offline: the full text and every image
  /// readable from the pool, size checked.
  Future<void> expectReadableOffline(ArticleRecordStore store) async {
    final media = ArticleMediaStore(root: mediaDir());
    for (final id in [...bookmarked, ...temporary]) {
      final r = (await store.read(ref(id)))!;
      expect(r.bodyState, MediaState.ready, reason: id);
      expect(r.body, contains('Tam metin $id'), reason: id);
      expect(r.media, isNotEmpty, reason: id);
      for (final entry in r.media.entries) {
        expect(entry.value.state, MediaState.ready, reason: entry.key);
        expect(await media.verify(entry.value), isTrue, reason: entry.key);
        expect(await media.read(entry.value), imageBytes(entry.key));
      }
    }
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('offline_content_migration_');
    mediaDir().createSync();
    FullTextExtractionService.debugClearSession();
  });
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test(
    'full text and offline images survive Journal → SQLite, an offline '
    'start and a restart; temporary media still goes, durable stays',
    () async {
      // 1. Journal build: register and prepare while online.
      final j = journal();
      final prep = preparation(j, online: true);
      for (final id in bookmarked) {
        await prep.registerArticle(item(id), const {'bookmark'});
      }
      for (final id in temporary) {
        await prep.registerArticle(item(id), const {'tempCache'});
      }
      await prep.preparePending(unmetered: true);
      prep.dispose();
      await expectReadableOffline(j);
      final before = await offlineView(j);
      // 5 thumbnails + 5 inline images + the shared one.
      expect(poolFiles(), hasLength(11));
      expect(db().existsSync(), isFalse);

      // 2. SQLite build, offline from the first start: the migration runs,
      //    then a preparation pass and a cleanup sweep with no network.
      ageAllFiles();
      final s = indexed();
      expect(await offlineView(s), before);
      expect(db().existsSync(), isTrue);
      expect(v3().existsSync(), isFalse);
      final offline = preparation(s, online: false);
      await offline.preparePending(unmetered: true);
      final swept = await offline.sweepCleanup(
        isBookmarked: (r) => bookmarked.contains(r.id),
      );
      offline.dispose();
      expect(swept.failed, isFalse);
      expect(swept.deletedFiles, 0);
      expect(await offlineView(s), before);
      await expectReadableOffline(s);

      // 3. Restart: a new store over the same database.
      final restarted = indexed();
      expect(await offlineView(restarted), before);
      await expectReadableOffline(restarted);

      // 4. The temporary members leave the offline cache: their own images
      //    go, the shared image and every bookmarked file stay.
      for (final id in temporary) {
        await restarted.mutate(ref(id), (c) => c!.copyWith(owners: const {}));
      }
      ageAllFiles();
      final cleanup = preparation(restarted, online: false);
      final result = await cleanup.sweepCleanup(
        isBookmarked: (r) => bookmarked.contains(r.id),
      );
      cleanup.dispose();
      expect(result.failed, isFalse);
      final gone = {
        for (final id in temporary) ...[
          ArticleMediaStore.fileNameFor(image(id)),
          ArticleMediaStore.fileNameFor(inline(id)),
        ],
      };
      expect(result.deletedFiles, gone.length);
      expect(
        poolFiles().keys.toSet(),
        (before['files']! as Map<String, String>).keys.toSet().difference(gone),
      );
      expect(poolFiles(), contains(ArticleMediaStore.fileNameFor(shared)));
      for (final id in temporary) {
        expect((await restarted.read(ref(id)))?.tombstoned ?? true, isTrue);
      }
      final after = indexed();
      for (final id in bookmarked) {
        expect(
          (await offlineView(after))['records']! as Map,
          containsPair(id, (before['records']! as Map)[id]),
        );
      }
      final media = ArticleMediaStore(root: mediaDir());
      for (final id in bookmarked) {
        for (final entry in (await after.read(ref(id)))!.media.values) {
          expect(await media.verify(entry), isTrue);
        }
      }
    },
  );
}
