import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:anitrip/map/map_location_follower.dart';

Position _fix(
  double lat,
  double lng, {
  double heading = -1,
  double speed = 0,
}) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime(2026),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: heading,
  headingAccuracy: 0,
  speed: speed,
  speedAccuracy: 0,
);

void main() {
  test('heading is only trusted while moving', () {
    expect(headingFromFix(heading: 90, speed: 1.5), 90);
    expect(headingFromFix(heading: 90, speed: 0.2), isNull);
    expect(headingFromFix(heading: -1, speed: 3), isNull);
    expect(headingFromFix(heading: 360, speed: 3), 0);
    expect(headingFromFix(heading: double.nan, speed: 3), isNull);
  });

  test(
    'follows the stream, keeps the last heading when standing still',
    () async {
      final controller = StreamController<Position>();
      final follower = MapLocationFollower(
        streamFactory: (_) => controller.stream,
        headingFactory: () => const Stream.empty(),
      );
      var notified = 0;
      follower.addListener(() => notified++);

      follower.start();
      follower.start(); // a second start must not subscribe twice
      expect(controller.hasListener, isTrue);

      controller.add(_fix(35, 135, heading: 45, speed: 2));
      await Future<void>.delayed(Duration.zero);
      expect(follower.position, const LatLng(35, 135));
      expect(follower.heading, 45);

      controller.add(_fix(35.0001, 135, heading: 0, speed: 0));
      await Future<void>.delayed(Duration.zero);
      expect(follower.heading, 45);
      expect(notified, 2);

      controller.add(_fix(95, 0)); // out of range, ignored
      await Future<void>.delayed(Duration.zero);
      expect(notified, 2);

      await follower.stop();
      expect(controller.hasListener, isFalse);
      expect(follower.isRunning, isFalse);
      follower.dispose();
      await controller.close();
    },
  );

  test(
    'standing still the compass points; walking fast the course does',
    () async {
      final fixes = StreamController<Position>();
      final compass = StreamController<double?>();
      final follower = MapLocationFollower(
        streamFactory: (_) => fixes.stream,
        headingFactory: () => compass.stream,
      );
      follower.start();
      compass.add(120);
      await Future<void>.delayed(Duration.zero);
      expect(follower.heading, 120);

      compass.add(121); // a wobble under 2 degrees is ignored
      await Future<void>.delayed(Duration.zero);
      expect(follower.heading, 120);

      fixes.add(_fix(35, 135, heading: 30, speed: 2));
      await Future<void>.delayed(Duration.zero);
      expect(follower.heading, 30);

      compass.add(200); // while walking fast the compass does not take over
      await Future<void>.delayed(Duration.zero);
      expect(follower.heading, 30);

      fixes.add(_fix(35, 135, speed: 0));
      await Future<void>.delayed(Duration.zero);
      expect(follower.heading, 200);

      await follower.stop();
      expect(compass.hasListener, isFalse);
      follower.dispose();
      await fixes.close();
      await compass.close();
    },
  );
}
