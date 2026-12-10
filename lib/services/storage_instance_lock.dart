import 'dart:io';

import 'lifecycle_mutex.dart';

/// One desktop process per storage root (TH-024).
///
/// An exclusive, nonblocking OS lock on `<root>/instance.lock` through the
/// lifecycle mutex backend (flock on POSIX, LockFileEx on Windows). The owner
/// holds it for the rest of the process: exit or a crash releases it in the
/// kernel, so no stale owner outlives its process. Only the UI isolate
/// claims it before opening storage; other isolates of the owning process
/// never take it. It is a separate file from `lifecycle/publication.lock`,
/// whose per-open mutex it must not share.
///
/// Pure Dart (no Flutter) so real-process tests can run it with `dart run`.
abstract final class StorageInstanceLock {
  static const fileName = 'instance.lock';

  static LifecycleMutexHandle? _held;
  static String? _heldRoot;

  /// True when this process owns [root] (now or already); false when
  /// another process does. Throws [FileSystemException] when the lock file
  /// cannot be created or locked — the caller must then not open storage.
  static bool tryAcquire(String root) {
    if (_held != null) {
      if (_heldRoot == root) return true;
      throw StateError('Process already owns storage at $_heldRoot');
    }
    Directory(root).createSync(recursive: true);
    final handle = LifecycleMutexBindings().open('$root/$fileName');
    final bool acquired;
    try {
      acquired = handle.tryAcquire();
    } catch (_) {
      handle.close();
      rethrow;
    }
    if (!acquired) {
      handle.close();
      return false;
    }
    // Never closed: kept reachable so its finalizer cannot release the lock.
    _held = handle;
    _heldRoot = root;
    return true;
  }
}
