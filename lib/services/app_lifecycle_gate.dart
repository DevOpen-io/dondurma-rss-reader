import 'package:flutter/foundation.dart';

import 'app_reset_service.dart';
import 'lifecycle_gate.dart';
import 'lifecycle_gate_factory_stub.dart'
    if (dart.library.io) 'lifecycle_gate_factory_io.dart';

export 'lifecycle_gate.dart';

/// Opens the app's gate: the native coordinator in application support
/// storage, or the single-isolate [MemoryLifecycleGate] on web.
Future<LifecycleGate> openAppLifecycleGate() => openPlatformLifecycleGate();

/// Desktop: claims this user's storage for the process before anything opens
/// it (TH-024); call first in `main()`, before the window or Hive.
///
/// Another process owning it ends this one with exit code 0 and a log line:
/// the native runner has normally activated that primary already (only a
/// degraded launch reaches here), and the window is still hidden until the
/// first frame, so nothing lingers. A lock that cannot be taken ends it with
/// code 1 — storage is never opened unlocked.
Future<void> claimAppStorageOrExit() async {
  final bool owned;
  try {
    owned = await claimPlatformStorage();
  } catch (error) {
    exitPlatformProcess(1, 'Cannot lock app storage, not starting: $error');
  }
  if (!owned) {
    exitPlatformProcess(0, 'App storage is owned by a running instance.');
  }
}

/// Entry-point setup for every isolate (UI, background dispatcher): installs
/// the isolate's gate and finishes an interrupted reset. Call after the Hive
/// boxes open and before anything reads them.
///
/// A recovery failure leaves the reset pending — new work then fails closed
/// until a later start completes it. A gate that cannot open at all (lock
/// timeout, unreadable journal, no storage directory) never leaves the
/// isolate ungated: an [UnavailableLifecycleGate] fails every publication
/// and reset closed, and opens the real gate on a later attempt. The app
/// still starts and shows its data; [lifecycleProtectionUnavailable] tells
/// the UI to say why refresh and offline saving are paused.
Future<void> installAppLifecycleGate({
  Future<LifecycleGate> Function() open = openAppLifecycleGate,
}) async {
  final LifecycleGate gate;
  try {
    gate = LifecycleGate.current ??= await open();
  } catch (error) {
    debugPrint('Lifecycle gate unavailable, failing closed: $error');
    LifecycleGate.current = UnavailableLifecycleGate(open, error);
    return;
  }
  try {
    await AppResetService.recover(gate);
  } catch (error) {
    debugPrint('Interrupted reset still pending: $error');
  }
}

/// Whether this isolate runs without its lifecycle gate (it could not open
/// and has not opened since), so gated work is paused.
bool get lifecycleProtectionUnavailable {
  final gate = LifecycleGate.current;
  return gate is UnavailableLifecycleGate && !gate.recovered;
}
