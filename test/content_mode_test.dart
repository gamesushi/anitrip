import 'package:anitrip/content/content_mode.dart';
import 'package:anitrip/content/content_mode_switcher.dart';
import 'package:anitrip/content/kdrama_home.dart';
import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/kdrama/kdrama_detail_screen.dart';
import 'package:anitrip/kdrama/kr_explore_catalog.dart';
import 'package:anitrip/kdrama/kr_spots_controller.dart';
import 'package:anitrip/explore/widgets/featured_carousel.dart';
import 'package:anitrip/explore/widgets/horizontal_work_list.dart';
import 'package:anitrip/explore/widgets/explore_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(KrExploreCatalog.load);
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
      host(KDramaHome(onOpenMap: () => opened++), locale: const Locale('en')),
    );

    expect(find.text('Explore'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('Busan'),
      find.byKey(const ValueKey('kdrama-home')),
      const Offset(0, -240),
    );
    await tester.ensureVisible(find.text('Busan'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionChip), findsNWidgets(6));

    await tester.tap(find.text('Busan'));
    expect(opened, 1);
    expect(krSpotsController.regionFilter, '부산광역시');
    krSpotsController.filterRegion(null);
  });

  testWidgets('韩剧首屏无地图数据也有五张精选和热门作品海报', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1170, 2532);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(KDramaHome(onOpenMap: () {})));
    await tester.pumpAndSettle();
    expect(find.text('探索'), findsOneWidget);
    expect(find.text('发现韩剧里的真实场景'), findsOneWidget);
    expect(find.text('热门作品'), findsOneWidget);
    expect(find.byType(ExploreSearchBar), findsOneWidget);
    expect(find.byType(ContentModeSwitcher), findsOneWidget);
    final carousel = tester.widget<FeaturedCarousel>(
      find.byType(FeaturedCarousel),
    );
    expect(carousel.items, hasLength(5));
    expect(carousel.items.first.title, '国王：永远的君主');
    expect(carousel.items.first.city, '光化门广场');
    expect(
      carousel.items.first.imageUrl,
      endsWith('/b7yAC3yhRxe3Uei6MSHkpaYBonQ.jpg'),
    );
    final posters = tester.widget<HorizontalWorkList>(
      find.byType(HorizontalWorkList),
    );
    expect(posters.items.length, greaterThan(3));
    expect(
      posters.items.every((i) => i.imageUrl != null && i.pointCount! > 0),
      isTrue,
    );
    expect(
      tester.getTopLeft(find.byType(HorizontalWorkList)).dy,
      lessThan(530),
    );
    await tester.tap(find.byKey(const ValueKey('explore-featured')));
    await tester.pumpAndSettle();
    final detail = tester.widget<KDramaDetailScreen>(
      find.byType(KDramaDetailScreen),
    );
    expect(detail.drama.tmdbId, 93846);
    expect(detail.featuredScene?.name, '光化门广场');
    expect(
      detail.featuredScene?.still?.original,
      carousel.items.first.imageUrl,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
