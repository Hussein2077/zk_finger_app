import 'dart:isolate';
import 'dart:typed_data';

import 'fingerprint_reader.dart';
import 'zkfp_device.dart';

/// Entry point of the reader isolate. libzkfp blocks, so it never runs on the
/// UI isolate.
///
/// Request:  {'id': int, 'cmd': String, ...args}
/// Response: {'id': int, 'ok': true, 'data': ...}
///        or {'id': int, 'ok': false, 'kind': ReaderErrorKind.name, 'error': String}
void zkWorkerMain(SendPort replies) {
  final requests = ReceivePort();
  replies.send(requests.sendPort);

  ZkfpDevice? device;
  var cancelRequested = false;

  ZkfpDevice openDevice() =>
      device ??
      (throw const ReaderException(
        ReaderErrorKind.deviceLost,
        'Reader is not open',
      ));

  Future<Object?> capture(int timeoutMs) async {
    cancelRequested = false;
    final clock = Stopwatch()..start();
    while (true) {
      if (cancelRequested) {
        throw const ReaderException(
          ReaderErrorKind.cancelled,
          'Capture cancelled',
        );
      }
      if (clock.elapsedMilliseconds > timeoutMs) {
        throw const ReaderException(
          ReaderErrorKind.timeout,
          'No finger was placed on the reader in time',
        );
      }
      final scan = openDevice().tryCapture();
      if (scan != null) return {'template': scan.template, 'image': scan.image};
      // Yield so a 'cancel' message gets a chance to run.
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  }

  Future<Object?> handle(Map message) async {
    switch (message['cmd']) {
      case 'open':
        final d = device ??= ZkfpDevice();
        d.open();
        return {
          'width': d.width,
          'height': d.height,
          'model': d.model,
          'serial': d.serial,
        };
      case 'capture':
        return capture(message['timeoutMs'] as int);
      case 'cancel':
        cancelRequested = true;
        return null;
      case 'match':
        return openDevice().match(
          message['a'] as Uint8List,
          message['b'] as Uint8List,
        );
      case 'merge':
        return openDevice().merge(
          message['t1'] as Uint8List,
          message['t2'] as Uint8List,
          message['t3'] as Uint8List,
        );
      case 'close':
        device?.close();
        device = null;
        return null;
    }
    throw ArgumentError('Unknown command ${message['cmd']}');
  }

  requests.listen((message) async {
    final request = message as Map;
    final id = request['id'];
    try {
      replies.send({'id': id, 'ok': true, 'data': await handle(request)});
    } catch (e) {
      final error = _toReaderException(e);
      replies.send({
        'id': id,
        'ok': false,
        'kind': error.kind.name,
        'error': error.message,
      });
    }
  });
}

ReaderException _toReaderException(Object e) {
  if (e is ReaderException) return e;
  if (e is ZkfpException &&
      e.code != null &&
      ZkfpDevice.isDeviceLost(e.code!)) {
    return ReaderException(ReaderErrorKind.deviceLost, e.toString());
  }
  if (e.toString().contains('Failed to load dynamic library')) {
    return const ReaderException(
      ReaderErrorKind.failed,
      'libzkfp.dll could not be loaded. Install the ZKFinger SDK (x64) '
      'or put its DLLs next to zk_agent.exe.',
    );
  }
  return ReaderException(ReaderErrorKind.failed, e.toString());
}
