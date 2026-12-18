import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

import 'support/delegating_journal.dart';

/// Phase 3 addendum B: what a lock-free reader may observe while a writer's
/// append is in flight, fails, or is rolled back.
void main() {
  late Directory dir;
  late File snapshot;

  const feed = 'https://example.com/feed.xml';
  ArticleRef ref(String id) => ArticleRef(feed, id);
  ArticleRecord record(String id, String title) => ArticleRecord(
    id: id,
    feedUrl: feed,
    title: title,
    owners: const {'bookmark'},
    generation: 1,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('journal_visibility_test_');
    snapshot = File('${dir.path}/feeds.hive.article-archive.v3.json');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  ArticleRecordStore plain() =>
      ArticleRecordStore(KernelLockedArchivePersistence(stateFile: snapshot));

  /// A writer whose next append reaches the file, lets [whileWritten] run,
  /// then fails its flush; [truncateFails] also breaks the rollback.
  ({ArticleRecordStore store, _FlushFails journal}) failing({
    required Future<void> Function() whileWritten,
    bool truncateFails = false,
  }) {
    final journal = _FlushFails(
      KernelLockedArchivePersistence(stateFile: snapshot),
      whileWritten: whileWritten,
      truncateFails: truncateFails,
    );
    return (store: ArticleRecordStore(journal), journal: journal);
  }

  // Titles of equal length make the committed frame exactly as long as the
  // reverted one, so byte offsets alone cannot tell them apart.
  for (final readBetween in [false, true]) {
    for (final committed in ['short', 'samelen!', 'a much longer title']) {
      test(
        'a reverted append is never shown, nor hides the next commit '
        '(next frame "$committed", reader reads in between: $readBetween)',
        () async {
          await plain().write(record('a', 'initial'));
          final reader = plain();
          expect((await reader.read(ref('a')))!.title, 'initial');

          String? seenMidAppend;
          final writer = failing(
            whileWritten: () async {
              seenMidAppend = (await reader.read(ref('a')))?.title;
            },
          );
          expect(
            await writer.store.write(record('a', 'reverted')),
            StoreWriteResult.failed,
          );
          // Not durable, never acknowledged: no reader may see it.
          expect(seenMidAppend, 'initial');
          if (readBetween) {
            expect((await reader.read(ref('a')))!.title, 'initial');
          }

          expect(
            await plain().write(record('a', committed)),
            StoreWriteResult.applied,
          );
          expect((await reader.read(ref('a')))!.title, committed);
          // A reader that writes next must not cut the committed frame.
          expect(
            await reader.write(record('b', 'other')),
            StoreWriteResult.applied,
          );
          expect((await plain().read(ref('a')))!.title, committed);
          expect((await plain().read(ref('b')))!.title, 'other');
        },
      );
    }
  }

  test(
    'a reader with a view does not wait for a writer; a cold one does',
    () async {
      await plain().write(record('a', 'initial'));
      final warm = plain();
      expect((await warm.read(ref('a')))!.title, 'initial');

      final release = Completer<void>();
      final held = Completer<void>();
      final writer = KernelLockedArchivePersistence(stateFile: snapshot);
      final holding = writer.runExclusive(() async {
        held.complete();
        await release.future;
      });
      await held.future;
      // Lock held (an append or a compaction in flight): the warm reader
      // answers from its committed view at once.
      expect((await warm.read(ref('a')))!.title, 'initial');
      var coldDone = false;
      final cold = plain().read(ref('a')).then((r) {
        coldDone = true;
        return r;
      });
      await pumpEventQueue();
      expect(coldDone, isFalse);
      release.complete();
      await holding;
      expect((await cold)!.title, 'initial');
    },
  );

  test('a stream of writers does not starve a reader', () async {
    await plain().write(record('a', 'initial'));
    // Every append of this writer is durable; once the gate is closed it
    // then holds the lock until the test lets it go. So when a write ends
    // is an event here, not a matter of how fast the disk flushes: a slow
    // fsync on a CI VM outlasted the warm reader's wait budget, and that
    // reader rightly answered from its older committed view.
    final gated = _GatedAppends(
      KernelLockedArchivePersistence(stateFile: snapshot),
    );
    final writer = ArticleRecordStore(gated);
    await writer.read(ref('a'));
    // A hundred queued writers: what matters is that one is always next,
    // not how many durable appends follow the reads.
    var written = 0;
    final writes = Future.wait([
      for (var k = 0; k < 100; k++)
        writer.write(record('w$k', 'x')).then((r) {
          if (r == StoreWriteResult.applied) written++;
        }),
    ]);
    // A cold reader, then a warm one whose view goes stale meanwhile.
    final cold = plain();
    final title = (await cold.read(ref('a')))?.title;
    final writtenWhenColdRead = written;
    // The next append (after the cold read) holds the lock.
    gated.close();
    await gated.holding();
    // Past the warm reader's staleness bound (100 ms), with a writer
    // holding the lock and the rest queued behind it.
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final writtenAtWarmStart = written;
    final warmRead = cold.listRecords();
    // The holder finishes once the reader waits; the reader must get in
    // before the next writer, which would hold the lock again.
    await gated.readerWaiting();
    gated.release();
    final warmSeen = (await warmRead).length;
    gated.open();
    await writes;
    expect(written, 100);
    expect(title, 'initial');
    // Both got in while the writes were still going on.
    expect(writtenWhenColdRead, lessThan(100));
    expect(writtenAtWarmStart, lessThan(100));
    // The stale warm reader caught up to a recent view, not its first one.
    expect(
      warmSeen,
      greaterThan(1 + writtenWhenColdRead),
      reason:
          'cold read after $writtenWhenColdRead writes, warm read began '
          'after $writtenAtWarmStart and saw $warmSeen records',
    );
  });

  test(
    'a waiting writer keeps new readers out (no writer starvation)',
    () async {
      final persistence = KernelLockedArchivePersistence(stateFile: snapshot);
      await plain().write(record('a', 'initial'));
      // A reader inside its shared section.
      final reading = Completer<void>();
      final finishRead = Completer<void>();
      final firstRead = persistence.runShared(() async {
        reading.complete();
        await finishRead.future;
      }, wait: false);
      await reading.future;
      // A writer arrives and waits for that reader.
      var written = false;
      final writer = KernelLockedArchivePersistence(
        stateFile: snapshot,
      ).runExclusive(() async => written = true);
      await pumpEventQueue();
      expect(written, isFalse);
      // A new non-waiting reader is turned away instead of overlapping the
      // first one and holding the writer off.
      var entered = false;
      final second = await persistence.runShared(
        () async => entered = true,
        wait: false,
      );
      expect(second.acquired, isFalse);
      expect(entered, isFalse);
      finishRead.complete();
      await firstRead;
      expect((await writer).acquired, isTrue);
      expect(written, isTrue);
    },
  );

  // A writer killed after its frame reached the log but before it returned
  // a result: with the flush done the frame is committed; without it the
  // bytes may or may not survive the crash, and if they do they replay.
  // Either way the outcome was never acknowledged: "maybe applied".
  for (final flushed in [true, false]) {
    test(
      'a whole frame left by a writer that died before acknowledging '
      '(${flushed ? 'after' : 'before'} its flush) replays on restart',
      () async {
        await plain().write(record('a', 'initial'));
        final log = File('${snapshot.path}.log');
        final file = log.openSync(mode: FileMode.append);
        file.writeFromSync(
          encodeJournalFrame({
            'r': {ref('a').key: record('a', 'unacknowledged').toJson()},
          }),
        );
        if (flushed) file.flushSync();
        file.closeSync();
        // No store call returned for that frame; a fresh process loads it.
        expect((await plain().read(ref('a')))!.title, 'unacknowledged');
        expect(
          await plain().write(record('b', 'next')),
          StoreWriteResult.applied,
        );
        expect((await plain().read(ref('a')))!.title, 'unacknowledged');
      },
    );
  }

  test('a rollback that fails reports an unknown outcome', () async {
    await plain().write(record('a', 'initial'));
    final writer = failing(whileWritten: () async {}, truncateFails: true);
    expect(
      await writer.store.write(record('a', 'maybe')),
      StoreWriteResult.unknown,
    );
    // Whatever the outcome, the archive stays readable and writable.
    final title = (await plain().read(ref('a')))!.title;
    expect(title, anyOf('initial', 'maybe'));
    expect(await plain().write(record('b', 'next')), StoreWriteResult.applied);
    expect((await plain().read(ref('b')))!.title, 'next');
  });
}

class _FlushFails with DelegatingJournal implements ObservedArticlePersistence {
  _FlushFails(
    this.delegate, {
    required this.whileWritten,
    required this.truncateFails,
  });

  final FileObservedArticlePersistence delegate;
  final Future<void> Function() whileWritten;
  final bool truncateFails;
  bool _failed = false;

  @override
  ObservedArticlePersistence get journalDelegate => delegate;

  @override
  Future<String?> read() => delegate.read();

  @override
  Future<void> write(String value) => delegate.write(value);

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action) =>
      delegate.runExclusive(action);

  @override
  Future<void> appendLog(Uint8List frame) async {
    if (_failed) return super.appendLog(frame);
    _failed = true;
    // The bytes reach the file (page cache); only the flush fails.
    final file = await delegate.logFile.open(mode: FileMode.append);
    try {
      await file.writeFrom(frame);
    } finally {
      await file.close();
    }
    await whileWritten();
    throw const FileSystemException('fsync failed (injected)');
  }

  @override
  Future<void> truncateLog(int length) async {
    if (truncateFails) {
      throw const FileSystemException('truncate failed (injected)');
    }
    return super.truncateLog(length);
  }
}

