import 'photo_location.dart';

/// Web has no camera capture files to write into.
Future<bool> writePhotoLocationToFile(
  String path,
  PhotoLocationData location,
) async => false;
