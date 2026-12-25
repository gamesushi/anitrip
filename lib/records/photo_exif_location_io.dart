import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';

import 'photo_backfill.dart';

/// The GPS position stored in a JPEG's EXIF, or null when there is none
/// (or the file is not a JPEG).
Future<LatLng?> readPhotoLocation(String path) async {
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    final exif = img.JpegDecoder().decode(await file.readAsBytes())?.exif;
    if (exif == null) return null;
    final gps = exif.gpsIfd;
    double? coordinate(int valueTag, int refTag) {
      final value = gps[valueTag];
      if (value == null || value.length < 3) return null;
      return exifCoordinate(
        degrees: value.toDouble(0),
        minutes: value.toDouble(1),
        seconds: value.toDouble(2),
        ref: gps[refTag]?.toString(),
      );
    }

    final lat = coordinate(0x0002, 0x0001);
    final lng = coordinate(0x0004, 0x0003);
    if (lat == null || lng == null) return null;
    return validPhotoLocation(lat, lng);
  } catch (_) {
    return null;
  }
}
