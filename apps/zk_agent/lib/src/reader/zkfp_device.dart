import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'zkfp_bindings.dart';

class ZkfpException implements Exception {
  ZkfpException(this.message, [this.code]);

  final String message;
  final int? code;

  @override
  String toString() =>
      code == null ? message : '$message: ${zkfpErrorText(code!)} ($code)';
}

class ZkfpCapture {
  ZkfpCapture(this.template, this.image);

  final Uint8List template;
  final Uint8List image;
}

/// Synchronous wrapper around libzkfp.dll. Blocking and not thread-safe, so
/// it only ever lives inside the reader isolate (see zkfp_worker.dart).
class ZkfpDevice {
  static const int maxTemplateSize = 2048;

  /// Codes after which the handle is useless: the reader was unplugged or the
  /// SDK lost it. Everything else from a capture just means "no finger yet".
  static bool isDeviceLost(int code) => const {-3, -7, -23, -24}.contains(code);

  final ZkfpBindings _zk = ZkfpBindings.load();

  Pointer<Void> _device = nullptr;
  Pointer<Void> _db = nullptr;
  Pointer<Uint8> _imageBuf = nullptr;
  Pointer<Uint8> _tmplBuf = nullptr;
  Pointer<Uint32> _tmplLen = nullptr;

  int width = 0;
  int height = 0;
  String? model;
  String? serial;

  bool get isOpen => _device != nullptr;

  void open({int index = 0}) {
    if (isOpen) return;

    final initRet = _zk.init();
    if (initRet != 0 && initRet != 1) {
      throw ZkfpException('ZKFPM_Init failed', initRet);
    }
    if (_zk.getDeviceCount() <= 0) {
      _zk.terminate();
      throw ZkfpException(
        'No fingerprint reader found. Check the USB cable and driver.',
        -3,
      );
    }

    _device = _zk.openDevice(index);
    if (_device == nullptr) {
      _zk.terminate();
      throw ZkfpException(
        'Could not open the reader. Is another app (ZKBio, the SDK demo) using it?',
      );
    }

    _db = _zk.dbInit();
    if (_db == nullptr) {
      close();
      throw ZkfpException('ZKFPM_DBInit failed');
    }

    width = _intParam(1);
    height = _intParam(2);
    // Vendor strings are nice to have for the audit log; not every firmware
    // answers, so failures are ignored.
    model = _stringParam(1102);
    serial = _stringParam(1103);

    _imageBuf = calloc<Uint8>(width * height);
    _tmplBuf = calloc<Uint8>(maxTemplateSize);
    _tmplLen = calloc<Uint32>();
  }

  /// One capture attempt. Returns null while no finger is on the sensor.
  ZkfpCapture? tryCapture() {
    _ensureOpen();
    _tmplLen.value = maxTemplateSize;
    final ret = _zk.acquireFingerprint(
      _device,
      _imageBuf,
      width * height,
      _tmplBuf,
      _tmplLen,
    );
    if (isDeviceLost(ret)) {
      throw ZkfpException('Reader stopped responding', ret);
    }
    if (ret != 0) return null;

    return ZkfpCapture(
      Uint8List.fromList(_tmplBuf.asTypedList(_tmplLen.value)),
      Uint8List.fromList(_imageBuf.asTypedList(width * height)),
    );
  }

  Uint8List merge(Uint8List t1, Uint8List t2, Uint8List t3) {
    _ensureOpen();
    final p1 = _toNative(t1), p2 = _toNative(t2), p3 = _toNative(t3);
    final out = calloc<Uint8>(maxTemplateSize);
    final outLen = calloc<Uint32>()..value = maxTemplateSize;
    try {
      final ret = _zk.dbMerge(_db, p1, p2, p3, out, outLen);
      if (ret != 0) {
        throw ZkfpException('Could not merge the three presses', ret);
      }
      return Uint8List.fromList(out.asTypedList(outLen.value));
    } finally {
      for (final p in [p1, p2, p3, out]) {
        calloc.free(p);
      }
      calloc.free(outLen);
    }
  }

  int match(Uint8List a, Uint8List b) {
    _ensureOpen();
    final pa = _toNative(a), pb = _toNative(b);
    try {
      final score = _zk.dbMatch(_db, pa, a.length, pb, b.length);
      return score < 0 ? 0 : score;
    } finally {
      calloc.free(pa);
      calloc.free(pb);
    }
  }

  void close() {
    if (_db != nullptr) _zk.dbFree(_db);
    if (_device != nullptr) _zk.closeDevice(_device);
    for (final p in [_imageBuf, _tmplBuf]) {
      if (p != nullptr) calloc.free(p);
    }
    if (_tmplLen != nullptr) calloc.free(_tmplLen);
    _db = _device = nullptr;
    _imageBuf = _tmplBuf = nullptr;
    _tmplLen = nullptr;
    _zk.terminate();
  }

  int _intParam(int code) {
    final value = calloc<Uint8>(4);
    final size = calloc<Uint32>()..value = 4;
    try {
      final ret = _zk.getParameters(_device, code, value, size);
      if (ret != 0) {
        throw ZkfpException('ZKFPM_GetParameters($code) failed', ret);
      }
      return value.cast<Int32>().value;
    } finally {
      calloc.free(value);
      calloc.free(size);
    }
  }

  String? _stringParam(int code) {
    const capacity = 128;
    final value = calloc<Uint8>(capacity);
    final size = calloc<Uint32>()..value = capacity;
    try {
      if (_zk.getParameters(_device, code, value, size) != 0) return null;
      final bytes = value.asTypedList(size.value.clamp(0, capacity));
      final end = bytes.indexOf(0);
      final text = String.fromCharCodes(
        end < 0 ? bytes : bytes.sublist(0, end),
      ).trim();
      return text.isEmpty ? null : text;
    } finally {
      calloc.free(value);
      calloc.free(size);
    }
  }

  void _ensureOpen() {
    if (!isOpen) throw ZkfpException('Reader is not open', -23);
  }

  Pointer<Uint8> _toNative(Uint8List bytes) {
    final p = calloc<Uint8>(bytes.length);
    p.asTypedList(bytes.length).setAll(0, bytes);
    return p;
  }
}
