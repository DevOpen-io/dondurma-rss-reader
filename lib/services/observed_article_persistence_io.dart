import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:hive_ce/hive.dart';
import 'package:meta/meta.dart';

import 'archive_journal.dart';
import 'indexed_archive.dart';
import 'lifecycle_mutex.dart';
import 'observed_article_persistence.dart';

ObservedArticlePersistence createObservedArticlePersistence(
  Box box, {
  String fileSuffix = '.observed-articles.json',
}) {
  final boxPath = box.path;
  if (boxPath == null || boxPath.isEmpty) {
    throw StateError(
      'Observed article storage requires a file-backed Hive box.',
    );
  }
  return FileObservedArticlePersistence(stateFile: File('$boxPath$fileSuffix'));
}

/// The indexed (SQLite) article archive beside [box] — Phase 4 candidate
/// (ADR-003), not selected in production builds.
IndexedArchiveApi? createIndexedArchive(Box box) {
  final boxPath = box.path;
  if (boxPath == null || boxPath.isEmpty) {
    throw StateError('Article archive requires a file-backed Hive box.');
  }
  return IndexedArchive(path: '$boxPath$indexedArchiveSuffix');
}

/// File name suffix of the indexed archive beside the `feeds` box.
const indexedArchiveSuffix = '.article-archive.db';

/// What decides the authoritative backend at startup (Phase 5 A): a
/// database (or its WAL) at [dbPath] makes the indexed archive
/// authoritative whatever the build flag says; a recorded permanent
/// migration failure of the current migration code keeps the journal.
({bool present, bool migrationBlocked}) probeIndexedArchive(String dbPath) {
  bool exists(String p) {
    try {
      return File(p).existsSync();
    } catch (_) {
      // Unknown is not absent: an unreadable path counts as present, so
      // the archive fails closed instead of a new journal starting.
      return true;
    }
  }

  final present = exists(dbPath) || exists('$dbPath-wal');
  var blocked = false;
  final marker = File('$dbPath$migrationFailedSuffix');
  if (!present && exists(marker.path)) {
    try {
      final decoded = jsonDecode(marker.readAsStringSync());
      blocked =
          decoded is Map && decoded['code'] == IndexedArchive.migrationCode;
    } catch (_) {
      blocked = true;
    }
  }
  return (present: present, migrationBlocked: blocked);
}

/// Factory reset in a journal-backed build: what an earlier indexed build
/// left beside [dbPath] — a half-built migration database (a copy of the
/// user's articles), a recorded migration failure, journals kept aside.
Future<void> deleteIndexedLeftovers(String dbPath) async {
  final db = File(dbPath);
  final name = db.uri.pathSegments.last;
  final prefix = name.substring(0, name.lastIndexOf('.') + 1);
  for (final suffix in const ['', '-wal', '-shm', '-journal']) {
    final f = File('$dbPath.migrating$suffix');
    if (f.existsSync()) await f.delete();
  }
  final marker = File('$dbPath$migrationFailedSuffix');
  if (marker.existsSync()) await marker.delete();
  if (!db.parent.existsSync()) return;
  await for (final e in db.parent.list()) {
    final n = e.uri.pathSegments.last;
    if (e is File && n.startsWith(prefix) && n.contains('.orphan-')) {
      await e.delete();
    }
  }
}

/// The journaled article archive's persistence: a kernel-locked file with
/// an append-only log beside it (ADR-002).
ObservedArticlePersistence createArchivePersistence(
  Box box, {
  required String fileSuffix,
}) {
  final boxPath = box.path;
  if (boxPath == null || boxPath.isEmpty) {
    throw StateError('Article archive requires a file-backed Hive box.');
  }
  return KernelLockedArchivePersistence(stateFile: File('$boxPath$fileSuffix'));
}

