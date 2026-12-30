import 'dart:convert';

import 'package:anitrip/account/supabase_api.dart';
import 'package:anitrip/kdrama/kr_map_layer.dart';
import 'package:anitrip/kdrama/kr_plan_points.dart';
import 'package:anitrip/kdrama/kr_still_image.dart';
import 'package:anitrip/explore/widgets/explore_search_bar.dart';
import 'package:anitrip/map/map_work_widgets.dart';
import 'package:anitrip/kdrama/kr_navigation.dart';
import 'package:anitrip/kdrama/kr_spots.dart';
import 'package:anitrip/kdrama/kr_stills.dart';
import 'package:anitrip/kdrama/kr_spots_controller.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

const _backend = BackendConfig(url: 'https://x.supabase.co', anonKey: 'anon');

Map<String, dynamic> _row({
  required String id,
  required String name,
  required double lat,
  required double lng,
  required int tmdb,
  required String drama,
  String region = '서울특별시',
  int? ep,
}) => {
  'episode_number': ep,
  'scene_title': '',
  'kr_locations': {
    'id': id,
    'slug': id,
    'name': name,
    'name_ko': '$name-ko',
    'latitude': lat,
    'longitude': lng,
    'region': region,
    'city': '',
    'category': 'street',
  },
  'dramas': {'tmdb_id': tmdb, 'title': drama},
};

final _rows = [
  _row(
    id: 'a',
    name: '地点A',
    lat: 37.566,
    lng: 126.975,
    tmdb: 1,
    drama: '鬼怪',
    ep: 1,
  ),
  // 同一个地点出现在第二部剧里
  _row(
    id: 'a',
    name: '地点A',
    lat: 37.566,
    lng: 126.975,
    tmdb: 2,
    drama: '另一部',
    ep: 3,
  ),
  _row(
    id: 'b',
    name: '地点B',
    lat: 37.895,
    lng: 128.831,
    tmdb: 1,
    drama: '鬼怪',
    region: '강원특별자치도',
  ),
];

