import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/map/route_leg_cache.dart';
import 'package:anitrip/map/valhalla_route_client.dart';
import 'package:anitrip/plan/offline_prep_sheet.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan/pilgrimage_plan_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _NoStore implements RouteLegStore {
  @override
  bool get isSupported => true;
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String contents) async {}
  @override
  Future<void> delete() async {}
  @override
  Future<int> byteCount() async => 0;
}

class _OfflineClient extends ValhallaRouteClient {
  @override
  Future<NavigationRoute> route({
    required String baseUrl,
    required List<LatLng> locations,
  }) async => throw const ValhallaRouteException('x', unreachable: true);
}

PilgrimagePlan _plan() {
  final createdAt = DateTime(2026);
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
      PilgrimagePlanGroup(
        id: 'g',
        name: '片区 A',
        orderIndex: 0,
        createdAt: createdAt,
      ),
    ],
    points: [point('a', 34.89, 0), point('b', 34.891, 1)],
    createdAt: createdAt,
    updatedAt: createdAt,
  );
}

void main() {
  testWidgets('lists each group and reports a partial preparation', (
    tester,
  ) async {
    final controller = PilgrimagePlanController(plan: _plan());
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          body: OfflinePrepSheet(
            controller: controller,
            settings: const AppSettings(
              mapTileProvider: MapTileProvider.openStreetMap,
            ),
            repository: SamplePilgrimageRepository(),
            legCache: RouteLegCache(storeOverride: _NoStore()),
            routeClient: _OfflineClient(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('片区 A'), findsOneWidget);
    expect(find.text('参考图：已齐'), findsOneWidget);
    expect(find.text('步行路线：缺 1/1 段'), findsOneWidget);
    expect(find.textContaining('不允许离线保存'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('offline-prep-run')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.byKey(const ValueKey('offline-prep-result')), findsOneWidget);
    expect(find.textContaining('部分内容'), findsOneWidget);
  });
}
