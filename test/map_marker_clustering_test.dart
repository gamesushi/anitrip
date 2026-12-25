import 'package:anitrip/map/map_marker_clustering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  final camera = MapCamera(
    crs: const Epsg3857(),
    center: const LatLng(35, 139),
    zoom: 15,
    rotation: 0,
    nonRotatedSize: const Size(800, 600),
    minZoom: 4,
    maxZoom: 24,
  );

  test('clusters nearby markers and keeps distant ones apart', () {
    const points = [
      LatLng(35, 139),
      LatLng(35.0001, 139.0001),
      LatLng(35.01, 139.01),
    ];
    final clusters = clusterMapMarkers<LatLng>(
      items: points,
      positionOf: (p) => p,
      camera: camera,
      radiusPixels: 64,
    );
    expect(clusters, hasLength(2));
    expect(clusters.map((c) => c.items.length), containsAll([2, 1]));
  });

  test('the selected marker stays outside a nearby cluster, last', () {
    const selected = LatLng(35.0001, 139.0001);
    const points = [LatLng(35, 139), selected, LatLng(35.0002, 139.0002)];
    final clusters = clusterMapMarkers<LatLng>(
      items: points,
      positionOf: (p) => p,
      camera: camera,
      radiusPixels: 64,
      keepSeparate: (p) => p == selected,
    );
    expect(clusters, hasLength(2));
    expect(clusters.last.items, [selected]);
    expect(clusters.first.items, hasLength(2));
  });

  test('a tap zooms in two steps but not past the merge zoom', () {
    expect(nextClusterZoom(camera), mapClusterMaxZoom + 0.25);
    final far = camera.withPosition(zoom: 10);
    expect(nextClusterZoom(far), 12);
  });

  Future<void> pumpBadge(WidgetTester tester, int count, int done) =>
      tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: MapMarkerClusterBadge(
              count: count,
              doneCount: done,
              semanticLabel: 'label',
              onTap: () {},
            ),
          ),
        ),
      );

  testWidgets('the badge shows the count', (tester) async {
    await pumpBadge(tester, 12, 3);
    expect(find.text('12'), findsOneWidget);
    await pumpBadge(tester, 1200, 0);
    expect(find.text('999+'), findsOneWidget);
  });

  testWidgets('the badge reads its label to screen readers', (tester) async {
    await pumpBadge(tester, 4, 4);
    expect(find.bySemanticsLabel(RegExp('label')), findsOneWidget);
  });
}
