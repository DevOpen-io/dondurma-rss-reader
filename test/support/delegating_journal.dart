import 'dart:typed_data';

import 'package:ice_cream_rss_reader/services/archive_journal.dart';
import 'package:ice_cream_rss_reader/services/observed_article_persistence.dart';

/// Forwards the [ArchiveJournal] half of a wrapped persistence, so a test
/// double that intercepts the lock or writes keeps the store in journal
/// mode like production (ADR-002). Override a method to intercept it.
mixin DelegatingJournal implements ArchiveJournal {
  ObservedArticlePersistence get journalDelegate;

  ArchiveJournal get _journal => journalDelegate as ArchiveJournal;

  @override
  Future<JournalLoad> loadJournal({required int schema, bool shared = false}) =>
      _journal.loadJournal(schema: schema, shared: shared);

  @override
  Future<ExclusiveResult<T>> runShared<T>(
    Future<T> Function() action, {
    required bool wait,
    Duration? budget,
  }) => _journal.runShared(action, wait: wait, budget: budget);

  @override
  Future<({bool exists, int? generation})> readSnapshotGeneration() =>
      _journal.readSnapshotGeneration();

  @override
  Future<({int? generation, Uint8List bytes, int length})?> readLogTail(
    int from,
  ) => _journal.readLogTail(from);

  @override
  Future<
    ({
      bool absent,
      Map<String, dynamic>? state,
      int snapshotBytes,
      int logLength,
    })
  >
  adoptPrevious(
    ObservedArticlePersistence previous, {
    required int schema,
    required int generation,
  }) =>
      _journal.adoptPrevious(previous, schema: schema, generation: generation);

  @override
  Future<({Map<String, Object?>? delta, int end, JournalTail tail, int frames})>
  foldLogTail(Uint8List bytes) => _journal.foldLogTail(bytes);

  @override
  Future<void> syncDirectory() => _journal.syncDirectory();

  @override
  Future<void> appendLog(Uint8List frame) => _journal.appendLog(frame);

  @override
  Future<void> truncateLog(int length) => _journal.truncateLog(length);

  @override
  Future<void> replaceLog(Uint8List header) => _journal.replaceLog(header);

  @override
  Future<void> publishJournal(String snapshot, Uint8List header) =>
      _journal.publishJournal(snapshot, header);

  @override
  Future<({int snapshotBytes, int logLength})> compactJournal({
    required int schema,
    required int generation,
  }) => _journal.compactJournal(schema: schema, generation: generation);
}
