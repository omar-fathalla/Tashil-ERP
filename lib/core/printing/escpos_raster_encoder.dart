import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Maximum rows allowed per `GS v 0` raster chunk (`TAS2-114`).
const int kMaxEscPosRasterRowsPerChunk = 255;

/// Default luminance threshold (`0..255`) for 1-bit monochrome conversion.
/// Pixels with luma `< 128` become black (bit `1`); `>= 128` become white.
const int kDefaultEscPosLumaThreshold = 128;

/// ESC/POS `ESC @` — initialize printer.
const List<int> escPosInitBytes = <int>[0x1B, 0x40];

/// ESC/POS `ESC a 1` — center alignment.
const List<int> escPosAlignCenterBytes = <int>[0x1B, 0x61, 0x01];

/// ESC/POS `GS V 66 0` — feed and partial cut.
const List<int> escPosCutBytes = <int>[0x1D, 0x56, 66, 0];

/// Returns ESC/POS `ESC d n` (`1B 64 n`) bytes to feed [lines] text rows.
///
/// Returns an empty buffer when `lines <= 0`. Values above 255 are emitted as
/// sequential `ESC d 255` commands.
Uint8List escPosFeedBytes(int lines) {
  if (lines <= 0) return Uint8List(0);
  final out = BytesBuilder(copy: false);
  var remaining = lines;
  while (remaining > 0) {
    final chunk = math.min(255, remaining);
    out.add(<int>[0x1B, 0x64, chunk]);
    remaining -= chunk;
  }
  return out.toBytes();
}

/// Pure function: decodes [pngBytes] via `dart:ui` and encodes them into a
/// 1-bit ESC/POS raster stream (`ESC @`, `ESC a 1`, then one or more `GS v 0`
/// blocks of at most [maxRowsPerChunk] rows).
///
/// Luminance is thresholded at [lumaThreshold] (`128` by default) after
/// alpha-compositing onto white paper (`255`). Black pixels are encoded as
/// bit `1`, MSB first (bit 7 = leftmost pixel in each byte). For a 384 px wide
/// 58mm receipt, `xBytes = 48`.
Future<Uint8List> encodePngToEscPosRaster(
  Uint8List pngBytes, {
  int maxRowsPerChunk = kMaxEscPosRasterRowsPerChunk,
  int lumaThreshold = kDefaultEscPosLumaThreshold,
}) async {
  if (pngBytes.isEmpty) {
    throw ArgumentError.value(
      pngBytes,
      'pngBytes',
      'PNG bytes must not be empty',
    );
  }
  final codec = await ui.instantiateImageCodec(pngBytes);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final byteData = await image.toByteData();
      if (byteData == null) {
        throw StateError('Failed to decode PNG bitmap into raw RGBA pixels.');
      }
      final rgba = byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );
      return encodeRgbaToEscPosRaster(
        rgba,
        width: image.width,
        height: image.height,
        maxRowsPerChunk: maxRowsPerChunk,
        lumaThreshold: lumaThreshold,
      );
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// Pure synchronous encoder converting packed `rawRgba` (`4 * width * height`)
/// pixels into an ESC/POS raster command stream:
/// - `ESC @` (`1B 40`)
/// - `ESC a 1` (`1B 61 01`)
/// - One or more `GS v 0` (`1D 76 30 00 xL xH yL yH`) blocks of `<= 255` rows.
///
/// Transparent pixels are alpha-composited onto white thermal paper (`255`)
/// before computing integer BT.601 luma `(77 * R + 150 * G + 29 * B) >> 8`.
Uint8List encodeRgbaToEscPosRaster(
  Uint8List rgbaBytes, {
  required int width,
  required int height,
  int maxRowsPerChunk = kMaxEscPosRasterRowsPerChunk,
  int lumaThreshold = kDefaultEscPosLumaThreshold,
}) {
  if (width <= 0) {
    throw ArgumentError.value(width, 'width', 'Must be positive');
  }
  if (height <= 0) {
    throw ArgumentError.value(height, 'height', 'Must be positive');
  }
  if (maxRowsPerChunk < 1 || maxRowsPerChunk > kMaxEscPosRasterRowsPerChunk) {
    throw ArgumentError.value(
      maxRowsPerChunk,
      'maxRowsPerChunk',
      'Must be between 1 and $kMaxEscPosRasterRowsPerChunk',
    );
  }
  if (lumaThreshold < 0 || lumaThreshold > 256) {
    throw ArgumentError.value(
      lumaThreshold,
      'lumaThreshold',
      'Must be between 0 and 256',
    );
  }
  final expectedLen = width * height * 4;
  if (rgbaBytes.length < expectedLen) {
    throw ArgumentError.value(
      rgbaBytes.length,
      'rgbaBytes',
      'Expected at least $expectedLen bytes for ${width}x$height RGBA',
    );
  }

  final xBytes = (width + 7) ~/ 8;
  final xL = xBytes & 0xFF;
  final xH = (xBytes >> 8) & 0xFF;

  final out = BytesBuilder(copy: false)
    ..add(escPosInitBytes)
    ..add(escPosAlignCenterBytes);

  for (var startRow = 0; startRow < height; startRow += maxRowsPerChunk) {
    final chunkRows = math.min(maxRowsPerChunk, height - startRow);
    final yL = chunkRows & 0xFF;
    final yH = (chunkRows >> 8) & 0xFF;

    out.add(<int>[0x1D, 0x76, 0x30, 0x00, xL, xH, yL, yH]);

    final raster = Uint8List(chunkRows * xBytes);
    for (var rowOffset = 0; rowOffset < chunkRows; rowOffset++) {
      final y = startRow + rowOffset;
      final rowByteStart = rowOffset * xBytes;
      final pixelRowStart = y * width;

      for (var byteCol = 0; byteCol < xBytes; byteCol++) {
        var packed = 0;
        final xBase = byteCol * 8;
        final bitsInByte = math.min(8, width - xBase);
        for (var bit = 0; bit < bitsInByte; bit++) {
          final pixelOffset = (pixelRowStart + xBase + bit) * 4;
          final r = rgbaBytes[pixelOffset];
          final g = rgbaBytes[pixelOffset + 1];
          final b = rgbaBytes[pixelOffset + 2];
          final a = rgbaBytes[pixelOffset + 3];

          final int compR;
          final int compG;
          final int compB;
          if (a == 255) {
            compR = r;
            compG = g;
            compB = b;
          } else {
            final invA = 255 - a;
            compR = (r * a + 255 * invA + 127) ~/ 255;
            compG = (g * a + 255 * invA + 127) ~/ 255;
            compB = (b * a + 255 * invA + 127) ~/ 255;
          }

          final luma = (77 * compR + 150 * compG + 29 * compB) >> 8;
          if (luma < lumaThreshold) {
            packed |= 0x80 >> bit;
          }
        }
        raster[rowByteStart + byteCol] = packed;
      }
    }
    out.add(raster);
  }

  return out.toBytes();
}
