import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:hive_ce/hive.dart';
import 'package:meta/meta.dart' show visibleForTesting;

import '../models/feed_item.dart';
import '../utils/platform_caps.dart';
import 'archive_journal.dart';
import 'indexed_archive_api.dart';
import 'article_identity.dart';
import 'feed_cache_policy.dart';
import 'observed_article_persistence.dart';
import 'observed_article_persistence_stub.dart'
    if (dart.library.io) 'observed_article_persistence_io.dart'
    as persistence_factory;

/// Whether the article archive can serve requests (Phase 5 B):
/// [migrating] — the indexed archive is still being built from the
/// journal; [unavailable] — it cannot be opened (busy, damaged, a schema
/// this build does not know). Neither means "empty".
enum ArchiveAvailability { ready, migrating, unavailable }

/// [gone] marks a permanently failed piece (404/410, non-image payload,
/// oversize) — durable, never retried automatically.
enum MediaState { pending, ready, failed, gone }

/// Outcome of a mutation on [ArticleRecordStore]:
/// - [applied]: durably committed (flushed) before this was returned.
/// - [rejected]: the lifecycle fence or the contract refused it; nothing
///   was written — drop the write.
/// - [failed]: not committed — the lock timed out, storage errored and the
///   write was rolled back, or the persisted state is undecodable. A retry
///   later is reasonable; mutations are re-planned on current state, so a
///   retry is idempotent.
/// - [unknown]: the flush failed AND its rollback failed — the write may
///   or may not survive, and may become visible later. Treat it like
///   [failed] (retry: idempotent), never as success.
enum StoreWriteResult {
  applied,
  rejected,
  failed,
  unknown;

  /// Not committed for certain or possibly not committed: worth a retry.
  bool get retryable => this == failed || this == unknown;
}

/// A failed append whose rollback failed too: the outcome is unknown.
class _UnknownOutcome implements Exception {
  const _UnknownOutcome();
}

/// One downloaded media artifact referenced by an article record's manifest.
class MediaEntry {
  const MediaEntry({
    required this.file,
    required this.byteSize,
    required this.state,
    this.attempts = 0,
    this.nextRetryAt,
    this.waitSource,
  });

  factory MediaEntry.fromJson(Map<String, dynamic> json) => MediaEntry(
    file: json['file'] as String? ?? '',
    byteSize: (json['byteSize'] as num?)?.toInt() ?? 0,
    state: MediaState.values.asNameMap()[json['state']] ?? MediaState.pending,
    attempts: (json['attempts'] as num?)?.toInt() ?? 0,
    nextRetryAt: DateTime.tryParse(
      json['nextRetryAt'] as String? ?? '',
    )?.toUtc(),
    waitSource: json['waitSource'] as String?,
  );

  /// File name inside the shared media pool (never a path).
  final String file;
  final int byteSize;
  final MediaState state;

  /// Preparation attempts so far — each piece is tried at most once per pass.
  final int attempts;

  /// Earliest time this piece may be retried (server `Retry-After` wins).
  final DateTime? nextRetryAt;

  /// What set [nextRetryAt]: `'server'` when a `Retry-After` header drove
  /// the wait (a manual retry must not bypass it), `'backoff'` for the
  /// local doubling backoff (manual retry may bypass). `null` marks a
  /// legacy wait of unknown origin — protected like a server wait.
  final String? waitSource;

  MediaEntry copyWith({
    String? file,
    int? byteSize,
    MediaState? state,
    int? attempts,
    DateTime? Function()? nextRetryAt,
    String? Function()? waitSource,
  }) => MediaEntry(
    file: file ?? this.file,
    byteSize: byteSize ?? this.byteSize,
    state: state ?? this.state,
    attempts: attempts ?? this.attempts,
    nextRetryAt: nextRetryAt != null ? nextRetryAt() : this.nextRetryAt,
    waitSource: waitSource != null ? waitSource() : this.waitSource,
  );

  Map<String, dynamic> toJson() => {
    'file': file,
    'byteSize': byteSize,
    'state': state.name,
    'attempts': attempts,
    'nextRetryAt': nextRetryAt?.toIso8601String(),
    'waitSource': waitSource,
  };
}

/// Durable per-article record: the saved content snapshot, its media
/// manifest, ownership references, retry schedule, and the generation fence
/// that stops stale in-flight writes from resurrecting deleted records.
class ArticleRecord {
  const ArticleRecord({
    required this.id,
    required this.feedUrl,
    this.link = '',
    this.title,
    this.siteName,
    this.body,
    this.bodyState = MediaState.pending,
    this.bodySource,
    this.publishedAt,
    this.savedAt,
    this.imageUrls = const [],
    this.media = const {},
    this.owners = const {},
    this.attempts = 0,
    this.nextRetryAt,
    this.generation = 0,
    this.tombstoned = false,
  });

