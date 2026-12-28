import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:native_pdf_viewer/src/util/png_encoder.dart';

void main() {
  testWidgets('a PNG decodes to the same pixels, without the padding of the rows', (WidgetTester tester) async {
    const int width = 5;
    const int height = 4;
    const int stride = width * 4 + 8;
    final Uint8List pixels = Uint8List(stride * height);
    for (int i = 0; i < pixels.length; i++) {
      pixels[i] = (i * 37) & 0xFF;
    }

    await tester.runAsync(() async {
      final Uint8List png = encodePng(pixels, width: width, height: height, stride: stride);
      final ui.Codec codec = await ui.instantiateImageCodec(png);
      final ui.Image image = (await codec.getNextFrame()).image;
      final ByteData decoded = (await image.toByteData())!;

      expect((image.width, image.height), (width, height));
      for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
          final int from = y * stride + x * 4;
          final int at = (y * width + x) * 4;
          expect(
            <int>[for (int channel = 0; channel < 4; channel++) decoded.getUint8(at + channel)],
            <int>[pixels[from], pixels[from + 1], pixels[from + 2], 255],
            reason: 'pixel $x, $y',
          );
        }
      }
      image.dispose();
    });
  });
}