KrSpotsController _controller() => KrSpotsController(
  repository: KrSpotRepository(
    backend: _backend,
    httpClient: MockClient(
      (_) async => http.Response.bytes(utf8.encode(jsonEncode(_rows)), 200),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(KrStillIndex.load);

  group('导航链接', () {
    const to = LatLng(37.5661668, 126.9751703);

    test('NAVER App 链接带坐标和名称', () {
      final uri = naverAppUri(to, '덕수궁');
      expect(uri.scheme, 'nmap');
      expect(uri.host, 'route');
      expect(uri.path, '/walk');
      expect(uri.queryParameters['dlat'], '37.566167');
      expect(uri.queryParameters['dlng'], '126.975170');
      expect(uri.queryParameters['dname'], '덕수궁');
    });

    test('NAVER 网页和 Kakao 链接', () {
      expect(naverWebUri(to, '덕수궁').host, 'map.naver.com');
      final kakao = kakaoUri(to, '덕수궁');
      expect(kakao.host, 'map.kakao.com');
      expect(kakao.path, startsWith('/link/to/'));
      expect(kakao.toString(), contains('37.566167,126.975170'));
    });

    test('Google 路线带途经点', () {
      final uri = googleRouteUri([
        const LatLng(1, 1),
        const LatLng(2, 2),
        const LatLng(3, 3),
      ]);
      expect(uri.queryParameters['origin'], '1.000000,1.000000');
      expect(uri.queryParameters['destination'], '3.000000,3.000000');
      expect(uri.queryParameters['waypoints'], '2.000000,2.000000');
    });

    test('按最近的下一个点排序', () {
      const far = LatLng(35.1, 129.0);
      const near = LatLng(37.6, 127.0);
      const start = LatLng(37.5, 127.0);
      final ordered = orderByNearest<LatLng>(
        [far, near],
        (p) => p,
        start: start,
      );
      expect(ordered, [near, far]);
      expect(orderByNearest<LatLng>([far], (p) => p), [far]);
    });
  });

  group('KrSpotsController', () {
    test('同一个地点合并，多部剧都列出来', () async {
      final c = _controller();
      await c.load();
      final places = c.places;

      expect(places.length, 2);
      final a = places.firstWhere((p) => p.id == 'a');
      expect(a.dramaTitles, ['鬼怪', '另一部']);
      expect(c.dramas, {1: '鬼怪', 2: '另一部'});
      expect(c.regions.length, 2);
    });

    test('按剧和地区筛选', () async {
      final c = _controller();
      await c.load();

      c.filterDrama(2);
      expect(c.places.map((p) => p.id), ['a']);

      c.filterDrama(1);
      c.filterRegion('강원특별자치도');
      expect(c.places.map((p) => p.id), ['b']);

      c.filterDrama(null);
      c.filterRegion(null);
      expect(c.places.length, 2);
    });

    test('读取失败时保持为空，不抛出', () async {
      final c = KrSpotsController(
        repository: KrSpotRepository(
          backend: _backend,
          httpClient: MockClient((_) async => http.Response('x', 500)),
        ),
      );
      await c.load();
      expect(c.places, isEmpty);
    });
  });

  Widget host(Widget child) => MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('地图上显示标记，点击弹出地点详情和三个导航入口', (tester) async {
    final c = _controller();
    await c.load();
    c.needsFit = false;

    await tester.pumpWidget(
      host(
        FlutterMap(
          options: const MapOptions(
            initialCenter: LatLng(37.566, 126.975),
            initialZoom: 17,
          ),
          children: [KrSpotLayer(controller: c)],
        ),
      ),
    );
    await tester.pump();

    final pin = find.byKey(const ValueKey('kr-pin-a'));
    expect(pin, findsOneWidget);
    await tester.tap(pin);
    await tester.pumpAndSettle();

    expect(find.text('地点A'), findsWidgets);
    expect(find.textContaining('鬼怪'), findsWidgets);
    expect(find.textContaining('另一部'), findsWidgets);
    expect(find.byKey(const ValueKey('kr-nav-naver')), findsOneWidget);
    expect(find.byKey(const ValueKey('kr-nav-kakao')), findsOneWidget);
    expect(find.byKey(const ValueKey('kr-nav-google')), findsOneWidget);
  });

  testWidgets('地点弹窗的「加入巡礼计划」调用回调并提示', (tester) async {
    final c = _controller();
    await c.load();
    final place = c.places.firstWhere((p) => p.id == 'a');
    KrPlace? added;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showKrPlaceSheet(
              context,
              place,
              onAddToPlan: (p) async {
                added = p;
                return true;
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kr-add-to-plan')));
    await tester.pumpAndSettle();

    expect(added?.id, 'a');
    expect(find.text('已加入韩剧巡礼计划'), findsOneWidget);
  });

  testWidgets('没有回调时不显示「加入巡礼计划」', (tester) async {
    final c = _controller();
    await c.load();
    await tester.pumpWidget(host(KrPlaceSheet(place: c.places.first)));
    expect(find.byKey(const ValueKey('kr-add-to-plan')), findsNothing);
  });

  testWidgets('筛选条能选剧，两个以上地点时有规划路线', (tester) async {
    final c = _controller();
    await c.load();
    await tester.pumpWidget(host(KrFilterBar(controller: c)));

    expect(find.byKey(const ValueKey('kr-plan-route')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('kr-filter-drama')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('另一部').last);
    await tester.pumpAndSettle();

    expect(c.dramaFilter, 2);
    // 只剩一个地点，不再显示规划路线
    expect(find.byKey(const ValueKey('kr-plan-route')), findsNothing);
  });

  testWidgets('没有已核实地点时提示', (tester) async {
    final c = KrSpotsController(
      repository: KrSpotRepository(
        backend: _backend,
        httpClient: MockClient((_) async => http.Response('[]', 200)),
      ),
    );
    await c.load();
    await tester.pumpWidget(host(KrFilterBar(controller: c)));
    expect(find.text('韩国地图上还没有核实过的取景地。'), findsOneWidget);
  });

  testWidgets('窄屏下地图可以搜地点，保留同地点已选的剧，空筛选可清除', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _controller();
    await c.load();
    c.filterDrama(2);
    await tester.pumpWidget(host(KrFilterBar(controller: c)));
    expect(find.byType(ExploreSearchBar), findsOneWidget);
    expect(find.byType(MapWorkFilterBar), findsOneWidget);
    await tester.tap(find.byType(ExploreSearchBar));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '地点A');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '地点A'));
    await tester.pumpAndSettle();
    final sheet = tester.widget<KrPlaceSheet>(find.byType(KrPlaceSheet));
    expect(sheet.place.featured.dramaTmdbId, 2);
    expect(c.dramaFilter, 2);
    Navigator.pop(tester.element(find.byType(KrPlaceSheet)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kr-frames-only')));
    await tester.pumpAndSettle();
    expect(find.text('当前筛选没有已核实机位'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(c.places, hasLength(2));
  });

  testWidgets('同机位筛选内搜作品和地点只返回已核对的画面，选中后保持筛选', (tester) async {
    final rows = [
      ..._rows,
      _row(
        id: 'kr-d3621d40d736',
        name: '湖畔木桥',
        lat: 37.5,
        lng: 127.0,
        tmdb: 96162,
        drama: '梨泰院 Class',
        ep: 15,
      ),
      _row(
        id: 'kr-d3621d40d736',
        name: '湖畔木桥',
        lat: 37.5,
        lng: 127.0,
        tmdb: 1,
        drama: '鬼怪',
        ep: 15,
      ),
    ];
    final c = KrSpotsController(
      repository: KrSpotRepository(
        backend: _backend,
        httpClient: MockClient(
          (_) async => http.Response.bytes(utf8.encode(jsonEncode(rows)), 200),
        ),
      ),
    );
    await c.load();
    c.filterFrames(true);
    expect(c.searchPlaces('地点A'), isEmpty);
    expect(c.searchPlaces('木桥').single.scenes, hasLength(1));
    expect(c.regions, ['서울특별시']);
    await tester.pumpWidget(host(KrFilterBar(controller: c)));
    await tester.tap(find.byType(ExploreSearchBar));
    await tester.pumpAndSettle();
    expect(find.text('鬼怪'), findsNothing);
    expect(
      tester.widget<KrStillImage>(find.byType(KrStillImage)).still.path,
      c.places.single.featured.still!.path,
    );
    await tester.enterText(find.byType(TextField), '梨泰院');
    await tester.pumpAndSettle();
    await tester.tap(find.text('梨泰院 Class'));
    await tester.pumpAndSettle();
    expect(c.dramaFilter, 96162);
    expect(c.framesOnly, isTrue);
    c.filterRegion('other');
    expect(c.framePreviews(search: false), isEmpty);
    c.focus(c.searchPlaces('木桥').single);
    expect(c.framesOnly, isTrue);
    expect(c.places.single.featured.episodeNumber, 15);
    c.filterFrames(false);
    expect(c.searchPlaces('地点A'), isNotEmpty);
  });

  testWidgets('地点打开大图，剧照和同机位图分开，未核实的不会进入拍摄计划', (tester) async {
    final index = await KrStillIndex.load();
    KrSpot scene(String id, int? ep) => KrSpot.fromSceneRow(
      _row(
        id: id,
        name: '地点',
        lat: 37,
        lng: 127,
        tmdb: 83941,
        drama: '男朋友',
        ep: ep,
      ),
      index: index,
    )!;
    final library = scene('kr-de603dd5836d', null);
    expect(library.still?.path, '/bfpF1Bv0iAlSLDxB2fK8nZUQ8X6.jpg');
    final bridge = scene('kr-df2d5956221e', 2);
    expect(bridge.still, isNull);
    // The cover is reserved, but the episode now has a second gallery still.
    expect(bridge.preview?.kind, KrImageKind.episode);
    expect(bridge.preview?.episode, 2);
    expect(bridge.preview?.path, '/imUtgBmrqduvQa1DcAh5ar8nhhD.jpg');
    expect(bridge.artwork.any((s) => s.kind == KrImageKind.series), isTrue);
    expect(
      bridge.artwork.map((s) => s.path),
      isNot(contains('/xcIRqjmi6yaVtlYdl9wRgT1JklJ.jpg')),
    );
    expect(
      bridge.artwork.map((s) => s.path),
      isNot(contains(library.still!.path)),
    );
    expect(scene('other', 4).preview?.episode, 4);
    expect(krPlaceToPoint(KrPlace([bridge])).referenceImageUrl, isNull);
    expect(scene('other', null).preview?.kind, KrImageKind.series);
    expect(
      scene('other', 15).preview?.path,
      isNot(index.lookup(83941, 15, 'kr-7e793ef19393')!.path),
    );
    await tester.pumpWidget(host(KrPlaceSheet(place: KrPlace([bridge]))));
    expect(find.byKey(ValueKey('kr-artwork-${bridge.slug}')), findsOneWidget);
    expect(find.byType(KrStillImage), findsWidgets);
    expect(find.byKey(ValueKey('kr-hero-${bridge.slug}')), findsNothing);
    expect(find.text('剧照仅供浏览，尚未核实此处机位'), findsOneWidget);
    expect(find.text('同机位拍摄'), findsNothing);
    await tester.pumpWidget(host(KrPlaceSheet(place: KrPlace([library]))));
    expect(
      tester.widget<KrStillImage>(find.byType(KrStillImage)).large,
      isTrue,
    );
    expect(find.text('剧照仅供浏览，尚未核实此处机位'), findsNothing);
  });
}
