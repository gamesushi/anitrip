import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../plan/pilgrimage_models.dart';

/// A photo farther than this from every point is not matched on its own.
const backfillMatchRadiusMeters = 150.0;

/// Degrees, minutes and seconds to signed decimal degrees; S and W are
/// negative.
double exifCoordinate({
  required double degrees,
  required double minutes,
  required double seconds,
  String? ref,
}) {
  final value = degrees + minutes / 60 + seconds / 3600;
  final r = ref?.trim().toUpperCase();
  return r == 'S' || r == 'W' ? -value : value;
}

/// Null for an out-of-range position, or the 0,0 some cameras write when
/// they had no fix.
LatLng? validPhotoLocation(double lat, double lng) {
  if (!lat.isFinite || !lng.isFinite) return null;
  if (lat.abs() > 90 || lng.abs() > 180) return null;
  if (lat == 0 && lng == 0) return null;
  return LatLng(lat, lng);
}

@immutable
class PointMatch {
  const PointMatch(this.point, this.meters);
  final PilgrimagePoint point;
  final double meters;
}

/// The point nearest to [location] within [radiusMeters], or null.
PointMatch? nearestPoint(
  LatLng location,
  Iterable<PilgrimagePoint> points, {
  double radiusMeters = backfillMatchRadiusMeters,
}) {
  const distance = Distance();
  PointMatch? best;
  for (final point in points) {
    final meters = distance(location, point.position);
    if (meters <= radiusMeters && (best == null || meters < best.meters)) {
      best = PointMatch(point, meters);
    }
  }
  return best;
}

/// One picked photo and what it will be checked in as.
class BackfillItem {
  BackfillItem({required this.path, this.location, this.capturedAt, this.match})
    : point = match?.point,
      selected = match != null;

  final String path;
  final LatLng? location;
  final DateTime? capturedAt;

  /// The automatic match, kept to show its distance.
  final PointMatch? match;

  /// The point it will be checked in at; the user can change it.
  PilgrimagePoint? point;
  bool selected;

  bool get ready => selected && point != null;
}

/// Points sorted for the manual picker: nearest to [location] first when
/// the photo has one, else in plan order.
List<PilgrimagePoint> pointsForPicker(
  List<PilgrimagePoint> points,
  LatLng? location,
) {
  if (location == null) return points;
  const distance = Distance();
  return [...points]..sort(
    (a, b) => distance(
      location,
      a.position,
    ).compareTo(distance(location, b.position)),
  );
}
