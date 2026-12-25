import 'package:anitrip/content/content_mode.dart';
import 'package:anitrip/content/content_mode_switcher.dart';
import 'package:anitrip/content/kdrama_home.dart';
import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('ContentMode.defaultMapCenter', () {
    const seoul = LatLng(37.5665, 126.9780);
    const kyoto = LatLng(34.9671, 135.7727);
    const tokyo = LatLng(35.6762, 139.6503);
    const busan = LatLng(35.1796, 129.0756);

    test('没有位置时用板块默认城市', () {
      expect(ContentMode.anime.defaultMapCenter(null), kyoto);
      expect(ContentMode.kDrama.defaultMapCenter(null), seoul);
    });

    test('用户在板块地区内时用用户位置', () {
      expect(ContentMode.anime.defaultMapCenter(tokyo), tokyo);
      expect(ContentMode.kDrama.defaultMapCenter(busan), busan);
    });

    test('用户在别的国家时回到板块默认城市', () {
      expect(ContentMode.kDrama.defaultMapCenter(tokyo), seoul);
      expect(ContentMode.anime.defaultMapCenter(busan), kyoto);
    });
  });

  group('ContentModeController', () {
    test('默认动漫，选择后保存，重启后恢复', () async {
      final store = MemoryJsonStore();
      final first = ContentModeController(store: store);
      expect(first.value, ContentMode.anime);

      await first.select(ContentMode.kDrama);
      expect(store.value, contains('k_drama'));

      final second = ContentModeController(store: store);
      await second.restore();
      expect(second.value, ContentMode.kDrama);
    });

    test('存档损坏时保持动漫', () async {
      final controller = ContentModeController(store: MemoryJsonStore('{{{'));
      await controller.restore();
      expect(controller.value, ContentMode.anime);
    });
  });

  Widget host(Widget child, {Locale locale = const Locale('zh')}) =>
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      );

  testWidgets('切换器点韩剧后更新状态', (tester) async {
    final controller = ContentModeController(store: MemoryJsonStore());
    await tester.pumpWidget(host(ContentModeSwitcher(controller: controller)));

    expect(find.text('动漫'), findsOneWidget);
    expect(find.text('韩剧'), findsOneWidget);

    await tester.tap(find.text('韩剧'));
    await tester.pump();
    expect(controller.value, ContentMode.kDrama);

    await tester.tap(find.text('动漫'));
    await tester.pump();
    expect(controller.value, ContentMode.anime);
  });

  testWidgets('韩剧首页显示标题和六个地区，点地区打开地图', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      host(
        SingleChildScrollView(child: KDramaHome(onOpenMap: () => opened++)),
        locale: const Locale('en'),
      ),
    );

    expect(find.text('K-Drama Pilgrimage'), findsOneWidget);
    expect(find.byType(ActionChip), findsNWidgets(6));

    await tester.tap(find.text('Busan'));
    expect(opened, 1);
  });
}