  factory ArticleRecord.fromJson(Map<String, dynamic> json) {
    final rawMedia = json['media'];
    final rawOwners = json['owners'];
    final rawImages = json['imageUrls'];
    // Ownership/manifest fields that exist but carry a wrong type are
    // corruption, not absence — decoding them as empty would silently
    // strip claims and let GC free bytes it can't prove unreferenced.
    if (rawMedia != null && rawMedia is! Map) {
      throw const FormatException('media must be a map');
    }
    if (rawOwners != null && rawOwners is! List) {
      throw const FormatException('owners must be a list');
    }
    if (rawImages != null && rawImages is! List) {
      throw const FormatException('imageUrls must be a list');
    }
    final media = <String, MediaEntry>{};
    if (rawMedia is Map) {
      for (final entry in rawMedia.entries) {
        final value = entry.value;
        if (value is Map) {
          media[entry.key.toString()] = MediaEntry.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
      }
    }
    return ArticleRecord(
      id: json['id'] as String? ?? '',
      feedUrl: json['feedUrl'] as String? ?? '',
      link: json['link'] as String? ?? '',
      title: json['title'] as String?,
      siteName: json['siteName'] as String?,
      body: json['body'] as String?,
      bodyState:
          MediaState.values.asNameMap()[json['bodyState']] ??
          MediaState.pending,
      bodySource: json['bodySource'] as String?,
      publishedAt: DateTime.tryParse(
        json['publishedAt'] as String? ?? '',
      )?.toUtc(),
      savedAt: DateTime.tryParse(json['savedAt'] as String? ?? '')?.toUtc(),
      imageUrls:
          (rawImages as List?)?.map((e) => e.toString()).toList() ?? const [],
      media: media,
      owners:
          (rawOwners as List?)?.map((e) => e.toString()).toSet() ?? const {},
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      nextRetryAt: DateTime.tryParse(
        json['nextRetryAt'] as String? ?? '',
      )?.toUtc(),
      generation: (json['generation'] as num?)?.toInt() ?? 0,
      tombstoned: json['tombstoned'] as bool? ?? false,
    );
  }

  /// Normalized article id (see [ArticleIdentity.normalizeItemId]).
  final String id;
  final String feedUrl;

  /// The article's page URL — the target for full-text extraction.
  final String link;
  final String? title;
  final String? siteName;

  /// Best saved body — extracted full text when available, else the RSS body.
  final String? body;
  final MediaState bodyState;

  /// Provenance of [body]: `'rss'` (feed body) or `'extracted'` (full-text
  /// result). Lets a full-text preference flip re-pend only records whose
  /// ready body was never extracted — absent in older records, where it
  /// reads as `'rss'` and costs at most one re-extraction.
  final String? bodySource;
  final DateTime? publishedAt;
  final DateTime? savedAt;
  final List<String> imageUrls;

  /// Image url -> downloaded file entry in the shared media pool.
  final Map<String, MediaEntry> media;

  /// 'bookmark' | 'tempCache' | 'reader' — whoever still needs this record.
  final Set<String> owners;

  /// Whole-article preparation attempts — drives the 1→2→4…→60min backoff.
  final int attempts;

  /// Earliest time this article may be prepared again.
  final DateTime? nextRetryAt;
  final int generation;

  /// Tombstoned records fence off stale writes and carry no content.
  final bool tombstoned;

  ArticleRecord copyWith({
    String? id,
    String? feedUrl,
    String? link,
    String? Function()? title,
    String? Function()? siteName,
    String? Function()? body,
    MediaState? bodyState,
    String? Function()? bodySource,
    DateTime? Function()? publishedAt,
    DateTime? Function()? savedAt,
    List<String>? imageUrls,
    Map<String, MediaEntry>? media,
    Set<String>? owners,
    int? attempts,
    DateTime? Function()? nextRetryAt,
    int? generation,
    bool? tombstoned,
  }) => ArticleRecord(
    id: id ?? this.id,
    feedUrl: feedUrl ?? this.feedUrl,
    link: link ?? this.link,
    title: title != null ? title() : this.title,
    siteName: siteName != null ? siteName() : this.siteName,
    body: body != null ? body() : this.body,
    bodyState: bodyState ?? this.bodyState,
    bodySource: bodySource != null ? bodySource() : this.bodySource,
    publishedAt: publishedAt != null ? publishedAt() : this.publishedAt,
    savedAt: savedAt != null ? savedAt() : this.savedAt,
    imageUrls: imageUrls ?? this.imageUrls,
    media: media ?? this.media,
    owners: owners ?? this.owners,
    attempts: attempts ?? this.attempts,
    nextRetryAt: nextRetryAt != null ? nextRetryAt() : this.nextRetryAt,
    generation: generation ?? this.generation,
    tombstoned: tombstoned ?? this.tombstoned,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'feedUrl': feedUrl,
    'link': link,
    'title': title,
    'siteName': siteName,
    'body': body,
    'bodyState': bodyState.name,
    'bodySource': bodySource,
    'publishedAt': publishedAt?.toIso8601String(),
    'savedAt': savedAt?.toIso8601String(),
    'imageUrls': imageUrls,
    'media': media.map((key, value) => MapEntry(key, value.toJson())),
    'owners': owners.toList(),
    'attempts': attempts,
    'nextRetryAt': nextRetryAt?.toIso8601String(),
    'generation': generation,
    'tombstoned': tombstoned,
  };
}

/// Persists [ArticleRecord]s and per-instance first-seen timestamps in a
/// lock-file-serialized JSON sidecar next to the `'feeds'` Hive box — the
/// same proven mechanism [ObservedArticleStore] uses, because a shared Hive
/// box cannot arbitrate writes between the foreground and Workmanager
/// isolates (each keeps its own in-memory keystore).
///
/// Schema 2 keys every record by its source instance ([ArticleRef]), so two
/// feeds sharing a GUID never share a record. It lives in its own file; the
/// schema-1 archive (global ids) is migration input only, read under this
/// store's lock the first time schema 2 is absent, and never rewritten
/// except by [wipeAll]. A legacy record is re-keyed only when exactly one
/// known instance (cached items + bookmark snapshots) carries its id and its
/// stored feed agrees; everything else is quarantined — bytes and manifest
/// kept (media stays referenced), never shown as an instance's offline copy.
class ArticleRecordStore {
  ArticleRecordStore(
    this._persistence, {
    ObservedArticlePersistence? previous,
    ObservedArticlePersistence? legacy,
    Iterable<FeedItem> Function()? knownInstances,
    int? compactAfterLogBytes,
    Future<void> Function()? wipeLeftovers,
  }) : _previous = previous,
       _legacy = legacy,
       _knownInstances = knownInstances,
       _compactAfterLogBytes = compactAfterLogBytes,
       _wipeLeftovers = wipeLeftovers,
       _indexed = null,
       _migrateIndexed = null,
       _wipeOlder = null;

  /// The indexed (SQLite) archive — Phase 4 candidate (ADR-003). Every
  /// operation goes to [archive]; mutation plans still run here, on the
  /// state of the rows they touch (`IndexedArchiveApi.begin`).
  ///
  /// [migrate] runs once before the first operation (again after a
  /// failure; operations fail closed until it succeeds). [wipeOlder] runs
  /// with [wipeAll]: the older archives a reset must clear too.
  ArticleRecordStore.indexed(
    IndexedArchiveApi archive, {
    Future<void> Function()? migrate,
    Future<bool> Function()? wipeOlder,
  }) : _persistence = const _NoPersistence(),
       _previous = null,
       _legacy = null,
       _knownInstances = null,
       _compactAfterLogBytes = null,
       _wipeLeftovers = null,
       _indexed = archive,
       _migrateIndexed = migrate,
       _wipeOlder = wipeOlder;

  final IndexedArchiveApi? _indexed;

  /// Journal-backed builds: removes, on [wipeAll], what an earlier indexed
  /// build left behind (Phase 5 C).
  final Future<void> Function()? _wipeLeftovers;
  final Future<void> Function()? _migrateIndexed;
  final Future<bool> Function()? _wipeOlder;
  Future<void>? _indexedReady;

  /// Completes once the indexed archive is migrated; throws when it is
  /// not. A transient failure (busy, no space yet) is retried by the next
  /// call; a permanent one (a database this build must not touch, a
  /// damaged source) stays failed for the process — no retry storm, and
  /// operations keep failing closed (Phase 5 B).
  Future<void> _ready() {
    final migrate = _migrateIndexed;
    if (migrate == null) return Future.value();
    return _indexedReady ??= migrate().catchError((Object e) {
      if (!(e is IndexedArchiveException && e.permanent)) _indexedReady = null;
      throw e;
    });
  }

  /// Which archive this store uses: `indexed` or `journal`.
  String get backend => _indexed != null ? 'indexed' : 'journal';

  /// Whether the archive can serve requests now — so a caller can tell an
  /// archive that is migrating or unavailable from an empty one (Phase 5
  /// B). The journal is always [ArchiveAvailability.ready] (its own read
  /// errors fail closed per call).
  Future<ArchiveAvailability> availability() async {
    if (_migrateIndexed == null) return ArchiveAvailability.ready;
    final pending = _indexedReady;
    if (pending == null) return ArchiveAvailability.migrating;
    try {
      await pending.timeout(Duration.zero);
      return ArchiveAvailability.ready;
    } on TimeoutException {
      return ArchiveAvailability.migrating;
    } catch (_) {
      return ArchiveAvailability.unavailable;
    }
  }

  /// The archive of the `feeds` [box]: the journal — or, where
  /// [indexedStorage] allows it, the indexed archive, migrated from the
  /// journal on first use.
  ///
  /// The backend is decided by what is on disk, not by the flag alone
  /// (Phase 5 A, STORAGE-ACTIVATION-POLICY.md): see [selecting].
  factory ArticleRecordStore.forBox(Box box) {
    final archive = persistence_factory.createIndexedArchive(box);
    final base = box.path;
    if (archive == null || base == null) {
      return ArticleRecordStore._journalFor(box);
    }
    final dbPath = '$base${persistence_factory.indexedArchiveSuffix}';
    return ArticleRecordStore.selecting(
      archive,
      journal: ({wipeLeftovers}) =>
          ArticleRecordStore._journalFor(box, wipeLeftovers: wipeLeftovers),
      journalBase: '$base.article-archive.v3.json',
      probe: persistence_factory.probeIndexedArchive(dbPath),
      wipeLeftovers: () => persistence_factory.deleteIndexedLeftovers(dbPath),
      migrationAllowed: indexedStorage,
    );
  }

  /// The authoritative backend (Phase 5 A):
  /// - a database present ([probe]) → the indexed archive, whatever
  ///   [migrationAllowed] says; it is never created or replaced here, only
  ///   opened once verified active — anything else fails closed;
  /// - no database, migration allowed (the build flag) and not recorded as
  ///   failed for good → migrate the journal into a new database;
  /// - otherwise → the journal.
  @visibleForTesting
  factory ArticleRecordStore.selecting(
    IndexedArchiveApi archive, {
    required ArticleRecordStore Function({
      Future<void> Function()? wipeLeftovers,
    })
    journal,
    required String journalBase,
    required ({bool present, bool migrationBlocked}) probe,
    required Future<void> Function() wipeLeftovers,
    required bool migrationAllowed,
  }) {
    if (probe.present || (migrationAllowed && !probe.migrationBlocked)) {
      return ArticleRecordStore.migratingTo(
        archive,
        journal: journal(),
        journalBase: journalBase,
        create: !probe.present,
      );
    }
    return journal(wipeLeftovers: wipeLeftovers);
  }

