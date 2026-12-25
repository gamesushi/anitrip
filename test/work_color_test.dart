import 'dart:typed_data';

import 'package:anitrip/records/work_color.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _png(void Function(img.Image image) paint) {
  final image = img.Image(width: 64, height: 64);
  paint(image);
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  test('a mostly blue frame with some red gives a blue work colour', () {
    final bytes = _png((image) {
      img.fill(image, color: img.ColorRgb8(40, 90, 220));
      img.fillRect(
        image,
        x1: 0,
        y1: 0,
        x2: 15,
        y2: 63,
        color: img.ColorRgb8(220, 40, 40),
      );
    });
    final hsv = HSVColor.fromColor(workColorFromImage(bytes)!);
    expect(hsv.hue, inInclusiveRange(200, 240));
    expect(hsv.value, inInclusiveRange(0.5, 0.82));
  });

  test('a grey picture has no work colour', () {
    final bytes = _png(
      (image) => img.fill(image, color: img.ColorRgb8(128, 128, 128)),
    );
    expect(workColorFromImage(bytes), isNull);
  });

  test('bytes that are not an image give none', () {
    expect(workColorFromImage(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
