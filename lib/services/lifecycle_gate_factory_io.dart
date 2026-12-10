import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'lifecycle_coordinator.dart';
import 'storage_instance_lock.dart';

/// The journal and mutex live in application support storage, outside every
/// reset target (Hive boxes, sidecars, the media pool).
Future<LifecycleGate> openPlatformLifecycleGate() async {
  final support = await getApplicationSupportDirectory();
  final coordinator = LifecycleCoordinator(
    directory: Directory('${support.path}/lifecycle'),
  );
  await coordinator.initialize();
  return coordinator;
}

/// The instance lock lives in application support storage too: one
/// directory per user and app ID, shared by every launch that would open the
/// same Hive boxes (documents directory) and lifecycle journal.
Future<bool> claimPlatformStorage() async => StorageInstanceLock.tryAcquire(
  (await getApplicationSupportDirectory()).path,
);

Never exitPlatformProcess(int code, String message) {
  stderr.writeln(message);
  exit(code);
}