  /// The indexed archive [archive], migrated on first use from [journal]
  /// (whose snapshot is [journalBase], its log and lock beside it): v1/v2
  /// become v3 through the journal's own verified migration, then v3
  /// becomes the database (IndexedArchiveApi.migrateFrom). A reset clears
  /// the journal's files too.
  ///
  /// Without [create] no database is built: only an active one is opened
  /// (a journal beside it is retired as [IndexedArchiveApi.migrateFrom]
  /// says), and the journal is never touched otherwise.
  factory ArticleRecordStore.migratingTo(
    IndexedArchiveApi archive, {
    required ArticleRecordStore journal,
    required String journalBase,
    bool create = true,
  }) => ArticleRecordStore.indexed(
    archive,
    migrate: () async {
      // v1/v2 become v3 first — only when a database is to be built: next
      // to any existing database the journal is left as it is.
      if (create && await archive.state() == ArchiveDbState.absent) {
        await journal.currentEpoch();
      }
      await archive.migrateFrom(
        snapshotPath: journalBase,
        logPath: '$journalBase.log',
        lockPath: '$journalBase.flock',
        create: create,
      );
    },
    wipeOlder: journal.wipeAll,
  );

  /// Whether this build may migrate the journal into the indexed archive
  /// (it only gates migration: an active database is opened either way,
  /// STORAGE-ACTIVATION-POLICY.md). An explicit
  /// `--dart-define=DONDURMA_INDEXED_STORAGE=true|false` wins on every
  /// platform — `=false` is the forward-compatible rollback build; without
  /// one, [PlatformCaps.indexedStorageByDefault] decides.
  static bool get indexedStorage => _indexedDefined
      ? _indexedValue
      : PlatformCaps.indexedStorageByDefault;
  static const _indexedDefined = bool.hasEnvironment(
    'DONDURMA_INDEXED_STORAGE',
  );
  static const _indexedValue = bool.fromEnvironment(
    'DONDURMA_INDEXED_STORAGE',
  );

  ArticleRecordStore._journalFor(
    Box box, {
    Future<void> Function()? wipeLeftovers,
  }) : this(
        persistence_factory.createArchivePersistence(
          box,
          fileSuffix: '.article-archive.v3.json',
        ),
        previous: persistence_factory.createObservedArticlePersistence(
          box,
          fileSuffix: '.article-archive.v2.json',
        ),
        legacy: persistence_factory.createObservedArticlePersistence(
          box,
          fileSuffix: '.article-archive.json',
        ),
        knownInstances: () => _knownInstancesFor(box),
        wipeLeftovers: wipeLeftovers,
      );

  static final _shared = Expando<ArticleRecordStore>();

  /// The isolate's store for [box]. Callers share it so a decoded archive
  /// is reused across them instead of each decoding the file anew.
  static ArticleRecordStore of(Box box) =>
      _shared[box] ??= ArticleRecordStore.forBox(box);

  static const int schemaVersion = 2;
  static const int legacySchemaVersion = 1;

  final ObservedArticlePersistence _persistence;

  /// The schema-2 archive written before the journal (ADR-002): migration
  /// input only, emptied by [wipeAll].
  final ObservedArticlePersistence? _previous;

  /// Whether this instance already looked for an older archive left behind
  /// by an interrupted migration.
  bool _previousChecked = false;
  final ObservedArticlePersistence? _legacy;
  final Iterable<FeedItem> Function()? _knownInstances;

  /// Instances the app can currently show: the cache snapshot and the
  /// bookmark snapshots. Corrupt payloads contribute nothing.
  static Iterable<FeedItem> _knownInstancesFor(Box feeds) sync* {
    Iterable<FeedItem> decode(Object? raw) sync* {
      if (raw is! String || raw.isEmpty) return;
      try {
        for (final entry in jsonDecode(raw) as List) {
          yield FeedItem.fromJson(Map<String, dynamic>.from(entry as Map));
        }
      } catch (_) {}
    }

    yield* decode(readListSnapshot(feeds));
    if (Hive.isBoxOpen('bookmarks')) {
      yield* decode(Hive.box('bookmarks').get('bookmarkedItemsJson'));
    }
  }

  static Map<String, dynamic> _empty(int epoch) => {
    'schema': schemaVersion,
    'records': <String, dynamic>{},
    'seen': <String, dynamic>{},
    'quarantine': <String, dynamic>{},
    'epoch': epoch,
  };

  /// Decodes persisted state of [schema]. Returns null when the content is
  /// undecodable or foreign — mutations must refuse to overwrite it rather
  /// than destroy unknown user data. A container of the wrong type also
  /// fails closed: coercing it to empty would let a GC pass "prove" every
  /// file unreferenced (#40 fail-closed).
  static Map<String, dynamic>? _tryDecode(String? raw, {int? schema}) =>
      decodeArchiveState(raw, schema: schema ?? schemaVersion);

  static int _epochOf(Map<String, dynamic> state) =>
      state['epoch'] is int ? state['epoch'] as int : 0;

  /// State derived from the previous archive file (schema 2, same shape —
  /// the store before the journal), else the legacy archive, else empty.
  /// Null when an existing input is undecodable (fail closed, migrate
  /// nothing).
  Future<Map<String, dynamic>?> _migratedState() async =>
      _migrateFrom(await _previous?.read());

  Future<Map<String, dynamic>?> _migrateFrom(String? previous) async {
    if (previous != null && previous.isNotEmpty) return _tryDecode(previous);
    final raw = await _legacy?.read();
    if (raw == null || raw.isEmpty) return _empty(0);
    final legacy = _tryDecode(raw, schema: legacySchemaVersion);
    if (legacy == null) return null;
    final feedsById = <String, Set<String>>{};
    for (final item in _knownInstances?.call() ?? const <FeedItem>[]) {
      final ref = ArticleRef.of(item);
      (feedsById[ref.id] ??= {}).add(ref.feedUrl);
    }
    final state = _empty(_epochOf(legacy));
    final records = state['records'] as Map<String, dynamic>;
    final quarantine = state['quarantine'] as Map<String, dynamic>;
    for (final MapEntry(key: legacyId, :value)
        in (legacy['records'] as Map<String, dynamic>).entries) {
      ArticleRecord? record;
      if (value is Map) {
        try {
          record = ArticleRecord.fromJson(Map<String, dynamic>.from(value));
        } catch (_) {}
      }
      // A legacy tombstone fenced writers of the global key; nothing in
      // schema 2 writes that key, so the fence has no subject left.
      if (record != null && record.tombstoned) continue;
      final feeds = feedsById[legacyId] ?? const <String>{};
      if (record != null &&
          feeds.length == 1 &&
          feeds.single == record.feedUrl) {
        final ref = ArticleRef(record.feedUrl, legacyId);
        records[ref.key] = record.copyWith(id: ref.id).toJson();
      } else {
        quarantine[legacyId] = value;
      }
    }
    // Ambiguous stamps go to every known instance — the conservative side:
    // nothing already observed reads as new again.
    final seen = state['seen'] as Map<String, dynamic>;
    for (final MapEntry(key: legacyId, :value)
        in (legacy['seen'] as Map<String, dynamic>).entries) {
      for (final feed in feedsById[legacyId] ?? const <String>{}) {
        seen[ArticleRef(feed, legacyId).key] = value;
      }
    }
    return state;
  }

