import 'dart:convert';

import 'package:anitrip/account/supabase_api.dart';
import 'package:anitrip/kdrama/drama.dart';
import 'package:anitrip/kdrama/kdrama_detail_screen.dart';
import 'package:anitrip/kdrama/kr_spots.dart';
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
  group('KrSpotRepository', () {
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

  testWidgets('详情页显示剧照，并把第 N 集的画面放在该集的取景地旁边', (tester) async {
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
    // 第 1 集的取景地旁边有这一集的画面，并标明
    expect(find.text('第 1 集画面'), findsOneWidget);
    expect(find.textContaining('不一定是这个地点'), findsOneWidget);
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
