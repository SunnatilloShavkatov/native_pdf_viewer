import 'dart:io';
import 'dart:typed_data';

/// Encodes [pixels] as an opaque 8-bit RGB PNG. A pixel is four bytes, RGB and one that is ignored; rows are [stride]
/// bytes apart.
///
/// Every row stores the difference to the row above, which turns the empty parts of a page into zeros, and the fastest
/// compression level is enough for them.
Uint8List encodePng(Uint8List pixels, {required int width, required int height, required int stride}) {
  final int rowLength = width * 3 + 1;
  final Uint8List rows = Uint8List(rowLength * height);
  for (int y = 0; y < height; y++) {
    int to = y * rowLength;
    int from = y * stride;
    if (y == 0) {
      to++;
      for (int x = 0; x < width; x++, from += 4, to += 3) {
        rows[to] = pixels[from];
        rows[to + 1] = pixels[from + 1];
        rows[to + 2] = pixels[from + 2];
      }
    } else {
      rows[to++] = _filterUp;
      int above = from - stride;
      for (int x = 0; x < width; x++, from += 4, above += 4, to += 3) {
        rows[to] = pixels[from] - pixels[above];
        rows[to + 1] = pixels[from + 1] - pixels[above + 1];
        rows[to + 2] = pixels[from + 2] - pixels[above + 2];
      }
    }
  }
  final ByteData header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // Bits per channel.
    ..setUint8(9, 2); // RGB.
  final BytesBuilder png = BytesBuilder(copy: false)..add(_signature);
  _addChunk(png, 'IHDR', header.buffer.asUint8List());
  _addChunk(png, 'IDAT', ZLibCodec(level: 1).encode(rows) as Uint8List);
  _addChunk(png, 'IEND', Uint8List(0));
  return png.takeBytes();
}

const int _filterUp = 2;

final Uint8List _signature = Uint8List.fromList(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

void _addChunk(BytesBuilder png, String type, Uint8List data) {
  final Uint8List typeBytes = Uint8List.fromList(type.codeUnits);
  png
    ..add(_uint32(data.length))
    ..add(typeBytes)
    ..add(data)
    ..add(_uint32(_crc(data, _crc(typeBytes, 0xFFFFFFFF)) ^ 0xFFFFFFFF));
}

Uint8List _uint32(int value) => (ByteData(4)..setUint32(0, value)).buffer.asUint8List();

int _crc(Uint8List data, int start) {
  int crc = start;
  for (final int byte in data) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return crc;
}

final Uint32List _crcTable = Uint32List.fromList(<int>[for (int i = 0; i < 256; i++) _crcOf(i)]);

int _crcOf(int byte) {
  int crc = byte;
  for (int bit = 0; bit < 8; bit++) {
    crc = crc.isOdd ? 0xEDB88320 ^ (crc >> 1) : crc >> 1;
  }
  return crc;
}
