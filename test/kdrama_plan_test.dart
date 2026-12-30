import 'package:anitrip/content/content_mode.dart';
import 'package:anitrip/data/local/app_database.dart';
import 'package:anitrip/data/local/sqlite_pilgrimage_repository.dart';
import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/kdrama/kr_explore_catalog.dart';
import 'package:anitrip/kdrama/kr_plan_points.dart';
import 'package:anitrip/kdrama/kr_spots.dart';
import 'package:anitrip/kdrama/kr_spots_controller.dart';
import 'package:anitrip/main.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan_transfer/plan_package.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

KrPlace _place() => KrPlace([
  const KrSpot(
    locationId: 'loc-1',
    slug: 'deoksugung-stonewall-road',
    name: '德寿宫石墙路',
    nameKo: '덕수궁 돌담길',
    position: LatLng(37.5667, 126.9753),
    region: '서울특별시',
    city: '중구',
    episodeNumber: 3,
    sceneTitle: '石墙路',
    dramaTmdbId: 67915,
    dramaTitle: '鬼怪',
  ),
]);

void main() {
  test('计划默认是动漫；不认识的板块值当作动漫', () {
    final plan = PilgrimagePlan(
      id: 'p',
      name: 'n',
      area: 'a',
      works: const [],
      points: const [],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    expect(plan.contentType, planContentAnime);
    expect(plan.isKDrama, isFalse);
    expect(plan.copyWith(contentType: planContentKDrama).isKDrama, isTrue);
    expect(normalizePlanContentType('weird'), planContentAnime);
    expect(normalizePlanContentType(null), planContentAnime);
  });

  test('SQLite：韩剧计划的板块能存下并读回', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = SqlitePilgrimageRepository(database: database);
    final kr = await repository.createPlan(
      name: '韩剧巡礼计划',
      area: '韩国',
      contentType: planContentKDrama,
    );
    final anime = await repository.createPlan(name: '动漫', area: '京都');

    final plans = await repository.loadPlans();
    expect(plans.firstWhere((p) => p.id == kr.id).contentType, planContentKDrama);
    expect(plans.firstWhere((p) => p.id == anime.id).contentType, planContentAnime);
  });

  test('导出再导入，板块不丢', () {
    final plan = PilgrimagePlan(
      id: 'p',
      name: 'n',
      area: 'a',
      works: const [],
      points: const [],
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      contentType: planContentKDrama,
    );
    final text = PlanPackage(plan: plan, visitRecords: const []).toJsonString();
    expect(PlanPackage.fromJsonString(text).plan.contentType, planContentKDrama);
  });

  test('韩剧取景地变成计划点位：编号稳定、韩文名留给导航', () {
    final point = krPlaceToPoint(_place());
    expect(point.id, 'kr-loc-1-67915-3');
    expect(krPointId(_place()), point.id);
    expect(point.name, '德寿宫石墙路');
    expect(point.subtitle, '덕수궁 돌담길');
    expect(point.episodeLabel, 'EP 3');
    expect(point.work.id, 'kr-tmdb-67915');
    expect(point.work.title, '鬼怪');
    expect(point.sourceUrl, contains('/k-drama/location/deoksugung-stonewall-road/'));
  });

  test('板块记住各自上次用的计划，重启后还在', () async {
    final store = MemoryJsonStore();
    final first = ContentModeController(store: store);
    await first.rememberPlan(ContentMode.anime, 'a1');
    await first.rememberPlan(ContentMode.kDrama, 'k1');
    await first.select(ContentMode.kDrama);

    final second = ContentModeController(store: store);
    await second.restore();
    expect(second.value, ContentMode.kDrama);
    expect(second.lastPlanId(ContentMode.anime), 'a1');
    expect(second.lastPlanId(ContentMode.kDrama), 'k1');
  });

  testWidgets('切到韩剧：当前计划换成韩剧计划（没有就新建），切回动漫换回原来的', (
    tester,
  ) async {
    await tester.runAsync(KrExploreCatalog.load);
    addTearDown(() => contentModeController.value = ContentMode.anime);
    final repository = SamplePilgrimageRepository(
      settings: const AppSettings(language: 'zh'),
    );
    final animePlan = await repository.loadActivePlan();
    await tester.pumpWidget(
      anitripApp(
        repository: repository,
        initialSettings: const AppSettings(language: 'zh'),
      ),
    );
    await tester.pumpAndSettle();

    contentModeController.value = ContentMode.kDrama;
    await tester.pumpAndSettle();
    final krPlan = await repository.loadActivePlan();
    expect(krPlan.isKDrama, isTrue);
    expect(krPlan.name, '韩剧巡礼计划');

    contentModeController.value = ContentMode.anime;
    await tester.pumpAndSettle();
    expect((await repository.loadActivePlan()).id, animePlan.id);

    // 再切回韩剧：用刚才那个韩剧计划，不会再新建一个
    contentModeController.value = ContentMode.kDrama;
    await tester.pumpAndSettle();
    expect((await repository.loadActivePlan()).id, krPlan.id);
    final krPlans = [
      for (final plan in await repository.loadPlans())
        if (plan.isKDrama) plan,
    ];
    expect(krPlans.length, 1);
  });
}