  /// Empties the schema-2 archive once its content lives in the durable
  /// journal, so bodies of articles deleted later do not linger in it. The
  /// directory is synced first: the journal's renames must survive a power
  /// loss before the only other copy goes. Best effort — a failure leaves
  /// the old file, which is never read again while the journal exists.
  Future<void> _retirePrevious(ArchiveJournal journal, int epoch) async {
    try {
      await journal.syncDirectory();
      await _previous?.write(jsonEncode(_empty(epoch)));
    } catch (_) {}
  }

  Future<bool> _hasMigrationInput() async {
    final previous = await _previous?.read();
    if (previous != null && previous.isNotEmpty) return true;
    final legacy = await _legacy?.read();
    return legacy != null && legacy.isNotEmpty;
  }

  // ---------------------------------------------------------------------
  // Journal mode (ADR-002): the persistence keeps a snapshot plus an
  // append-only log of deltas. The decoded state lives here and is brought
  // up to date by replaying only the log bytes it has not seen; a mutation
  // appends one frame. Readers take no writer lock: they read the files
  // under the shared reader lock (no append in flight, so every frame they
  // see is committed) and decode without any lock; offset, generation and
  // identity checks let them catch up concurrently with this isolate's
  // writers (Phase 3, PHASE3-REVISED-FINAL-REPORT.md §B).

  /// Time since this instance last read the files under the reader lock.
  final Stopwatch _sinceCatchUp = Stopwatch()..start();

  /// A warm reader older than this waits up to [_staleWait] for writers.
  static const Duration _maxStaleness = Duration(milliseconds: 100);
  static const Duration _staleWait = Duration(milliseconds: 50);

  ArchiveJournal? get _journal =>
      _persistence is ArchiveJournal ? _persistence as ArchiveJournal : null;

  Map<String, dynamic>? _state;
  int _generation = 0;

  /// Log offset just past the last frame applied to [_state]; 0 when the
  /// state came from the snapshot alone (no usable log at load).
  int _offset = 0;
  int _snapshotBytes = 0;

  void _invalidate() {
    _state = null;
    _offset = 0;
  }

  /// Current state, caught up with the files. Under the lock it also
  /// repairs the files for an append: migrates into a missing snapshot,
  /// recreates a missing or stale log, cuts a torn tail. Null when the
  /// stored content is undecodable (fail closed).
  Future<Map<String, dynamic>?> _refresh({required bool locked}) async {
    final journal = _journal!;
    for (var attempt = 0; attempt < 4; attempt++) {
      final state = _state;
      final generation = _generation;
      final offset = _offset;
      Future<
        (
          ({bool exists, int? generation}),
          ({int? generation, Uint8List bytes, int length})?,
        )
      >
      readFiles() async {
        final snapshot = await journal.readSnapshotGeneration();
        final current =
            state != null &&
            snapshot.exists &&
            snapshot.generation == generation;
        return (snapshot, current ? await journal.readLogTail(offset) : null);
      }

      final ({bool exists, int? generation}) snapshot;
      final ({int? generation, Uint8List bytes, int length})? tail;
      if (locked) {
        (snapshot, tail) = await readFiles();
      } else {
        // Lock-free readers read the files under the reader lock, so they
        // never see a frame whose append is still in flight (it may yet
        // fail and be rolled back). A cached view does not wait: while a
        // writer holds the lock it is the committed state as of the last
        // catch-up.
        // A cold reader waits for writers. A warm one does not, unless
        // its view is older than [_maxStaleness]: then it waits briefly (and
        // escalates past a stream of writers), so continuous writing cannot
        // keep it on an old view indefinitely.
        final stale = _sinceCatchUp.elapsed > _maxStaleness;
        final read = await journal.runShared(
          readFiles,
          wait: state == null || stale,
          budget: state == null ? null : _staleWait,
        );
        if (!read.acquired) return state;
        _sinceCatchUp.reset();
        (snapshot, tail) = read.value!;
      }
      if (state != null &&
          snapshot.exists &&
          snapshot.generation == generation) {
        if (!identical(state, _state) ||
            generation != _generation ||
            offset != _offset) {
          continue; // Another caller moved the cache meanwhile.
        }
        if (tail == null || tail.length == 0) {
          if (offset == 0) {
            if (locked) await _replaceLog(journal, state, generation);
            return state;
          }
        } else if (tail.generation == generation && tail.length >= offset) {
          if (offset == 0) {
            // The log appeared after a snapshot-only load: replay it whole.
          } else {
            var read = (end: 0, tail: JournalTail.corrupt);
            if (tail.bytes.length >= foldTailBytes) {
              // A long unseen suffix (background work while this isolate
              // was idle): decoded and folded into one delta off this
              // isolate, applied below in one atomic step.
              // Concurrent readers of one suffix share one fold.
              final key = (state, generation, offset, tail.length);
              final pending = _sharedFold;
              final Future<
                ({
                  Map<String, Object?>? delta,
                  int end,
                  JournalTail tail,
                  int frames,
                })
              >
              fold;
              if (pending != null && pending.key == key) {
                fold = pending.fold;
              } else {
                fold = journal.foldLogTail(tail.bytes);
                final shared = (key: key, fold: fold);
                _sharedFold = shared;
                fold.whenComplete(() {
                  if (identical(_sharedFold, shared)) _sharedFold = null;
                }).ignore();
              }
              final folded = await fold;
              if (!identical(state, _state) ||
                  generation != _generation ||
                  offset != _offset) {
                continue;
              }
              try {
                if (folded.tail != JournalTail.corrupt &&
                    folded.delta != null) {
                  applyJournalDelta(state, folded.delta);
                }
                read = (end: folded.end, tail: folded.tail);
              } on FormatException {
                read = (end: 0, tail: JournalTail.corrupt);
              }
            } else {
              try {
                read = readJournalFrames(
                  tail.bytes,
                  0,
                  (payload) => applyJournalDelta(state, payload),
                );
              } on FormatException {
                read = (end: 0, tail: JournalTail.corrupt);
              }
            }
            if (read.tail != JournalTail.corrupt) {
              _offset = offset + read.end;
              if (locked && read.tail == JournalTail.torn) {
                await journal.truncateLog(_offset);
              }
              return state;
            }
          }
        } else if (tail.generation == generation - 1) {
          // A stale log: compaction published this snapshot and died
          // before the fresh log. The snapshot already holds its frames.
          // (A damaged header or a wider gap falls through to the full
          // load, which fails closed.)
          if (offset == 0) {
            if (locked) await _replaceLog(journal, state, generation);
            return state;
          }
        }
      }
      final normalized = snapshot.generation != null;
      // Concurrent lock-free readers share one full load: an archive is
      // decoded once at startup however many callers ask at once.
      final loaded = locked
          ? await _load(journal, locked: true, normalized: normalized)
          : await (_sharedLoad ??= _load(
              journal,
              locked: false,
              normalized: normalized,
            ).whenComplete(() => _sharedLoad = null));
      if (loaded.retry) continue;
      return loaded.state;
    }
    return null;
  }

  Future<void> _replaceLog(
    ArchiveJournal journal,
    Map<String, dynamic> state,
    int generation,
  ) async {
    final header = journalHeader(generation);
    await journal.replaceLog(header);
    if (identical(state, _state) && generation == _generation) {
      _offset = header.length;
    } else {
      _invalidate();
    }
  }

  Future<({Map<String, dynamic>? state, bool retry})>? _sharedLoad;

  ({
    (Map<String, dynamic>, int, int, int) key,
    Future<
      ({Map<String, Object?>? delta, int end, JournalTail tail, int frames})
    >
    fold,
  })?
  _sharedFold;

