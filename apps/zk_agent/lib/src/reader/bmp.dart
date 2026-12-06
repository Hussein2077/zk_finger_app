import 'dart:typed_data';

Uint8List grayToBmp(Uint8List gray, int width, int height) {
  final rowSize = (width + 3) & ~3; // rows padded to 4 bytes
  final imageSize = rowSize * height;
  const paletteSize = 256 * 4;
  const pixelOffset = 14 + 40 + paletteSize;
  final fileSize = pixelOffset + imageSize;

  final b = ByteData(fileSize);
  // BITMAPFILEHEADER
  b.setUint8(0, 0x42); // 'B'
  b.setUint8(1, 0x4D); // 'M'
  b.setUint32(2, fileSize, Endian.little);
  b.setUint32(10, pixelOffset, Endian.little);
  // BITMAPINFOHEADER
  b.setUint32(14, 40, Endian.little);
  b.setInt32(18, width, Endian.little);
  b.setInt32(22, height, Endian.little); // positive = bottom-up
  b.setUint16(26, 1, Endian.little); // planes
  b.setUint16(28, 8, Endian.little); // bits per pixel
  b.setUint32(34, imageSize, Endian.little);
  b.setUint32(46, 256, Endian.little); // colors used
  // Grayscale palette
  for (var i = 0; i < 256; i++) {
    final p = 54 + i * 4;
    b.setUint8(p, i);
    b.setUint8(p + 1, i);
    b.setUint8(p + 2, i);
  }

  final out = b.buffer.asUint8List();
  for (var y = 0; y < height; y++) {
    final src = y * width;
    final dst = pixelOffset + (height - 1 - y) * rowSize;
    out.setRange(dst, dst + width, gray, src);
  }
  return out;
}
