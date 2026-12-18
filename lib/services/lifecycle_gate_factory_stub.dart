import 'lifecycle_gate.dart';

Future<LifecycleGate> openPlatformLifecycleGate() async =>
    MemoryLifecycleGate();

Future<bool> claimPlatformStorage() async => true;

Never exitPlatformProcess(int code, String message) =>
    throw UnsupportedError(message);
