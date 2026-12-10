import 'dart:typed_data';

import 'archive_journal.dart';

class ExclusiveResult<T> {
  const ExclusiveResult.acquired(this.value) : acquired = true;
  const ExclusiveResult.timeout() : acquired = false, value = null;

  final bool acquired;
  final T? value;
}

abstract interface class ObservedArticlePersistence {
  Future<String?> read();

  Future<void> write(String value);

  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action);
}

/// Storage of a journaled archive (ADR-002): the snapshot is the
/// [ObservedArticlePersistence] state, plus an append-only log beside it.
/// Every method that changes files runs inside [ObservedArticlePersistence.runExclusive].
abstract interface class ArchiveJournal {
  /// Snapshot + replayed log. Large archives decode off the calling isolate.
  Future<JournalLoad> loadJournal({required int schema});

  /// Whether the snapshot exists, and the generation its first bytes name
  /// (null when they name none: legacy or foreign content).
  Future<({bool exists, int? generation})> readSnapshotGeneration();

  /// The log's header generation and its bytes from [from]; null when the
  /// log is missing. [length] is the log's full length.
  Future<({int? generation, Uint8List bytes, int length})?> readLogTail(
    int from,
  );

  /// Publishes [previous]'s archive of [schema] (the same shape) as this
  /// journal's snapshot at [generation] with an empty log, decoding and
  /// encoding off the calling isolate when large. [absent]: [previous] has
  /// no content, nothing written. A null [state] otherwise: undecodable,
  /// nothing written (fail closed).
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
  });

  /// Makes completed renames in the archive's directory durable.
  Future<void> syncDirectory();

  /// Appends [frame] durably (flushed before returning).
  Future<void> appendLog(Uint8List frame);

  Future<void> truncateLog(int length);

  /// Atomically replaces the log with [header] alone.
  Future<void> replaceLog(Uint8List header);

  /// Publishes [snapshot] then a fresh log holding [header] — in that
  /// order, so a crash between them leaves a stale log the next load
  /// ignores, never a log replayed onto the wrong snapshot.
  Future<void> publishJournal(String snapshot, Uint8List header);

  /// Rewrites snapshot + log as one snapshot of [generation] and an empty
  /// log, off the calling isolate for large archives. Returns the new
  /// snapshot's length and the new log's length.
  Future<({int snapshotBytes, int logLength})> compactJournal({
    required int schema,
    required int generation,
  });
}
