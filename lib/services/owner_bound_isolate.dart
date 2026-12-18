import 'dart:async';
import 'dart:isolate';

/// Ties a spawned worker isolate's life to the isolate that spawned it.
///
/// A spawned isolate outlives its spawner. On Android a destroyed Activity
/// shuts down its Flutter engine's root isolate, but a worker still
/// listening on a port stays alive — and with it its isolate group, whose
/// heap still holds everything the dead root isolate allocated. Each
/// Activity recreation in the same process then left one more group behind
/// (D-1: ~110 MB per recreation, seen as orphan `indexed-archive` isolate
/// groups in the VM service).
///
/// Call [watch] in the worker with the spawner's [Isolate.controlPort]
/// (send `Isolate.current.controlPort` along with the spawn message).
/// [onOwnerExit] then runs once when the owner exits; it must release what
/// keeps the worker alive (ports, timers, database handles) so the worker
/// ends.
final class OwnerBoundIsolate {
  OwnerBoundIsolate._(this._port, this._handshake);

  final RawReceivePort _port;
  Timer? _handshake;
  bool _closed = false;

  /// How long the owner may take to answer the handshake ping. Only an
  /// owner that is already dead stays silent: control messages are handled
  /// even while it is busy. A false alarm only ends the worker early; its
  /// owner replaces a worker that exited.
  static const handshakeTimeout = Duration(seconds: 30);

  static OwnerBoundIsolate watch(
    SendPort ownerControl,
    void Function() onOwnerExit, {
    Duration timeout = handshakeTimeout,
  }) {
    late final OwnerBoundIsolate watcher;
    final port = RawReceivePort();
    void ownerGone() {
      if (watcher._closed) return;
      watcher.close();
      onOwnerExit();
    }

    port.handler = (Object? message) {
      if (message == _alive) {
        watcher._handshake?.cancel();
        watcher._handshake = null;
      } else {
        ownerGone();
      }
    };
    final owner = Isolate(ownerControl);
    // An exit listener added after the owner died is never notified. The
    // ping is sent after it, on the same port, so its answer proves the
    // listener is in place; no answer means the owner is already gone.
    owner.addOnExitListener(port.sendPort, response: _exited);
    owner.ping(port.sendPort, response: _alive);
    watcher = OwnerBoundIsolate._(port, Timer(timeout, ownerGone));
    return watcher;
  }

  static const _alive = 'owner-alive';
  static const _exited = 'owner-exited';

  /// Stops watching (the worker is closing for another reason). Idempotent.
  void close() {
    if (_closed) return;
    _closed = true;
    _handshake?.cancel();
    _handshake = null;
    _port.close();
  }
}
