import '../data/anitabi_image_url.dart';
import '../data/reference_image_cache_stub.dart'
    if (dart.library.io) '../data/reference_image_cache_io.dart'
    show referenceCachePathMatchesUrl;
import '../plan/pilgrimage_models.dart';
import '../plan/reference_image_status.dart';
import '../plan/pilgrimage_plan_controller.dart';
import 'kr_spots_controller.dart';
import 'kr_stills.dart';

/// 把一个韩剧取景地变成计划里的点位。
///
/// 同地点不同作品或集数分别记录，兼容旧版只有地点编号的点位。
/// 点位的 [PilgrimagePoint.subtitle] 放韩文名：NAVER、Kakao 用它搜索更准。
PilgrimagePoint krPlaceToPoint(KrPlace place) {
  final scene = place.featured;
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
    referenceImageUrl: scene.still?.original,
    sourceId: 'kr:${scene.slug}',
    sourceUrl: scene.slug.isEmpty
        ? null
        : 'https://anitrip.pages.dev/k-drama/location/${scene.slug}/',
    note: scene.sceneDescription.isEmpty ? null : scene.sceneDescription,
  );
}

String krPointId(KrPlace place) {
  final scene = place.featured;
  return 'kr-${place.id}-${scene.dramaTmdbId ?? 'unknown'}-${scene.episodeNumber ?? 'na'}';
}

PilgrimagePoint? krSavedScene(PilgrimagePlan plan, PilgrimagePoint scene) =>
    plan.points
        .where(
          (point) =>
              point.sourceId == scene.sourceId &&
              point.work.id == scene.work.id &&
              point.episodeLabel == scene.episodeLabel &&
              (scene.sourceId != 'kr:' || point.id == scene.id),
        )
        .firstOrNull;

Future<PilgrimagePoint?> saveKrScene(
  PilgrimagePlanController controller,
  PilgrimagePoint scene,
) async {
  final plan = controller.plan;
  final repository = controller.repository;
  if (!plan.isKDrama || repository == null) return null;
  final existing = krSavedScene(plan, scene);
  if (existing != null) return existing;
  final updated = await repository.addPointToPlan(
    planId: plan.id,
    point: scene,
  );
  if (controller.plan.id != plan.id) return null;
  controller.applyPlan(updated);
  return krSavedScene(updated, scene);
}

/// Remove obsolete series/episode artwork and its downloaded caches on read.
/// User uploads, unrelated links, visit records and non-drama plans are untouched.
Future<PilgrimagePlan> withKrStills(PilgrimagePlan plan) async {
  if (!plan.isKDrama || plan.points.isEmpty) return plan;
  final index = await KrStillIndex.load();
  PilgrimagePoint fill(PilgrimagePoint point) {
    final source = point.sourceId;
    if (source == null ||
        !source.startsWith('kr:') ||
        !point.work.id.startsWith('kr-tmdb-')) {
      return point;
    }
    final id = int.tryParse(point.work.id.substring('kr-tmdb-'.length));
    // Keep older saved scenes under the same ID and preserve personal photos.
    if (point.episodeLabel.isEmpty) {
      final episode = index.knownEpisode(id, source.substring(3));
      if (episode != null) point = point.copyWith(episodeLabel: 'EP $episode');
    }
    if (isLocalUploadedReference(point)) return point;
    final old = point.referenceImageUrl;
    if (id == null ||
        (old != null && old.isNotEmpty && !index.isCatalogImage(id, old))) {
      return point;
    }
    final episode = int.tryParse(point.episodeLabel.replaceFirst('EP ', ''));
    final url = episode == null && point.episodeLabel.isNotEmpty
        ? null
        : index.lookup(id, episode, source.substring(3))?.original;
    // Older plans may store only a cache path. Keep it only when the
    // download's URL fingerprint matches the reviewed image.
    String? current(String? path, String? expected) =>
        path != null &&
            expected != null &&
            referenceCachePathMatchesUrl(path, expected)
        ? path
        : null;

    final thumb = current(
      point.referenceThumbnailPath,
      anitabiThumbnailImageUrl(url),
    );
    final full = current(point.referenceFullImagePath, url);
    if (old == url &&
        thumb == point.referenceThumbnailPath &&
        full == point.referenceFullImagePath) {
      return point;
    }
    return point.copyWith(
      referenceImageUrl: url,
      referenceThumbnailPath: thumb,
      referenceFullImagePath: full,
    );
  }

  return plan.copyWith(points: plan.points.map(fill).toList(growable: false));
}
