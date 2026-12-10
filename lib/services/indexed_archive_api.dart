/// What ArticleRecordStore needs from the indexed (SQLite) archive — pure
/// Dart, so the store still compiles for the web, where no indexed archive
/// exists (see IndexedArchive in indexed_archive.dart, native only).
abstract interface class IndexedArchiveApi {
  /// The record (metadata and body) for [key], or null.
  Future<Map<String, Object?>?> readRecord(String key);

  /// Every record's metadata (bodies left out unless [withBodies]) — or,
  /// with [quarantine], the quarantined records — and the keys of records
  /// holding a non-empty body.
  Future<({List<Map<String, Object?>> records, Set<String> withBody})>
  listRecords({bool withBodies = false, bool quarantine = false});

  Future<int> epoch();

  Future<Map<String, String>> allSeen();

  /// Opens a write transaction; returns its id and the partial state a
  /// mutation plan reads (`records` with bodies for [recordKeys], `seen`
  /// for [seenKeys], `epoch`).
  Future<(int, Map<String, dynamic>)> begin(
    List<String> recordKeys,
    List<String> seenKeys,
  );

  /// Applies a journal-format delta (`r`, `p`, `s`, `e`) and commits.
  Future<void> commit(int txn, Map<String, Object?> delta);

  Future<void> rollback(int txn);

  /// Empties the archive and sets [epoch], in one transaction.
  Future<void> wipe(int epoch);

  /// Bulk load (migration), one transaction.
  Future<void> load({
    required Map<String, Object?> records,
    Map<String, Object?> seen,
    Map<String, Object?> quarantine,
    int? epoch,
  });

  /// Whether the database passes `PRAGMA quick_check`.
  Future<bool> check();

  Future<void> checkpoint();

  Future<void> close();

  /// Whether a verified archive is active (migration done).
  Future<bool> isActive();

  /// Builds the archive from a journaled (v3) archive — snapshot at
  /// [snapshotPath], log at [logPath] — unless it is already active
  /// (Phase 4 G). Holds the journal's writer lock ([lockPath]) throughout,
  /// so no journal writer runs meanwhile; builds a separate database,
  /// verifies every record, seen stamp, quarantined record and the epoch
  /// against the source, activates it by an atomic rename, and only then
  /// removes the source. Returns how it ended: `active` (already),
  /// `migrated`, or `empty` (no source). Throws, with the source untouched,
  /// when it cannot be done.
  Future<String> migrateFrom({
    required String snapshotPath,
    required String logPath,
    required String lockPath,
  });
}

/// The archive cannot serve a request: closed, damaged, busy past its
/// timeout, or an invalid delta. Nothing was committed by that request.
class IndexedArchiveException implements Exception {
  const IndexedArchiveException(this.message, {this.busy = false});
  final String message;

  /// Another connection held the write lock past the busy timeout.
  final bool busy;

  @override
  String toString() => 'IndexedArchiveException($message)';
}

/// The COMMIT itself failed (e.g. its fsync): the transaction may or may
/// not be durable. Treated like StoreWriteResult.unknown.
class IndexedCommitUnknown implements Exception {
  const IndexedCommitUnknown();
  @override
  String toString() => 'IndexedCommitUnknown';
}