  Future<({Map<String, dynamic>? state, bool retry})> _load(
    ArchiveJournal journal, {
    required bool locked,
    required bool normalized,
  }) async {
    final load = await journal.loadJournal(
      schema: schemaVersion,
      shared: !locked,
    );
    if (load.snapshotMissing) {
      // Every publication writes the snapshot before its log, so a log that
      // holds frames — or cannot be read — without a snapshot is damage, not
      // a fresh install: migrating over it would destroy those frames.
      final logGeneration = load.logGeneration;
      if (load.logLength > 0 &&
          (logGeneration == null ||
              load.logLength > journalHeader(logGeneration).length)) {
        _invalidate();
        return (state: null, retry: false);
      }
      if (!locked) {
        // Whether an older archive exists is decided under the lock: reading
        // one here would decode it on the calling isolate.
        if (_previous == null && _legacy == null) {
          return (state: _empty(0), retry: false);
        }
        final result = await _persistence.runExclusive(
          () => _refresh(locked: true),
        );
        return (state: result.acquired ? result.value : null, retry: false);
      }
      // Past any orphan log's generation, so it can never replay onto the
      // migrated snapshot.
      final generation = (load.logGeneration ?? 0) + 1;
      final previous = _previous;
      if (previous != null) {
        _invalidate();
        final adopted = await journal.adoptPrevious(
          previous,
          schema: schemaVersion,
          generation: generation,
        );
        if (!adopted.absent) {
          final state = adopted.state;
          if (state == null) return (state: null, retry: false);
          _state = state;
          _generation = generation;
          _snapshotBytes = adopted.snapshotBytes;
          _offset = adopted.logLength;
          await _retirePrevious(journal, _epochOf(state));
          return (state: state, retry: false);
        }
      }
      final migrated = await _migrateFrom(null);
      if (migrated == null) return (state: null, retry: false);
      return (
        state: await _publish(journal, migrated, generation),
        retry: false,
      );
    }
    final state = load.state;
    if (state == null) {
      _invalidate();
      return (state: null, retry: false);
    }
    final logGeneration = load.logGeneration;
    if (logGeneration != null && logGeneration > load.generation) {
      // A reader raced a compaction (new log, old snapshot): read again.
      // Under the lock no compaction runs, so this is foreign content.
      _invalidate();
      return (state: null, retry: !locked);
    }
    if (locked && !normalized) {
      // A snapshot without a leading generation (written before the
      // journal or by hand): republish it in journal form.
      final generation = (logGeneration ?? 0) > load.generation
          ? logGeneration! + 1
          : load.generation + 1;
      return (state: await _publish(journal, state, generation), retry: false);
    }
    _state = state;
    _generation = load.generation;
    _snapshotBytes = load.snapshotBytes;
    _offset = load.logApplies ? load.offset : 0;
    if (locked && !_previousChecked) {
      // A migration that died after publishing v3 but before emptying the
      // older archive left a copy of personal data behind; v3 already holds
      // it (its snapshot is published whole by rename).
      _previousChecked = true;
      final previous = await _previous?.read();
      if (previous != null && previous != jsonEncode(_empty(_epochOf(state)))) {
        final decoded = _tryDecode(previous, schema: schemaVersion);
        if (decoded != null &&
            ((decoded['records'] as Map).isNotEmpty ||
                (decoded['seen'] as Map).isNotEmpty ||
                (decoded['quarantine'] as Map).isNotEmpty)) {
          await _retirePrevious(journal, _epochOf(state));
        }
      }
    }
    if (locked) {
      if (!load.logApplies) {
        await _replaceLog(journal, state, load.generation);
      } else if (load.tail == JournalTail.torn) {
        await journal.truncateLog(load.offset);
      }
    }
    return (state: state, retry: false);
  }

  Future<Map<String, dynamic>> _publish(
    ArchiveJournal journal,
    Map<String, dynamic> state,
    int generation,
  ) async {
    _invalidate();
    final snapshot = encodeArchiveSnapshot(state, generation);
    final header = journalHeader(generation);
    await journal.publishJournal(snapshot, header);
    _state = state;
    _generation = generation;
    _snapshotBytes = snapshot.length;
    _offset = header.length;
    return state;
  }

  /// Unseen log bytes from which catch-up folds the suffix off the calling
  /// isolate ([ArchiveJournal.foldLogTail]) instead of replaying it here.
  static const int foldTailBytes = 64 * 1024;

  /// Log bytes after which a mutation compacts the journal into a fresh
  /// snapshot. Default: the snapshot's own size, at least 1 MiB — every
  /// byte appended is rewritten at most once more.
  final int? _compactAfterLogBytes;

  /// Appends [delta] durably, then applies it to the cache. Under the lock.
  Future<void> _append(
    ArchiveJournal journal,
    Map<String, dynamic> state,
    Map<String, Object?> delta, {
    required int generation,
    required int start,
  }) async {
    final frame = encodeJournalFrame(delta);
    try {
      await journal.appendLog(frame);
    } catch (_) {
      _invalidate();
      try {
        // Flushed: the rollback is durable, so the write is not committed.
        await journal.truncateLog(start);
      } catch (_) {
        throw const _UnknownOutcome();
      }
      rethrow;
    }
    if (!identical(state, _state) || generation != _generation) {
      _invalidate();
      return;
    }
    final end = start + frame.length;
    if (_offset == start) {
      try {
        applyJournalDelta(state, delta);
      } catch (_) {
        // The frame is durable; only the cache is in doubt — reload it.
        _invalidate();
        return;
      }
      _offset = end;
    } else if (_offset != end) {
      _invalidate();
      return;
    }
    final threshold =
        _compactAfterLogBytes ??
        (_snapshotBytes > _defaultCompactBytes
            ? _snapshotBytes
            : _defaultCompactBytes);
    if (end - journalHeader(generation).length <= threshold) return;
    // After a failed compaction (no disk space, an I/O error) the next try
    // waits until the log has grown by another [_defaultCompactBytes]:
    // retrying on every append would rewrite the archive under the lock
    // each time.
    if (generation == _compactRetryGeneration && end < _compactRetryAt) {
      return;
    }
    // The delta is durable; a failed compaction changes no file a load
    // trusts (a published snapshot carries the next generation, which the
    // next refresh detects), so the cache stays valid.
    try {
      final compacted = await journal.compactJournal(
        schema: schemaVersion,
        generation: generation + 1,
      );
      if (identical(state, _state) && _offset == end) {
        _generation = generation + 1;
        _offset = compacted.logLength;
        _snapshotBytes = compacted.snapshotBytes;
      } else {
        _invalidate();
      }
    } catch (_) {
      _compactRetryGeneration = generation;
      _compactRetryAt = end + _defaultCompactBytes;
    }
  }

  int _compactRetryGeneration = -1;
  int _compactRetryAt = 0;

  static const int _defaultCompactBytes = 1024 * 1024;

  // ---------------------------------------------------------------------
  // Snapshot mode: persistences without a journal (the web's Hive store,
  // test doubles) rewrite the whole state on every mutation.

  /// The last file text this store decoded, and its state. Every access
  /// still reads the file — another isolate may have written it — but a
  /// byte-identical text skips `jsonDecode`.
  String? _decodedRaw;
  Map<String, dynamic>? _decodedState;

  /// Decoded state of [raw] as a private copy: writers replace entries of
  /// the top-level maps (never edit a record's map in place), so copying
  /// those maps keeps the reused state untouched.
  Map<String, dynamic>? _decode(String raw) {
    if (raw != _decodedRaw) {
      _decodedState = _tryDecode(raw);
      _decodedRaw = raw;
    }
    final state = _decodedState;
    return state == null ? null : _copyState(state);
  }

  static Map<String, dynamic> _copyState(Map<String, dynamic> state) => {
    ...state,
    for (final key in const ['records', 'seen', 'quarantine'])
      key: Map<String, dynamic>.of(state[key] as Map<String, dynamic>),
  };

  /// Persists [state]; the written text becomes the reusable decode.
  Future<void> _writeState(Map<String, dynamic> state) async {
    final raw = jsonEncode(state);
    await _persistence.write(raw);
    _decodedRaw = raw;
    _decodedState = _copyState(state);
  }

  // ---------------------------------------------------------------------

  /// State for a mutation, inside the lock. Null when stored content
  /// cannot be decoded (fail closed — never rewrite blindly).
  Future<Map<String, dynamic>?> _stateForMutation() async {
    if (_journal != null) return _refresh(locked: true);
    final raw = await _persistence.read();
    if (raw == null || raw.isEmpty) return _migratedState();
    return _decode(raw);
  }

