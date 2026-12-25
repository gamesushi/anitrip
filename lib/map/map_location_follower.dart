import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Below this speed (m/s) the GPS course is noise, so the last heading stays.
const minHeadingSpeed = 0.8;

/// The travel direction in degrees (0 = north, clockwise), or null when the
/// fix does not carry a usable one.
double? headingFromFix({required double heading, required double speed}) {
  if (!heading.isFinite || heading < 0 || heading > 360) return null;
  if (!speed.isFinite || speed < minHeadingSpeed) return null;
  return heading % 360;
}

typedef PositionStreamFactory =
    Stream<Position> Function(LocationSettings settings);

/// Compass headings in degrees from north; null entries mean no reading.
typedef HeadingStreamFactory = Stream<double?> Function();

Stream<double?> _deviceCompass() {
  if (kIsWeb) return const Stream.empty();
  return FlutterCompass.events?.map((event) => event.heading) ??
      const Stream.empty();
}

/// Below this speed the compass gives the direction; faster, the direction
/// of travel does (it does not swing when the phone is held at an angle).
const compassBelowSpeed = 1.5;

/// Keeps the map's own position and heading up to date while the map is
/// visible. It never asks for permission: [start] is called after the user
/// has located themselves once, so permission is already granted.
class MapLocationFollower extends ChangeNotifier {
  MapLocationFollower({
    PositionStreamFactory? streamFactory,
    HeadingStreamFactory? headingFactory,
  }) : _streamFactory =
           streamFactory ??
           ((settings) =>
               Geolocator.getPositionStream(locationSettings: settings)),
       _headingFactory = headingFactory ?? _deviceCompass;

  final PositionStreamFactory _streamFactory;
  final HeadingStreamFactory _headingFactory;
  StreamSubscription<Position>? _subscription;
  StreamSubscription<double?>? _compass;
  double? _compassHeading;
  double _speed = 0;
  bool _disposed = false;

  LatLng? position;
  double? accuracy;

  /// Direction of travel in degrees, null until the user has moved.
  double? heading;
  bool get isRunning => _subscription != null;

  /// Seeds the marker with a one-off fix, so it does not jump when the
  /// stream's first fix arrives.
  void seed(LatLng value) {
    position = value;
    notifyListeners();
  }

  void start() {
    if (_disposed || _subscription != null) return;
    _subscription = _streamFactory(
      const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 3,
      ),
    ).listen(_onFix, onError: (Object _) {}, cancelOnError: false);
    try {
      _compass = _headingFactory().listen(
        _onCompass,
        onError: (Object _) {},
        cancelOnError: false,
      );
    } catch (_) {
      // No compass on this device: the direction of travel is used.
    }
  }

  void _onCompass(double? value) {
    if (_disposed || value == null || !value.isFinite) return;
    final next = value % 360;
    // Ignore tiny wobbles so the marker does not rebuild every frame.
    final previous = _compassHeading;
    if (previous != null && _angleBetween(previous, next) < 2) return;
    _compassHeading = next;
    if (_speed < compassBelowSpeed) {
      heading = next;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    final subscription = _subscription;
    _subscription = null;
    final compass = _compass;
    _compass = null;
    await compass?.cancel();
    await subscription?.cancel();
  }

  void _onFix(Position fix) {
    if (_disposed) return;
    if (!fix.latitude.isFinite ||
        !fix.longitude.isFinite ||
        fix.latitude.abs() > 90 ||
        fix.longitude.abs() > 180) {
      return;
    }
    position = LatLng(fix.latitude, fix.longitude);
    accuracy = fix.accuracy > 0 ? fix.accuracy : null;
    _speed = fix.speed.isFinite ? fix.speed : 0;
    final course = headingFromFix(heading: fix.heading, speed: fix.speed);
    heading = _speed >= compassBelowSpeed
        ? (course ?? _compassHeading ?? heading)
        : (_compassHeading ?? course ?? heading);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stop());
    super.dispose();
  }
}

double _angleBetween(double a, double b) {
  final d = (a - b).abs() % 360;
  return d > 180 ? 360 - d : d;
}
