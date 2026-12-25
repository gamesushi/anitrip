import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/map/gps_track.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan/pilgrimage_plan_controller.dart';
import 'package:anitrip/records/footprint_map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

PilgrimageVisitRecord _record(String id, String pointId, DateTime at) =>
    PilgrimageVisitRecord(
      id: id,
      planId: 'p',
      pointId: pointId,
      workId: 'w',
      photoPath: 'x.jpg',
      referenceMode: 'none',
      capturedAt: at,
    );

void main() {
  test('check-ins are grouped by day, newest day first, in time order', () {
    final days = footprintsByDay(
      [
        _record('r3', 'b', DateTime(2026, 5, 2, 9)),
        _record('r2', 'b', DateTime(2026, 5, 1, 15)),
        _record('r1', 'a', DateTime(2026, 5, 1, 10)),
        _record('gone', 'missing', DateTime(2026, 5, 1, 11)),
      ],
      {'a': const LatLng(35, 135), 'b': const LatLng(35.01, 135)},
    );
    expect(days.keys, [DateTime(2026, 5, 2), DateTime(2026, 5, 1)]);
    expect(days[DateTime(2026, 5, 1)]!.map((s) => s.record.id), ['r1', 'r2']);
  });

  testWidgets('a day chip shows only that day, numbered', (tester) async {
    final repository = SamplePilgrimageRepository();
    final plan = await repository.loadActivePlan();
    final controller = PilgrimagePlanController(
      plan: plan,
      visitRepository: repository,
    );
    await controller.loadVisitRecords();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: FootprintMapScreen(
          controller: controller,
          settings: const AppSettings(
            mapTileProvider: MapTileProvider.openStreetMap,
          ),
          trackStore: InMemoryGpsTrackStore(),
        ),
      ),
    );
    await tester.pump();
    final records = controller.visitRecords;
    expect(records, isNotEmpty);
    final days = footprintsByDay(records, {
      for (final p in controller.points) p.id: p.position,
    });
    final newest = days.values.first;
    expect(find.text('这一天 ${newest.length} 次打卡，按时间顺序编号'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text('全部'));
    await tester.pump();
    final all = days.values.fold<int>(0, (n, d) => n + d.length);
    expect(find.text('全部 · $all 次打卡'), findsOneWidget);
  });
}