  /// Read view without the writer lock (journal mode: files read under the
  /// shared reader lock). When the archive is absent but an older one
  /// exists, the migration is persisted under the lock first, so every
  /// reader and writer agrees on one mapping. Null when undecodable.
  Future<Map<String, dynamic>?> _readState() async {
    if (_journal != null) return _refresh(locked: false);
    final raw = await _persistence.read();
    if (raw != null && raw.isNotEmpty) return _decode(raw);
    if (!await _hasMigrationInput()) return _empty(0);
    final result = await _persistence.runExclusive(() async {
      final current = await _persistence.read();
      if (current != null && current.isNotEmpty) return _decode(current);
      final migrated = await _migratedState();
      if (migrated != null) await _writeState(migrated);
      return migrated;
    });
    return result.acquired ? result.value : null;
  }

  /// Runs [plan] on the current state inside the lock and commits the delta
  /// it returns (null: nothing to write). [plan] must not change the state.
  /// A delta is `{'r': {key: record json | null}, 's': {key: iso | null},
  /// 'e': epoch}` and lands entirely or not at all.
  Future<StoreWriteResult> _commit(
    ({StoreWriteResult result, Map<String, Object?>? delta}) Function(
      Map<String, dynamic> state,
    )
    plan, {
    Iterable<String> keys = const [],
    Iterable<String> seenKeys = const [],
  }) async {
    final indexed = _indexed;
    if (indexed != null) {
      return _commitIndexed(indexed, plan, keys, seenKeys);
    }
    try {
      final result = await _persistence.runExclusive(() async {
        var state = await _stateForMutation();
        // A lock-free load finishing meanwhile may have replaced the cache
        // with its own (consistent) view: catch that one up instead.
        for (var retry = 0; retry < 3; retry++) {
          if (state == null || _journal == null || identical(state, _state)) {
            break;
          }
          state = await _stateForMutation();
        }
        if (state == null) return StoreWriteResult.failed;
        if (_journal != null && !identical(state, _state)) {
          _invalidate();
          return StoreWriteResult.failed;
        }
        // Where the locked refresh left the log for this state: the append
        // offset (and a failed append's rollback point) belong to it.
        final generation = _generation;
        final start = _offset;
        final planned = plan(state);
        final delta = planned.delta;
        if (delta != null) {
          final journal = _journal;
          if (journal != null) {
            await _append(
              journal,
              state,
              delta,
              generation: generation,
              start: start,
            );
          } else {
            applyJournalDelta(state, delta);
            await _writeState(state);
          }
        }
        return planned.result;
      });
      return result.acquired ? result.value! : StoreWriteResult.failed;
    } on _UnknownOutcome {
      return StoreWriteResult.unknown;
    } catch (_) {
      return StoreWriteResult.failed;
    }
  }

  /// [_commit] on the indexed archive: the write transaction opens there
  /// and returns the rows [plan] reads; [plan] runs here, on that state
  /// (it may consult live caller state); its delta commits there (fsync on
  /// the archive's worker, never on this isolate).
  Future<StoreWriteResult> _commitIndexed(
    IndexedArchiveApi indexed,
    ({StoreWriteResult result, Map<String, Object?>? delta}) Function(
      Map<String, dynamic> state,
    )
    plan,
    Iterable<String> keys,
    Iterable<String> seenKeys,
  ) async {
    int? txn;
    try {
      await _ready();
      final (id, state) = await indexed.begin(keys.toList(), seenKeys.toList());
      txn = id;
      final planned = plan(state);
      final delta = planned.delta;
      if (delta == null) {
        txn = null;
        await indexed.rollback(id);
        return planned.result;
      }
      txn = null;
      await indexed.commit(id, delta);
      return planned.result;
    } on IndexedCommitUnknown {
      return StoreWriteResult.unknown;
    } catch (_) {
      final open = txn;
      if (open != null) {
        try {
          await indexed.rollback(open);
        } catch (_) {}
      }
      return StoreWriteResult.failed;
    }
  }

  static const _noChange = (result: StoreWriteResult.applied, delta: null);

  /// The delta for [changes] (key → new record json, or null: delete):
  /// fields that differ from the stored record, so an update that leaves
  /// the body alone does not rewrite it.
  static ({StoreWriteResult result, Map<String, Object?>? delta})
  _recordsChanged(Map<String, dynamic> state, Map<String, Object?> changes) {
    final delta = recordDelta(
      state['records'] as Map<String, dynamic>,
      changes,
    );
    if (delta.replace.isEmpty && delta.patch.isEmpty) return _noChange;
    return _applied({
      if (delta.replace.isNotEmpty) 'r': delta.replace,
      if (delta.patch.isNotEmpty) 'p': delta.patch,
    });
  }

  static ({StoreWriteResult result, Map<String, Object?>? delta}) _applied(
    Map<String, Object?> delta,
  ) => (result: StoreWriteResult.applied, delta: delta);

  static ArticleRecord? _decodeRecord(
    Map<String, dynamic> state,
    ArticleRef ref,
  ) => _decodeRaw(state['records'][ref.key]);

  static ArticleRecord? _decodeRaw(Object? raw) {
    if (raw is! Map) return null;
    try {
      return ArticleRecord.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      // Corrupt records read as missing rather than crashing callers.
      return null;
    }
  }

  /// Advisory snapshot — callers that write must re-check inside
  /// [writeIfGeneration]/[mutate]; this read is not a consistent base.
  /// Fails closed (returns `null`) on storage errors so unawaited callers
  /// never surface an async exception.
  Future<ArticleRecord?> read(ArticleRef ref) async {
    try {
      final indexed = _indexed;
      if (indexed != null) {
        await _ready();
        return _decodeRaw(await indexed.readRecord(ref.key));
      }
      final state = await _readState();
      return state == null ? null : _decodeRecord(state, ref);
    } catch (_) {
      return null;
    }
  }

  /// Current lifecycle epoch — bumped by [wipeAll]. Units of work capture
  /// this once and pass it as `expectedEpoch` to mutations so nothing
  /// started before a reset can write after it.
  Future<int> currentEpoch() async {
    try {
      final indexed = _indexed;
      if (indexed != null) {
        await _ready();
        return await indexed.epoch();
      }
      final state = await _readState();
      return state == null ? 0 : _epochOf(state);
    } catch (_) {
      return 0;
    }
  }

  /// GC-facing snapshot: live records, quarantined legacy records (their
  /// media stays referenced) and whether the read was fully clean.
  /// `clean == false` means the state was undecodable or an entry was
  /// skipped — a cleanup pass must then treat "unreferenced" as "unknown"
  /// and delete nothing (#40).
  Future<
    ({
      List<ArticleRecord> records,
      List<ArticleRecord> quarantine,
      bool clean,
      Set<ArticleRef> withBody,
    })
  >
  listRecordsForGc() async {
    const unclean = (
      records: <ArticleRecord>[],
      quarantine: <ArticleRecord>[],
      clean: false,
      withBody: <ArticleRef>{},
    );
    final indexed = _indexed;
    if (indexed != null) {
      try {
        await _ready();
        final live = await indexed.listRecords();
        final held = await indexed.listRecords(quarantine: true);
        var clean = true;
        List<ArticleRecord> decodeAll(List<Map<String, Object?>> raws) {
          final result = <ArticleRecord>[];
          for (final raw in raws) {
            final record = _decodeRaw(raw);
            record == null ? clean = false : result.add(record);
          }
          return result;
        }

        return (
          records: decodeAll(live.records),
          quarantine: decodeAll(held.records),
          clean: clean,
          withBody: {
            for (final key in live.withBody) ?ArticleRef.tryParse(key),
          },
        );
      } catch (_) {
        return unclean;
      }
    }
    final Map<String, dynamic>? state;
    try {
      state = await _readState();
    } catch (_) {
      return unclean;
    }
    if (state == null) return unclean;
    var clean = true;
    List<ArticleRecord> decodeAll(String key) {
      final result = <ArticleRecord>[];
      for (final raw in (state![key] as Map).values) {
        if (raw is Map) {
          try {
            result.add(ArticleRecord.fromJson(Map<String, dynamic>.from(raw)));
          } catch (_) {
            clean = false;
          }
        } else {
          clean = false;
        }
      }
      return result;
    }

    final records = decodeAll('records');
    final quarantine = decodeAll('quarantine');
    return (
      records: records,
      quarantine: quarantine,
      clean: clean,
      withBody: {
        for (final r in records)
          if (r.body?.isNotEmpty ?? false) ArticleRef(r.feedUrl, r.id),
      },
    );
  }

