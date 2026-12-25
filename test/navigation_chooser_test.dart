import 'package:anitrip/map/navigation_chooser.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  final at = DateTime(2026);
  const work = PilgrimageWork(
    id: 'w',
    title: 'W',
    subtitle: '',
    city: 'C',
    source: WorkSource.manual,
  );
  PilgrimagePoint p(String id, int order, {String? group = 'g'}) =>
      PilgrimagePoint(
        id: id,
        work: work,
        name: id,
        subtitle: '',
        position: LatLng(35 + order / 1000, 135),
        episodeLabel: '',
        referenceLabel: '',
        groupId: group,
        groupOrderIndex: order,
      );
  final points = [
    p('a', 0),
    p('b', 1),
    p('c', 2),
    p('d', 3),
    p('x', 0, group: null),
  ];
  PilgrimagePlan plan(Set<String> done) => PilgrimagePlan(
    id: 'plan',
    name: 'P',
    area: 'C',
    works: const [work],
    groups: [
      PilgrimagePlanGroup(id: 'g', name: 'G', orderIndex: 0, createdAt: at),
    ],
    points: points,
    completedPointIds: done,
    createdAt: at,
    updatedAt: at,
  );

  test('stops run from the point to the end, skipping visited ones', () {
    expect(groupStopsFrom(points[1], plan({'c'})).map((s) => s.id), ['b', 'd']);
  });

  test('no group, last stop, or no plan gives nothing', () {
    expect(groupStopsFrom(points[4], plan({})), isEmpty);
    expect(groupStopsFrom(points[3], plan({})), isEmpty);
    expect(groupStopsFrom(points[0], null), isEmpty);
  });
}
