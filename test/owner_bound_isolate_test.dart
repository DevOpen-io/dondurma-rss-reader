import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/owner_bound_isolate.dart';

// D-1: on Android a destroyed Activity shuts down its engine's root
// isolate, but a worker it spawned kept listening and kept the whole
// isolate group (and the dead root's heap) alive. These tests stand in for
// that: an "owner" isolate spawns a worker, then exits.

/// A worker that, like the app's workers, lives as long as its command
/// port is open; with [bound] it watches its owner.
void _worker((SendPort, SendPort, bool) args) {
  final (ready, owner, bound) = args;
  final commands = ReceivePort();
  commands.listen((m) => (m as SendPort).send('pong'));
  if (bound) OwnerBoundIsolate.watch(owner, commands.close);
  ready.send(commands.sendPort);
}

/// The owner: spawns a worker (its exit reported on [workerExit]), hands
/// the worker's command port to the test, then exits.
Future<void> _owner((SendPort, SendPort, bool) args) async {
  final (report, workerExit, bound) = args;
  final ready = ReceivePort();
  await Isolate.spawn(_worker, (
    ready.sendPort,
    Isolate.current.controlPort,
    bound,
  ), onExit: workerExit);
  report.send(await ready.first);
}

/// Spawns an owner and its worker; completes with the worker's command
/// port and a future of the worker's exit.
Future<(SendPort, Future<void>)> _start({required bool bound}) async {
  final report = ReceivePort();
  final workerExit = ReceivePort();
  final ownerExit = ReceivePort();
  await Isolate.spawn(_owner, (
    report.sendPort,
    workerExit.sendPort,
    bound,
  ), onExit: ownerExit.sendPort);
  final commands = await report.first as SendPort;
  await ownerExit.first; // the owner is gone
  return (commands, workerExit.first.then((_) {}));
}

Future<String> _ping(SendPort worker) async {
  final reply = ReceivePort();
  worker.send(reply.sendPort);
  return await reply.first.timeout(const Duration(seconds: 5)) as String;
}

void main() {
  test(
    'control: an unbound worker outlives its owner (the D-1 leak)',
    () async {
      final (commands, exited) = await _start(bound: false);
      // Still alive well after its owner exited.
      expect(await _ping(commands), 'pong');
      await expectLater(
        exited.timeout(const Duration(seconds: 2)),
        throwsA(isA<TimeoutException>()),
      );
    },
  );

  test('a bound worker ends when its owner exits', () async {
    final (_, exited) = await _start(bound: true);
    await exited.timeout(const Duration(seconds: 5));
  });

  test('a bound worker keeps serving while its owner lives', () async {
    final ready = ReceivePort();
    final exit = ReceivePort();
    final worker = await Isolate.spawn(_worker, (
      ready.sendPort,
      Isolate.current.controlPort,
      true,
    ), onExit: exit.sendPort);
    final commands = await ready.first as SendPort;
    for (var i = 0; i < 3; i++) {
      expect(await _ping(commands), 'pong');
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    worker.kill();
    await exit.first;
  });

  test('watching an owner that is already dead ends the worker', () async {
    final gone = ReceivePort();
    final dead = await Isolate.spawn(_noop, null, onExit: gone.sendPort);
    await gone.first;
    final ended = Completer<void>();
    final watcher = OwnerBoundIsolate.watch(
      dead.controlPort,
      ended.complete,
      timeout: const Duration(milliseconds: 300),
    );
    await ended.future.timeout(const Duration(seconds: 5));
    watcher.close(); // idempotent after it fired
  });

  test('close stops watching; repeated close is harmless', () async {
    var fired = 0;
    final watcher = OwnerBoundIsolate.watch(
      Isolate.current.controlPort,
      () => fired++,
      timeout: const Duration(milliseconds: 100),
    );
    watcher
      ..close()
      ..close();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fired, 0);
  });

  test('an answering owner never trips the handshake timeout', () async {
    var fired = 0;
    final watcher = OwnerBoundIsolate.watch(
      Isolate.current.controlPort,
      () => fired++,
      timeout: const Duration(milliseconds: 200),
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(fired, 0);
    watcher.close();
  });

  test('repeated owners and workers leave none behind', () async {
    for (var i = 0; i < 10; i++) {
      final (_, exited) = await _start(bound: true);
      await exited.timeout(const Duration(seconds: 5));
    }
  });
}

void _noop(Object? _) {}
