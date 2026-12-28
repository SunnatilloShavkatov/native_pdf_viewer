import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Rewrites the Hive box at [path] without the entries whose key is not valid UTF-8.
///
/// Up to 0.4.0 a key over 255 bytes was written as it was, and Hive stored only the lowest byte of its length. When that
/// cut the key inside a character, Hive could not open the box again, and the data of all documents was out of reach.
/// The other entries are copied byte for byte, up to the first damaged one: Hive does not read past it either.
Future<void> removeUnreadableHiveKeys(String path) async {
  final File repaired = File('$path.repair');
  final RandomAccessFile source = await File(path).open();
  try {
    final RandomAccessFile target = await repaired.open(mode: FileMode.write);
    try {
      await _copyReadableFrames(source, target);
      await target.flush();
    } finally {
      await target.close();
    }
  } finally {
    await source.close();
  }
  await repaired.rename(path);
}

/// A frame is its length (uint32, little endian, with these 4 bytes), the key, the value and the CRC-32 of all that.
Future<void> _copyReadableFrames(RandomAccessFile source, RandomAccessFile target) async {
  final int end = await source.length();
  int offset = 0;
  while (end - offset >= _minFrameLength) {
    final int length = ByteData.sublistView(await source.read(4)).getUint32(0, Endian.little);
    if (length < _minFrameLength || length > end - offset) {
      return;
    }
    await source.setPosition(offset);
    final Uint8List frame = await source.read(length);
    // Hive does not open a box whose first frame has a wrong checksum, and a removed frame can make this one the first.
    if (_crc32(frame, length - 4) != ByteData.sublistView(frame).getUint32(length - 4, Endian.little)) {
      return;
    }
    if (_hasReadableKey(frame)) {
      await target.writeFrom(frame);
    }
    offset += length;
  }
}

const int _minFrameLength = 8;
const int _stringKeyType = 1;

int _crc32(Uint8List bytes, int end) {
  int crc = 0xFFFFFFFF;
  for (int i = 0; i < end; i++) {
    crc ^= bytes[i];
    for (int bit = 0; bit < 8; bit++) {
      crc = crc.isOdd ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

/// The key starts at byte 4: its type, the length of a string key in one byte, and the string.
bool _hasReadableKey(Uint8List frame) {
  if (frame[4] != _stringKeyType) {
    return true;
  }
  final int keyEnd = 6 + frame[5];
  if (keyEnd > frame.length) {
    return false;
  }
  try {
    utf8.decode(Uint8List.sublistView(frame, 6, keyEnd));
    return true;
  } on FormatException {
    return false;
  }
}
