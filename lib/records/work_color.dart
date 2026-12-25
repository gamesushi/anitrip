import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// The colour that best stands for an image (a frame of the work): the
/// most common vivid hue, toned so it works as a border. Null when the
/// image cannot be read or has no vivid colour (black and white, grey).
Color? workColorFromImage(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  final small = img.copyResize(decoded, width: 48);
  const buckets = 12;
  final weight = List<double>.filled(buckets, 0);
  final sumHue = List<double>.filled(buckets, 0);
  final sumSat = List<double>.filled(buckets, 0);
  final sumVal = List<double>.filled(buckets, 0);
  for (final pixel in small) {
    final c = HSVColor.fromColor(
      Color.fromARGB(255, pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt()),
    );
    if (c.saturation < 0.35 || c.value < 0.25 || c.value > 0.97) continue;
    final bucket = (c.hue / 360 * buckets).floor() % buckets;
    final w = c.saturation;
    weight[bucket] += w;
    sumHue[bucket] += c.hue * w;
    sumSat[bucket] += c.saturation * w;
    sumVal[bucket] += c.value * w;
  }
  var best = -1;
  for (var i = 0; i < buckets; i++) {
    if (weight[i] > 0 && (best < 0 || weight[i] > weight[best])) best = i;
  }
  // Too few vivid pixels: the picture has no colour worth naming.
  final total = weight.fold<double>(0, (a, b) => a + b);
  if (best < 0 || total < small.width * small.height * 0.02) return null;
  final w = weight[best];
  return HSVColor.fromAHSV(
    1,
    sumHue[best] / w,
    (sumSat[best] / w).clamp(0.45, 0.85),
    (sumVal[best] / w).clamp(0.5, 0.82),
  ).toColor();
}

/// [workColorFromImage] off the UI thread.
Future<Color?> workColorFromImageAsync(Uint8List bytes) async {
  final argb = await compute(_workColorArgb, bytes);
  return argb == null ? null : Color(argb);
}

int? _workColorArgb(Uint8List bytes) => workColorFromImage(bytes)?.toARGB32();