  /// Live, owned records that may have preparation work due: the body or a
  /// media piece is not final ([RecordFilter.pendingWork]) — a superset of
  /// the preparation sweep's own check, which keeps the retry times. The
  /// indexed archive filters in its worker (Phase 5 F): records with
  /// nothing to do never cross into this isolate. Fails closed (empty).
  Future<List<ArticleRecord>> listRecordsWithPendingWork() => _listFiltered(
    RecordFilter.pendingWork,
    (r) =>
        !r.tombstoned &&
        r.owners.isNotEmpty &&
        ((r.bodyState != MediaState.ready && r.link.isNotEmpty) ||
            r.media.values.any(
              (e) => e.state != MediaState.ready && e.state != MediaState.gone,
            )),
  );

  /// Live records titled exactly [title] (worker-filtered, as above).
  Future<List<ArticleRecord>> listRecordsTitled(String title) => _listFiltered(
    RecordFilter.titled,
    (r) => !r.tombstoned && r.title == title,
    title: title,
  );

  Future<List<ArticleRecord>> _listFiltered(
    String only,
    bool Function(ArticleRecord record) keep, {
    String? title,
  }) async {
    final indexed = _indexed;
    if (indexed == null) return (await listRecords()).where(keep).toList();
    try {
      await _ready();
      return [
        for (final raw in (await indexed.listRecords(
          only: only,
          title: title,
        )).records)
          ?_decodeRaw(raw),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Every decodable live record. Corrupt entries are skipped — callers
  /// doing media GC must treat "absent here" as "unknown", not "safe to
  /// delete". Fails closed (returns empty) on storage errors. The indexed
  /// archive leaves bodies out (a list never loads every body): read a
  /// record for its body.
  Future<List<ArticleRecord>> listRecords() async {
    final indexed = _indexed;
    if (indexed != null) {
      try {
        await _ready();
        return [
          for (final raw in (await indexed.listRecords()).records)
            ?_decodeRaw(raw),
        ];
      } catch (_) {
        return const [];
      }
    }
    final Map<String, dynamic>? state;
    try {
      state = await _readState();
    } catch (_) {
      return const [];
    }
    if (state == null) return const [];
    final records = <ArticleRecord>[];
    for (final raw in (state['records'] as Map).values) {
      if (raw is Map) {
        try {
          records.add(ArticleRecord.fromJson(Map<String, dynamic>.from(raw)));
        } catch (_) {}
      }
    }
    return records;
  }

  /// Atomically replaces the record of [ref] with [update]'s result inside
  /// the write lock. Returning `null` deletes the record; returning the
  /// unchanged [ArticleRecord] instance skips the write. The stored payload
  /// is coerced to [ref]'s identity so key and payload never diverge.
  ///
  /// [expectedEpoch] fences a unit of work against [wipeAll]: callers capture
  /// [currentEpoch] before starting, and any mutation landing after a reset
  /// sees a different epoch and is rejected — a reset can never resurrect a
  /// record through a queued write.
  Future<StoreWriteResult> mutate(
    ArticleRef ref,
    ArticleRecord? Function(ArticleRecord? current) update, {
    int? expectedEpoch,
  }) async {
    if (ref.id.isEmpty) return StoreWriteResult.rejected;
    return _commit(keys: [ref.key], (state) {
      if (expectedEpoch != null && _epochOf(state) != expectedEpoch) {
        return (result: StoreWriteResult.rejected, delta: null);
      }
      final current = _decodeRecord(state, ref);
      final next = update(current);
      if (identical(next, current)) return _noChange;
      return _recordsChanged(state, {
        ref.key: next?.copyWith(id: ref.id, feedUrl: ref.feedUrl).toJson(),
      });
    });
  }

  /// [mutate] for many records in one critical section: one lock, one read
  /// of the state and at most one write. [update] runs for each of [refs] in
  /// order with that record's current value, under the same contract as
  /// [mutate]'s (null deletes, the unchanged instance skips, the payload is
  /// coerced to the ref's identity). The epoch fence and every failure apply
  /// to the whole batch — it lands entirely or not at all. Refs with an
  /// empty id are skipped.
  Future<StoreWriteResult> mutateMany(
    Iterable<ArticleRef> refs,
    ArticleRecord? Function(ArticleRef ref, ArticleRecord? current) update, {
    int? expectedEpoch,
  }) => _commit(keys: {for (final ref in refs) ref.key}, (state) {
    if (expectedEpoch != null && _epochOf(state) != expectedEpoch) {
      return (result: StoreWriteResult.rejected, delta: null);
    }
    final records = state['records'] as Map<String, dynamic>;
    // Later refs see earlier refs' results, as if applied one by one.
    final changes = <String, Object?>{};
    for (final ref in refs) {
      if (ref.id.isEmpty) continue;
      final current = _decodeRaw(
        changes.containsKey(ref.key) ? changes[ref.key] : records[ref.key],
      );
      final next = update(ref, current);
      if (identical(next, current)) continue;
      changes[ref.key] = next
          ?.copyWith(id: ref.id, feedUrl: ref.feedUrl)
          .toJson();
    }
    return _recordsChanged(state, changes);
  });

  static ArticleRef _refOf(ArticleRecord record) =>
      ArticleRef(record.feedUrl, record.id);

  /// Writes a live record; refuses to overwrite a tombstone — re-creating a
  /// deleted record is a lifecycle transition and must go through [revive].
  Future<StoreWriteResult> write(ArticleRecord record) async {
    var refused = false;
    final result = await mutate(_refOf(record), (current) {
      if (current?.tombstoned == true) {
        refused = true;
        return current;
      }
      return record;
    });
    return result == StoreWriteResult.applied && refused
        ? StoreWriteResult.rejected
        : result;
  }

  /// Re-creates [record] after a tombstone by continuing the generation
  /// sequence, so stale writes fenced to the old generation still lose.
  Future<StoreWriteResult> revive(ArticleRecord record) => mutate(
    _refOf(record),
    (current) => record.copyWith(generation: (current?.generation ?? 0) + 1),
  );

  /// Compare-and-swap: applies [record] only when the stored record exists,
  /// is not tombstoned, still carries [expectedGeneration], and [record]
  /// itself carries that same generation (a generation change is a lifecycle
  /// transition, not a content write). [rejected] means the fence refused;
  /// [failed] means nothing was decided (lock/IO/undecodable state).
  Future<StoreWriteResult> writeIfGeneration(
    ArticleRecord record,
    int expectedGeneration,
  ) async {
    final ref = _refOf(record);
    if (ref.id.isEmpty || record.generation != expectedGeneration) {
      return StoreWriteResult.rejected;
    }
    return _commit(keys: [ref.key], (state) {
      final current = _decodeRecord(state, ref);
      if (current == null ||
          current.tombstoned ||
          current.generation != expectedGeneration) {
        return (result: StoreWriteResult.rejected, delta: null);
      }
      return _recordsChanged(state, {
        ref.key: record.copyWith(id: ref.id).toJson(),
      });
    });
  }

  /// Fences [ref] off: content is dropped, generation bumped, and later
  /// generation-checked writes are rejected. Tombstoning a never-existing
  /// instance still records the fence.
  Future<StoreWriteResult> tombstone(ArticleRef ref, {int? expectedEpoch}) =>
      mutate(
        ref,
        expectedEpoch: expectedEpoch,
        (current) => ArticleRecord(
          id: ref.id,
          feedUrl: ref.feedUrl,
          generation: (current?.generation ?? 0) + 1,
          tombstoned: true,
        ),
      );

  Future<bool> isTombstoned(ArticleRef ref) async =>
      (await read(ref))?.tombstoned ?? false;

  /// Hard-deletes the record only (media GC and firstSeen pruning are
  /// separate lifecycle concerns).
  Future<StoreWriteResult> deleteRecord(ArticleRef ref) =>
      mutate(ref, (_) => null);

  /// Records the earliest first-observation of [ref] inside the write lock;
  /// later observations never overwrite the earliest stored value. Intended
  /// for archived candidates — the `seen` map is not pruned here, so callers
  /// must not stamp every article in every sync.
  Future<StoreWriteResult> recordFirstSeen(
    ArticleRef ref,
    DateTime observedAt, {
    int? expectedEpoch,
  }) async {
    if (ref.id.isEmpty) return StoreWriteResult.rejected;
    final at = observedAt.toUtc();
    return _commit(seenKeys: [ref.key], (state) {
      if (expectedEpoch != null && _epochOf(state) != expectedEpoch) {
        return (result: StoreWriteResult.rejected, delta: null);
      }
      final raw = (state['seen'] as Map<String, dynamic>)[ref.key];
      final existing = raw is String ? DateTime.tryParse(raw)?.toUtc() : null;
      if (existing != null && !existing.isAfter(at)) return _noChange;
      return _applied({
        's': {ref.key: at.toIso8601String()},
      });
    });
  }

  Future<DateTime?> firstSeen(ArticleRef ref) async {
    try {
      final indexed = _indexed;
      if (indexed != null) {
        await _ready();
        final raw = (await indexed.allSeen())[ref.key];
        return raw == null ? null : DateTime.tryParse(raw)?.toUtc();
      }
      final state = await _readState();
      final raw = (state?['seen'] as Map?)?[ref.key];
      return raw is String ? DateTime.tryParse(raw)?.toUtc() : null;
    } catch (_) {
      return null;
    }
  }

  /// Snapshot of every recorded first-observation time, keyed by
  /// [ArticleRef] — one storage read for callers that sort many candidates
  /// at once (temp-cache selection).
  Future<Map<ArticleRef, DateTime>> allFirstSeen() async {
    try {
      final indexed = _indexed;
      if (indexed != null) await _ready();
      final state = indexed != null
          ? {'seen': await indexed.allSeen()}
          : await _readState();
      if (state == null) return const {};
      final result = <ArticleRef, DateTime>{};
      for (final entry in (state['seen'] as Map).entries) {
        final ref = entry.key is String
            ? ArticleRef.tryParse(entry.key as String)
            : null;
        final value = entry.value;
        if (ref != null && value is String) {
          final parsed = DateTime.tryParse(value);
          if (parsed != null) result[ref] = parsed.toUtc();
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  Future<StoreWriteResult> deleteFirstSeen(
    ArticleRef ref, {
    int? expectedEpoch,
  }) async {
    if (ref.id.isEmpty) return StoreWriteResult.rejected;
    return _commit(seenKeys: [ref.key], (state) {
      if (expectedEpoch != null && _epochOf(state) != expectedEpoch) {
        return (result: StoreWriteResult.rejected, delta: null);
      }
      if (!(state['seen'] as Map<String, dynamic>).containsKey(ref.key)) {
        return _noChange;
      }
      return _applied({
        's': {ref.key: null},
      });
    });
  }

  /// Bumps the lifecycle epoch without touching records — the clearCache
  /// fence: any fenced write captured before the bump is rejected, so a
  /// background-isolate registration in flight during the clear cannot
  /// re-add an owner the strip just removed (#40 §1 cross-isolate case).
  /// Records and stamps stay exactly as they were.
  Future<bool> bumpEpoch() async =>
      await _commit((state) => _applied({'e': _nextEpoch(_epochOf(state))})) ==
      StoreWriteResult.applied;

  /// Next epoch value: a timestamp beats every fence captured from any
  /// past era, but never regresses below `previous + 1` — two writes in
  /// the same microsecond must not tie and let a stale fence pass.
  static int _nextEpoch(int previous) {
    final now = DateTime.now().microsecondsSinceEpoch;
    return now > previous ? now : previous + 1;
  }

  /// Wipes every record, quarantined legacy record and observation stamp —
  /// the factory-reset path — including the older archive files, which hold
  /// personal data too. Orphaned media files left behind are the S5 sweep's
  /// job. The lifecycle epoch is bumped so writes carrying a pre-reset fence
  /// are rejected instead of resurrecting content.
  ///
  /// Returns `false` when the lock/write could not be completed even after
  /// one retry — the caller must not report a reset it couldn't enforce.
  Future<bool> wipeAll() async {
    final indexed = _indexed;
    if (indexed != null) {
      // Older archives hold personal data too, whether or not the
      // migration got to them.
      final older = await _wipeOlder?.call() ?? true;
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          // Not through [_ready]: a reset must also clear a database that
          // cannot be opened (corrupt, unsupported, a failed migration) —
          // the archive replaces it with an empty one (Phase 5 C).
          // A timestamp beats any fence captured before, as below.
          final current = await indexed.epoch().catchError((_) => 0);
          await indexed.reset(_nextEpoch(current));
          // The archive is empty and active now: let operations resume
          // (a permanent failure latched before no longer holds).
          _indexedReady = null;
          return older;
        } catch (_) {}
      }
      return false;
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final result = await _persistence.runExclusive(() async {
          // A timestamp, not a counter: the pre-wipe state may be corrupt
          // or absent, and any fence captured from it must still lose —
          // only a monotonically fresh value guarantees that.
          int epochIn(String? raw, int schema) {
            final decoded = _tryDecode(raw, schema: schema);
            return decoded == null ? 0 : _epochOf(decoded);
          }

          final previous = _previous;
          final previousRaw = await previous?.read();
          final legacy = _legacy;
          final legacyRaw = await legacy?.read();
          final journal = _journal;
          var current = 0;
          var generation = 0;
          if (journal != null) {
            final load = await journal.loadJournal(schema: schemaVersion);
            final state = load.state;
            current = state == null ? 0 : _epochOf(state);
            generation = (load.logGeneration ?? 0) > load.generation
                ? load.logGeneration!
                : load.generation;
          } else {
            current = epochIn(await _persistence.read(), schemaVersion);
          }
          final epoch = _nextEpoch(
            [
              current,
              epochIn(previousRaw, schemaVersion),
              epochIn(legacyRaw, legacySchemaVersion),
            ].reduce((a, b) => a > b ? a : b),
          );
          if (journal != null) {
            // First an empty log of the current generation: a reset cut
            // between the snapshot and the log below then leaves a log
            // exactly one generation behind (stale, ignored) — never a
            // damaged or older one, which would fail the archive closed.
            await journal.replaceLog(journalHeader(generation));
            await _publish(journal, _empty(epoch), generation + 1);
          } else {
            await _persistence.write(jsonEncode(_empty(epoch)));
          }
          if (previous != null &&
              previousRaw != null &&
              previousRaw.isNotEmpty) {
            await previous.write(jsonEncode(_empty(epoch)));
          }
          if (legacy != null && legacyRaw != null && legacyRaw.isNotEmpty) {
            await legacy.write(
              jsonEncode({
                'schema': legacySchemaVersion,
                'records': <String, dynamic>{},
                'seen': <String, dynamic>{},
                'epoch': 0,
              }),
            );
          }
          return true;
        });
        if (result.acquired) {
          if (result.value != true) return false;
          await _wipeLeftovers?.call();
          return true;
        }
      } catch (_) {
        _invalidate();
        // Retry once below; a second failure reports honestly.
      }
    }
    return false;
  }
}

/// The persistence slot of an indexed store: never used.
class _NoPersistence implements ObservedArticlePersistence {
  const _NoPersistence();

  @override
  Future<String?> read() => throw StateError('indexed archive');

  @override
  Future<void> write(String value) => throw StateError('indexed archive');

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(Future<T> Function() action) =>
      throw StateError('indexed archive');
}
