import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../app_theme.dart';

// Clustering algorithm and status ring ported from MiriaGo (MIT).

/// Below this zoom nearby spots merge into one badge; from it on every
/// spot has its own marker.
const mapClusterMaxZoom = 16.0;

/// Spots closer than this on screen merge.
const mapClusterRadiusPixels = 56.0;

class MapMarkerCluster<T> {
  const MapMarkerCluster({required this.items, required this.position});

  final List<T> items;
  final LatLng position;

  bool get isCluster => items.length > 1;
}

List<MapMarkerCluster<T>> clusterMapMarkers<T>({
  required Iterable<T> items,
  required LatLng Function(T item) positionOf,
  required MapCamera camera,
  required double radiusPixels,
  bool Function(T item)? keepSeparate,
}) {
  final radius = radiusPixels.clamp(1.0, 256.0);
  final radiusSquared = radius * radius;
  final buckets = <(int, int), List<_WorkingCluster<T>>>{};
  final workingClusters = <_WorkingCluster<T>>[];
  final separateClusters = <MapMarkerCluster<T>>[];

  for (final item in items) {
    final position = positionOf(item);
    if (keepSeparate?.call(item) ?? false) {
      separateClusters.add(MapMarkerCluster(items: [item], position: position));
      continue;
    }

    final projected = camera.projectAtZoom(position);
    final cell = _cellFor(projected, radius);
    _WorkingCluster<T>? nearest;
    var nearestDistanceSquared = double.infinity;
    final candidates = <_WorkingCluster<T>>{};

    for (var x = cell.$1 - 1; x <= cell.$1 + 1; x++) {
      for (var y = cell.$2 - 1; y <= cell.$2 + 1; y++) {
        candidates.addAll(buckets[(x, y)] ?? const []);
      }
    }

    for (final candidate in candidates) {
      final dx = projected.dx - candidate.center.dx;
      final dy = projected.dy - candidate.center.dy;
      final distanceSquared = dx * dx + dy * dy;
      if (distanceSquared <= radiusSquared &&
          distanceSquared < nearestDistanceSquared) {
        nearest = candidate;
        nearestDistanceSquared = distanceSquared;
      }
    }

    if (nearest == null) {
      final cluster = _WorkingCluster<T>(item, projected);
      workingClusters.add(cluster);
      buckets.putIfAbsent(cell, () => []).add(cluster);
      continue;
    }

    nearest.add(item, projected);
    final updatedCell = _cellFor(nearest.center, radius);
    final updatedBucket = buckets.putIfAbsent(updatedCell, () => []);
    if (!updatedBucket.contains(nearest)) {
      updatedBucket.add(nearest);
    }
  }

  return [
    for (final cluster in workingClusters)
      MapMarkerCluster(
        items: List<T>.unmodifiable(cluster.items),
        position: cluster.items.length == 1
            ? positionOf(cluster.items.single)
            : camera.unprojectAtZoom(cluster.center),
      ),
    ...separateClusters,
  ];
}

(int, int) _cellFor(Offset point, double cellSize) {
  return ((point.dx / cellSize).floor(), (point.dy / cellSize).floor());
}

class _WorkingCluster<T> {
  _WorkingCluster(T item, Offset point)
    : items = [item],
      _sumX = point.dx,
      _sumY = point.dy;

  final List<T> items;
  double _sumX;
  double _sumY;

  Offset get center => Offset(_sumX / items.length, _sumY / items.length);

  void add(T item, Offset point) {
    items.add(item);
    _sumX += point.dx;
    _sumY += point.dy;
  }
}

/// Size of the cluster circle including its status ring.
const mapClusterBadgeDiameter = 48.0;

/// The zoom a tap on a cluster goes to: two steps in, and never past the
/// zoom where spots stop merging.
double nextClusterZoom(MapCamera camera) => math.min(
  camera.maxZoom ?? 24,
  math.min(camera.zoom + 2, mapClusterMaxZoom + 0.25),
);

/// A cluster of map spots. The ring around the count shows how many are
/// already visited: a grey arc for that share, the whole badge grey once
/// every one is.
class MapMarkerClusterBadge extends StatelessWidget {
  const MapMarkerClusterBadge({
    required this.count,
    required this.onTap,
    required this.semanticLabel,
    this.doneCount = 0,
    super.key,
  });

  final int count;
  final int doneCount;
  final VoidCallback onTap;
  final String semanticLabel;

  static const _coreDiameter = 38.0;
  static const _ringWidth = 4.0;

  @override
  Widget build(BuildContext context) {
    final label = count > 999 ? '999+' : '$count';
    final done = doneCount.clamp(0, count);
    final allDone = count > 0 && done == count;
    final accent = AppColors.accent;
    final doneColor = AppColors.textSecondary;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        child: InkResponse(
          onTap: onTap,
          radius: mapClusterBadgeDiameter / 2,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: mapClusterBadgeDiameter,
            child: CustomPaint(
              key: const ValueKey('map-cluster-status-ring'),
              painter: _ClusterStatusRingPainter(
                doneFraction: count == 0 ? 0 : done / count,
                trackColor: accent.withValues(alpha: 0.28),
                doneColor: doneColor,
                width: _ringWidth,
              ),
              child: Center(
                child: Container(
                  width: _coreDiameter,
                  height: _coreDiameter,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: allDone ? doneColor : accent,
                    border: Border.all(color: Colors.white, width: 2.5),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: label.length >= 4 ? 12 : 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClusterStatusRingPainter extends CustomPainter {
  const _ClusterStatusRingPainter({
    required this.doneFraction,
    required this.trackColor,
    required this.doneColor,
    required this.width,
  });

  final double doneFraction;
  final Color trackColor;
  final Color doneColor;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    canvas.drawOval(rect, paint..color = trackColor);
    final fraction = doneFraction.clamp(0.0, 1.0);
    if (fraction <= 0) {
      return;
    }
    // Starts at twelve o'clock and runs clockwise.
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * fraction,
      false,
      paint..color = doneColor,
    );
  }

  @override
  bool shouldRepaint(_ClusterStatusRingPainter oldDelegate) =>
      oldDelegate.doneFraction != doneFraction ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.doneColor != doneColor ||
      oldDelegate.width != width;
}
