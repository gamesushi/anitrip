import 'package:flutter/foundation.dart';

import '../plan/pilgrimage_models.dart';

/// How far the user is through one city's pilgrimage points.
@immutable
class CityProgress {
  const CityProgress({
    required this.city,
    required this.visited,
    required this.total,
    required this.checkins,
  });

  final String city;

  /// Points in this city with at least one check-in.
  final int visited;

  /// Points in this city, in the plan or checked in.
  final int total;
  final int checkins;

  double get fraction => total == 0 ? 0 : visited / total;
  bool get lit => visited > 0;
}

/// The city of a work: Bangumi-only works keep compound meta in `city`
/// ("宇治市 / 2015"), so only the first segment is a place.
String? cityOfWork(PilgrimageWork? work) {
  final raw = work?.city.split('/').first.trim();
  return raw == null || raw.isEmpty ? null : raw;
}

/// One row per city that has plan points or check-ins. Lit cities come
/// first, the most complete on top; unvisited cities follow by size.
List<CityProgress> cityProgressFor({
  required Iterable<PilgrimagePoint> points,
  required Iterable<PilgrimageVisitRecord> records,
  required Map<String, PilgrimageWork> worksById,
}) {
  final pointsByCity = <String, Set<String>>{};
  for (final point in points) {
    final city = cityOfWork(point.work);
    if (city == null) continue;
    pointsByCity.putIfAbsent(city, () => {}).add(point.id);
  }
  final visitedByCity = <String, Set<String>>{};
  final checkinsByCity = <String, int>{};
  for (final record in records) {
    final city = cityOfWork(worksById[record.workId]);
    if (city == null) continue;
    visitedByCity.putIfAbsent(city, () => {}).add(record.pointId);
    checkinsByCity.update(city, (v) => v + 1, ifAbsent: () => 1);
  }
  final cities = {...pointsByCity.keys, ...visitedByCity.keys};
  final result = [
    for (final city in cities)
      () {
        final visited = visitedByCity[city] ?? const <String>{};
        final all = {...?pointsByCity[city], ...visited};
        return CityProgress(
          city: city,
          visited: visited.length,
          total: all.length,
          checkins: checkinsByCity[city] ?? 0,
        );
      }(),
  ];
  result.sort((a, b) {
    if (a.lit != b.lit) return a.lit ? -1 : 1;
    if (a.lit) {
      final byFraction = b.fraction.compareTo(a.fraction);
      if (byFraction != 0) return byFraction;
    }
    final byTotal = b.total.compareTo(a.total);
    return byTotal != 0 ? byTotal : a.city.compareTo(b.city);
  });
  return result;
}
