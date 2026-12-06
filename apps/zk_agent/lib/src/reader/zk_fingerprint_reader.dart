import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'fingerprint_reader.dart';
import 'zkfp_worker.dart';

/// The real ZKTeco reader (ZK9500, SLK20R, ...). Each call is a message to
/// the reader isolate, so the UI never freezes while the SDK blocks.
class ZkFingerprintReader implements FingerprintReader {
  Isolate? _isolate;
  ReceivePort? _inbox;
  SendPort? _outbox;
  final _pending = <int, Completer<Object?>>{};
  var _nextId = 0;
  ReaderInfo? _info;

  @override
  Future<ReaderInfo> open() async {
    final inbox = _inbox = ReceivePort();
    final ready = Completer<SendPort>();
    inbox.listen((message) {
      if (message is SendPort) {
        ready.complete(message);
        return;
      }
      final reply = message as Map;
      final completer = _pending.remove(reply['id']);
      if (completer == null) return;
      if (reply['ok'] == true) {
        completer.complete(reply['data']);
      } else {
        completer.completeError(
          ReaderException(
            ReaderErrorKind.values.byName(reply['kind'] as String),
            reply['error'] as String,
          ),
        );
      }
    });

    _isolate = await Isolate.spawn(
      zkWorkerMain,
      inbox.sendPort,
      debugName: 'zkfp',
    );
    _outbox = await ready.future;

    final data = await _call({'cmd': 'open'}) as Map;
    return _info = ReaderInfo(
      width: data['width'] as int,
      height: data['height'] as int,
      model: data['model'] as String? ?? 'ZKTeco reader',
      serial: data['serial'] as String?,
    );
  }

  @override
  Future<ReaderCapture> capture({required Duration timeout}) async {
    final data =
        await _call({'cmd': 'capture', 'timeoutMs': timeout.inMilliseconds})
            as Map;
    return ReaderCapture(
      template: data['template'] as Uint8List,
      image: data['image'] as Uint8List,
      width: _info!.width,
      height: _info!.height,
    );
  }

  @override
  Future<void> cancel() async {
    if (_outbox != null) await _call({'cmd': 'cancel'});
  }

  @override
  Future<int> match(Uint8List a, Uint8List b) async =>
      await _call({'cmd': 'match', 'a': a, 'b': b}) as int;

  @override
  Future<Uint8List> merge(Uint8List a, Uint8List b, Uint8List c) async =>
      await _call({'cmd': 'merge', 't1': a, 't2': b, 't3': c}) as Uint8List;

  @override
  Future<void> close() async {
    if (_outbox != null) {
      try {
        await _call({'cmd': 'close'}).timeout(const Duration(seconds: 3));
      } catch (_) {
        // The isolate is killed below either way.
      }
    }
    _isolate?.kill(priority: Isolate.immediate);
    _inbox?.close();
    for (final completer in _pending.values) {
      completer.completeError(
        const ReaderException(ReaderErrorKind.deviceLost, 'Reader closed'),
      );
    }
    _pending.clear();
    _isolate = null;
    _inbox = null;
    _outbox = null;
  }

  Future<Object?> _call(Map<String, Object?> message) {
    final outbox = _outbox;
    if (outbox == null) {
      return Future.error(
        const ReaderException(ReaderErrorKind.deviceLost, 'Reader is not open'),
      );
    }
    final id = _nextId++;
    final completer = _pending[id] = Completer<Object?>();
    outbox.send({...message, 'id': id});
    return completer.future;
  }
}
