import 'dart:async';

import 'package:zk_bridge/protocol.dart';

import 'fingerprint_reader.dart';

enum ReaderState { disconnected, connecting, connected }

class ReaderStatus {
  const ReaderStatus(this.state, {this.info, this.error});

  final ReaderState state;
  final ReaderInfo? info;
  final String? error;

  bool get isConnected => state == ReaderState.connected;
}

/// Keeps the reader open for the life of the agent and reopens it when it
/// is unplugged. Sessions come and go many times a day; opening the device
/// for each one would add a second of delay every time.
class ReaderSupervisor {
  ReaderSupervisor(
    this._createReader, {
    this.retryInterval = const Duration(seconds: 5),
  });

  final FingerprintReader Function() _createReader;
  final Duration retryInterval;

  final _changes = StreamController<ReaderStatus>.broadcast();
  ReaderStatus _status = const ReaderStatus(ReaderState.disconnected);
  FingerprintReader? _reader;
  Timer? _retry;
  bool _disposed = false;

  ReaderStatus get status => _status;
  Stream<ReaderStatus> get changes => _changes.stream;

  /// The open reader, or a [BridgeException] the server can send straight back.
  FingerprintReader get reader =>
      _reader ??
      (throw const BridgeException(
        BridgeErrorCode.readerNotConnected,
        'No fingerprint reader is connected to this computer.',
      ));

  Future<void> connect() async {
    if (_disposed || _status.state != ReaderState.disconnected) return;
    _retry?.cancel();
    _setStatus(ReaderStatus(ReaderState.connecting, error: _status.error));

    final reader = _createReader();
    try {
      final info = await reader.open();
      if (_disposed) return reader.close();
      _reader = reader;
      _setStatus(ReaderStatus(ReaderState.connected, info: info));
    } catch (e) {
      await reader.close();
      _setStatus(ReaderStatus(ReaderState.disconnected, error: '$e'));
      _scheduleRetry();
    }
  }

  /// Called when a capture says the device is gone (unplugged, driver reset).
  Future<void> reportLost(Object error) async {
    final reader = _reader;
    _reader = null;
    _setStatus(ReaderStatus(ReaderState.disconnected, error: '$error'));
    await reader?.close();
    _scheduleRetry();
  }

  Future<void> dispose() async {
    _disposed = true;
    _retry?.cancel();
    await _reader?.close();
    _reader = null;
    await _changes.close();
  }

  void _scheduleRetry() {
    if (_disposed) return;
    _retry?.cancel();
    _retry = Timer(retryInterval, connect);
  }

  void _setStatus(ReaderStatus status) {
    _status = status;
    if (!_changes.isClosed) _changes.add(status);
  }
}
