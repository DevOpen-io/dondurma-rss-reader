import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:hive_ce/hive.dart';

import 'archive_journal.dart';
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
  });

  final File stateFile;
  final Duration lockTimeout;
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

  @override
  Future<JournalLoad> loadJournal({required int schema}) async {
    final snapshotPath = stateFile.path;
    final logPath = logFile.path;
    if (await _large()) {
      return Isolate.run(
        () => _loadJournalFiles(snapshotPath, logPath, schema),
      );
    }
    return _loadJournalFiles(snapshotPath, logPath, schema);
  }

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
      final large = await file.exists() && await file.length() >= offloadBytes;
      return large ? Isolate.run(job) : job();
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
      await File('${directory.path}/$ownerName').delete();
      await directory.delete();
      return true;
    } on FileSystemException {
      return false;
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

Future<JournalLoad> _loadJournalFiles(
  String snapshotPath,
  String logPath,
  int schema,
) async {
  final snapshot = File(snapshotPath);
  final log = File(logPath);
  final text = await snapshot.exists() ? await snapshot.readAsString() : null;
  final bytes = await log.exists() ? await log.readAsBytes() : null;
  return loadJournalState(text, bytes, schema: schema);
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
    this.pollDelay = const Duration(milliseconds: 2),
  });

  final Duration pollDelay;
  Future<void> _tail = Future<void>.value();

  File get kernelLockFile => File('${stateFile.path}.flock');

  @override
  Future<ExclusiveResult<T>> runExclusive<T>(
    Future<T> Function() action,
  ) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      await previous;
      await stateFile.parent.create(recursive: true);
      final handle = LifecycleMutexBindings().open(kernelLockFile.path);
      try {
        final stopwatch = Stopwatch()..start();
        while (!handle.tryAcquire()) {
          if (stopwatch.elapsed >= lockTimeout) {
            return ExclusiveResult<T>.timeout();
          }
          await Future<void>.delayed(pollDelay);
        }
        return ExclusiveResult<T>.acquired(await action());
      } finally {
        handle.close();
      }
    } finally {
      done.complete();
    }
  }
}
