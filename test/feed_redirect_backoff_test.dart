import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ice_cream_rss_reader/models/feed_subscription.dart';
import 'package:ice_cream_rss_reader/services/feed_backoff.dart';
import 'package:ice_cream_rss_reader/services/feed_refresh.dart';
import 'package:ice_cream_rss_reader/services/feed_service.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';
import 'package:ice_cream_rss_reader/services/observed_article_store.dart';

/// Host cooldowns must land on the host that actually answers. A feed
/// fetched through a learned redirect (`feedRedirects`) talks to the
/// redirect target, so its 429 cools that target, and a cooled target
/// holds the feed back — whether or not `hostKey` merges the two hosts.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('feed-redirect-backoff-');
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  FeedSubscription sub(String url) =>
      FeedSubscription(url: url, name: url, category: 'News');

  FeedRefresher refresher(List<String> requests, FeedBackoff backoff) =>
      FeedRefresher(
        feedService: FeedService(
          client: MockClient((request) async {
            requests.add(request.url.toString());
            final hop = switch (request.url.toString()) {
              'https://www.c.test/feed' => 'https://c.test/feed',
              'https://www.d.test/feed' => 'https://d.test/a',
              'https://d.test/a' => 'https://d.test/feed',
              _ => null,
            };
            if (hop != null) {
              return http.Response(
                '',
                301,
                headers: {'location': hop},
                isRedirect: true,
              );
            }
            return http.Response('', 429);
          }),
        ),
        observedArticleStore: ObservedArticleStore(
          FileObservedArticlePersistence(
            stateFile: File('${root.path}/observed.json'),
          ),
        ),
        backoff: backoff,
        hostGap: Duration.zero,
      );

  Future<void> refresh(
    FeedRefresher r,
    FeedSubscription s, {
    Map<String, String> redirects = const {},
  }) => r.refresh(
    subscriptions: [s],
    existingItems: const [],
    validators: const {},
    bookmarkedItems: const [],
    redirects: redirects,
  );

  test(
    'a 429 at a learned http→https redirect target cools that host',
    () async {
      final requests = <String>[];
      final backoff = FeedBackoff();
      await refresh(
        refresher(requests, backoff),
        sub('http://a.test/feed'),
        redirects: {'http://a.test/feed': 'https://a.test/feed'},
      );
      expect(requests, ['https://a.test/feed']);
      final now = DateTime.now();
      // The https origin answered the 429 — its siblings must stop too.
      expect(backoff.isBackedOff('https://a.test/other', now), isTrue);
      expect(backoff.isBackedOff('http://a.test/feed', now), isTrue);
    },
  );

  test('a 429 at a cross-host redirect target cools the target', () async {
    final requests = <String>[];
    final backoff = FeedBackoff();
    await refresh(
      refresher(requests, backoff),
      sub('https://a.test/feed'),
      redirects: {'https://a.test/feed': 'https://b.test/feed'},
    );
    expect(requests, ['https://b.test/feed']);
    expect(backoff.isBackedOff('https://b.test/other', DateTime.now()), isTrue);
  });

  test('a cooled redirect target holds the feed back', () async {
    final requests = <String>[];
    final backoff = FeedBackoff()
      ..recordFailure(
        'https://b.test/article',
        FeedFetchException(
          FeedFetchErrorKind.httpStatus,
          'status 429',
          statusCode: 429,
        ),
        DateTime.now(),
      );
    await refresh(
      refresher(requests, backoff),
      sub('https://a.test/feed'),
      redirects: {'https://a.test/feed': 'https://b.test/feed'},
    );
    expect(requests, isEmpty, reason: 'b.test is inside its cooldown');
  });

  test('a www→apex redirect hop shares the subscription host bucket', () async {
    // Not yet learned: the 429 comes from the hop target inside one
    // fetch, so it is recorded against the subscription URL — the www
    // merge is what makes that land on the answering host.
    final requests = <String>[];
    final backoff = FeedBackoff();
    await refresh(refresher(requests, backoff), sub('https://www.c.test/feed'));
    expect(requests, ['https://www.c.test/feed', 'https://c.test/feed']);
    expect(backoff.isBackedOff('https://c.test/other', DateTime.now()), isTrue);
  });

  test('a www→apex redirect chain cools the answering host', () async {
    final requests = <String>[];
    final backoff = FeedBackoff();
    await refresh(refresher(requests, backoff), sub('https://www.d.test/feed'));
    expect(requests, [
      'https://www.d.test/feed',
      'https://d.test/a',
      'https://d.test/feed',
    ]);
    expect(backoff.isBackedOff('https://d.test/other', DateTime.now()), isTrue);
  });
}
