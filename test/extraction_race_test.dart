import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;

import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_media_store.dart';
import 'package:ice_cream_rss_reader/services/article_preparation_service.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/feed_backoff.dart';
import 'package:ice_cream_rss_reader/services/feed_service.dart';
import 'package:ice_cream_rss_reader/services/full_text_extraction_service.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';
import 'package:ice_cream_rss_reader/utils/host_pacer.dart';

/// Concurrent extractions of one URL must each get their own outcome.
///
/// The service used to answer "was this call deferred?" from a URL-keyed
/// marker shared by every caller, so a sibling call for the same URL could
/// flip another call's classification. These tests drive the real service
/// against a loopback server and order the calls with completers only.
void main() {
  late HttpServer server;
  late Directory tempDir;
  final handlers = <String, Future<void> Function(HttpRequest)>{};

  String url(String path) =>
      'http://${server.address.host}:${server.port}$path';

  FeedFetchException rateLimit() => FeedFetchException(
    FeedFetchErrorKind.httpStatus,
    'status 429',
    statusCode: 429,
  );

  setUpAll(() async {
    HttpOverrides.global = null;
    tempDir = Directory.systemTemp.createTempSync('extraction_race_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final handler = handlers[request.uri.path];
      if (handler != null) {
        await handler(request);
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
  });

  tearDownAll(() async {
    await server.close(force: true);
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    handlers.clear();
    FullTextExtractionService.debugClearSession();
    FullTextExtractionService.instance.backoff = null;
    FullTextExtractionService.instance.pacer = HostPacer(minGap: Duration.zero);
  });

  tearDown(() {
    FullTextExtractionService.instance.backoff = null;
    FullTextExtractionService.instance.pacer = HostPacer(
      minGap: const Duration(seconds: 1),
    );
  });

  /// A page handler that signals when its request arrived and answers
  /// [status] only once [release] completes.
  ({Completer<void> arrived, Completer<void> release}) heldPage(
    String path,
    int status,
  ) {
    final arrived = Completer<void>();
    final release = Completer<void>();
    handlers[path] = (request) async {
      arrived.complete();
      await release.future;
      request.response.statusCode = status;
    };
    return (arrived: arrived, release: release);
  }

  test('a fetched 429 is counted as an attempt even when a sibling call '
      'for the same URL was deferred meanwhile', () async {
    final backoff = FeedBackoff();
    FullTextExtractionService.instance.backoff = backoff;
    final link = url('/article');
    final page = heldPage('/article', HttpStatus.tooManyRequests);

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final store = ArticleRecordStore(
      FileObservedArticlePersistence(
        stateFile: File('${tempDir.path}/state_$stamp.json'),
      ),
    );
    final prep = ArticlePreparationService(
      recordStore: store,
      mediaStore: ArticleMediaStore(root: Directory('${tempDir.path}/m$stamp')),
      client: http_testing.MockClient((_) async => http.Response('', 404)),
      minHostGap: Duration.zero,
      backoff: backoff,
    );
    addTearDown(prep.dispose);
    final item = FeedItem(
      id: 'a1',
      siteName: 'S',
      title: 'T',
      description: 'd',
      link: link,
      content: '<p>rss body</p>',
      feedUrl: 'https://feed.example/rss',
    );
    await prep.registerArticle(item, const {'bookmark'});

    // Pass A fires the real request and waits for the page.
    final pass = prep.preparePending(unmetered: true);
    await page.arrived.future;

    // A sibling feed on the page's host is rate limited meanwhile; a
    // second extraction of the same URL (another reader of the article)
    // is skipped by that cooldown without any request.
    backoff.recordFailure(link, rateLimit(), DateTime.now());
    expect(
      await FullTextExtractionService.instance.extractFullText(link),
      isNull,
    );

    // The page now answers 429 to pass A's own request.
    page.release.complete();
    await pass;

    final record = (await store.read(ArticleRef(item.feedUrl, item.id)))!;
    expect(record.bodyState, MediaState.failed);
    expect(record.attempts, 1);
    expect(record.nextRetryAt, isNotNull);
  });

  test(
    'ten concurrent calls for one URL each keep their own outcome',
    () async {
      final backoff = FeedBackoff();
      final service = FullTextExtractionService.instance..backoff = backoff;
      final link = url('/story');
      final arrived = Completer<void>();
      final release = Completer<void>();
      handlers['/story'] = (request) async {
        if (!arrived.isCompleted) arrived.complete();
        await release.future;
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<html><body><article><p>${'Readable story text. ' * 60}</p>'
          '</article></body></html>',
        );
      };

      final first = service.extract(link);
      await arrived.future;
      backoff.recordFailure(link, rateLimit(), DateTime.now());
      final siblings = await Future.wait([
        for (var i = 0; i < 9; i++) service.extract(link),
      ]);
      release.complete();
      final own = await first;

      expect(own.status, FullTextStatus.extracted);
      expect(own.html, contains('Readable story text.'));
      expect(
        siblings.map((r) => r.status),
        everyElement(FullTextStatus.deferred),
      );
      expect(siblings.map((r) => r.html), everyElement(isNull));
    },
  );

  test('a deferred call stays deferred when a forced retry of the same URL '
      'fails afterwards', () async {
    final backoff = FeedBackoff();
    final service = FullTextExtractionService.instance..backoff = backoff;
    final link = url('/flaky');
    handlers['/flaky'] = (request) async {
      request.response.statusCode = HttpStatus.internalServerError;
    };

    backoff.recordFailure(link, rateLimit(), DateTime.now());
    final skipped = await service.extract(link);
    // A user tap bypasses the locally estimated host cooldown.
    final forced = await service.extract(link, forceRefresh: true);

    expect(skipped.status, FullTextStatus.deferred);
    expect(forced.status, FullTextStatus.failed);
    expect(forced.httpStatus, HttpStatus.internalServerError);
  });
}
