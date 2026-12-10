import 'dart:io';

/// Compiles the real-process test worker [target] once per test file into a
/// self-contained bundle (AOT executable + its native libraries, including
/// liblifecycle_mutex) and returns the executable path.
///
/// Spawning `dart run` per worker rebuilt native assets into a per-process
/// temp directory each time; concurrent workers (several test files, or
/// several workers of one test) sometimes started without their
/// liblifecycle_mutex.so ("cannot open shared object file") — a harness
/// race, not a locking defect. One prebuilt bundle per file removes it.
Future<String> workerExecutable(String target) =>
    _built[target] ??= _build(target);

final _built = <String, Future<String>>{};

Future<String> _build(String target) async {
  final out = await Directory.systemTemp.createTemp('worker-bundle-');
  final result = await Process.run('dart', [
    'build',
    'cli',
    '-t',
    File(target).absolute.path,
    '-o',
    out.path,
  ]);
  if (result.exitCode != 0) {
    throw StateError('dart build cli $target failed:\n${result.stderr}');
  }
  final name = File(target).uri.pathSegments.last.replaceAll('.dart', '');
  final exe = File('${out.path}/bundle/bin/$name');
  if (!exe.existsSync()) throw StateError('No executable at ${exe.path}');
  return exe.path;
}
