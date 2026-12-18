// TH-024: one desktop process per storage root. Real `dart run` processes
// stand in for app launches; evidence is collected on Linux only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/lifecycle_coordinator.dart';
import 'package:ice_cream_rss_reader/services/storage_instance_lock.dart';

import 'support/worker_bundle.dart';

class _Launch {
  _Launch(this.process) {
    lines = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    errors = process.stderr.transform(utf8.decoder).join();
  }
  final Process process;
  late final StreamIterator<String> lines;
  late final Future<String> errors;

  static Future<_Launch> start(String root) async {
    final launch = _Launch(
      await Process.start(
        await workerExecutable('test/support/storage_lock_worker.dart'),
        [root],
      ),
    );
    addTearDown(launch.close);
    return launch;
  }

  /// The next event; `ready` arrives once the process runs.
  Future<Map> next() async {
    if (await lines.moveNext().timeout(const Duration(seconds: 60))) {
      return jsonDecode(lines.current) as Map;
    }
    throw TestFailure('Launch ended without an event: ${await errors}');
  }

  Future<void> ready() async => expect((await next())['event'], 'ready');

  /// Tries the lock (after [ready]) and returns the outcome event.
  Future<String> claim() async {
    process.stdin.writeln('go');
    return (await next())['event'] as String;
  }

  /// An owner exits normally without closing its lock.
  Future<int> exitNormally() async {
    process.stdin.writeln('exit');
    return process.exitCode;
  }

  Future<void> close() async {
    process.kill(ProcessSignal.sigkill);
    await process.exitCode;
    await lines.cancel();
    await process.stdin.close().catchError((_) {});
    await errors;
  }
}

Future<String> _launchAndClaim(String root) async {
  final launch = await _Launch.start(root);
  await launch.ready();
  return launch.claim();
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('storage-instance-lock-');
  });
  tearDown(() async {
    await Process.run('chmod', ['-R', 'u+rwx', root.path]);
    await root.delete(recursive: true);
  });

  final unsupported = !Platform.isLinux;

  test(
    'first launch owns the storage; a concurrent second fails fast',
    () async {
      final first = await _Launch.start(root.path);
      await first.ready();
      expect(await first.claim(), 'acquired');

      final second = await _Launch.start(root.path);
      await second.ready();
      final watch = Stopwatch()..start();
      expect(await second.claim(), 'busy');
      expect(
        watch.elapsed,
        lessThan(const Duration(seconds: 5)),
        reason: 'A busy storage is reported at once, not waited for',
      );
      expect(await second.process.exitCode, 0);
      expect(await first.exitNormally(), 0);
    },
    skip: unsupported,
  );

  test(
    'repeated launches each own the storage after the previous one exits',
    () async {
      for (var i = 0; i < 3; i++) {
        final launch = await _Launch.start(root.path);
        await launch.ready();
        expect(await launch.claim(), 'acquired', reason: 'launch $i');
        expect(await launch.exitNormally(), 0);
      }
    },
    skip: unsupported,
  );

  test(
    'SIGKILL of the owner leaves no stale lock for the next launch',
    () async {
      final owner = await _Launch.start(root.path);
      await owner.ready();
      expect(await owner.claim(), 'acquired');
      owner.process.kill(ProcessSignal.sigkill);
      expect(await owner.process.exitCode, isNot(0));
      expect(File('${root.path}/instance.lock').existsSync(), isTrue);

      expect(await _launchAndClaim(root.path), 'acquired');
    },
    skip: unsupported,
  );

  test(
    'concurrent startup race: exactly one of N launches owns the storage',
    () async {
      const n = 6;
      final launches = [
        for (var i = 0; i < n; i++) await _Launch.start(root.path),
      ];
      await Future.wait(launches.map((l) => l.ready()));
      final outcomes = await Future.wait(launches.map((l) => l.claim()));
      expect(outcomes.where((o) => o == 'acquired'), hasLength(1));
      expect(outcomes.where((o) => o == 'busy'), hasLength(n - 1));
    },
    skip: unsupported,
  );

  test(
    'unwritable storage directory fails clearly instead of running unlocked',
    () async {
      await Process.run('chmod', ['0500', root.path]);
      final launch = await _Launch.start(root.path);
      await launch.ready();
      launch.process.stdin.writeln('go');
      final event = await launch.next();
      expect(event['event'], 'error');
      expect(event['detail'], contains('instance.lock'));
      expect(await launch.process.exitCode, 1);
      expect(File('${root.path}/instance.lock').existsSync(), isFalse);
    },
    skip: unsupported
        ? true
        : Platform.environment['USER'] == 'root'
        ? 'root ignores directory permissions'
        : false,
  );

  test('separate storage roots are owned independently', () async {
    final other = await Directory.systemTemp.createTemp(
      'storage-instance-lock-other-',
    );
    addTearDown(() => other.delete(recursive: true));
    final a = await _Launch.start(root.path);
    final b = await _Launch.start(other.path);
    await a.ready();
    await b.ready();
    expect(await a.claim(), 'acquired');
    expect(await b.claim(), 'acquired');
  }, skip: unsupported);

  test(
    'in-process: repeat claims of the same root hold; another root is refused',
    () async {
      expect(StorageInstanceLock.tryAcquire(root.path), isTrue);
      expect(StorageInstanceLock.tryAcquire(root.path), isTrue);
      final other = await Directory.systemTemp.createTemp(
        'storage-instance-lock-other-',
      );
      addTearDown(() => other.delete(recursive: true));
      expect(
        () => StorageInstanceLock.tryAcquire(other.path),
        throwsStateError,
      );
      // Still owned: another launch is turned away.
      expect(await _launchAndClaim(root.path), 'busy');

      // Isolates of the owning process do not take the instance lock; the
      // lifecycle publication mutex beside it stays available to them.
      final entered = await Isolate.run(() async {
        final coordinator = LifecycleCoordinator(
          directory: Directory('${root.path}/lifecycle'),
        );
        final ticket = await coordinator.beginWork();
        return coordinator.withPublication(ticket, () async => true);
      });
      expect(entered, isTrue);
    },
    skip: unsupported,
  );
}
