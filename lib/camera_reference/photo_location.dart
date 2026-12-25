import 'dart:typed_data';

import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
// Not exported from the package root.
// ignore: implementation_imports
import 'package:image/src/util/rational.dart' show Rational;

/// Whether, and how, a photo taken in the app gets the user's GPS position
/// written into its EXIF. Ported from MiriaGo. Only the real position is
/// written, never the point's coordinates.
enum PhotoLocationStrategy {
  /// Ask the first time the shutter is pressed, then remember the answer.
  askOnFirstCapture,

  /// Never ask for location and never write GPS into photos.
  disabled,

  /// Use a recent fix (at most 15 minutes old) right away; get one only when
  /// there is none.
  useRecentLocation,

  /// Get a fresh fix on the confirmation page; saving waits for it.
  waitOnConfirmation,
}

PhotoLocationStrategy photoLocationStrategyFromIndex(int index) =>
    index >= 0 && index < PhotoLocationStrategy.values.length
    ? PhotoLocationStrategy.values[index]
    : PhotoLocationStrategy.askOnFirstCapture;

class PhotoLocationData {
  const PhotoLocationData({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.timestamp,
    this.altitude,
  });

  factory PhotoLocationData.fromPosition(Position position) {
    return PhotoLocationData(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      // Geolocator reports 0 when the platform has no altitude.
      altitude: position.altitude == 0 ? null : position.altitude,
      timestamp: position.timestamp,
    );
  }

  final double latitude;
  final double longitude;

  /// Horizontal accuracy in metres.
  final double accuracy;
  final double? altitude;
  final DateTime timestamp;
}

/// Why no location could be had for a photo.
enum PhotoLocationFailure { serviceOff, denied, failed }

class PhotoLocationException implements Exception {
  const PhotoLocationException(this.failure);
  final PhotoLocationFailure failure;

  @override
  String toString() => 'PhotoLocationException($failure)';
}

typedef LastKnownPositionReader = Future<Position?> Function();
typedef CurrentPositionResolver = Future<Position> Function();
typedef PhotoLocationPermissionReader = Future<LocationPermission> Function();

/// A fresh fix, asking for permission when it was never asked.
Future<Position> resolveCurrentPhotoPosition() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const PhotoLocationException(PhotoLocationFailure.serviceOff);
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    throw const PhotoLocationException(PhotoLocationFailure.denied);
  }
  try {
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
  } catch (_) {
    throw const PhotoLocationException(PhotoLocationFailure.failed);
  }
}

/// The last known fix when it is recent and good enough, else a fresh one.
Future<PhotoLocationData> resolveRecentPhotoLocation({
  LastKnownPositionReader? getLastKnownPosition,
  CurrentPositionResolver? resolveCurrentPosition,
  PhotoLocationPermissionReader? checkPermission,
  DateTime Function()? now,
  Duration maximumAge = const Duration(minutes: 15),
  double maximumAccuracyMeters = 250,
}) async {
  final permission = await (checkPermission ?? Geolocator.checkPermission)();
  if (permission == LocationPermission.whileInUse ||
      permission == LocationPermission.always) {
    Position? last;
    try {
      last = await (getLastKnownPosition ?? Geolocator.getLastKnownPosition)();
    } catch (_) {
      last = null;
    }
    final age = (now ?? DateTime.now)().difference(last?.timestamp ?? DateTime(0));
    if (last != null &&
        !age.isNegative &&
        age <= maximumAge &&
        last.accuracy <= maximumAccuracyMeters) {
      return PhotoLocationData.fromPosition(last);
    }
  }
  return PhotoLocationData.fromPosition(
    await (resolveCurrentPosition ?? resolveCurrentPhotoPosition)(),
  );
}

Future<PhotoLocationData> resolveFreshPhotoLocation({
  CurrentPositionResolver? resolveCurrentPosition,
}) async {
  return PhotoLocationData.fromPosition(
    await (resolveCurrentPosition ?? resolveCurrentPhotoPosition)(),
  );
}

/// [jpeg] with [location] written into its EXIF GPS block, keeping the rest
/// of the EXIF (orientation, capture time). The image data is not
/// re-encoded. Null when [jpeg] is not a JPEG or cannot be rewritten.
Uint8List? addPhotoLocationToJpeg(Uint8List jpeg, PhotoLocationData location) {
  if (jpeg.length < 4 || jpeg[0] != 0xFF || jpeg[1] != 0xD8) return null;
  try {
    final exif = img.decodeJpgExif(jpeg) ?? img.ExifData();
    final gps = exif.gpsIfd;
    final utc = location.timestamp.toUtc();
    gps[0x0000] = img.IfdByteValue.list(Uint8List.fromList([2, 3, 0, 0]));
    gps[0x0001] = img.IfdValueAscii(location.latitude < 0 ? 'S' : 'N');
    gps[0x0002] = _dms(location.latitude.abs());
    gps[0x0003] = img.IfdValueAscii(location.longitude < 0 ? 'W' : 'E');
    gps[0x0004] = _dms(location.longitude.abs());
    final altitude = location.altitude;
    if (altitude != null && altitude.isFinite) {
      gps[0x0005] = img.IfdByteValue(altitude < 0 ? 1 : 0);
      gps[0x0006] = img.IfdValueRational(
        (altitude.abs() * 100).round(),
        100,
      );
    } else {
      gps.data.remove(0x0005);
      gps.data.remove(0x0006);
    }
    gps[0x0007] = img.IfdValueRational.list([
      Rational(utc.hour, 1),
      Rational(utc.minute, 1),
      Rational(utc.second, 1),
    ]);
    gps[0x001D] = img.IfdValueAscii(
      '${utc.year.toString().padLeft(4, '0')}:'
      '${utc.month.toString().padLeft(2, '0')}:'
      '${utc.day.toString().padLeft(2, '0')}',
    );
    if (location.accuracy.isFinite && location.accuracy > 0) {
      gps[0x001F] = img.IfdValueRational(
        (location.accuracy * 100).round(),
        100,
      );
    }
    return img.injectJpgExif(jpeg, exif);
  } catch (_) {
    return null;
  }
}

/// Degrees, minutes and seconds as three EXIF rationals.
img.IfdValueRational _dms(double value) {
  final degrees = value.floor();
  final minutesFull = (value - degrees) * 60;
  final minutes = minutesFull.floor();
  final seconds = (minutesFull - minutes) * 60;
  return img.IfdValueRational.list([
    Rational(degrees, 1),
    Rational(minutes, 1),
    Rational((seconds * 10000).round(), 10000),
  ]);
}
