import 'dart:typed_data';

class ReaderInfo {
  const ReaderInfo({
    required this.width,
    required this.height,
    this.model,
    this.serial,
    this.mock = false,
  });

  final int width;
  final int height;
  final String? model;
  final String? serial;
  final bool mock;
}

class ReaderCapture {
  const ReaderCapture({
    required this.template,
    required this.image,
    required this.width,
    required this.height,
  });

  /// ZKFinger template bytes.
  final Uint8List template;

  /// Raw 8-bit grayscale, width * height.
  final Uint8List image;
  final int width;
  final int height;
}

enum ReaderErrorKind { timeout, cancelled, deviceLost, failed }

class ReaderException implements Exception {
  const ReaderException(this.kind, this.message);

  final ReaderErrorKind kind;
  final String message;

  @override
  String toString() => message;
}

/// One fingerprint reader, real or fake.
///
/// The session manager runs one session at a time, so calls never overlap,
/// except [cancel], which exists to interrupt a running [capture].
abstract interface class FingerprintReader {
  Future<ReaderInfo> open();

  /// Waits for a finger. Throws [ReaderException] on timeout or cancel.
  Future<ReaderCapture> capture({required Duration timeout});

  Future<void> cancel();

  /// Similarity score; higher is closer. 0 means no match.
  Future<int> match(Uint8List a, Uint8List b);

  /// Merges three presses of one finger into a single enrollment template.
  Future<Uint8List> merge(Uint8List a, Uint8List b, Uint8List c);

  Future<void> close();
}
