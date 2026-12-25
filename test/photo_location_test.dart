import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:anitrip/camera_reference/photo_location.dart';
import 'package:anitrip/camera_reference/photo_location_widgets.dart';
import 'package:anitrip/camera_reference/visit_record_confirmation_screen.dart';
import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/plan/pilgrimage_plan_controller.dart';
import 'package:anitrip/settings/extra_prefs.dart';
import 'package:anitrip/camera_reference/photo_location_save_io.dart';
import 'package:anitrip/records/photo_exif_location_io.dart';

PhotoLocationData _at(double lat, double lng) => PhotoLocationData(
  latitude: lat,
  longitude: lng,
  accuracy: 8.5,
  altitude: 21.3,
  timestamp: DateTime.utc(2026, 12, 25, 3, 4, 5),
);

Uint8List _jpeg({img.ExifData? exif}) {
  final image = img.Image(width: 8, height: 6);
  img.fill(image, color: img.ColorRgb8(200, 80, 40));
  if (exif != null) image.exif = exif;
  return img.encodeJpg(image);
}

Position _position({required DateTime at, double accuracy = 10}) => Position(
  latitude: 35.0,
  longitude: 135.7,
  timestamp: at,
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  test('the location is written and read back', () async {
    final dir = await Directory.systemTemp.createTemp('anitrip_gps_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'photo.jpg'));
    await file.writeAsBytes(_jpeg());

    expect(await writePhotoLocationToFile(file.path, _at(34.884, 135.8001)), isTrue);
    final read = await readPhotoLocation(file.path);
    expect(read!.latitude, closeTo(34.884, 1e-6));
    expect(read.longitude, closeTo(135.8001, 1e-6));
    expect(File('${file.path}.gps').existsSync(), isFalse);

    final gps = img.decodeJpgExif(await file.readAsBytes())!.gpsIfd;
    expect(gps[0x001D].toString(), '2026:12:25');
    expect(gps[0x0006]!.toDouble(), closeTo(21.3, 0.01));
  });

  test('south and west keep their sign', () async {
    final bytes = addPhotoLocationToJpeg(_jpeg(), _at(-33.8568, -70.6483))!;
    final gps = img.decodeJpgExif(bytes)!.gpsIfd;
    expect(gps[0x0001].toString(), 'S');
    expect(gps[0x0003].toString(), 'W');
  });

  test('orientation and other EXIF survive, pixels are not re-encoded', () {
    final exif = img.ExifData();
    exif.imageIfd.orientation = 6;
    final source = _jpeg(exif: exif);
    final bytes = addPhotoLocationToJpeg(source, _at(34.9, 135.8))!;
    expect(img.decodeJpgExif(bytes)!.imageIfd.orientation, 6);
    // The compressed image data is copied as is.
    final sos = [0xFF, 0xDA];
    int tail(Uint8List b) {
      for (var i = 0; i < b.length - 1; i++) {
        if (b[i] == sos[0] && b[i + 1] == sos[1]) return b.length - i;
      }
      return -1;
    }

    expect(tail(bytes), tail(source));
  });

  test('a file that is not a JPEG is left alone', () async {
    final dir = await Directory.systemTemp.createTemp('anitrip_gps_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'photo.png'));
    final png = img.encodePng(img.Image(width: 2, height: 2));
    await file.writeAsBytes(png);
    expect(await writePhotoLocationToFile(file.path, _at(34.9, 135.8)), isFalse);
    expect(await file.readAsBytes(), png);
  });

  group('recent location', () {
    final now = DateTime(2026, 12, 25, 10);

    test('a recent, accurate fix is used without a new one', () async {
      var fresh = 0;
      final location = await resolveRecentPhotoLocation(
        checkPermission: () async => LocationPermission.whileInUse,
        getLastKnownPosition: () async =>
            _position(at: now.subtract(const Duration(minutes: 5))),
        resolveCurrentPosition: () async {
          fresh++;
          return _position(at: now);
        },
        now: () => now,
      );
      expect(fresh, 0);
      expect(location.latitude, 35.0);
    });

    test('an old or rough fix asks for a new one', () async {
      for (final last in [
        _position(at: now.subtract(const Duration(minutes: 30))),
        _position(at: now, accuracy: 900),
      ]) {
        var fresh = 0;
        await resolveRecentPhotoLocation(
          checkPermission: () async => LocationPermission.whileInUse,
          getLastKnownPosition: () async => last,
          resolveCurrentPosition: () async {
            fresh++;
            return _position(at: now);
          },
          now: () => now,
        );
        expect(fresh, 1);
      }
    });

    test('without permission the last fix is not read', () async {
      var readLast = false;
      await resolveRecentPhotoLocation(
        checkPermission: () async => LocationPermission.denied,
        getLastKnownPosition: () async {
          readLast = true;
          return null;
        },
        resolveCurrentPosition: () async => _position(at: now),
        now: () => now,
      );
      expect(readLast, isFalse);
    });
  });

  test('unknown stored strategies fall back to asking', () {
    expect(photoLocationStrategyFromIndex(2), PhotoLocationStrategy.useRecentLocation);
    expect(photoLocationStrategyFromIndex(9), PhotoLocationStrategy.askOnFirstCapture);
    expect(photoLocationStrategyFromIndex(-1), PhotoLocationStrategy.askOnFirstCapture);
  });

  group('confirm page', () {
    Future<
      ({PilgrimagePlanController controller, List<String> written})
    >
    pump(
      WidgetTester tester, {
      required PhotoLocationStrategy strategy,
      required Future<PhotoLocationData> Function() resolve,
    }) async {
      // Tall enough that the list builds every panel and button.
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = SamplePilgrimageRepository(visitRecords: const []);
      final plan = await repository.loadActivePlan();
      final controller = PilgrimagePlanController(
        plan: plan,
        visitRepository: repository,
      );
      final written = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => VisitRecordConfirmationScreen(
                      point: plan.points.first,
                      controller: controller,
                      photoPath: 'shot.jpg',
                      referenceMode: '叠加',
                      photoLocationStrategy: strategy,
                      resolvePhotoLocation: resolve,
                      writePhotoLocation: (path, location) async {
                        written.add(
                          '$path ${location.latitude},${location.longitude}',
                        );
                        return true;
                      },
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      return (controller: controller, written: written);
    }

    FilledButton saveButton(WidgetTester tester) => tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('保存记录'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );

    testWidgets('saving waits for the fix, then writes it into the photo', (
      tester,
    ) async {
      final fix = Completer<PhotoLocationData>();
      final run = await pump(
        tester,
        strategy: PhotoLocationStrategy.waitOnConfirmation,
        resolve: () => fix.future,
      );
      expect(find.text('正在获取位置…'), findsOneWidget);
      expect(saveButton(tester).onPressed, isNull);

      fix.complete(_at(34.884, 135.8));
      await tester.pump();
      expect(find.text('已获取位置，误差约 9 米'), findsOneWidget);
      await tester.ensureVisible(find.text('保存记录'));
      await tester.tap(find.text('保存记录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(run.written, ['shot.jpg 34.884,135.8']);
      expect(run.controller.visitRecords, hasLength(1));
    });

    testWidgets('skip saves the photo without a location', (tester) async {
      final run = await pump(
        tester,
        strategy: PhotoLocationStrategy.waitOnConfirmation,
        resolve: () => Completer<PhotoLocationData>().future,
      );
      await tester.tap(find.byKey(const ValueKey('photo-location-skip')));
      await tester.pump();
      expect(find.text('这张照片不带位置'), findsOneWidget);
      await tester.ensureVisible(find.text('保存记录'));
      await tester.tap(find.text('保存记录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(run.written, isEmpty);
      expect(run.controller.visitRecords, hasLength(1));
    });

    testWidgets('a denied permission is told and saving still works', (
      tester,
    ) async {
      await pump(
        tester,
        strategy: PhotoLocationStrategy.useRecentLocation,
        resolve: () async =>
            throw const PhotoLocationException(PhotoLocationFailure.denied),
      );
      expect(find.text('没有定位权限，照片不带位置'), findsOneWidget);
      expect(saveButton(tester).onPressed, isNotNull);
    });

    testWidgets('with location off nothing is shown', (tester) async {
      var asked = false;
      await pump(
        tester,
        strategy: PhotoLocationStrategy.disabled,
        resolve: () async {
          asked = true;
          return _at(1, 1);
        },
      );
      expect(asked, isFalse);
      expect(find.byKey(const ValueKey('photo-location-status')), findsNothing);
    });
  });

  testWidgets('the first photo asks once and remembers the answer', (
    tester,
  ) async {
    final prefs = ExtraPrefs(store: MemoryJsonStore());
    final answers = <PhotoLocationStrategy>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => answers.add(
                await photoLocationStrategyForCapture(context, prefs: prefs),
              ),
              child: const Text('shoot'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('shoot'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-location-choice-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('photo-location-choice-recent')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('shoot'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-location-choice-sheet')), findsNothing);
    expect(answers, [
      PhotoLocationStrategy.useRecentLocation,
      PhotoLocationStrategy.useRecentLocation,
    ]);
    expect(prefs.photoLocationStrategy, PhotoLocationStrategy.useRecentLocation.index);
  });
}
