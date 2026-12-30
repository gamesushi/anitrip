import 'dart:convert';

import 'package:anitrip/account/supabase_api.dart';
import 'package:anitrip/kdrama/drama.dart';
import 'package:anitrip/kdrama/kdrama_detail_screen.dart';
import 'package:anitrip/kdrama/kr_spots.dart';
import 'package:anitrip/kdrama/kr_plan_points.dart';
import 'package:anitrip/kdrama/kr_spots_controller.dart';
import 'package:anitrip/kdrama/kr_stills.dart';
import 'package:anitrip/kdrama/tmdb_client.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _backend = BackendConfig(url: 'https://x.supabase.co', anonKey: 'anon');

const _rows = [
  {
    'episode_number': 1,
    'scene_title': '石墙路',
    'scene_description': null,
    'kr_locations': {
      'id': 'loc-1',
      'slug': 'deoksugung-stonewall-road',
      'name': '德寿宫石墙路',
      'name_ko': '덕수궁 돌담길',
      'name_en': 'Deoksugung Stone Wall Road',
      'address_ko': null,
      'latitude': 37.5661668,
      'longitude': 126.9751703,
      'region': '서울특별시',
      'city': '중구',
      'category': 'street',
    },
  },
  // 坏数据：没有地点，要被跳过
  {'episode_number': 2, 'kr_locations': null},
];

