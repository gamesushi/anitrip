import 'dart:io';
import 'package:flutter_driver/flutter_driver.dart';

late FlutterDriver d;
final dir = Platform.environment['SHOTS'] ?? 'build/smoke_shots';
const t = Duration(seconds: 12);
final results = <String>[];

Future<void> p(int s) => Future.delayed(Duration(seconds: s));
Future<void> shot(String n) async =>
    File('$dir/$n.png').writeAsBytesSync(await d.screenshot());
Future<void> tapText(String text) => d.tap(find.text(text), timeout: t);
Future<void> tapKey(String key) => d.tap(find.byValueKey(key), timeout: t);
Future<void> back() => d.tap(find.byTooltip('返回'), timeout: t);

Future<void> step(String name, Future<void> Function() body) async {
  try {
    await body();
    results.add('PASS $name');
  } catch (e) {
    results.add('FAIL $name: ${'$e'.split('\n').first}');
    try { await shot('fail-$name'); } catch (_) {}
  }
}

Future<void> expectText(String text) =>
    d.waitFor(find.text(text), timeout: t);

/// Clicks through the newer features on a running app and saves a
/// screenshot of each. Build the app with `FLUTTER_TARGET=test_driver/app.dart`,
/// start it, then run:
///   VM_URL=<Dart VM service URL> dart run test_driver/smoke_test.dart
/// Each step prints PASS or FAIL.
Future<void> main() async {
  Directory(dir).createSync(recursive: true);
  d = await FlutterDriver.connect(
    dartVmServiceUrl: Platform.environment['VM_URL'],
    timeout: const Duration(seconds: 30),
  );
  await p(2);

  await step('1-footprint-map', () async {
    await tapText('我的');
    await p(2);
    await tapKey('profile-footprint-map');
    await p(4);
    await d.waitFor(find.byValueKey('footprint-summary'), timeout: t);
    await shot('A1-footprint-map');
    await tapText('全部');
    await p(2);
    await shot('A2-footprint-all');
    await back();
    await p(1);
  });

  await step('2-favorite-import', () async {
    await tapKey('profile-favorites');
    await p(2);
    await tapKey('favorites-import');
    await p(2);
    await tapKey('favorite-import-user');
    await d.enterText('sai');
    await p(1);
    await shot('B1-import-sheet');
    await tapKey('favorite-import-run');
    await d.waitForAbsent(find.byValueKey('favorite-import-run'),
        timeout: const Duration(seconds: 90));
    await p(1);
    await shot('B2-import-done');
    await back();
    await p(1);
  });

  await step('3-work-color', () async {
    await d.tap(
      find.descendant(
        of: find.byType('_FootprintsTab'),
        matching: find.byType('_RecordRow'),
        firstMatchOnly: true,
      ),
      timeout: t,
    );
    await p(3);
    await d.tap(find.byTooltip('导出对比图'), timeout: t);
    await p(6);
    await shot('C1-export-sheet');
    await expectText('作品色');
    await d.tap(find.text('作品色'), timeout: t);
    await p(1);
    await shot('C2-work-color-selected');
  });

  await step('3b-close-export', () async {
    await tapText('取消');
  });
  await p(2);
  await step('3c-back', () async {
    await back();
    await p(1);
  });

  await step('4-group-navigation', () async {
    await tapText('地图');
    await p(5);
    await tapText('10');
    await p(3);
    await tapText('5');
    await p(2);
    await tapText('导航');
    await p(2);
    await shot('D1-nav-chooser');
    await tapKey('navigate-group');
    await p(15);
    await shot('D2-group-nav');
    await d.waitFor(find.byValueKey('navigation-stop-progress'), timeout: t);
    await back();
    await p(2);
  });

  await step('5-layers-panel', () async {
    await tapKey('map-layers-button');
    await p(2);
    await shot('E1-layers');
    await d.tap(find.byType('ModalBarrier'), timeout: t);
    await p(1);
  });

  await step('6-routing-setting', () async {
    await tapText('我的');
    await p(2);
    await d.tap(find.byTooltip('设置'), timeout: t);
    await p(2);
    await tapText('数据源设置');
    await p(2);
    for (var i = 0; i < 8; i++) {
      try {
        await d.waitFor(find.byValueKey('routing-service-url'),
            timeout: const Duration(seconds: 1));
        break;
      } catch (_) {
        await d.scroll(find.byType('ListView'), 0, -400,
            const Duration(milliseconds: 300), timeout: t);
      }
    }
    await d.scrollIntoView(find.byValueKey('routing-service-url'), timeout: t);
    await tapKey('routing-service-url');
    await d.enterText('ftp://bad');
    await tapKey('routing-service-save');
    await p(1);
    await expectText('请输入以 http:// 或 https:// 开头的完整地址');
    await shot('F1-routing-invalid');
    await back();
    await p(1);
    await back();
    await p(1);
  });

  for (final r in results) {
    print(r);
  }
  await d.close();
}
