import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_cream_rss_reader/services/background_fetch_service.dart';
import 'package:ice_cream_rss_reader/services/lifecycle_gate.dart';
import 'package:ice_cream_rss_reader/services/storage_owner.dart';

/// A gate whose publication slot is held by someone else until [release].
class _BusyGate extends Fake implements LifecycleGate {
  final _free = Completer<void>();
  void release() => _free.complete();

  @override
  Future<T> withPublication<T>(
    LifecycleTicket ticket,
    Future<T> Function() action,
  ) async {
    await _free.future;
    return action();
  }
}

/// TH-026: the background pass checked whether the app had appeared, then
/// waited for the lifecycle gate (up to 10 s — as long as the app waits
/// for the task) and wrote, even if the app had opened the boxes by then.
void main() {
  tearDown(StorageOwner.debugReset);

  final ticket = LifecycleTicket.fromJson({
    'ticketVersion': 1,
    'storageId': 'a' * 64,
    'resetEpoch': 'epoch',
  });

  test('a publication waiting for the gate does not write once the app '
      'appeared meanwhile', () async {
    StorageOwner.enterBackground();
    final gate = _BusyGate();
    var wrote = false;
    final publishing = publishFromBackground(gate, ticket, () async {
      wrote = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // The app's isolate announces itself while the task waits.
    final app = ReceivePort();
    IsolateNameServer.registerPortWithName(app.sendPort, StorageOwner.uiName);
    gate.release();
    expect(await publishing, isFalse);
    expect(wrote, isFalse);
    app.close();
  });

  test('without the app it publishes', () async {
    StorageOwner.enterBackground();
    final gate = _BusyGate()..release();
    var wrote = false;
    expect(
      await publishFromBackground(gate, ticket, () async => wrote = true),
      isTrue,
    );
    expect(wrote, isTrue);
  });
}
