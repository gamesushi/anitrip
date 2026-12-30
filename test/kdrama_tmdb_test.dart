import 'dart:convert';

import 'package:anitrip/content/kdrama_home.dart';
import 'package:anitrip/kdrama/kr_explore_catalog.dart';
import 'package:anitrip/kdrama/kdrama_detail_screen.dart';
import 'package:anitrip/kdrama/tmdb_client.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _searchJson = {
  'results': [
    {
      'id': 67915,
      'name': '孤单又灿烂的神－鬼怪',
      'original_name': '쓸쓸하고 찬란하神-도깨비',
      'original_language': 'ko',
      'origin_country': ['KR'],
      'first_air_date': '2016-12-02',
      'poster_path': '/goblin.jpg',
      'overview': '简介',
    },
    {
      // 日本剧：要被过滤掉
      'id': 1,
      'name': '日本の剧',
      'original_name': '日本の剧',
      'original_language': 'ja',
      'origin_country': ['JP'],
    },
  ],
};

const _detailJson = {
  'id': 67915,
  'name': '孤单又灿烂的神－鬼怪',
  'original_name': '쓸쓸하고 찬란하神-도깨비',
  'overview': '九百多岁的鬼怪……',
  'poster_path': '/goblin.jpg',
  'first_air_date': '2016-12-02',
  'credits': {
    'cast': [
      {'name': '孔刘', 'character': '金信', 'profile_path': '/gy.jpg'},
    ],
  },
  'images': {
    'backdrops': [
      {'file_path': '/still1.jpg'},
      {'file_path': '/still2.jpg'},
    ],
  },
  'translations': {
    'translations': [
      {
        'iso_639_1': 'en',
        'data': {'name': 'Guardian: The Lonely and Great God'},
      },
      {
        'iso_639_1': 'zh',
        'data': {'name': '孤单又灿烂的神－鬼怪'},
      },
      {
        'iso_639_1': 'ko',
        'data': {'name': ''},
      },
    ],
  },
};

TmdbClient _client({
  String token = 'test-token',
  List<Uri>? seen,
  List<Map<String, String>>? headers,
}) => TmdbClient(
  token: token,
  now: () => DateTime(2026, 12, 25),
  httpClient: MockClient((request) async {
    seen?.add(request.url);
    headers?.add(request.headers);
    if (request.url.path.endsWith('/search/tv')) {
      return http.Response.bytes(utf8.encode(jsonEncode(_searchJson)), 200);
    }
    if (request.url.path.endsWith('/tv/67915/season/1')) {
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'episodes': [
              {'episode_number': 1, 'still_path': '/ep1.jpg'},
              {'episode_number': 2, 'still_path': null},
              {'episode_number': 3, 'still_path': ''},
            ],
          }),
        ),
        200,
      );
    }
    if (request.url.path.endsWith('/tv/67915')) {
      return http.Response.bytes(utf8.encode(jsonEncode(_detailJson)), 200);
    }
    return http.Response('nope', 404);
  }),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(KrExploreCatalog.load);
  group('TmdbClient', () {
    test('搜索只返回韩国剧，并带上令牌和语言', () async {
      final seen = <Uri>[];
      final headers = <Map<String, String>>[];
      final results = await _client(
        seen: seen,
        headers: headers,
      ).search('도깨비', language: 'ko-KR');

      expect(results.map((d) => d.tmdbId), [67915]);
      expect(results.single.year, 2016);
      expect(seen.single.queryParameters['query'], '도깨비');
      expect(seen.single.queryParameters['language'], 'ko-KR');
      expect(headers.single['Authorization'], 'Bearer test-token');
    });

    test('空关键词不发请求', () async {
      final seen = <Uri>[];
      expect(await _client(seen: seen).search('  '), isEmpty);
      expect(seen, isEmpty);
    });

    test('详情带三种语言名称和演员，空的译名被忽略', () async {
      final drama = await _client().detail(67915);

      expect(drama.nameEn, 'Guardian: The Lonely and Great God');
      expect(drama.nameZh, '孤单又灿烂的神－鬼怪');
      expect(drama.nameKo, '쓸쓸하고 찬란하神-도깨비');
      expect(drama.cast.single.name, '孔刘');
      expect(drama.slug, 'guardian-the-lonely-and-great-god');
      expect(drama.updatedAt, DateTime(2026, 12, 25));
      // 中文名和 name 相同，只显示一次
      expect(drama.displayNames.length, 3);
    });

    test('详情请求带上剧照，且不按语言过滤掉无语言的图', () async {
      final seen = <Uri>[];
      final drama = await _client(seen: seen).detail(67915);
      expect(drama.stills, ['/still1.jpg', '/still2.jpg']);
      expect(
        seen.single.queryParameters['append_to_response'],
        contains('images'),
      );
      expect(
        seen.single.queryParameters['include_image_language'],
        startsWith('null'),
      );
    });

    test('分集截图：只收有图的集', () async {
      final stills = await _client().episodeStills(67915);
      expect(stills, {1: '/ep1.jpg'});
    });

    test('没有令牌时抛出未配置', () async {
      expect(
        _client(token: '').search('x'),
        throwsA(isA<TmdbNotConfiguredException>()),
      );
    });

    test('HTTP 错误抛出 TmdbException', () async {
      expect(_client().detail(1), throwsA(isA<TmdbException>()));
    });

    test('界面语言对应 TMDB 语言', () {
      expect(tmdbLanguageFor(const Locale('zh')), 'zh-CN');
      expect(
        tmdbLanguageFor(
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        ),
        'zh-TW',
      );
      expect(tmdbLanguageFor(const Locale('ko')), 'ko-KR');
      expect(tmdbLanguageFor(const Locale('fr')), 'en-US');
    });

    test('图片地址', () {
      expect(tmdbImageUrl('/a.jpg'), 'https://image.tmdb.org/t/p/w500/a.jpg');
      expect(tmdbImageUrl(null), isNull);
    });
  });

  Widget host(Widget child) => MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('搜索 → 结果 → 详情页', (tester) async {
    await tester.pumpWidget(
      host(KDramaHome(onOpenMap: () {}, client: _client())),
    );

    await tester.tap(find.text('搜索韩剧名称'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('kdrama-search-field')),
      '鬼怪',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.text('孤单又灿烂的神－鬼怪'), findsOneWidget);
    expect(find.text('日本の剧'), findsNothing);

    await tester.tap(find.text('孤单又灿烂的神－鬼怪'));
    await tester.pumpAndSettle();

    expect(find.byType(KDramaDetailScreen), findsOneWidget);
    expect(find.text('Guardian: The Lonely and Great God'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('孔刘  ·  金信'),
      find.byKey(const ValueKey('kdrama-detail')),
      const Offset(0, -200),
    );
    expect(find.text('孔刘  ·  金信'), findsOneWidget);
    expect(find.text('已收录 0 处取景地'), findsOneWidget);
  });

  testWidgets('没配置令牌时提示，不报错', (tester) async {
    await tester.pumpWidget(
      host(
        KDramaHome(
          onOpenMap: () {},
          client: _client(token: ''),
        ),
      ),
    );
    expect(find.textContaining('TMDB 访问令牌'), findsNothing);
    await tester.tap(find.text('搜索韩剧名称'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'no-such-drama-xyz');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.textContaining('TMDB 访问令牌'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '男朋友');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, '男朋友'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('热门作品'), findsOneWidget);
  });
}
