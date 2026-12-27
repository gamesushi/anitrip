import '../plan/pilgrimage_models.dart';
import 'kr_spots_controller.dart';

/// 把一个韩剧取景地变成计划里的点位。
///
/// 一个地点只进计划一次（点位编号取自地点编号），所属作品取第一个场景的剧。
/// 点位的 [PilgrimagePoint.subtitle] 放韩文名：NAVER、Kakao 用它搜索更准。
PilgrimagePoint krPlaceToPoint(KrPlace place) {
  final scene = place.first;
  final tmdb = scene.dramaTmdbId;
  final work = PilgrimageWork(
    id: tmdb == null ? 'kr-drama-unknown' : 'kr-tmdb-$tmdb',
    title: scene.dramaTitle.isNotEmpty ? scene.dramaTitle : place.name,
    subtitle: 'K-Drama',
    city: scene.area,
    source: WorkSource.manual,
  );
  final episode = scene.episodeNumber;
  return PilgrimagePoint(
    id: krPointId(place),
    work: work,
    name: place.name,
    subtitle: scene.nameKo.isNotEmpty ? scene.nameKo : scene.addressKo,
    position: place.position,
    episodeLabel: episode == null ? '' : 'EP $episode',
    referenceLabel: scene.sceneTitle,
    sourceId: 'kr:${scene.slug}',
    sourceUrl: scene.slug.isEmpty
        ? null
        : 'https://anitrip.pages.dev/k-drama/location/${scene.slug}/',
    note: scene.sceneDescription.isEmpty ? null : scene.sceneDescription,
  );
}

String krPointId(KrPlace place) => 'kr-${place.id}';
