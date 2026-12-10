import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:ice_cream_rss_reader/services/app_lifecycle_gate.dart';
import 'package:ice_cream_rss_reader/services/app_reset_service.dart';
import 'package:ice_cream_rss_reader/services/article_media_store.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/lifecycle_coordinator.dart';

/// Gate initialization and reset failures on a real temporary file system:
/// a gate that cannot open must fail closed (never run ungated), and a reset
/// that cannot begin must delete nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('lifecycle-failure-');
    Hive.init(root.path);
    for (final name in ['feeds', 'settings', 'bookmarks']) {
      await Hive.openBox(name);
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => root.path,
        );
    LifecycleGate.current = null;
  });

  tearDown(() async {
    LifecycleGate.current = null;
    await Hive.close();
    if (!Platform.isWindows) {
      await Process.run('chmod', ['-R', 'u+rwx', root.path]);
    }
    await root.delete(recursive: true);
  });

  Directory lifecycleDir() => Directory('${root.path}/lifecycle');

  Future<LifecycleGate> openCoordinator() async {
    final coordinator = LifecycleCoordinator(directory: lifecycleDir());
    await coordinator.initialize();
    return coordinator;
  }

  Future<MediaEntry> seed() async {
    await Hive.box('bookmarks').put('bookmarkedItemIds', ['a']);
    await Hive.box('feeds').put('subscriptions', '[{"url":"u"}]');
    await Hive.box('settings').put('notificationsEnabled', false);
    await ArticleRecordStore.forBox(
      Hive.box('feeds'),
    ).write(ArticleRecord(id: 'a', feedUrl: 'f', owners: {'bookmark'}));
    return ArticleMediaStore().put('https://i.test/a.png', [1, 2, 3]);
  }

  Future<void> expectIntact(MediaEntry media) async {
    expect(Hive.box('bookmarks').get('bookmarkedItemIds'), ['a']);
    expect(Hive.box('feeds').get('subscriptions'), '[{"url":"u"}]');
    expect(Hive.box('settings').get('notificationsEnabled'), isFalse);
    expect(
      await ArticleRecordStore.forBox(Hive.box('feeds')).listRecords(),
      hasLength(1),
    );
    expect(await ArticleMediaStore().verify(media), isTrue);
  }

  Future<void> expectFailsClosed() async {
    expect(lifecycleProtectionUnavailable, isTrue);
    final gate = LifecycleGate.current!;
    await expectLater(gate.beginWork(), throwsA(isA<LifecycleUnavailable>()));
    // Every existing fail-closed handler treats it as a pending reset.
    await expectLater(gate.beginWork(), throwsA(isA<LifecycleResetPending>()));
    var published = false;
    final ticket = await MemoryLifecycleGate().beginWork();
    expect(
      await publishInEra(gate, ticket, () async => published = true),
      isFalse,
    );
    expect(published, isFalse);
  }

  test('an unreadable journal leaves the isolate gated closed, not ungated; '
      'a reset then deletes nothing', () async {
    final media = await seed();
    await lifecycleDir().create(recursive: true);
    // A journal another version (or a torn disk) left unreadable.
    final journal = File('${lifecycleDir().path}/lifecycle.json');
    await journal.writeAsString('{"version": "not-a-journal"', flush: true);

    await installAppLifecycleGate(open: openCoordinator);

    await expectFailsClosed();
    var discarded = false;
    final outcome = await AppResetService.start(
      LifecycleGate.current,
      AppResetService.appStages(feedStorage: AppResetService.wipeFeedStorage),
      onStarted: () => discarded = true,
    );
    expect(outcome, ResetOutcome.notStarted);
    expect(discarded, isFalse, reason: 'in-memory state stays loaded');
    await expectIntact(media);
    expect(
      await journal.readAsString(),
      '{"version": "not-a-journal"',
      reason: 'the journal is evidence, never rewritten blindly',
    );
  });

  test('a storage directory without permission fails closed', () async {
    if (Platform.isWindows) return; // POSIX permissions only
    final uid = (await Process.run('id', ['-u'])).stdout.toString().trim();
    if (uid == '0') return; // root ignores directory permissions
    final media = await seed();
    await lifecycleDir().create(recursive: true);
    await Process.run('chmod', ['000', lifecycleDir().path]);

    await installAppLifecycleGate(open: openCoordinator);

    await expectFailsClosed();
    expect(
      await AppResetService.start(
        LifecycleGate.current,
        AppResetService.appStages(feedStorage: AppResetService.wipeFeedStorage),
      ),
      ResetOutcome.notStarted,
    );
    await expectIntact(media);
  });

  test('the unavailable gate opens the real one on a later attempt and '
      'delegates from then on', () async {
    var now = DateTime.utc(2026, 1, 1);
    var attempts = 0;
    final gate = UnavailableLifecycleGate(
      () async {
        attempts++;
        if (attempts < 2) throw StateError('lock timeout');
        return openCoordinator();
      },
      StateError('initial'),
      retryAfter: const Duration(seconds: 30),
      now: () => now,
    );
    LifecycleGate.current = gate;

    // Before the retry window: no attempt, still closed.
    await expectLater(gate.beginWork(), throwsA(isA<LifecycleUnavailable>()));
    expect(attempts, 0);
    now = now.add(const Duration(seconds: 31));
    await expectLater(gate.beginWork(), throwsA(isA<LifecycleUnavailable>()));
    expect(attempts, 1);
    expect(gate.lastError, isA<StateError>());
    // Next window: the real gate opens; work proceeds through it.
    now = now.add(const Duration(seconds: 31));
    final ticket = await gate.beginWork();
    expect(attempts, 2);
    expect(gate.recovered, isTrue);
    expect(lifecycleProtectionUnavailable, isFalse);
    var published = false;
    expect(
      await publishInEra(gate, ticket, () async => published = true),
      isTrue,
    );
    expect(published, isTrue);
  });

  test('a stage failing after the start leaves the reset pending; the next '
      'start finishes it', () async {
    final media = await seed();
    final first = await openCoordinator();
    var discarded = false;
    final outcome = await AppResetService.start(first, [
      (AppResetService.bookmarks, () => Hive.box('bookmarks').clear()),
      (AppResetService.feeds, () async => throw StateError('disk error')),
    ], onStarted: () => discarded = true);
    expect(outcome, ResetOutcome.pending);
    expect(discarded, isTrue);
    await expectLater(first.beginWork(), throwsA(isA<LifecycleResetPending>()));

    // Restart: the entry point recovers before anything reads storage.
    await installAppLifecycleGate(open: openCoordinator);
    expect(lifecycleProtectionUnavailable, isFalse);
    await LifecycleGate.current!.beginWork();
    expect(Hive.box('bookmarks').isEmpty, isTrue);
    expect(
      await ArticleRecordStore.forBox(Hive.box('feeds')).listRecords(),
      isEmpty,
    );
    expect(await ArticleMediaStore().verify(media), isFalse);
    // Only the stages of the journaled reset ran: settings stay.
    expect(Hive.box('settings').get('notificationsEnabled'), isFalse);
  });

  test(
    'a completed reset reports completed and calls onStarted once',
    () async {
      final media = await seed();
      var started = 0;
      final outcome = await AppResetService.start(
        await openCoordinator(),
        AppResetService.appStages(feedStorage: AppResetService.wipeFeedStorage),
        onStarted: () => started++,
      );
      expect(outcome, ResetOutcome.completed);
      expect(started, 1);
      expect(Hive.box('bookmarks').isEmpty, isTrue);
      expect(await ArticleMediaStore().verify(media), isFalse);
    },
  );

  test('over a pending reset whose recovery fails, start reports pending, '
      'not "nothing deleted"', () async {
    await seed();
    final gate = await openCoordinator();
    // An earlier reset began (its journal is durable) and never finished.
    await gate.beginReset(cleanupStages: AppResetService.allStages);
    // Its recovery cannot finish now: a store it must clear is unavailable.
    await Hive.box('bookmarks').close();
    var discarded = false;

    final outcome = await AppResetService.start(
      gate,
      AppResetService.appStages(feedStorage: AppResetService.wipeFeedStorage),
      onStarted: () => discarded = true,
    );

    expect(outcome, ResetOutcome.pending);
    expect(discarded, isFalse, reason: 'this reset itself never began');
    await expectLater(gate.beginWork(), throwsA(isA<LifecycleResetPending>()));
  });
}
