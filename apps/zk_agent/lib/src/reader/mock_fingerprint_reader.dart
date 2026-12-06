import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'fingerprint_reader.dart';

/// A pretend reader for building and testing the web flow without hardware.
/// Start the agent with `--mock`. Every "press" lands [pressDelay] after the
/// reader starts waiting, and comes from [finger].
///
/// Mock templates are plain text, so they never match a real one.
class MockFingerprintReader implements FingerprintReader {
  MockFingerprintReader({
    this.finger = 'A',
    this.pressDelay = const Duration(milliseconds: 1500),
  });

  static const _width = 256;
  static const _height = 288;
  static const _prefix = 'MOCK-FINGER-';

  /// Which finger the next presses come from. Same finger, same match.
  String finger;
  final Duration pressDelay;

  void Function()? _cancelCapture;

  static Uint8List templateFor(String finger) {
    final salt = Random().nextInt(1 << 32).toRadixString(16);
    return Uint8List.fromList(utf8.encode('$_prefix$finger:$salt'));
  }

  @override
  Future<ReaderInfo> open() async => const ReaderInfo(
    width: _width,
    height: _height,
    model: 'Mock reader',
    serial: 'MOCK-0001',
    mock: true,
  );

  @override
  Future<ReaderCapture> capture({required Duration timeout}) async {
    final outcome = Completer<ReaderErrorKind?>();
    void finish(ReaderErrorKind? kind) {
      if (!outcome.isCompleted) outcome.complete(kind);
    }

    final press = Timer(pressDelay, () => finish(null));
    final deadline = Timer(timeout, () => finish(ReaderErrorKind.timeout));
    _cancelCapture = () => finish(ReaderErrorKind.cancelled);

    final error = await outcome.future;
    press.cancel();
    deadline.cancel();
    _cancelCapture = null;

    switch (error) {
      case ReaderErrorKind.cancelled:
        throw const ReaderException(
          ReaderErrorKind.cancelled,
          'Capture cancelled',
        );
      case ReaderErrorKind.timeout:
        throw const ReaderException(
          ReaderErrorKind.timeout,
          'No finger was placed on the reader in time',
        );
      default:
        return ReaderCapture(
          template: templateFor(finger),
          image: _fakeScan(),
          width: _width,
          height: _height,
        );
    }
  }

  @override
  Future<void> cancel() async => _cancelCapture?.call();

  @override
  Future<int> match(Uint8List a, Uint8List b) async {
    final fingerA = _fingerOf(a);
    return fingerA != null && fingerA == _fingerOf(b) ? 92 : 0;
  }

  @override
  Future<Uint8List> merge(Uint8List a, Uint8List b, Uint8List c) async {
    final finger = _fingerOf(a);
    if (finger == null || finger != _fingerOf(b) || finger != _fingerOf(c)) {
      throw const ReaderException(
        ReaderErrorKind.failed,
        'Presses are from different fingers',
      );
    }
    return templateFor(finger);
  }

  @override
  Future<void> close() async => _cancelCapture?.call();

  static String? _fingerOf(Uint8List template) {
    final text = utf8.decode(template, allowMalformed: true);
    if (!text.startsWith(_prefix)) return null;
    return text.substring(_prefix.length, text.indexOf(':'));
  }

  /// Concentric ridges inside an oval: close enough to look like a scan.
  static Uint8List _fakeScan() {
    final pixels = Uint8List(_width * _height);
    const cx = _width / 2, cy = _height / 2;
    for (var y = 0; y < _height; y++) {
      for (var x = 0; x < _width; x++) {
        final dx = (x - cx) / (cx - 20), dy = (y - cy) / (cy - 16);
        final inside = dx * dx + dy * dy <= 1;
        final r = sqrt(pow(x - cx, 2) + pow((y - cy) * 0.85, 2));
        final ridge = sin(r / 2.4 + 0.35 * sin(x / 19));
        pixels[y * _width + x] = inside
            ? (150 + 95 * ridge).round().clamp(0, 255)
            : 255;
      }
    }
    return pixels;
  }
}
