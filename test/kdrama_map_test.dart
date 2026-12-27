import 'dart:convert';

import 'package:anitrip/account/supabase_api.dart';
import 'package:anitrip/kdrama/kr_map_layer.dart';
import 'package:anitrip/kdrama/kr_navigation.dart';
import 'package:anitrip/kdrama/kr_spots.dart';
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
  _row(id: 'a', name: '地点A', lat: 37.566, lng: 126.975, tmdb: 1, drama: '鬼怪', ep: 1),
  // 同一个地点出现在第二部剧里
  _row(id: 'a', name: '地点A', lat: 37.566, lng: 126.975, tmdb: 2, drama: '另一部', ep: 3),
  _row(id: 'b', name: '地点B', lat: 37.895, lng: 128.831, tmdb: 1, drama: '鬼怪', region: '강원특별자치도'),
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
}
