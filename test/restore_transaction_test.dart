import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ice_cream_rss_reader/models/feed_item.dart';
import 'package:ice_cream_rss_reader/models/feed_subscription.dart';
import 'package:ice_cream_rss_reader/providers/bookmark_provider.dart';
import 'package:ice_cream_rss_reader/providers/feed_provider.dart';
import 'package:ice_cream_rss_reader/providers/settings_provider.dart';
import 'package:ice_cream_rss_reader/providers/subscription_provider.dart';
import 'package:ice_cream_rss_reader/services/app_backup.dart';
import 'package:ice_cream_rss_reader/services/article_media_store.dart';
import 'package:ice_cream_rss_reader/services/article_preparation_service.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/full_text_extraction_service.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';
import 'package:ice_cream_rss_reader/services/restore_coordinator.dart';
import 'package:ice_cream_rss_reader/services/restore_journal.dart';

FeedItem _article(String id, String feedUrl) => FeedItem(
  id: id,
  siteName: 'Site',
  title: 'Title $id',
  description: 'Summary $id',
  content: '<p>Body $id</p>',
  link: 'https://site.test/$id',
  feedUrl: feedUrl,
  category: 'Tech',
  pubDate: DateTime.utc(2026, 10, 20),
);

/// A backup touching every restore step.
String _backup() => jsonEncode({
  'format': AppBackup.format,
  'version': AppBackup.version,
  'settings': {'fontSize': 'xl', 'autoFullText': true},
  'customCategories': ['Science'],
  'categoryIcons': {'Science': 'science'},
  'categoryOrder': ['Science', 'Tech'],
  'subscriptions': [
    FeedSubscription(
      url: 'https://b.test/feed',
      name: 'B',
      category: 'Science',
    ).toJson(),
  ],
  'bookmarks': [
    {
      ..._article('g1', 'https://b.test/feed').toJson(),
      'tags': ['later'],
    },
    _article('g1', 'https://c.test/feed').toJson(),
  ],
  'readItems': [
    ['https://b.test/feed', 'r1'],
  ],
});

typedef _Snapshot = ({
  Map<dynamic, dynamic> settings,
  Map<dynamic, dynamic> bookmarks,
  Map<String, Object?> feeds,
});

_Snapshot _snapshot() => (
  settings: Map.of(Hive.box('settings').toMap()),
  bookmarks: Map.of(Hive.box('bookmarks').toMap()),
  feeds: {
    for (final k in RestoreJournal.feedsKeys) k: Hive.box('feeds').get(k),
  },
);

