import 'dart:convert';
import 'dart:typed_data';

import 'package:anitrip/data/anitabi_image_fetcher.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

import 'package:anitrip/account/supabase_api.dart';
import 'package:anitrip/data/anitabi_image_url.dart';
import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/plan/pilgrimage_plan_controller.dart';
import 'package:anitrip/camera_reference/camerawesome_reference_screen.dart';
import 'package:anitrip/kdrama/kr_explore_catalog.dart';
import 'package:anitrip/kdrama/kr_map_layer.dart';
import 'package:anitrip/kdrama/kr_plan_points.dart';
import 'package:anitrip/kdrama/kr_spots.dart';
import 'package:anitrip/kdrama/kr_spots_controller.dart';
import 'package:anitrip/kdrama/kr_still_image.dart';
import 'package:anitrip/kdrama/kr_stills.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan/reference_image_status.dart';
import 'package:anitrip/widgets/image_viewer_screen.dart';
import 'package:anitrip/widgets/map_thumbnail_marker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('location photos are display-only and keyed by place and work', () {
    const url = 'https://tong.visitkorea.or.kr/cms/resource/00/test.jpg';
    const gallery = 'https://tong.visitkorea.or.kr/cms/resource_photo/12/a.jpg';
    final entries = {
      '12': {
        'placePhotos': {
          'loc': url,
          'village': gallery,
          'bad': 'https://example.com/not.jpg',
          'other': 'https://tong.visitkorea.or.kr/cms/resource_other/12/a.jpg',
        },
      },
    };
    final index = KrStillIndex(entries, const {}, true);
    expect(index.placePhoto(12, 'loc')?.original, url);
    expect(index.placePhoto(12, 'village')?.original, gallery);
    expect(index.placePhoto(12, 'village')?.source, 'VISITKOREA');
    expect(index.lookup(12, null, 'village'), isNull);
    expect(index.placePhoto(12, 'other'), isNull);
    expect(index.placePhoto(12, 'loc'), isNot(isA<KrFrame>()));
    expect(index.lookup(12, null, 'loc'), isNull);
    expect(index.placePhoto(13, 'loc'), isNull);
    expect(index.placePhoto(12, 'bad'), isNull);
    expect(
      KrStillIndex(entries, const {}, false).placePhoto(12, 'loc'),
      isNull,
    );
  });
  test('Commons links credit the original file and stay preview only', () {
    const url =
        'https://thumb.wikimedia.org/wikipedia/commons/thumb/'
        'f/f7/A%26B.jpg/960px-A%26B.jpg?utm_source=ko.wikipedia.org'
        '&utm_campaign=parser&utm_content=thumbnail';
    final entries = {
      '12': {
        'placePhotos': {'loc': url},
      },
    };
    final index = KrStillIndex(entries, const {}, true);
    final photo = index.placePhoto(12, 'loc')!;
    expect(photo.source, 'Wikimedia Commons');
    expect(photo.attributionPage!.host, 'commons.wikimedia.org');
    expect(photo.attributionPage!.pathSegments.last, 'File:A&B.jpg');
    expect(index.lookup(12, null, 'loc'), isNull);
    expect(
      KrStillIndex(entries, const {}, false).placePhoto(12, 'loc'),
      isNull,
    );
  });
  test('place photos retain the actual source and building name', () {
    const url = 'https://stat.ameba.jp/user_images/20221201/abc.jpg?caw=800';
    final index = KrStillIndex(
      {
        '12': {
          'placePhotos': {'park': url},
          'placePhotoNames': {'park': 'Museum'},
        },
      },
      const {},
      true,
    );
    final photo = index.placePhoto(12, 'park')!;
    expect(photo.source, 'Ameblo');
    expect(photo.subject, 'Museum');
    expect(index.lookup(12, 1, 'park'), isNull);
    expect(index.lookup(12, null, 'park'), isNull);
  });
  test(
    'recap images always require a verified region, including CDN links',
    () async {
      for (final entry in {
        'https://image.idntimes.com/post/20200401/frame.jpg': 'IDN Times',
        'https://img.kversal.com/drama-places/scene.webp': 'Kversal',
        'https://lynnjourney.com/wp-content/uploads/scene.jpg': 'Lynn Journey',
        'https://i0.wp.com/thefangirlverdict.com/wp-content/uploads/frame.png':
            'The Fangirl Verdict',
        'https://dramacurrent.com/wp-content/uploads/frame.jpg': 'DramaCurrent',
        'https://i1.wp.com/dramacurrent.com/wp-content/uploads/test.jpg?fit=960%2C540':
            'DramaCurrent',
        'https://kjtamusings.wordpress.com/wp-content/uploads/frame.jpg':
            'kjtamusings',
      }.entries) {
        expect(KrStill(entry.key).source, entry.value);
        var requests = 0;
        final result = await fetchAnitabiImageBytes(
          entry.key,
          get: (_, {timeout}) async {
            requests++;
            return http.Response('', 404);
          },
        );
        expect(requests, 0);
        expect(result, isNull);
      }
      expect(
        KrStill(
          'https://i1.wp.com/dramacurrent.com.fake/wp-content/uploads/frame.jpg',
        ).source,
        isNot('DramaCurrent'),
      );
    },
  );

  test('guide panels keep only the reviewed pixels and fail closed', () async {
    const url =
        'https://koreatravelart.wordpress.com/wp-content/uploads/2022/07/test.jpg?w=4';
    final source = img.Image(width: 4, height: 2);
    source.setPixelRgb(2, 0, 255, 0, 0);
    final original = img.encodePng(source);
    final hash = sha256.convert(original);
    Future<http.Response> get(Uri uri, {Duration? timeout}) async {
      expect(uri.toString(), url);
      return http.Response.bytes(original, 200);
    }

    final data = await fetchAnitabiImageBytes(
      '$url#xywh=pixel:2,0,2,1&sha256=$hash',
      get: get,
    );
    final panel = img.decodePng(Uint8List.fromList(data!))!;
    expect([panel.width, panel.height], [2, 1]);
    expect(panel.getPixel(0, 0).r, 255);
    expect(panel.getPixel(1, 0).r, 0);
    for (final invalid in [
      url,
      '$url#xywh=pixel:2,0,3,2&sha256=$hash',
      '$url#xywh=pixel:0,0,1,2&sha256=${'0' * 64}',
    ]) {
      expect(await fetchAnitabiImageBytes(invalid, get: get), isNull);
    }
  });

  late KrStillIndex index;
  setUpAll(() async {
    index = await KrStillIndex.load();
  });

  test('同一校区按作品区分机位，外站原图和相机缩略图保留校验信息', () {
    const campus = 'kr-c698bda61e1e';
    final museum = index.lookup(60957, null, campus)!;
    expect(museum.source, 'ameblo.jp');
    expect(museum.original, startsWith('https://stat.ameba.jp/'));
    expect(museum.original, contains('#xywh=pixel:'));
    expect(museum.thumbnail, museum.original);
    expect(museum.zh, contains('6号馆'));
    expect(index.lookup(60957, 13, campus), isNull);
    expect(index.lookup(90447, 10, campus)!.original, isNot(museum.original));
  });

  testWidgets('同机位原图加载中只显示同一构图的缩略图，加载后显示原图', (tester) async {
    final frame = index.lookup(78385, 13, 'kr-b6b2a9d4a764')!;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: KrFramePreview(frame: frame)),
      ),
    );
    final images = tester.widgetList<Image>(find.byType(Image));
    final large = images.firstWhere(
      (w) => w.image == NetworkImage(frame.original),
    );
    final context = tester.element(find.byType(KrFramePreview));
    const original = SizedBox();
    final loading =
        large.frameBuilder!(context, original, null, false) as Image;
    expect(loading.image, NetworkImage(frame.thumbnail));
    expect(loading.fit, BoxFit.contain);
    expect(large.frameBuilder!(context, original, 0, false), same(original));
  });

  test('匹配必须同时指定作品、集数和地点，缺集数也不能跨场景', () {
    final frame = index.lookup(99654, 14, 'kr-1837283eab49')!;
    expect(frame.episode, 14);
    expect(
      frame.original,
      endsWith('/original/xCzLlB24SA2odOaJd8MuNKHSeOR.jpg'),
    );
    expect(anitabiThumbnailImageUrl(frame.original), frame.thumbnail);
    expect(index.lookup(99654, 14, 'other'), isNull);
    expect(index.lookup(99654, 15, 'kr-1837283eab49'), isNull);
    expect(index.lookup(99654, null, 'kr-1837283eab49'), isNull);
    expect(index.lookup(67915, 14, 'kr-1837283eab49'), isNull);
    expect(index.lookup(93846, null, 'kr-95cfd803c589'), isNotNull);
    expect(index.lookup(93846, 1, 'kr-95cfd803c589'), isNull);
    expect(index.lookup(null, null, ''), isNull);
  });

  test('只在本机预览同剧同地点参考图，禁用后可识别计划旧图', () {
    const slug = 'kr-baff09527b53';
    final frame = index.lookup(117376, 18, slug)!;
    expect(frame.source, 'KDramaMap');
    expect(frame.original, endsWith('/20845/20845_02.webp'));
    expect(frame.locationPage!.path, endsWith('-20845/'));
    expect(frame.thumbnail, frame.original);
    expect(index.lookup(117376, 17, slug), isNull);
    expect(index.lookup(117376, 18, 'other'), isNull);
    final published = KrStillIndex(
      {
        '117376': {
          'frames': {
            '18:$slug': {
              'path': frame.path,
              'locationPage': frame.locationPage.toString(),
              'zh': frame.zh,
              'en': frame.en,
            },
          },
        },
      },
      const {},
      false,
    );
    expect(published.lookup(117376, 18, slug), isNull);
    expect(published.isCatalogImage(117376, frame.original), isTrue);
    expect(published.artwork(117376, 18), isEmpty);
  });

  test('外部专辑按原图地址和原始页面配对，双剧共用地点时保持独立', () {
    for (final (id, ep, slug, source, domain) in [
      (129888, 9, 'kr-9dbd95deb27a', 'Travel to Drama', 'traveltodrama.com'),
      (93097, 8, 'kr-180a90b5509e', 'Filme-P', 'filme-p.com'),
      (127527, 4, 'kr-22f4edc091d2', 'K Village MODULY', 'kasioda.com'),
      (128995, 5, 'kr-ef555cd49945', 'Creatrip', 'creatrip.com'),
      (128995, 23, 'kr-e423ed700cda', 'Creatrip', 'creatrip.com'),
      (93846, 2, 'kr-40fdbc608acc', 'FlyHoneyStars', 'www.flyhoneystars.com'),
      (89410, 7, 'kr-da1ae49f69a6', 'IDN Times', 'www.idntimes.com'),
    ]) {
      final frame = index.lookup(id, ep, slug)!;
      expect(frame.source, source);
      expect(frame.locationPage!.host, domain);
      expect(frame.original, frame.path);
      expect(frame.thumbnail, frame.original);
      expect(index.lookup(id, ep + 1, slug), isNull);
      expect(index.isCatalogImage(id, frame.original), isTrue);
    }
    const spa = 'kr-a7eb31fb967c';
    final first = index.lookup(94796, 11, spa)!;
    final second = index.lookup(67018, 11, spa)!;
    expect(first.original, isNot(second.original));
    expect(first.locationPage, isNot(second.locationPage));
  });

  test('分集图按集展示，避免重复和挪用已绑定图片', () {
    final catalog = KrStillIndex({
      '1': {
        'episodes': {'2': '/cover.jpg'},
        'episodeStills': {
          '2': ['/cover.jpg', '/b.jpg', '/ref.jpg', '/alias.jpg', '/b.jpg'],
          '3': ['/other.jpg'],
        },
        'stills': ['/series.jpg'],
        'frames': {
          '2:park': {
            'path': '/ref.jpg',
            'zh': '提示',
            'en': 'Hint',
            'aliases': ['/alias.jpg'],
          },
        },
      },
    });
    final pics = catalog.artwork(1, 2);
    expect(pics.map((p) => p.path), ['/cover.jpg', '/b.jpg', '/series.jpg']);
    expect(pics.map((p) => p.episode), [2, 2, null]);
    expect(catalog.artwork(1, null).single.path, '/series.jpg');
    expect(catalog.artwork(1, 3).first.path, '/other.jpg');
    expect(catalog.gallery(1).any((s) => s.path == '/b.jpg'), isTrue);
    expect(catalog.isCatalogImage(1, pics[1].original), isTrue);
    expect(catalog.lookup(1, 2, 'park')!.path, '/ref.jpg');
    expect(catalog.lookup(1, 2, 'station'), isNull);
    expect(catalog.lookup(1, 3, 'park'), isNull);
  });

  test('同一座益山摄影棚按剧和集数绑定不同原图', () {
    const slug = 'kr-b65f6d57328b';
    final w = index.lookup(66330, 4, slug)!;
    final diary = index.lookup(94680, 13, slug)!;
    expect(w.original, isNot(diary.original));
    expect(index.lookup(94680, 12, slug), isNull);
    expect(index.lookup(66330, 13, slug), isNull);
    expect(index.artwork(66330, 4).map((s) => s.path), isNot(contains(w.path)));
  });

  test('普通剧照与补充素材只在作品图库显示', () {
    expect(index.gallery(53604).first.source, 'TVmaze');
    expect(index.gallery(158955).any((s) => s.source == 'YouTube'), isTrue);
    expect(index.gallery(krSceneDramaId(42015)), isNotEmpty);
    expect(index.lookup(158955, 5, 'abc'), isNull);
  });

  const spot = KrSpot(
    locationId: 'a',
    slug: 'abc',
    name: '地点',
    position: LatLng(37.5, 127),
    dramaTmdbId: 67915,
    dramaTitle: '鬼怪',
  );
  const episode = KrSpot(
    locationId: 'a',
    slug: 'abc',
    name: '地点',
    position: LatLng(37.5, 127),
    dramaTmdbId: 158955,
    dramaTitle: '另一部剧',
    episodeNumber: 5,
    still: KrFrame('/ep.jpg', episode: 5, zh: '构图提示', en: 'Hint'),
  );
  const place = KrPlace([spot, episode]);

  test('同一地点优先已核对画面，加入计划时保留对应的作品和原图', () {
    final point = krPlaceToPoint(place);
    expect(point.referenceImageUrl, episode.still!.original);
    expect(point.work.id, 'kr-tmdb-158955');
    expect(point.episodeLabel, 'EP 5');
    expect(
      hasRemoteReferenceImage(
        point.copyWith(
          referenceThumbnailPath: '/dir/reference_thumbnails/a.jpg',
        ),
      ),
      isTrue,
    );
    expect(
      isLocalUploadedReference(
        point.copyWith(referenceThumbnailPath: '/dir/user_references/a.jpg'),
      ),
      isTrue,
    );
  });

  PilgrimagePlan planWith(List<PilgrimagePoint> points) => PilgrimagePlan(
    id: 'plan',
    name: 'plan',
    area: 'Seoul',
    works: [for (final p in points) p.work],
    points: points,
    contentType: planContentKDrama,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('只为有单一集数证据的旧点补图，不覆盖自选照片和其他集数', () async {
    final catalog = await KrExploreCatalog.load();
    final forest = catalog.reviewed.singleWhere(
      (s) => s.slug == 'kr-3bf569ee3139',
    );
    final point = krPlaceToPoint(KrPlace([forest]));
    final old = point.copyWith(
      id: 'existing',
      episodeLabel: '',
      referenceImageUrl: null,
    );
    final custom = old.copyWith(
      id: 'personal',
      referenceFullImagePath: '/custom.jpg',
    );
    final other = old.copyWith(id: 'other', episodeLabel: 'EP 7');
    final restored = await withKrStills(planWith([old, custom, other]));
    expect(restored.points.first.episodeLabel, 'EP 6');
    expect(restored.points.first.referenceImageUrl, forest.still!.original);
    expect(krSavedScene(restored, point)!.id, 'existing');
    expect(restored.points[1].referenceFullImagePath, '/custom.jpg');
    expect(restored.points[1].referenceImageUrl, isNull);
    expect(restored.points.last.referenceImageUrl, isNull);
    expect(index.lookup(78385, 7, 'kr-b6b2a9d4a764'), isNull);
    expect(index.lookup(78385, 13, 'kr-b6b2a9d4a764'), isNotNull);
  });

  test('探索页所有机位加入计划后均保留原图、集数和独立点位', () async {
    final catalog = await KrExploreCatalog.load();
    final scenes = catalog.reviewed;
    expect(scenes, isNotEmpty);
    final points = [
      for (final scene in scenes) krPlaceToPoint(KrPlace([scene])),
    ];
    expect(points.map((p) => p.id).toSet(), hasLength(scenes.length));
    final restored = await withKrStills(planWith(points));
    for (final (i, scene) in scenes.indexed) {
      final frame = scene.still!;
      final saved = krSavedScene(restored, points[i])!;
      expect(frame.episode, scene.episodeNumber);
      expect(frame.zh, isNotEmpty);
      expect(frame.en, isNotEmpty);
      expect(saved.referenceImageUrl, frame.original);
      expect(hasAnyReferenceImage(saved), isTrue);
      expect(
        index
            .artwork(scene.dramaTmdbId, scene.episodeNumber)
            .map((s) => s.path),
        isNot(contains(frame.path)),
      );
    }
  });

  test('旧计划清除错图及缓存，保留自选图片、原编号和动漫计划', () async {
    final old = krPlaceToPoint(place).copyWith(
      id: 'kr-a',
      referenceImageUrl: index.gallery(158955).first.original,
      referenceFullImagePath: '/dir/reference_full/a.jpg',
      referenceThumbnailPath: '/dir/reference_thumbnails/a.jpg',
    );
    final custom = old.copyWith(
      id: 'b',
      referenceImageUrl: null,
      referenceFullImagePath: '/custom.jpg',
    );
    final remote = old.copyWith(
      id: 'c',
      referenceImageUrl: 'https://example.com/mine.jpg',
    );
    final exact = old.copyWith(
      id: 'd',
      work: const PilgrimageWork(
        id: 'kr-tmdb-99654',
        title: '18',
        subtitle: '',
        city: '',
        source: WorkSource.manual,
      ),
      sourceId: 'kr:kr-1837283eab49',
      episodeLabel: 'EP 14',
      referenceImageUrl: null,
    );
    final plan = planWith([old, custom, remote, exact]);
    final resolved = await withKrStills(plan);
    expect(hasAnyReferenceImage(resolved.points.first), isFalse);
    final cacheOnly = await withKrStills(
      planWith([old.copyWith(referenceImageUrl: null)]),
    );
    expect(hasAnyReferenceImage(cacheOnly.points.single), isFalse);
    expect(resolved.points[1], same(custom));
    expect(resolved.points[2], same(remote));
    expect(
      resolved.points.last.referenceImageUrl,
      index.lookup(99654, 14, 'kr-1837283eab49')!.original,
    );
    expect(krSavedScene(resolved, krPlaceToPoint(place))!.id, 'kr-a');
    expect(
      (await withKrStills(
        plan.copyWith(contentType: planContentAnime),
      )).points.first,
      same(old),
    );
  });

  test('同地点分剧分集保存，重复添加沿用旧点位', () async {
    final first = krPlaceToPoint(const KrPlace([spot])).copyWith(id: 'kr-a');
    final plan = planWith([first]);
    final controller = PilgrimagePlanController(
      plan: plan,
      visitRepository: SamplePilgrimageRepository(plans: [plan]),
    );
    final second = krPlaceToPoint(place);
    expect(
      (await saveKrScene(controller, second))!.referenceImageUrl,
      episode.still!.original,
    );
    expect((await saveKrScene(controller, second))!.id, second.id);
    expect(
      (await saveKrScene(
        controller,
        krPlaceToPoint(const KrPlace([spot])),
      ))!.id,
      'kr-a',
    );
    expect(controller.points, hasLength(2));
  });

  Widget host(Widget child) => MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('地图复用动漫缩略图，限制张数，筛选后切换图片', (tester) async {
    final rows = [
      for (final (id, drama, ep, slug, lng) in [
        ('a', 70195, 1, 'kr-7e793ef19393', 127.0),
        ('a', 83941, 15, 'kr-7e793ef19393', 127.0),
        ('b', 99654, 14, 'kr-1837283eab49', 127.002),
        ('c', 99654, 14, 'unknown', 127.004),
      ])
        {
          'episode_number': ep,
          'kr_locations': {
            'id': id,
            'slug': slug,
            'name': id,
            'latitude': 37.5,
            'longitude': lng,
          },
          'dramas': {'tmdb_id': drama, 'title': 'Drama'},
        },
    ];
    final c = KrSpotsController(
      repository: KrSpotRepository(
        backend: const BackendConfig(
          url: 'https://x.supabase.co',
          anonKey: 'anon',
        ),
        httpClient: MockClient(
          (_) async => http.Response(jsonEncode(rows), 200),
        ),
      ),
    );
    await c.load();
    c.needsFit = false;
    await tester.pumpWidget(
      host(
        FlutterMap(
          options: const MapOptions(
            initialCenter: LatLng(37.5, 127),
            initialZoom: 17,
          ),
          children: [
            KrSpotLayer(controller: c, showThumbnails: true, thumbnailLimit: 1),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final marker = find.byKey(const ValueKey('kr-pin-a'));
    expect(
      tester.widget<MapThumbnailMarker>(marker).imageUrl,
      contains('image.tmdb.org'),
    );
    expect(
      tester
          .widgetList<MapThumbnailMarker>(find.byType(MapThumbnailMarker))
          .where((m) => m.showThumbnail),
      hasLength(1),
    );
    c.filterFrames(true);
    expect(c.places, hasLength(2));
    c.filterDrama(83941);
    await tester.pumpAndSettle();
    expect(
      tester.widget<MapThumbnailMarker>(marker).imageUrl,
      index.lookup(83941, 15, 'kr-7e793ef19393')!.thumbnail,
    );
    await tester.tap(marker);
    await tester.pumpAndSettle();
    expect(find.byType(KrStillImage), findsOneWidget);
  });

  testWidgets('地点图源未标集数时显示同机位参考，点拍摄传入该地点的 WebP', (tester) async {
    final catalog = await tester.runAsync(KrExploreCatalog.load);
    final spot = catalog!.reviewed.firstWhere(
      (s) => s.slug == 'kr-baff09527b53' && s.dramaTmdbId == 117376,
    );
    final plan = planWith([]);
    final controller = PilgrimagePlanController(
      plan: plan,
      visitRepository: SamplePilgrimageRepository(plans: [plan]),
    );
    final place = KrPlace([spot]);
    await tester.pumpWidget(
      host(KrPlaceSheet(place: place, planController: controller)),
    );
    await tester.pumpAndSettle();
    expect(find.text('同机位参考'), findsOneWidget);
    expect(find.text('第 18 集画面'), findsNothing);
    final button = find.byKey(ValueKey('kr-camera-${krPointId(place)}'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    final camera = tester.widget<CamerawesomeReferenceScreen>(
      find.byType(CamerawesomeReferenceScreen, skipOffstage: false),
    );
    expect(camera.point.referenceImageUrl, endsWith('/20845/20845_02.webp'));
    expect(
      camera.point.referenceImageUrl,
      controller.points.single.referenceImageUrl,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('选中非首个场景时，相机收到该剧原图，未配图行提供选图入口', (tester) async {
    final plan = planWith([]);
    final controller = PilgrimagePlanController(
      plan: plan,
      visitRepository: SamplePilgrimageRepository(plans: [plan]),
    );
    const other = KrSpot(
      locationId: 'a',
      slug: 'abc',
      name: '地点',
      position: LatLng(37, 127),
      dramaTmdbId: 1,
      dramaTitle: '首剧',
      still: KrFrame('/one.jpg', zh: '首图', en: 'One'),
    );
    await tester.pumpWidget(
      host(
        KrPlaceSheet(
          place: const KrPlace([other, episode, spot]),
          planController: controller,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('选图对比拍摄'),
      find.byType(ListView).first,
      const Offset(0, -180),
    );
    expect(find.text('选图对比拍摄'), findsOneWidget);
    final button = find.byKey(const ValueKey('kr-camera-kr-a-158955-5'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    expect(controller.points.single.work.id, 'kr-tmdb-158955');
    final camera = tester.widget<CamerawesomeReferenceScreen>(
      find.byType(CamerawesomeReferenceScreen, skipOffstage: false),
    );
    expect(camera.point.referenceImageUrl, episode.still!.original);
    expect(camera.controller, same(controller));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('多剧地点和路线都能点缩略图查看原图，小屏可以滚动', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      host(KrPlaceSheet(place: KrPlace([episode, ...List.filled(80, spot)]))),
    );
    await tester.pumpAndSettle();
    expect(find.text('第 5 集画面'), findsOneWidget);
    expect(find.byType(KrStillImage).evaluate().length, lessThan(80));
    await tester.tap(find.byType(KrStillImage).first);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ImageViewerScreen>(find.byType(ImageViewerScreen)).imageUrl,
      episode.still!.original,
    );
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(const KrRouteSheet(ordered: [place, place])));
    expect(find.byType(KrStillImage), findsNWidgets(2));
  });
}
