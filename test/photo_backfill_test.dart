import 'dart:io';

import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan/pilgrimage_plan_controller.dart';
import 'package:anitrip/records/photo_backfill.dart';
import 'package:anitrip/records/photo_backfill_screen.dart';
import 'package:anitrip/records/photo_exif_location_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
// ignore: implementation_imports
import 'package:image/src/util/rational.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('EXIF degrees, minutes, seconds become signed degrees', () {
    expect(
      exifCoordinate(degrees: 34, minutes: 53, seconds: 24, ref: 'N'),
      closeTo(34.89, 1e-9),
    );
    expect(
      exifCoordinate(degrees: 135, minutes: 48, seconds: 0, ref: 'W'),
      -135.8,
    );
    expect(validPhotoLocation(0, 0), isNull);
    expect(validPhotoLocation(91, 0), isNull);
    expect(validPhotoLocation(34.9, 135.8), const LatLng(34.9, 135.8));
  });

  test('a photo matches the nearest point within the radius only', () {
    final base = samplePilgrimagePlan.points.first;
    final near = base.copyWith(id: 'near', position: const LatLng(35, 135));
    final nearer = base.copyWith(
      id: 'nearer',
      position: const LatLng(35.0004, 135),
    );
    final far = base.copyWith(id: 'far', position: const LatLng(35.01, 135));
    final match = nearestPoint(const LatLng(35.0005, 135), [near, nearer, far]);
    expect(match?.point.id, 'nearer');
    expect(match!.meters, lessThan(20));
    expect(nearestPoint(const LatLng(35.005, 135), [near, far]), isNull);
  });

  test('the GPS position is read back from a JPEG', () async {
    final image = img.Image(width: 8, height: 8);
    final gps = image.exif.gpsIfd;
    gps[0x0001] = img.IfdValueAscii('N');
    gps[0x0002] = img.IfdValueRational.list([
      Rational(34, 1),
      Rational(53, 1),
      Rational(2412, 100),
    ]);
    gps[0x0003] = img.IfdValueAscii('E');
    gps[0x0004] = img.IfdValueRational.list([
      Rational(135, 1),
      Rational(48, 1),
      Rational(0, 1),
    ]);
    final dir = await Directory.systemTemp.createTemp('backfill');
    final file = File('${dir.path}/p.jpg')
      ..writeAsBytesSync(img.encodeJpg(image));
    final location = await readPhotoLocation(file.path);
    expect(location!.latitude, closeTo(34.8900, 1e-4));
    expect(location.longitude, closeTo(135.8, 1e-6));
    expect(await readPhotoLocation('${dir.path}/missing.jpg'), isNull);
    await dir.delete(recursive: true);
  });

  testWidgets('matched photos are checked in; others wait for a choice', (
    tester,
  ) async {
    final repository = SamplePilgrimageRepository(visitRecords: const []);
    final plan = await repository.loadActivePlan();
    final controller = PilgrimagePlanController(
      plan: plan,
      visitRepository: repository,
    );
    final target = plan.points.first;
    final copied = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: PhotoBackfillScreen(
          controller: controller,
          pickPhotos: () async => ['a.jpg', 'b.jpg'],
          readLocation: (path) async =>
              path == 'a.jpg' ? target.position : null,
          readCaptureTime: (path) async => DateTime(2025, 5, 1),
          copyPhoto: (path) async {
            copied.add(path);
            return 'copied-$path';
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(target.name), findsOneWidget);
    expect(find.text('照片没有位置信息，点这里选点位'), findsOneWidget);
    expect(find.text('补打卡 1 张'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('backfill-save')));
    await tester.pumpAndSettle();
    expect(copied, ['a.jpg']);
    final records = controller.visitRecords;
    expect(records.single.pointId, target.id);
    expect(records.single.capturedAt, DateTime(2025, 5, 1));
    expect(controller.statusFor(target), VisitStatus.completed);
  });
}