/// Each append is durable. While closed ([close]), an append then holds
/// the writer's lock until [release]; [open] lets every append through.
class _GatedAppends with DelegatingJournal
    implements ObservedArticlePersistence {
  _GatedAppends(this.delegate);

  final KernelLockedArchivePersistence delegate;
  bool _open = true;
  Completer<void>? _held;
  Completer<void> _heldSignal = Completer<void>();

  @override
  ObservedArticlePersistence get journalDelegate => delegate;

  @override
  Future<String?> read() => delegate.read();

  @override
  Future<void> write(String value) => delegate.write(value);

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action) =>
      delegate.runExclusive(action);

  @override
  Future<void> appendLog(Uint8List frame) async {
    await super.appendLog(frame);
    if (_open) return;
    final held = _held = Completer<void>();
    _heldSignal.complete();
    await held.future;
  }

  void close() => _open = false;

  /// Completes once an append holds the lock.
  Future<void> holding() => _heldSignal.future;

  /// Completes once a reader of this isolate waits for the lock. No timer
  /// runs meanwhile, so this costs the reader none of its wait budget.
  Future<void> readerWaiting() async {
    while (waitingReaders(delegate.kernelLockFile.path) == 0) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  void release() {
    final held = _held!;
    _held = null;
    _heldSignal = Completer<void>();
    held.complete();
  }

  void open() {
    _open = true;
    if (_held != null) release();
  }
}
