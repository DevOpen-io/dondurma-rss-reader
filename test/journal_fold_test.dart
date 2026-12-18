import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/article_identity.dart';
import 'package:ice_cream_rss_reader/services/article_record_store.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence_io.dart';

import 'support/delegating_journal.dart';

/// Phase 3 addendum C: a long unseen log suffix is folded into one delta
/// off the UI isolate. Folding must equal applying the frames in order.
void main() {
  Map<String, dynamic> base() => {
    'schema': 2,
    'records': <String, dynamic>{
      'k0': {'id': '0', 'title': 'zero', 'attempts': 0},
      'k1': {'id': '1', 'title': 'one', 'attempts': 0},
    },
    'seen': <String, dynamic>{'k0': '2026-01-01T00:00:00.000Z'},
    'quarantine': <String, dynamic>{},
    'epoch': 1,
  };

  Map<String, dynamic> copy(Map<String, dynamic> state) =>
      jsonDecode(jsonEncode(state)) as Map<String, dynamic>;

  Map<String, Object?> randomDelta(Random rnd) {
    String key() => 'k${rnd.nextInt(5)}';
    final delta = <String, Object?>{};
    if (rnd.nextInt(3) == 0) {
      delta['r'] = {
        for (var i = rnd.nextInt(3); i > 0; i--)
          key(): rnd.nextInt(4) == 0
              ? null
              : {'id': '${rnd.nextInt(9)}', 'title': 't${rnd.nextInt(99)}'},
      };
    }
    if (rnd.nextInt(2) == 0) {
      delta['p'] = {
        for (var i = 1 + rnd.nextInt(2); i > 0; i--)
          key(): {
            if (rnd.nextBool()) 'attempts': rnd.nextInt(5),
            if (rnd.nextBool()) 'title': rnd.nextInt(3) == 0 ? null : 'p',
          },
      };
    }
    if (rnd.nextInt(4) == 0) {
      delta['s'] = {
        key(): rnd.nextBool() ? null : '2026-0${1 + rnd.nextInt(9)}',
      };
    }
    if (rnd.nextInt(6) == 0) delta['e'] = rnd.nextInt(100);
    return delta;
  }

  Uint8List framesOf(List<Map<String, Object?>> deltas) {
    final out = BytesBuilder();
    for (final d in deltas) {
      out.add(encodeJournalFrame(d));
    }
    return out.takeBytes();
  }

  test('fold equals in-order application on 20,000 random runs', () {
    final rnd = Random(20261210);
    var compared = 0;
    var bothFailed = 0;
    for (var run = 0; run < 20000; run++) {
      final deltas = [
        for (var i = 1 + rnd.nextInt(12); i > 0; i--) randomDelta(rnd),
      ];
      // Every delta goes through JSON, as frames do.
      final decoded = [
        for (final d in deltas)
          jsonDecode(jsonEncode(d)) as Map<String, dynamic>,
      ];
      Map<String, dynamic>? sequential = copy(base());
      try {
        for (final d in decoded) {
          applyJournalDelta(sequential, d);
        }
      } on FormatException {
        sequential = null;
      }
      final folded = foldJournalFrames(framesOf(deltas));
      Map<String, dynamic>? viaFold;
      if (folded.tail != JournalTail.corrupt) {
        expect(folded.tail, JournalTail.clean);
        expect(folded.frames, deltas.length);
        viaFold = copy(base());
        try {
          if (folded.delta != null) applyJournalDelta(viaFold, folded.delta);
        } on FormatException {
          viaFold = null;
        }
      }
      if (sequential == null) {
        expect(viaFold, isNull, reason: 'run $run: ${jsonEncode(deltas)}');
        bothFailed++;
      } else {
        expect(viaFold, sequential, reason: 'run $run: ${jsonEncode(deltas)}');
        compared++;
      }
    }
    // Both outcomes are exercised.
    expect(compared, greaterThan(2000));
    expect(bothFailed, greaterThan(2000));
  });

  test('a torn last frame is left out; the end marks the last whole one', () {
    final whole = framesOf([
      {
        'r': {
          'k9': {'id': '9'},
        },
      },
    ]);
    final torn = encodeJournalFrame({'e': 5});
    final bytes = Uint8List.fromList([...whole, ...torn.sublist(0, 5)]);
    final folded = foldJournalFrames(bytes);
    expect(folded.tail, JournalTail.torn);
    expect(folded.end, whole.length);
    expect(folded.frames, 1);
    expect(folded.delta, {
      'r': {
        'k9': {'id': '9'},
      },
    });
  });

  test('a reader catches up a long unseen suffix exactly', () async {
    final dir = Directory.systemTemp.createTempSync('journal_fold_store_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/feeds.hive.article-archive.v3.json');
    ArticleRecordStore open() =>
        ArticleRecordStore(KernelLockedArchivePersistence(stateFile: file));
    const feed = 'https://example.com/feed.xml';
    ArticleRef ref(int i) => ArticleRef(feed, 'id$i');
    final writer = open();
    for (var i = 0; i < 40; i++) {
      await writer.write(
        ArticleRecord(id: 'id$i', feedUrl: feed, owners: const {'bookmark'}),
      );
    }
    final reader = open();
    expect(await reader.listRecords(), hasLength(40));
    final log = File('${file.path}.log');
    final start = log.lengthSync();
    // Patches, replaces, deletes and stamps — well past the fold threshold.
    // Long titles get there in a few hundred durable appends: each one is
    // flushed, so 1,500 short ones outlasted the test timeout on a slow
    // Windows runner disk.
    final long = 'p' * 300;
    for (var k = 0; k < 300; k++) {
      final i = k % 40;
      if (k % 97 == 0) {
        await writer.deleteRecord(ref(i));
      } else if (k % 13 == 0) {
        await writer.write(
          ArticleRecord(
            id: 'id$i',
            feedUrl: feed,
            title: 'replaced $k $long',
            owners: const {'tempCache'},
          ),
        );
      } else if (k % 7 == 0) {
        await writer.recordFirstSeen(ref(i), DateTime.utc(2026, 1, 1 + k % 28));
      } else {
        await writer.mutate(
          ref(i),
          (c) =>
              c?.copyWith(attempts: k % 5, title: () => 'patched $k $long'),
        );
      }
    }
    expect(
      log.lengthSync() - start,
      greaterThan(ArticleRecordStore.foldTailBytes),
    );
    final caughtUp = {
      for (final r in await reader.listRecords()) r.id: r.toJson(),
    };
    final fresh = {
      for (final r in await open().listRecords()) r.id: r.toJson(),
    };
    expect(caughtUp, fresh);
    expect(await reader.allFirstSeen(), await open().allFirstSeen());
  });

  test('concurrent readers of one suffix share one fold', () async {
    final dir = Directory.systemTemp.createTempSync('journal_fold_shared_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/feeds.hive.article-archive.v3.json');
    const feed = 'https://example.com/feed.xml';
    final writer = ArticleRecordStore(
      KernelLockedArchivePersistence(stateFile: file),
    );
    await writer.write(
      ArticleRecord(id: 'a', feedUrl: feed, owners: const {'bookmark'}),
    );
    final counting = _CountingFolds(
      KernelLockedArchivePersistence(stateFile: file),
    );
    final reader = ArticleRecordStore(counting);
    expect(await reader.listRecords(), hasLength(1));
    for (var k = 0; k < 400; k++) {
      await writer.write(
        ArticleRecord(
          id: 'id$k',
          feedUrl: feed,
          body: 'x' * 200,
          owners: const {'bookmark'},
        ),
      );
    }
    final lists = await Future.wait([
      for (var i = 0; i < 8; i++) reader.listRecords(),
    ]);
    expect(counting.folds, 1);
    for (final list in lists) {
      expect(list, hasLength(401));
    }
  });
}

class _CountingFolds
    with DelegatingJournal
    implements ObservedArticlePersistence {
  _CountingFolds(this.delegate);
  final KernelLockedArchivePersistence delegate;
  int folds = 0;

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
  Future<({Map<String, Object?>? delta, int end, JournalTail tail, int frames})>
  foldLogTail(Uint8List bytes) {
    folds++;
    return super.foldLogTail(bytes);
  }
}
