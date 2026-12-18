/// What ArticleRecordStore needs from the indexed (SQLite) archive — pure
/// Dart, so the store still compiles for the web, where no indexed archive
/// exists (see IndexedArchive in indexed_archive.dart, native only).
abstract interface class IndexedArchiveApi {
  /// The record (metadata and body) for [key], or null.
  Future<Map<String, Object?>?> readRecord(String key);

  /// Every record's metadata (bodies left out unless [withBodies]) — or,
  /// with [quarantine], the quarantined records — and the keys of records
  /// holding a non-empty body. With [only] the database worker filters
  /// (Phase 5 F) and only matching records cross into the caller's
  /// isolate: [RecordFilter.pendingWork], or [RecordFilter.titled] with
  /// [title].
  Future<({List<Map<String, Object?>> records, Set<String> withBody})>
  listRecords({
    bool withBodies = false,
    bool quarantine = false,
    String? only,
    String? title,
  });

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
  ///
  /// Only an [ArchiveDbState.absent] database is ever built and activated,
  /// and only with [create] (the build flag's permission to migrate). Any
  /// other state than `absent` or `active` throws an
  /// [IndexedArchiveException] carrying that state; nothing is replaced.
  /// With an active database, a journal left beside it is removed only
  /// when it is the exact source the database was built from (a death
  /// between activation and source removal); any other journal — e.g.
  /// written by an older app that cannot read the database — is kept aside
  /// (`<snapshot>.orphan-<ms>`), never deleted silently (Phase 5 A).
  Future<String> migrateFrom({
    required String snapshotPath,
    required String logPath,
    required String lockPath,
    bool create = true,
  });

  /// The database's [ArchiveDbState], classified without changing it.
  Future<String> state();

  /// Factory reset: an empty, activated archive at [epoch]. A healthy
  /// database is emptied in place; one that cannot be opened (corrupt,
  /// unsupported, unactivated, unknown) is replaced by a new empty one —
  /// its WAL and SHM removed first so nothing of it is replayed. A busy or
  /// unavailable database throws (the reset stays pending).
  Future<void> reset(int epoch);
}

/// Worker-side record filters for [IndexedArchiveApi.listRecords].
abstract final class RecordFilter {
  /// Live (not tombstoned), owned records whose body or some media piece
  /// is not final yet — a superset of what has preparation work due
  /// (retry times are the caller's to check).
  static const pendingWork = 'pendingWork';

  /// Live records with exactly this title.
  static const titled = 'titled';

  /// [pendingWork] on a record's JSON (the archive's own representation).
  static bool mayHavePendingWork(Map record) {
    if (record['tombstoned'] == true) return false;
    final owners = record['owners'];
    if (owners is! List || owners.isEmpty) return false;
    final link = record['link'];
    if (record['bodyState'] != 'ready' && link is String && link.isNotEmpty) {
      return true;
    }
    final media = record['media'];
    if (media is Map) {
      for (final entry in media.values) {
        final state = entry is Map ? entry['state'] : null;
        if (state != 'ready' && state != 'gone') return true;
      }
    }
    return false;
  }
}

/// Beside the database: a migration that failed for good (Phase 5 B).
/// While present (and written by the current `IndexedArchive.migrationCode`)
/// no build migrates again; the journal stays authoritative. A factory
/// reset removes it.
const migrationFailedSuffix = '.migration-failed';

/// What is at the indexed archive's path (Phase 5 A/B). Strings, so they
/// cross isolates as they are.
abstract final class ArchiveDbState {
  /// No database (nor a non-empty WAL): the only state a migration may
  /// build and activate a database in.
  static const absent = 'absent';

  /// A verified, activated archive of the supported schema.
  static const active = 'active';

  /// The supported schema but never activated: not a migration's output.
  /// Never replaced by a migration.
  static const candidate = 'candidate';

  /// A schema this build does not know (a newer app wrote it).
  static const unsupported = 'unsupported';

  /// Not a database, or damaged.
  static const corrupt = 'corrupt';

  /// Locked or not openable right now; worth retrying later.
  static const unavailable = 'unavailable';

  /// Anything else: treated as present and untouchable.
  static const unknown = 'unknown';

  /// States a retry will not change (latched for the process).
  static const permanent = {candidate, unsupported, corrupt, unknown};
}

/// The archive cannot serve a request: closed, damaged, busy past its
/// timeout, or an invalid delta. Nothing was committed by that request.
class IndexedArchiveException implements Exception {
  const IndexedArchiveException(
    this.message, {
    this.busy = false,
    this.state,
    this.migrationFailed = false,
  });
  final String message;

  /// Another connection held the write lock past the busy timeout.
  final bool busy;

  /// The database's [ArchiveDbState] when that is why the request failed.
  final String? state;

  /// A migration failed for good (damaged or unverifiable source): the
  /// source is untouched and the journal stays authoritative.
  final bool migrationFailed;

  /// Retrying in this process will not help.
  bool get permanent =>
      migrationFailed || ArchiveDbState.permanent.contains(state);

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
