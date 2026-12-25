import 'package:anitrip/map/route_leg_cache.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan_transfer/plan_export_v2.dart';
import 'package:anitrip/plan_transfer/plan_import_package.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

PilgrimagePlan _plan() {
  final at = DateTime(2026);
  const work = PilgrimageWork(
    id: 'w',
    title: 'W',
    subtitle: '',
    city: '宇治市',
    source: WorkSource.manual,
  );
  PilgrimagePoint point(String id, double lat, int order) => PilgrimagePoint(
    id: id,
    work: work,
    name: id,
    subtitle: '',
    position: LatLng(lat, 135.8),
    episodeLabel: '',
    referenceLabel: '',
    groupId: 'g',
    groupOrderIndex: order,
  );
  return PilgrimagePlan(
    id: 'plan',
    name: 'P',
    area: '宇治市',
    works: const [work],
    groups: [
      PilgrimagePlanGroup(id: 'g', name: 'G', orderIndex: 0, createdAt: at),
    ],
    points: [point('a', 34.890, 0), point('b', 34.891, 1)],
    createdAt: at,
    updatedAt: at,
  );
}

CachedRouteLeg _leg(LatLng from, LatLng to) => CachedRouteLeg(
  from: from,
  to: to,
  shape: [from, LatLng((from.latitude + to.latitude) / 2, 135.8001), to],
  maneuvers: const [],
  distanceKm: 0.12,
  duration: const Duration(minutes: 2),
  cachedAt: DateTime(2026),
);

void main() {
  test(
    'cached legs of the plan travel in the package; strays do not',
    () async {
      final plan = _plan();
      final a = plan.points[0].position;
      final b = plan.points[1].position;
      final stray = _leg(const LatLng(10, 10), const LatLng(10.001, 10));
      final result = await buildPlanExportV2Package(
        plan: plan,
        visitRecords: const [],
        options: const PlanExportV2Options(
          mode: PlanExportV2Mode.planOnly,
          includeFullReferenceCache: false,
        ),
        exportedAt: DateTime(2026),
        networkBytesReader: (_) async => null,
        routeLegs: [_leg(a, b), stray],
      );
      final package = readPlanImportPackageFromBytes(
        result.bytes,
        sourceName: 'p.sjhplan',
      );
      expect(package.routeLegs, hasLength(1));
      expect(package.routeLegs.single.from, a);
      expect(package.routeLegs.single.shape, hasLength(3));
      expect((package.manifest['counts'] as Map)['routeLegs'], 2);
    },
  );

  test('a package without legs imports with none', () async {
    final result = await buildPlanExportV2Package(
      plan: _plan(),
      visitRecords: const [],
      options: const PlanExportV2Options(
        mode: PlanExportV2Mode.planOnly,
        includeFullReferenceCache: false,
      ),
      networkBytesReader: (_) async => null,
    );
    final package = readPlanImportPackageFromBytes(
      result.bytes,
      sourceName: 'p.sjhplan',
    );
    expect(package.routeLegs, isEmpty);
  });
}