class FileObservedArticlePersistence
    implements ObservedArticlePersistence, ArchiveJournal {
  FileObservedArticlePersistence({
    required this.stateFile,
    this.lockTimeout = const Duration(seconds: 2),
    this.retryDelay = const Duration(milliseconds: 20),
    this.staleLockAge = const Duration(minutes: 2),
    this.afterLockAcquired,
    this.readTimeout = const Duration(seconds: 10),
    int Function(String directory)? freeSpace,
  }) : _freeSpace = freeSpace;

  final File stateFile;
  final Duration lockTimeout;

  /// How long a reader that has no cached view waits for writers.
  final Duration readTimeout;

  final int Function(String directory)? _freeSpace;

  /// Maintenance that writes a new copy of the archive (migration,
  /// compaction) first checks that the copy fits beside the old files,
  /// with this much to spare; otherwise it refuses before writing.
  static const int spareBytes = 8 * 1024 * 1024;

  /// Throws when fewer than [needed] + [spareBytes] bytes are free on the
  /// archive's volume. A volume that cannot report its free space is not
  /// refused (the write itself still fails safely on a full disk).
  void _ensureSpace(int needed) {
    final directory = stateFile.parent.path;
    int free;
    try {
      free = (_freeSpace ?? LifecycleMutexBindings().freeBytes)(directory);
    } on FileSystemException {
      return;
    }
    if (free < needed + spareBytes) {
      throw FileSystemException(
        'Not enough space for archive maintenance '
        '(free $free, needed ${needed + spareBytes})',
        directory,
      );
    }
  }

  final Duration retryDelay;

  /// A lock file older than this is presumed orphaned (its owner was killed)
  /// and may be stolen. Comfortably above [lockTimeout] so a live holder's
  /// fresh lock is never stolen.
  final Duration staleLockAge;

  /// Test seam used to hold the critical section after ownership is acquired.
  final Future<void> Function()? afterLockAcquired;

  File get lockFile => File('${stateFile.path}.lock');

  // A populated directory can be claimed by atomic rename but cannot be
  // overwritten or removed by another contender's stale cleanup. Keep the
  // existing lock file inside this protocol for legacy-lock recovery.
  Directory get _guardDirectory => Directory('${lockFile.path}.guard');

  static int _tokenCounter = 0;

  String _newToken() {
    final random = Random.secure().nextInt(1 << 32);
    return '${DateTime.now().microsecondsSinceEpoch}-${_tokenCounter++}-$random';
  }

  @override
  Future<String?> read() async {
    if (!await stateFile.exists()) return null;
    return stateFile.readAsString();
  }

  @override
  Future<void> write(String value) async {
    await stateFile.parent.create(recursive: true);
    final token = _newToken();
    final temp = File('${stateFile.path}.tmp.$token');
    try {
      await temp.writeAsString(value, flush: true);
      await temp.rename(stateFile.path);
    } finally {
      if (await temp.exists()) {
        await temp.delete();
      }
    }
  }

  File get logFile => File('${stateFile.path}.log');

  /// Archives at least this large are decoded and compacted in a helper
  /// isolate: the UI isolate only receives the decoded state.
  static const int offloadBytes = 256 * 1024;

  Future<bool> _large() async {
    try {
      return await stateFile.length() + await logFile.length() >= offloadBytes;
    } on FileSystemException {
      return (await stateFile.exists()) &&
          await stateFile.length() >= offloadBytes;
    }
  }

  /// The kernel reader lock's file, taken inside a helper isolate around
  /// the file reads alone; null: this persistence has no reader lock, so
  /// [loadJournal] runs entirely under [runShared].
  String? get _readerLockPath => null;

  @override
  Future<JournalLoad> loadJournal({
    required int schema,
    bool shared = false,
  }) async {
    final lockPath = shared ? _readerLockPath : null;
    final job = _loadJob(
      stateFile.path,
      logFile.path,
      schema,
      lockPath,
      readTimeout,
    );
    Future<JournalLoad> load() async =>
        await _large() ? Isolate.run(job) : job();
    if (!shared || lockPath != null) return load();
    final result = await runShared(load, wait: true);
    if (!result.acquired) {
      throw FileSystemException('Archive reader lock busy', stateFile.path);
    }
    return result.value!;
  }

  /// Without a kernel lock a reader excludes writers the only way this
  /// persistence can: the writers' own lock.
  @override
  Future<ExclusiveResult<T>> runShared<T>(
    Future<T> Function() action, {
    required bool wait,
    Duration? budget,
  }) => runExclusive(action);

  @override
  Future<({bool exists, int? generation})> readSnapshotGeneration() async {
    final RandomAccessFile file;
    try {
      file = await stateFile.open();
    } on FileSystemException {
      if (await stateFile.exists()) rethrow;
      return (exists: false, generation: null);
    }
    try {
      final head = await file.read(journalHeadBytes);
      if (head.isEmpty) return (exists: false, generation: null);
      return (
        exists: true,
        generation: snapshotGenerationOf(String.fromCharCodes(head)),
      );
    } finally {
      await file.close();
    }
  }

  @override
  Future<({int? generation, Uint8List bytes, int length})?> readLogTail(
    int from,
  ) async {
    final RandomAccessFile file;
    try {
      file = await logFile.open();
    } on FileSystemException {
      if (await logFile.exists()) rethrow;
      return null;
    }
    try {
      final length = await file.length();
      final head = await file.read(min(length, journalHeadBytes));
      final start = min(from, length);
      await file.setPosition(start);
      final bytes = await file.read(length - start);
      return (
        generation: readJournalHeader(head)?.generation,
        bytes: bytes,
        length: length,
      );
    } finally {
      await file.close();
    }
  }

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
  }) async {
    final snapshotPath = stateFile.path;
    final logPath = logFile.path;
    if (previous is FileObservedArticlePersistence) {
      final previousPath = previous.stateFile.path;
      Future<
        ({
          bool absent,
          Map<String, dynamic>? state,
          int snapshotBytes,
          int logLength,
        })
      >
      job() async {
        final file = File(previousPath);
        final text = await file.exists() ? await file.readAsString() : null;
        return _adopt(text, snapshotPath, logPath, schema, generation);
      }

      final file = previous.stateFile;
      final size = await file.exists() ? await file.length() : 0;
      // The new snapshot is about the old archive's size, written beside it.
      if (size > 0) _ensureSpace(size);
      return size >= offloadBytes ? Isolate.run(job) : job();
    }
    return _adopt(
      await previous.read(),
      snapshotPath,
      logPath,
      schema,
      generation,
    );
  }

  @override
  Future<({Map<String, Object?>? delta, int end, JournalTail tail, int frames})>
  foldLogTail(Uint8List bytes) => Isolate.run(_foldJob(bytes));

  @override
  Future<void> syncDirectory() async =>
      LifecycleMutexBindings().syncDirectory(stateFile.parent.path);

  @override
  Future<void> appendLog(Uint8List frame) async {
    final file = await logFile.open(mode: FileMode.append);
    try {
      await file.writeFrom(frame);
      await file.flush();
    } finally {
      await file.close();
    }
  }

  @override
  Future<void> truncateLog(int length) async {
    final file = await logFile.open(mode: FileMode.append);
    try {
      await file.truncate(length);
      await file.flush();
    } finally {
      await file.close();
    }
  }

  @override
  Future<void> replaceLog(Uint8List header) =>
      _replaceDurably(logFile.path, header);

  @override
  Future<void> publishJournal(String snapshot, Uint8List header) async {
    await _replaceDurably(stateFile.path, utf8.encode(snapshot));
    await replaceLog(header);
  }

  @override
  Future<({int snapshotBytes, int logLength})> compactJournal({
    required int schema,
    required int generation,
  }) async {
    final snapshotPath = stateFile.path;
    final logPath = logFile.path;
    // The new snapshot is written while the old one and the log still
    // exist. Its size is unknown before encoding; the current snapshot is
    // the estimate (logs mostly rewrite records, they rarely add size).
    // Demanding snapshot + log would refuse forever the very compaction
    // that frees the log's space. An underestimate fails safely (ENOSPC:
    // the temp is removed, nothing committed is touched).
    _ensureSpace(await _fileLength(stateFile));
    Future<({int snapshotBytes, int logLength})> job() =>
        _compactJournalFiles(snapshotPath, logPath, schema, generation);
    return await _large() ? Isolate.run(job) : job();
  }

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(
    Future<T> Function() action,
  ) async {
    await stateFile.parent.create(recursive: true);
    final stopwatch = Stopwatch()..start();

    while (true) {
      // A retry publishes a different owner marker, so a delayed recovery
      // from an earlier attempt cannot remove this attempt's fresh guard.
      final token = _newToken();
      var acquired = false;
      var guardAcquired = false;
      try {
        await _acquireGuard(token);
        guardAcquired = true;
        await lockFile.create(exclusive: true);
        acquired = true;
        await lockFile.writeAsString(
          '$token\n${DateTime.now().toUtc().toIso8601String()}',
          flush: true,
        );
        await afterLockAcquired?.call();
        return ExclusiveResult<T>.acquired(await action());
      } on FileSystemException {
        if (acquired) rethrow;
        // Fail closed: a lock that vanished between the failed create and
        // this check, or any persistent error, surfaces as a timeout — never
        // as an exception escaping the bool-style contract of callers.
        if (guardAcquired) {
          // All file-lock acquisition, recovery and release now hold the
          // same guard. A stale decision cannot unlink a newer owner's lock.
          if (await _stealIfStale()) continue;
        } else {
          if (await _recoverStaleGuard()) continue;
        }
        if (stopwatch.elapsed >= lockTimeout) {
          return ExclusiveResult<T>.timeout();
        }
        await Future<void>.delayed(retryDelay);
      } finally {
        try {
          if (acquired) await _releaseOwnedLock(token);
        } finally {
          if (guardAcquired) {
            await _removeGuardOwner(_guardDirectory, 'owner-$token');
          }
        }
      }
    }
  }

  Future<void> _acquireGuard(String token) async {
    final candidate = Directory('${_guardDirectory.path}.$token');
    final ownerName = 'owner-$token';
    try {
      await candidate.create();
      await File(
        '${candidate.path}/$ownerName',
      ).writeAsString(DateTime.now().toUtc().toIso8601String(), flush: true);
      // POSIX rename refuses to replace a non-empty directory; Windows
      // refuses an existing destination. The owner marker is present before
      // publication, so no contender can replace an active guard.
      await candidate.rename(_guardDirectory.path);
    } finally {
      // After a successful rename this path is absent. After a failed rename
      // it contains only this attempt's marker, never another owner's data.
      await _removeGuardOwner(candidate, ownerName);
    }
  }

  Future<bool> _recoverStaleGuard() async {
    try {
      final entries = await _guardDirectory.list(followLinks: false).toList();
      if (entries.isEmpty) {
        // A writer died after removing its marker. A concurrently published
        // fresh guard is non-empty, making this non-recursive delete fail.
        await _guardDirectory.delete();
        return true;
      }
      if (entries.length != 1 || entries.single is! File) return false;
      final owner = entries.single as File;
      final name = owner.path.split(Platform.pathSeparator).last;
      if (!RegExp(r'^owner-[0-9]+-[0-9]+-[0-9]+$').hasMatch(name)) {
        return false;
      }
      final stamped = DateTime.tryParse(await owner.readAsString())?.toUtc();
      if (stamped == null ||
          DateTime.now().toUtc().difference(stamped) <= staleLockAge) {
        return false;
      }
      return await _removeGuardOwner(_guardDirectory, name);
    } on FileSystemException {
      return false;
    }
  }

  Future<bool> _removeGuardOwner(Directory directory, String ownerName) async {
    try {
      // Delete only the snapshotted owner's unique marker. If another
      // contender already recovered/replaced the directory this fails; if it
      // replaces the now-empty directory afterwards, the non-recursive
      // directory delete fails because the new marker keeps it non-empty.
      await _deleteMarker(File('${directory.path}/$ownerName'));
      await directory.delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Windows refuses to delete a file another handle has open, and
  /// [_recoverStaleGuard] reads a guard's marker without holding the guard.
  /// Swallowing that refusal left a fresh marker behind that no contender
  /// may steal before [staleLockAge], so every writer timed out. A reader
  /// closes the marker within milliseconds: retry such a refusal briefly.
  /// Any other error, a missing marker included, ends the attempt at once.
  static Future<void> _deleteMarker(File marker) async {
    for (var attempt = 1; ; attempt++) {
      try {
        await marker.delete();
        return;
      } on FileSystemException catch (e) {
        final code = e.osError?.errorCode;
        // ERROR_SHARING_VIOLATION (32); ERROR_ACCESS_DENIED (5).
        if (!Platform.isWindows || (code != 32 && code != 5) || attempt >= 50) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    }
  }

  /// Deletes the lock file when its embedded timestamp (or mtime fallback)
  /// is older than [staleLockAge]. Returns true so the caller retries the
  /// exclusive create immediately. Only called while holding the guard.
  Future<bool> _stealIfStale() async {
    try {
      if (!await lockFile.exists()) return false;
      DateTime stamped;
      try {
        final lines = (await lockFile.readAsString()).split('\n');
        stamped =
            DateTime.tryParse(lines.length > 1 ? lines[1] : '')?.toUtc() ??
            (await lockFile.lastModified()).toUtc();
      } on FileSystemException {
        return false;
      }
      if (DateTime.now().toUtc().difference(stamped) <= staleLockAge) {
        return false;
      }
      await lockFile.delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> _releaseOwnedLock(String token) async {
    try {
      if (!await lockFile.exists()) return;
      final contents = await lockFile.readAsString();
      if (contents.split('\n').first == token) {
        await lockFile.delete();
      }
    } on FileSystemException {
      // Fail closed. Runtime contenders never steal an unreadable/orphan lock.
    }
  }
}

Future<int> _fileLength(File file) async {
  try {
    return await file.length();
  } on FileSystemException {
    return 0;
  }
}

String _tempToken() =>
    '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';

Future<void> _replaceBytes(String path, List<int> bytes) async {
  final temp = File('$path.tmp.${_tempToken()}');
  try {
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(path);
  } finally {
    if (await temp.exists()) await temp.delete();
  }
}

/// [_replaceBytes], then the directory entry made durable: a journal file's
/// name must survive a power loss before anything is appended to it or
/// before the next file of the publication is replaced.
Future<void> _replaceDurably(String path, List<int> bytes) async {
  await _replaceBytes(path, bytes);
  LifecycleMutexBindings().syncDirectory(File(path).parent.path);
}

Future<
  ({bool absent, Map<String, dynamic>? state, int snapshotBytes, int logLength})
>
_adopt(
  String? text,
  String snapshotPath,
  String logPath,
  int schema,
  int generation,
) async {
  if (text == null || text.isEmpty) {
    return (absent: true, state: null, snapshotBytes: 0, logLength: 0);
  }
  final state = decodeArchiveState(text, schema: schema);
  if (state == null) {
    return (absent: false, state: null, snapshotBytes: 0, logLength: 0);
  }
  final snapshot = encodeArchiveSnapshot(state, generation);
  final header = journalHeader(generation);
  await _replaceDurably(snapshotPath, utf8.encode(snapshot));
  await _replaceDurably(logPath, header);
  return (
    absent: false,
    state: state,
    snapshotBytes: snapshot.length,
    logLength: header.length,
  );
}

/// A fold job holding only [bytes], so it can be sent to a helper isolate.
({Map<String, Object?>? delta, int end, JournalTail tail, int frames})
Function()
_foldJob(Uint8List bytes) =>
    () => foldJournalFrames(bytes);

/// A load job whose closure holds nothing but its arguments, so it can be
/// sent to a helper isolate.
Future<JournalLoad> Function() _loadJob(
  String snapshotPath,
  String logPath,
  int schema,
  String? sharedLock,
  Duration timeout,
) =>
    () => _loadJournalFiles(
      snapshotPath,
      logPath,
      schema,
      sharedLock: sharedLock,
      timeout: timeout,
    );

/// Reads snapshot and log — under the kernel reader lock [sharedLock] when
/// given, released before decoding.
Future<JournalLoad> _loadJournalFiles(
  String snapshotPath,
  String logPath,
  int schema, {
  String? sharedLock,
  Duration timeout = Duration.zero,
}) async {
  Future<(String?, Uint8List?)> read() async {
    final snapshot = File(snapshotPath);
    final log = File(logPath);
    final text = await snapshot.exists() ? await snapshot.readAsString() : null;
    final bytes = await log.exists() ? await log.readAsBytes() : null;
    return (text, bytes);
  }

  final (String?, Uint8List?) files;
  if (sharedLock == null) {
    files = await read();
  } else {
    final result = await _underReaderLock(sharedLock, read, wait: timeout);
    if (!result.acquired) {
      throw FileSystemException('Archive reader lock busy', sharedLock);
    }
    files = result.value!;
  }
  return loadJournalState(files.$1, files.$2, schema: schema);
}

const Duration _readerPoll = Duration(milliseconds: 2);

/// Writer-preferring reader lock. A writer holds the gate `<lockPath>.gate`
/// exclusively while it waits for and holds [lockPath]; a reader holds the
/// gate shared only until it holds [lockPath] shared. So a waiting writer
/// keeps new readers out, and readers cannot starve it by overlapping.
String _gatePath(String lockPath) => '$lockPath.gate';

/// How long a waiting reader yields to writers before it competes for the
/// gate itself (exclusively, like a writer). Writer priority stops readers
/// from starving writers; this stops a stream of writers from starving a
/// reader: once escalated, it wins the gate in turn with the writers.
const Duration _readerEscalation = Duration(milliseconds: 20);

/// Longest a queued writer waits for readers of its own isolate.
const Duration _readerYield = Duration(milliseconds: 50);

/// Runs [action] holding [lockPath] shared; polls for up to [wait] (zero:
/// one attempt) while a writer holds or waits for it.
Future<ExclusiveResult<T>> _underReaderLock<T>(
  String lockPath,
  Future<T> Function() action, {
  required Duration wait,
}) async {
  final bindings = LifecycleMutexBindings();
  final stopwatch = Stopwatch()..start();
  var waiting = false;
  try {
    while (true) {
      final result = await _tryReader(
        bindings,
        lockPath,
        action,
        escalate: stopwatch.elapsed >= _readerEscalation,
      );
      if (result != null) return result;
      if (stopwatch.elapsed >= wait) return ExclusiveResult<T>.timeout();
      if (!waiting) {
        waiting = true;
        _ReaderIntent.enter(lockPath);
      }
      await Future<void>.delayed(_readerPoll);
    }
  } finally {
    if (waiting) _ReaderIntent.leave(lockPath);
  }
}

/// Readers of this isolate now waiting for [lockPath]: lets a test hand the
/// lock over once a reader waits, instead of guessing when it does.
@visibleForTesting
int waitingReaders(String lockPath) => _ReaderIntent._waiting[lockPath] ?? 0;

/// Readers of this isolate waiting for a lock. Writers of this isolate
/// queued behind each other let them in first (for a bounded time): with
/// coarse timers (Windows: ~15 ms) a reader's poll would otherwise keep
/// missing the moment between two queued writes.
abstract final class _ReaderIntent {
  static final _waiting = <String, int>{};
  static final _left = <String, Completer<void>>{};

  static void enter(String path) => _waiting[path] = (_waiting[path] ?? 0) + 1;

  static void leave(String path) {
    final n = (_waiting[path] ?? 1) - 1;
    if (n <= 0) {
      _waiting.remove(path);
    } else {
      _waiting[path] = n;
    }
    _left.remove(path)?.complete();
  }

  /// Waits, at most [limit], while readers of this isolate wait for [path].
  static Future<void> yieldTo(String path, Duration limit) async {
    final deadline = DateTime.now().add(limit);
    while ((_waiting[path] ?? 0) > 0) {
      final left = DateTime.now().isAfter(deadline)
          ? Duration.zero
          : deadline.difference(DateTime.now());
      if (left == Duration.zero) return;
      try {
        await (_left[path] ??= Completer<void>()).future.timeout(left);
      } on TimeoutException {
        return;
      }
    }
  }
}

/// One attempt at the reader lock; null when a writer holds or awaits it.
/// [escalate]: compete for the gate exclusively, like a writer.
Future<ExclusiveResult<T>?> _tryReader<T>(
  LifecycleMutexBindings bindings,
  String lockPath,
  Future<T> Function() action, {
  required bool escalate,
}) async {
  final gate = bindings.open(_gatePath(lockPath));
  LifecycleMutexHandle? handle;
  try {
    if (escalate ? gate.tryAcquire() : gate.tryAcquireShared()) {
      final main = bindings.open(lockPath);
      // A writer holds the gate while it holds the lock, so with the gate
      // held this only fails on an error.
      if (main.tryAcquireShared()) {
        handle = main;
      } else {
        main.close();
      }
    }
  } finally {
    gate.close();
  }
  if (handle == null) return null;
  try {
    return ExclusiveResult<T>.acquired(await action());
  } finally {
    handle.close();
  }
}

Future<({int snapshotBytes, int logLength})> _compactJournalFiles(
  String snapshotPath,
  String logPath,
  int schema,
  int generation,
) async {
  final load = await _loadJournalFiles(snapshotPath, logPath, schema);
  final state = load.state;
  if (state == null || load.tail == JournalTail.corrupt) {
    throw const FileSystemException('Archive journal is undecodable');
  }
  final snapshot = encodeArchiveSnapshot(state, generation);
  final header = journalHeader(generation);
  await _replaceDurably(snapshotPath, utf8.encode(snapshot));
  await _replaceDurably(logPath, header);
  return (snapshotBytes: snapshot.length, logLength: header.length);
}

/// [FileObservedArticlePersistence] serialized by a kernel lock: flock(2)
/// on POSIX, LockFileEx on Windows ([LifecycleMutexBindings]). The kernel
/// releases it when its holder dies, so there is no stale-lock recovery,
/// and acquiring it writes nothing. Callers of one instance queue in
/// memory before contending for the kernel lock. The lock file is never
/// renamed or deleted.
class KernelLockedArchivePersistence extends FileObservedArticlePersistence {
  KernelLockedArchivePersistence({
    required super.stateFile,
    super.lockTimeout,
    super.readTimeout,
    super.freeSpace,
    this.pollDelay = const Duration(milliseconds: 2),
  });

  final Duration pollDelay;
  Future<void> _tail = Future<void>.value();

  /// Writers of this instance queued or running.
  int _queued = 0;

  File get kernelLockFile => File('${stateFile.path}.flock');

  @override
  String get _readerLockPath => kernelLockFile.path;

  bool _swept = false;

  /// Deletes temporary copies of the snapshot or log left by a holder that
  /// died between writing and renaming them. Safe under the kernel lock:
  /// every such file is created and then renamed or deleted inside one
  /// exclusive section, so while this instance holds the lock none is in
  /// use, and no load or recovery ever reads one (only the snapshot and
  /// the log are trusted). Runs once per instance.
  Future<void> _removeAbandonedTemporaries() async {
    final name = stateFile.uri.pathSegments.last;
    final abandoned = RegExp(
      '^${RegExp.escape(name)}(\\.log)?\\.tmp\\.[0-9]+-[0-9]+(-[0-9]+)?\$',
    );
    try {
      await for (final entry in stateFile.parent.list(followLinks: false)) {
        if (entry is! File) continue;
        if (!abandoned.hasMatch(entry.uri.pathSegments.last)) continue;
        try {
          await entry.delete();
        } on FileSystemException {
          // Retried by the next instance.
        }
      }
    } on FileSystemException {
      // The directory is unreadable; nothing is lost by skipping.
    }
  }

  /// Readers do not queue behind this instance's writers: they take the
  /// shared kernel lock directly, so a busy writer (of any isolate) makes a
  /// non-waiting reader fall back to its cached committed view.
  @override
  Future<ExclusiveResult<T>> runShared<T>(
    Future<T> Function() action, {
    required bool wait,
    Duration? budget,
  }) async {
    if (!await stateFile.parent.exists()) {
      await stateFile.parent.create(recursive: true);
    }
    return _underReaderLock(
      kernelLockFile.path,
      action,
      wait: wait ? budget ?? readTimeout : Duration.zero,
    );
  }

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(
    Future<T> Function() action,
  ) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    final queued = _queued++ > 0;
    try {
      await previous;
      // Queued behind another writer of this instance: hand the lock over
      // through an event-loop turn. Resumed as a microtask, the next writer
      // would retake the lock before any waiting reader's poll could run,
      // so a burst of writes from one isolate would starve its readers.
      if (queued) {
        await Future<void>.delayed(Duration.zero);
        // Readers of this isolate waiting for the lock go first, for a
        // bounded time (writers are not starved either).
        await _ReaderIntent.yieldTo(kernelLockFile.path, _readerYield);
      }
      await stateFile.parent.create(recursive: true);
      final bindings = LifecycleMutexBindings();
      // Gate first: it stops new readers while this writer waits for the
      // ones still reading ([_underReaderLock]).
      final gate = bindings.open(_gatePath(kernelLockFile.path));
      final handle = bindings.open(kernelLockFile.path);
      try {
        final stopwatch = Stopwatch()..start();
        while (!gate.tryAcquire()) {
          if (stopwatch.elapsed >= lockTimeout) {
            return ExclusiveResult<T>.timeout();
          }
          await Future<void>.delayed(pollDelay);
        }
        while (!handle.tryAcquire()) {
          if (stopwatch.elapsed >= lockTimeout) {
            return ExclusiveResult<T>.timeout();
          }
          await Future<void>.delayed(pollDelay);
        }
        if (!_swept) {
          _swept = true;
          await _removeAbandonedTemporaries();
        }
        return ExclusiveResult<T>.acquired(await action());
      } finally {
        handle.close();
        gate.close();
      }
    } finally {
      _queued--;
      done.complete();
    }
  }
}
