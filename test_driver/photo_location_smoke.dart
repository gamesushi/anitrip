import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';

/// Drives `test_driver/photo_location_app.dart` on the iOS Simulator.
/// Before it: grant location and set a position, e.g.
///   xcrun simctl privacy booted grant location app.anitrip.anitrip
///   xcrun simctl location booted set 34.8843,135.8000
/// Then: VM_URL=<Dart VM service URL> dart run test_driver/photo_location_smoke.dart
late FlutterDriver d;
final dir = Platform.environment['SHOTS'] ?? 'build/smoke_shots';
const t = Duration(seconds: 20);
final results = <String>[];

Future<void> p(int s) => Future.delayed(Duration(seconds: s));
Future<void> shot(String n) async =>
    File('$dir/$n.png').writeAsBytesSync(await d.screenshot());

Future<void> step(String name, Future<void> Function() body) async {
  try {
    await body();
    results.add('PASS $name');
  } catch (e) {
    results.add('FAIL $name: ${'$e'.split('\n').first}');
    try {
      await shot('fail-$name');
    } catch (_) {}
  }
}

Future<void> shoot() => d.tap(find.byValueKey('sim-shutter'), timeout: t);

Future<void> save() async {
  await d.scrollIntoView(find.text('保存记录'), timeout: t);
  await d.tap(find.text('保存记录'), timeout: t);
  await d.waitFor(find.byValueKey('sim-shutter'), timeout: t);
  await p(1);
}

Future<void> main() async {
  Directory(dir).createSync(recursive: true);
  d = await FlutterDriver.connect(
    dartVmServiceUrl: Platform.environment['VM_URL'],
    timeout: const Duration(seconds: 30),
  );
  await d.requestData('resetPrefs');
  await p(1);

  await step('1-first-shot-asks', () async {
    await shoot();
    await d.waitFor(find.byValueKey('photo-location-choice-sheet'), timeout: t);
    await p(1);
    await shot('L1-choice-sheet');
    await d.tap(find.byValueKey('photo-location-choice-confirm'), timeout: t);
  });

  await step('2-confirm-page-locates', () async {
    var label = '';
    for (var i = 0; i < 40 && !label.startsWith('已获取位置'); i++) {
      label = await d.getText(
        find.byValueKey('photo-location-label'),
        timeout: t,
      );
      if (!label.startsWith('已获取位置')) await p(1);
    }
    stdout.writeln('label: $label');
    if (!label.startsWith('已获取位置')) throw StateError(label);
    await shot('L2-location-ready');
  });

  await step('3-saved-photo-has-gps', () async {
    await save();
    final gps = await d.requestData('photoGps');
    stdout.writeln('photoGps: $gps');
    if (!gps.contains('34.88') || !gps.contains('135.8')) {
      throw StateError('unexpected GPS $gps');
    }
  });

  await step('4-second-shot-does-not-ask', () async {
    await shoot();
    await d.waitFor(find.byValueKey('photo-location-status'), timeout: t);
    await d.waitForAbsent(
      find.byValueKey('photo-location-choice-sheet'),
      timeout: const Duration(seconds: 2),
    );
  });

  await step('5-skip-saves-without-gps', () async {
    // The fix may already be in; skip only shows while locating.
    final locating = await d
        .waitFor(find.byValueKey('photo-location-skip'),
            timeout: const Duration(milliseconds: 300))
        .then((_) => true, onError: (_) => false);
    if (locating) {
      await d.tap(find.byValueKey('photo-location-skip'));
      await d.waitFor(find.text('这张照片不带位置'), timeout: t);
      await shot('L3-skipped');
      await save();
      final gps = await d.requestData('photoGps');
      if (gps != 'none') throw StateError('skipped photo has GPS $gps');
    } else {
      await save();
      results.add('NOTE skip not tried: the fix came too fast');
    }
  });

  await d.close();
  results.forEach(stdout.writeln);
  exit(results.any((r) => r.startsWith('FAIL')) ? 1 : 0);
}