void _expectSame(_Snapshot actual, _Snapshot expected) {
  expect(jsonEncode(actual.settings), jsonEncode(expected.settings));
  expect(jsonEncode(actual.bookmarks), jsonEncode(expected.bookmarks));
  expect(jsonEncode(actual.feeds), jsonEncode(expected.feeds));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  Future<void> openBoxes() async {
    Hive.init(root.path);
    for (final name in ['feeds', 'settings', 'bookmarks']) {
      await Hive.openBox(name);
    }
  }

  setUp(() async {
    for (final channel in const [
      MethodChannel('dev.fluttercommunity.plus/connectivity'),
      MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      MethodChannel('home_widget'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
    }
    root = await Directory.systemTemp.createTemp('restore-tx-');
    await openBoxes();
    debugRestoreStepHook = null;
    debugSimulateCrashOnRestoreFailure = false;
  });

  tearDown(() async {
    debugRestoreStepHook = null;
    debugSimulateCrashOnRestoreFailure = false;
    await Hive.close();
    // A lock taken by work still finishing after stop() (seen on CI: the
    // records' `.lock.guard`) can reappear while the directory is being
    // deleted. Cleanup only: retried a bounded number of times.
    for (var attempt = 1; ; attempt++) {
      try {
        await root.delete(recursive: true);
        break;
      } on FileSystemException {
        if (attempt == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  });

  /// Existing user data the restore must never damage.
  Future<void> seedUserData() async {
    final feeds = Hive.box('feeds');
    await feeds.put(
      'subscriptions',
      jsonEncode([
        FeedSubscription(
          url: 'https://a.test/feed',
          name: 'A',
          category: 'Tech',
        ).toJson(),
      ]),
    );
    await feeds.put('custom_categories', jsonEncode(['Tech']));
    // ReadState's stored shape (read_state.dart toStored).
    await feeds.put('readItemRefs', {
      'version': 1,
      'refs': [
        jsonEncode(['https://a.test/feed', 'old-read']),
      ],
      'pendingLegacy': <String>[],
    });
    // The icon the provider would otherwise assign (and write) at startup.
    await feeds.put('category_icons', jsonEncode({'Tech': '61585'}));
    await Hive.box('bookmarks').put(
      'bookmarkedItemsJson',
      jsonEncode([_article('mine', 'https://a.test/feed').toJson()]),
    );
    await Hive.box('bookmarks').put('bookmarkedItemIds', ['mine']);
    await Hive.box('settings').put('fontSize', 'small');
  }

  ArticleRecordStore records() => ArticleRecordStore(
    FileObservedArticlePersistence(stateFile: File('${root.path}/arc.json')),
  );

  Future<
    ({
      SettingsProvider settings,
      SubscriptionProvider subs,
      BookmarkProvider bookmarks,
      FeedProvider feed,
      ArticlePreparationService prep,
    })
  >
  start() async {
    final prep = ArticlePreparationService(
      recordStore: records(),
      mediaStore: ArticleMediaStore(root: Directory('${root.path}/media')),
      client: MockClient((_) async => http.Response('', 404)),
      extractFullText: (_) async => const FullTextResult.failed(),
      minHostGap: Duration.zero,
    );
    final settings = SettingsProvider();
    final feed = FeedProvider(feedService: null, preparation: prep);
    await feed.refreshAll(); // startup load only (no subscriptions wired)
    return (
      settings: settings,
      subs: SubscriptionProvider(),
      bookmarks: BookmarkProvider(
        preparation: prep,
        fullTextFor: (_) => settings.autoFullText,
      ),
      feed: feed,
      prep: prep,
    );
  }

  Future<void> stop(dynamic app) async {
    app.feed.dispose();
    app.bookmarks.dispose();
    await app.feed.idle;
    // Registrations still queued would write into the directory the
    // teardown deletes.
    await app.prep.idle;
  }

  Future<RestoreSummary> restore(dynamic app) => restoreAppBackup(
    _backup(),
    settings: app.settings,
    subscriptions: app.subs,
    bookmarks: app.bookmarks,
    feed: app.feed,
  );

  for (final step in RestoreStep.values) {
    test(
      'a failure at ${step.name} rolls every box and provider back',
      () async {
        await seedUserData();
        final app = await start();
        final before = _snapshot();
        final subsBefore = app.subs.subscriptions.length;
        debugRestoreStepHook = (s) async {
          if (s == step) throw StateError('injected at ${s.name}');
        };

        await expectLater(restore(app), throwsA(isA<StateError>()));

        _expectSame(_snapshot(), before);
        expect(RestoreJournal.pending, isFalse);
        expect(app.subs.subscriptions, hasLength(subsBefore));
        expect(app.settings.fontSize, 'small');
        expect(app.bookmarks.bookmarkedItems.map((b) => b.id), ['mine']);
        expect(app.feed.isRead(_article('r1', 'https://b.test/feed')), isFalse);
        expect(
          app.feed.isRead(_article('old-read', 'https://a.test/feed')),
          isTrue,
        );
        // No durable record outlives the rollback.
        await Future<void>.delayed(Duration.zero);
        expect(
          (await records().listRecords()).where((r) => r.id == 'g1'),
          isEmpty,
        );
        await stop(app);
      },
    );
  }

  for (final step in RestoreStep.values) {
    test(
      'process death at ${step.name} is rolled back at the next start',
      () async {
        await seedUserData();
        final app = await start();
        final before = _snapshot();
        debugSimulateCrashOnRestoreFailure = true;
        debugRestoreStepHook = (s) async {
          if (s == step) throw StateError('killed at ${s.name}');
        };
        await expectLater(restore(app), throwsA(isA<StateError>()));
        expect(RestoreJournal.pending, isTrue);
        await stop(app);

        // Restart: boxes reopen from disk, the entry point recovers.
        await Hive.close();
        await openBoxes();
        expect(RestoreJournal.pending, isTrue);
        expect(await RestoreJournal.recover(), RestoreRecovery.completed);
        _expectSame(_snapshot(), before);
        // Recovery is idempotent.
        expect(await RestoreJournal.recover(), RestoreRecovery.none);
        _expectSame(_snapshot(), before);
      },
    );
  }

  test('a completed restore commits, keeps existing data and registers the '
      'restored bookmarks under the restored full-text setting', () async {
    await seedUserData();
    final app = await start();

    final summary = await restore(app);

    expect(summary, (feeds: 1, bookmarks: 2));
    expect(RestoreJournal.pending, isFalse);
    expect(app.settings.fontSize, 'xl');
    expect(
      app.subs.subscriptions.map((s) => s.url),
      containsAll(['https://a.test/feed', 'https://b.test/feed']),
    );
    expect(
      app.bookmarks.bookmarkedItems.map((b) => (b.feedUrl, b.id)),
      containsAll([
        ('https://a.test/feed', 'mine'),
        ('https://b.test/feed', 'g1'),
        ('https://c.test/feed', 'g1'),
      ]),
    );
    expect(
      app.feed.isRead(_article('old-read', 'https://a.test/feed')),
      isTrue,
    );
    expect(app.feed.isRead(_article('r1', 'https://b.test/feed')), isTrue);
    for (var i = 0; i < 200; i++) {
      if ((await records().listRecords()).where((r) => r.id == 'g1').length >=
          2) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final saved = await records().listRecords();
    // The existing bookmark registers at startup too; the restored pair is
    // there under its own sources.
    expect(
      saved.map((r) => (r.feedUrl, r.id)),
      containsAll([
        ('https://b.test/feed', 'g1'),
        ('https://c.test/feed', 'g1'),
      ]),
    );
    expect(
      saved
          .where((r) => r.id == 'g1')
          .every((r) => r.bodyState != MediaState.ready),
      isTrue,
      reason: 'autoFullText from the backup applies',
    );

    // Importing the same backup again changes nothing.
    final before = _snapshot();
    expect(await restore(app), (feeds: 0, bookmarks: 0));
    _expectSame((
      settings: before.settings,
      bookmarks: before.bookmarks,
      feeds: before.feeds,
    ), _snapshot());
    await stop(app);
  });

  test(
    'a version 1 backup from before tags and saved searches restores',
    () async {
      final app = await start();
      // The shape 1.6.x exported: no tags, no saved searches, no icons.
      const legacy =
          '{"format":"dondurma-backup","version":1,'
          '"settings":{"fontSize":"large","notificationsEnabled":false},'
          '"subscriptions":[{"url":"https://old.test/feed","name":"Old",'
          '"category":"News"}],'
          '"bookmarks":[],"readItems":[["https://old.test/feed","x"]]}';
      final summary = await restoreAppBackup(
        legacy,
        settings: app.settings,
        subscriptions: app.subs,
        bookmarks: app.bookmarks,
        feed: app.feed,
      );
      expect(summary.feeds, 1);
      expect(app.settings.fontSize, 'large');
      expect(app.feed.isRead(_article('x', 'https://old.test/feed')), isTrue);
      expect(RestoreJournal.pending, isFalse);
      await stop(app);
    },
  );

  test('an invalid document changes nothing and writes no journal', () async {
    await seedUserData();
    final app = await start();
    final before = _snapshot();
    await expectLater(
      restoreAppBackup(
        '{"format":"something-else"}',
        settings: app.settings,
        subscriptions: app.subs,
        bookmarks: app.bookmarks,
        feed: app.feed,
      ),
      throwsA(isA<BackupException>()),
    );
    expect(RestoreJournal.pending, isFalse);
    _expectSame(_snapshot(), before);
    await stop(app);
  });

  test('a restore refuses to start over an unresolved journal', () async {
    await seedUserData();
    await RestoreJournal.begin();
    final app = await start();
    await expectLater(restore(app), throwsA(isA<StateError>()));
    expect(app.settings.fontSize, 'small');
    await stop(app);
  });

  // Phase 4 B.2: an unreadable record used to be deleted ("dropped") and
  // the app started normally on possibly half-restored data. It is now kept,
  // reported, and set aside only by the user's explicit choice.
  test('an unreadable journal is kept, reported corrupted, never acted on; '
      'only an explicit choice sets it aside', () async {
    await seedUserData();
    final before = _snapshot();
    await Hive.box('feeds').put(RestoreJournal.key, 'garbage');
    final state = await RestoreJournal.recover();
    expect(state, RestoreRecovery.corrupted);
    expect(state.blocksStartup, isTrue);
    expect(RestoreJournal.pending, isTrue);
    expect(Hive.box('feeds').get(RestoreJournal.key), 'garbage');
    _expectSame(_snapshot(), before);
    // A rollback refuses it, untouched.
    await expectLater(
      RestoreJournal.rollback(),
      throwsA(isA<RestoreJournalUnreadable>()),
    );
    expect(Hive.box('feeds').get(RestoreJournal.key), 'garbage');

    await RestoreJournal.setAsideUnreadable();
    expect(RestoreJournal.pending, isFalse);
    final kept = Hive.box('feeds').keys
        .where((k) => '$k'.startsWith(RestoreJournal.quarantinePrefix))
        .toList();
    expect(kept, hasLength(1));
    expect(Hive.box('feeds').get(kept.single), 'garbage');
    _expectSame(_snapshot(), before);
    expect(await RestoreJournal.recover(), RestoreRecovery.none);
  });

  test(
    'a journal of another version is kept and reported unsupported',
    () async {
      await seedUserData();
      await Hive.box('feeds').put(RestoreJournal.key, {'v': 99, 'whatever': 1});
      expect(await RestoreJournal.recover(), RestoreRecovery.unsupported);
      expect(RestoreJournal.pending, isTrue);
      expect(RestoreRecovery.unsupported.blocksStartup, isTrue);
    },
  );

  test('a rollback that fails is reported failed, keeps the record, and a '
      'retry completes it', () async {
    await seedUserData();
    final before = _snapshot();
    await RestoreJournal.begin();
    await Hive.box('settings').put('fontSize', 'half-restored');
    debugRollbackHook = () async =>
        throw const FileSystemException('disk full (injected)');
    addTearDown(() => debugRollbackHook = null);
    final state = await RestoreJournal.recover();
    expect(state, RestoreRecovery.failed);
    expect(state.blocksStartup, isTrue);
    expect(RestoreJournal.pending, isTrue);
    debugRollbackHook = null;
    expect(await RestoreJournal.recover(), RestoreRecovery.completed);
    _expectSame(_snapshot(), before);
  });

  test('a restore whose rollback fails too is unresolved, not a plain '
      'failure', () async {
    await seedUserData();
    final app = await start();
    debugRestoreStepHook = (s) async {
      if (s == RestoreStep.settings) throw StateError('injected');
    };
    debugRollbackHook = () async =>
        throw const FileSystemException('disk full (injected)');
    addTearDown(() => debugRollbackHook = null);
    await expectLater(restore(app), throwsA(isA<RestoreUnresolved>()));
    expect(RestoreJournal.pending, isTrue);
    debugRollbackHook = null;
    expect(await RestoreJournal.recover(), RestoreRecovery.completed);
    await stop(app);
  });

  test('nothing incompatible runs during a restore (B.3)', () async {
    await seedUserData();
    final app = await start();
    Object? second;
    bool? reset;
    bool? cleared;
    var bookmarksDuring = 0;
    debugRestoreStepHook = (s) async {
      if (s != RestoreStep.bookmarks) return;
      expect(RestoreCoordinator.active, isTrue);
      try {
        await restore(app);
      } catch (e) {
        second = e;
      }
      reset = await app.feed.factoryReset();
      cleared = await app.feed.clearCache();
      app.bookmarks.toggleBookmark(_article('during', 'https://a.test/feed'));
      bookmarksDuring = app.bookmarks.bookmarkedItems.length;
      // A refresh request is a no-op, not a pass.
      await app.feed.refreshAll(userInitiated: true);
      expect(app.feed.isLoading, isFalse);
    };
    await restore(app);
    expect(second, isA<RestoreBusy>());
    expect(reset, isFalse);
    expect(cleared, isFalse);
    expect(bookmarksDuring, 1, reason: 'the toggle was refused');
    // The refused reset wiped nothing: the user's own data is all there.
    expect(
      app.bookmarks.bookmarkedItems.map((b) => b.id),
      containsAll(['mine', 'g1']),
    );
    expect(Hive.box('bookmarks').get('bookmarkedItemIds'), contains('mine'));
    expect(
      app.subs.subscriptions.map((s) => s.url),
      contains('https://a.test/feed'),
    );
    expect(RestoreCoordinator.active, isFalse);
    expect(RestoreJournal.pending, isFalse);
    await stop(app);
  });

  test('a real process killed mid-restore is rolled back at restart', () async {
    await seedUserData();
    final before = _snapshot();
    await Hive.close();
    // The child runs the restore on these boxes and SIGKILLs itself right
    // after the bookmarks were written.
    final child = await Process.run(
      'flutter',
      ['test', 'test/support/restore_kill_child.dart', '--reporter', 'silent'],
      environment: {'RESTORE_KILL_ROOT': root.path, 'RESTORE_KILL_AT': 'tags'},
    );
    expect(child.exitCode, isNot(0), reason: 'the child was killed');
    await openBoxes();
    expect(RestoreJournal.pending, isTrue);
    expect(
      Hive.box('bookmarks').get('bookmarkedItemIds'),
      isNot(before.bookmarks['bookmarkedItemIds']),
      reason: 'the kill landed after the bookmark write',
    );
    expect(await RestoreJournal.recover(), RestoreRecovery.completed);
    _expectSame(_snapshot(), before);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