KrSpotRepository _repo(List<Uri> seen, {int status = 200}) => KrSpotRepository(
  backend: _backend,
  httpClient: MockClient((request) async {
    seen.add(request.url);
    return http.Response.bytes(utf8.encode(jsonEncode(_rows)), status);
  }),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(KrStillIndex.load);

  group('KrSpotRepository', () {
    test('寒碧隧道两集共用地图点，计划和参考图按集区分，线上数据优先', () async {
      final rows = <Map<String, dynamic>>[
        {
          'episode_number': 2,
          'dramas': {'tmdb_id': 129888, 'title': '二十五，二十一'},
          'kr_locations': {
            'id': 'live-tunnel',
            'name': '한벽굴',
            'name_ko': '한벽굴',
            'slug': 'kr-ca500c4febf3',
            'latitude': 35.8119,
            'longitude': 127.1609,
          },
        },
      ];
      final repo = KrSpotRepository(
        backend: _backend,
        httpClient: MockClient(
          (_) async => http.Response.bytes(utf8.encode(jsonEncode(rows)), 200),
        ),
      );
      final spots = await repo.spotsForDrama(129888);
      expect(spots.map((s) => s.episodeNumber), [2, 10, 16]);
      final beach = spots[1];
      expect(beach.nameKo, '삼포해변');
      expect(beach.guide!.url.host, 'english.visitkorea.or.kr');
      expect(beach.still!.hint('zh'), contains('松林'));
      expect(spots.first.name, '寒碧隧道');
      expect(beach.guide!.urlZh!.host, 'chinese.visitkorea.or.kr');
      expect(spots.last.locationId, 'live-tunnel');
      expect(spots.first.position, spots.last.position);
      final a = krPlaceToPoint(KrPlace([spots.first]));
      final b = krPlaceToPoint(KrPlace([spots.last]));
      expect(a.id, isNot(b.id));
      expect(a.referenceImageUrl, endsWith('/anaxig27VmbM1JNklRKuyGyqGYg.jpg'));
      expect(b.referenceImageUrl, endsWith('/dflKi8NsPRe4SsHqvrxADNxguqp.jpg'));
      rows.add({...rows.first, 'episode_number': 16, 'scene_title': 'live'});
      final controller = KrSpotsController(repository: repo);
      await controller.load();
      controller.filterFrames(true);
      expect(controller.places, hasLength(2));
      expect(controller.framedScenes, hasLength(3));
      expect(controller.framedScenes.last.sceneTitle, 'live');
      controller.dispose();
    });

    test('沙川津海滩的官方记录不启用同机位，也不借给同地点其他作品', () async {
      final index = await KrStillIndex.load();
      const slug = 'kr-5492b6040dc6';
      expect(index.guide(83941, null, slug)!.publisher('zh'), '韩国海洋水产部');
      expect(index.lookup(83941, null, slug), isNull);
      expect(index.guide(83941, 9, slug), isNull);
      expect(index.guide(67802, null, slug), isNull);
    });

    test('按 TMDB id 查，解析地点，跳过坏数据', () async {
      final seen = <Uri>[];
      final spots = await _repo(seen).spotsForDrama(67915);

      expect(spots.single.name, '德寿宫石墙路');
      expect(spots.single.episodeNumber, 1);
      expect(spots.single.area, '서울특별시 · 중구');
      expect(spots.single.position.latitude, closeTo(37.566, 0.001));
      expect(seen.single.path, '/rest/v1/drama_scenes');
      expect(seen.single.queryParameters['dramas.tmdb_id'], 'eq.67915');
    });

    test('超过 1000 行时分页读完（Supabase 单次上限 1000）', () async {
      final offsets = <String?>[];
      Map<String, dynamic> row(int i) => {
        'episode_number': i,
        'scene_title': '',
        'kr_locations': {
          'id': 'loc-$i',
          'slug': 'slug-$i',
          'name': '地点$i',
          'latitude': 37.5,
          'longitude': 126.9,
        },
        'dramas': {'tmdb_id': 1, 'title': 'x'},
      };
      final repo = KrSpotRepository(
        backend: _backend,
        httpClient: MockClient((request) async {
          final offset = request.url.queryParameters['offset'];
          offsets.add(offset);
          final start = int.parse(offset!);
          final count = start == 0 ? 1000 : 5;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode([for (var i = 0; i < count; i++) row(start + i)]),
            ),
            200,
          );
        }),
      );

      final spots = await repo.allSpots();

      expect(spots.length, 1005);
      expect(offsets, ['0', '1000']);
      expect(spots.last.name, '地点1004');
    });

    test('没配置后端返回空，不发请求', () async {
      final seen = <Uri>[];
      final repo = KrSpotRepository(
        backend: const BackendConfig(url: '', anonKey: ''),
        httpClient: MockClient((r) async {
          seen.add(r.url);
          return http.Response('[]', 200);
        }),
      );
      expect(await repo.spotsForDrama(1), isEmpty);
      expect(seen, isEmpty);
    });

    test('服务器出错时抛出', () async {
      expect(_repo([], status: 500).spotsForDrama(1), throwsException);
    });
  });

  test('TmdbClient 没有令牌时走 Supabase 的 tmdb 函数', () async {
    late Uri url;
    late Map<String, String> headers;
    final client = TmdbClient(
      token: '',
      backend: _backend,
      httpClient: MockClient((request) async {
        url = request.url;
        headers = request.headers;
        return http.Response('{"results":[]}', 200);
      }),
    );

    expect(client.isConfigured, isTrue);
    await client.search('도깨비', language: 'ko-KR');

    expect(url.host, 'x.supabase.co');
    expect(url.path, '/functions/v1/tmdb');
    expect(url.queryParameters['path'], '/search/tv');
    expect(url.queryParameters['query'], '도깨비');
    expect(headers['apikey'], 'anon');
    // 令牌不会出现在任何请求里
    expect(headers.values.join(), isNot(contains('Bearer test')));
  });

  testWidgets('详情页显示已核实的取景地和数量', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: KDramaDetailScreen(
          drama: const Drama(tmdbId: 67915, name: '鬼怪'),
          client: TmdbClient(
            token: '',
            backend: const BackendConfig(url: '', anonKey: ''),
          ),
          spots: _repo([]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('已收录 1 处取景地'), findsOneWidget);
    expect(find.text('德寿宫石墙路'), findsOneWidget);
    expect(find.textContaining('第 1 集'), findsOneWidget);
  });

  testWidgets('详情页保留作品图库，未核对的同集图片不能出现在取景地旁', (tester) async {
    final client = TmdbClient(
      token: 'x',
      backend: const BackendConfig(url: '', anonKey: ''),
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/season/1')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'episodes': [
                  {'episode_number': 1, 'still_path': '/ep1.jpg'},
                ],
              }),
            ),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'id': 67915,
              'name': '鬼怪',
              'original_name': '도깨비',
              'images': {
                'backdrops': [
                  {'file_path': '/a.jpg'},
                  {'file_path': '/b.jpg'},
                ],
              },
            }),
          ),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: KDramaDetailScreen(
          drama: const Drama(tmdbId: 67915, name: '鬼怪'),
          client: client,
          spots: _repo([]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('剧照'), findsOneWidget);
    expect(find.byKey(const ValueKey('kdrama-still-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('kdrama-still-1')), findsOneWidget);
    final row = find.byKey(
      const ValueKey('kdrama-spot-deoksugung-stonewall-road-1'),
    );
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byType(Image)),
      findsNothing,
    );
  });

  testWidgets('没有取景地时显示提示', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: KDramaDetailScreen(
          drama: const Drama(tmdbId: 1, name: 'x'),
          client: TmdbClient(
            token: '',
            backend: const BackendConfig(url: '', anonKey: ''),
          ),
          spots: KrSpotRepository(
            backend: const BackendConfig(url: '', anonKey: ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('还没有核实过的取景地。'), findsOneWidget);
  });
}
