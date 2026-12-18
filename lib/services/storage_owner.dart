import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Keeps the Hive boxes to one writer per process.
///
/// The WorkManager task runs in a second isolate of the app's process, and
/// Hive gives each isolate its own write position in a box file: two
/// isolates writing the same box corrupt it (on device: "Recovering
/// corrupted box", read marks lost). So while the app's UI isolate is
/// alive — also in the background, when WorkManager fires most — the task
/// hands its pass to it instead of opening the boxes, and a task already
/// running stops writing once the app appears.
abstract final class StorageOwner {
  /// Names registered with [IsolateNameServer], shared by all isolates of
  /// the process.
  static const uiName = 'dondurma.storage.ui';
  static const backgroundName = 'dondurma.storage.background';

  static ReceivePort? _uiPort;
  static ReceivePort? _backgroundPort;

  /// Runs a background pass in the UI isolate (set once the app's providers
  /// exist). Until then a handed-off pass is acknowledged and skipped.
  static Future<void> Function()? onBackgroundTick;

  /// Announces the UI isolate before it opens the boxes, waiting up to
  /// [maxWait] for a background pass that holds them to finish.
  static Future<void> claimForUi({
    Duration maxWait = const Duration(seconds: 10),
  }) async {
    final port = _uiPort ??= ReceivePort()..listen(_onUiMessage);
    IsolateNameServer.removePortNameMapping(uiName);
    IsolateNameServer.registerPortWithName(port.sendPort, uiName);
    // A task killed mid-pass never removes its name: ask it first, and
    // drop a name nobody answers for.
    final task = IsolateNameServer.lookupPortByName(backgroundName);
    if (task == null) return;
    if (!await _answers(task)) {
      IsolateNameServer.removePortNameMapping(backgroundName);
      return;
    }
    final deadline = DateTime.now().add(maxWait);
    while (IsolateNameServer.lookupPortByName(backgroundName) != null &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Whether the isolate behind [port] is alive: it answers a reply port.
  static Future<bool> _answers(
    SendPort port, {
    Duration timeout = const Duration(seconds: 1),
  }) async {
    final reply = ReceivePort();
    try {
      port.send(reply.sendPort);
      return await reply.first.timeout(timeout, onTimeout: () => false) !=
          false;
    } finally {
      reply.close();
    }
  }

  /// The UI isolate is going away (app detached): its last writes
  /// ([flush]) land while it still owns the boxes, and only then does it
  /// let go — a background task opening them meanwhile would write beside
  /// those writes (TH-025). A failing flush still lets go.
  static Future<void> releaseUiAfter(Future<void> Function() flush) async {
    try {
      await flush();
    } catch (e) {
      debugPrint('[storage] last writes before release failed: $e');
    } finally {
      releaseUi();
    }
  }

  /// The UI isolate is going away (app detached).
  static void releaseUi() {
    IsolateNameServer.removePortNameMapping(uiName);
    _uiPort?.close();
    _uiPort = null;
  }

  static Future<void> _onUiMessage(Object? message) async {
    if (message is! SendPort) return;
    message.send('ack');
    // A task that waited too long for this ack dropped our name (and
    // skipped its pass): announce again, or its next pass would run beside
    // this isolate (TH-026).
    final port = _uiPort;
    if (port != null && IsolateNameServer.lookupPortByName(uiName) == null) {
      IsolateNameServer.registerPortWithName(port.sendPort, uiName);
    }
    try {
      await onBackgroundTick?.call();
    } catch (e) {
      debugPrint('[storage] handed-off pass failed: $e');
    }
    message.send('done');
  }

  /// Called by the background task first. False when the task must run the
  /// pass itself: no app. True when it must not: the app's UI isolate took
  /// the pass (and has run it) — or did not answer in time. A live app too
  /// busy to answer and a dead one leaving its name behind look the same
  /// from here, so the pass is skipped rather than run beside a live app
  /// (two isolates writing the same boxes corrupt them, TH-026); the name
  /// is dropped, a live app announces itself again when it gets to the
  /// request, and a dead one costs this single pass.
  static Future<bool> handOffToUi({
    Duration ackTimeout = const Duration(seconds: 3),
    Duration passTimeout = const Duration(minutes: 8),
  }) async {
    final ui = IsolateNameServer.lookupPortByName(uiName);
    if (ui == null) return false;
    final reply = ReceivePort();
    final replies = StreamIterator(reply);
    try {
      ui.send(reply.sendPort);
      final acked = await replies.moveNext().timeout(
        ackTimeout,
        onTimeout: () => false,
      );
      if (!acked) {
        IsolateNameServer.removePortNameMapping(uiName);
        debugPrint('[storage] the app did not answer: pass skipped');
        return true;
      }
      debugPrint('[storage] background pass handed to the app');
      await replies.moveNext().timeout(passTimeout, onTimeout: () => false);
      return true;
    } finally {
      unawaited(replies.cancel());
      reply.close();
    }
  }

  /// Marks a background pass that holds the boxes.
  static void enterBackground() {
    debugPrint('[storage] background pass runs in the task');
    // Answers the app's "still there?" while the pass holds the boxes.
    final port = _backgroundPort ??= ReceivePort()
      ..listen((message) {
        if (message is SendPort) message.send('alive');
      });
    IsolateNameServer.removePortNameMapping(backgroundName);
    IsolateNameServer.registerPortWithName(port.sendPort, backgroundName);
  }

  static void leaveBackground() {
    IsolateNameServer.removePortNameMapping(backgroundName);
    _backgroundPort?.close();
    _backgroundPort = null;
  }

  /// In a background pass: the app's UI isolate has appeared, so the pass
  /// must not write any more.
  static bool get uiAppeared =>
      _backgroundPort != null &&
      IsolateNameServer.lookupPortByName(uiName) != null;

  @visibleForTesting
  static void debugReset() {
    releaseUi();
    leaveBackground();
    onBackgroundTick = null;
  }
}
