import 'dart:io';

import 'photo_location.dart';

/// Writes [location] into the photo at [path] in place. The new file is
/// written next to it first and then moved over, so a failure leaves the
/// original photo untouched. Returns whether the location was written.
Future<bool> writePhotoLocationToFile(
  String path,
  PhotoLocationData location,
) async {
  final file = File(path);
  final temp = File('$path.gps');
  try {
    if (!await file.exists()) return false;
    final updated = addPhotoLocationToJpeg(await file.readAsBytes(), location);
    if (updated == null) return false;
    await temp.writeAsBytes(updated, flush: true);
    await temp.rename(path);
    return true;
  } catch (_) {
    try {
      if (await temp.exists()) await temp.delete();
    } catch (_) {}
    return false;
  }
}
