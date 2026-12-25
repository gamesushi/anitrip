import 'dart:async';
import '../settings/extra_prefs.dart';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

import '../data/pilgrimage_repository.dart';
import '../map/map_tile_config.dart';
import '../map/route_leg_cache.dart';
import '../map/valhalla_route_client.dart';
import 'pilgrimage_models.dart';
import 'plan_group_utils.dart';
import 'reference_full_cache_runner.dart';

/// Zooms saved for a group's offline map: street level, enough to walk by.
const offlineTileMinZoom = 14;
const offlineTileMaxZoom = 17;

/// Margin kept around a group's points, so the walk to the first one fits.
const offlineTilePaddingMeters = 400.0;

/// A group needing more tiles than this is too spread out to download.
const offlineTileLimit = 2500;

/// Rough size of one raster tile, for the size shown before downloading.
const offlineTileEstimatedBytes = 25 * 1024;

enum OfflineMapState {
  /// The current base map forbids offline copies (third-party tiles) or is
  /// a vector map; only a user's own XYZ source with caching on qualifies.
  notAllowed,
  tooLarge,
  available,
}

@immutable
class OfflineTileBounds {
  const OfflineTileBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  final double south;
  final double west;
  final double north;
  final double east;
}

/// The group's points with [offlineTilePaddingMeters] around them, or null
/// when the group has no points.
OfflineTileBounds? groupTileBounds(Iterable<PilgrimagePoint> points) {
  final list = points.toList(growable: false);
  if (list.isEmpty) return null;
  var south = 90.0, north = -90.0, west = 180.0, east = -180.0;
  for (final point in list) {
    south = math.min(south, point.position.latitude);
    north = math.max(north, point.position.latitude);
    west = math.min(west, point.position.longitude);
    east = math.max(east, point.position.longitude);
  }
  const metersPerDegree = 111320.0;
  final dLat = offlineTilePaddingMeters / metersPerDegree;
  final midLat = (south + north) / 2 * math.pi / 180;
  final dLng =
      offlineTilePaddingMeters /
      (metersPerDegree * math.max(math.cos(midLat), 0.01));
  return OfflineTileBounds(
    south: math.max(south - dLat, -85.0),
    north: math.min(north + dLat, 85.0),
    west: math.max(west - dLng, -180.0),
    east: math.min(east + dLng, 180.0),
  );
}

int _tileX(double lng, int z) =>
    ((lng + 180) / 360 * (1 << z)).floor().clamp(0, (1 << z) - 1);

int _tileY(double lat, int z) {
  final rad = lat * math.pi / 180;
  final n = (1 << z).toDouble();
  final y = (1 - math.log(math.tan(rad) + 1 / math.cos(rad)) / math.pi) / 2 * n;
  return y.floor().clamp(0, (1 << z) - 1);
}

/// Number of tiles covering [bounds] from [minZoom] to [maxZoom].
int tileCountFor(
  OfflineTileBounds bounds, {
  int minZoom = offlineTileMinZoom,
  int maxZoom = offlineTileMaxZoom,
}) {
  var count = 0;
  for (var z = minZoom; z <= maxZoom; z++) {
    final w = _tileX(bounds.east, z) - _tileX(bounds.west, z) + 1;
    final h = _tileY(bounds.south, z) - _tileY(bounds.north, z) + 1;
    count += w * h;
  }
  return count;
}

/// The tiles covering [bounds], coarsest zoom first.
Iterable<TileCoordinates> tilesFor(
  OfflineTileBounds bounds, {
  int minZoom = offlineTileMinZoom,
  int maxZoom = offlineTileMaxZoom,
}) sync* {
  for (var z = minZoom; z <= maxZoom; z++) {
    for (var x = _tileX(bounds.west, z); x <= _tileX(bounds.east, z); x++) {
      for (var y = _tileY(bounds.north, z); y <= _tileY(bounds.south, z); y++) {
        yield TileCoordinates(x, y, z);
      }
    }
  }
}

/// What one group still needs before it works without a connection.
@immutable
class GroupOfflineStatus {
  const GroupOfflineStatus({
    required this.group,
    required this.referencesMissing,
    required this.routesSupported,
    required this.legsTotal,
    required this.legsMissing,
    required this.mapState,
    this.bounds,
    this.tiles = 0,
  });

  final PlanGroupBucket group;
  final int referencesMissing;
  final bool routesSupported;
  final int legsTotal;
  final int legsMissing;
  final OfflineMapState mapState;
  final OfflineTileBounds? bounds;
  final int tiles;

  int get estimatedMapBytes => tiles * offlineTileEstimatedBytes;

  /// Images and routes are kept. The map is not part of this: whether it
  /// was downloaded is only known by asking the tile cache.
  bool get ready =>
      referencesMissing == 0 && (!routesSupported || legsMissing == 0);
}

/// The status of each ordered group of the plan, with groups as the plan
/// screen builds them (the ungrouped bucket has no itinerary and is left
/// out).
List<GroupOfflineStatus> offlineStatusesFor({
  required List<PlanGroupBucket> groups,
  required RouteLegCache legCache,
  required AppSettings settings,
}) {
  final tilesAllowed = offlineCachingAllowed(settings);
  return [
    for (var index = 0; index < groups.length; index += 1)
      if (!groups[index].isUngrouped && groups[index].points.isNotEmpty)
        () {
          final group = groups[index];
          final pairs = routeLegPairs(
            routeStopsForGroup(groups, index),
          ).toList(growable: false);
          final missingLegs = legCache.isLoaded
              ? pairs.where((p) => legCache.leg(p.$1, p.$2) == null).length
              : pairs.length;
          final bounds = groupTileBounds(group.points);
          final tiles = bounds == null ? 0 : tileCountFor(bounds);
          return GroupOfflineStatus(
            group: group,
            referencesMissing: pointsNeedingFullReferenceCache(
              group.points,
            ).length,
            routesSupported: legCache.isSupported,
            legsTotal: pairs.length,
            legsMissing: legCache.isSupported ? missingLegs : 0,
            mapState: !tilesAllowed
                ? OfflineMapState.notAllowed
                : tiles > offlineTileLimit
                ? OfflineMapState.tooLarge
                : OfflineMapState.available,
            bounds: bounds,
            tiles: tiles,
          );
        }(),
  ];
}

@immutable
class TilePrefetchResult {
  const TilePrefetchResult({
    required this.total,
    required this.saved,
    required this.failed,
  });

  final int total;

  /// Tiles now in the cache, including those that already were.
  final int saved;
  final int failed;
}

/// Downloads [tiles] into [cache], under the same URLs [layer] asks for, so
/// the map shows them later without a connection. Tiles already cached and
/// still fresh are skipped. Requests run one at a time, [gap] apart, to
/// stay polite to the user's tile server.
Future<TilePrefetchResult> prefetchTiles({
  required List<TileCoordinates> tiles,
  required TileLayer layer,
  required MapCachingProvider cache,
  http.Client? client,
  bool Function()? isCancelled,
  void Function(int done, int total)? onProgress,
  Duration gap = const Duration(milliseconds: 40),
}) async {
  if (!cache.isSupported) {
    return TilePrefetchResult(total: tiles.length, saved: 0, failed: 0);
  }
  final http.Client httpClient = client ?? http.Client();
  var saved = 0;
  var failed = 0;
  try {
    for (var i = 0; i < tiles.length; i++) {
      if (isCancelled?.call() ?? false) break;
      final url = layer.tileProvider.getTileUrl(tiles[i], layer);
      try {
        final existing = await cache.getTile(url);
        if (existing != null &&
            existing.metadata.staleAt.isAfter(DateTime.timestamp())) {
          saved++;
          onProgress?.call(i + 1, tiles.length);
          continue;
        }
      } catch (_) {
        // A damaged entry is replaced below.
      }
      try {
        final response = await httpClient
            .get(
              Uri.parse(url),
              headers: {'User-Agent': 'flutter_map ($mapUserAgentPackageName)'},
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          await cache.putTile(
            url: url,
            metadata: CachedMapTileMetadata.fromHttpHeaders(response.headers),
            bytes: response.bodyBytes,
          );
          saved++;
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      }
      onProgress?.call(i + 1, tiles.length);
      if (gap > Duration.zero) await Future<void>.delayed(gap);
    }
  } finally {
    if (client == null) httpClient.close();
  }
  return TilePrefetchResult(total: tiles.length, saved: saved, failed: failed);
}

enum OfflinePrepStep { references, routes, map }

@immutable
class OfflinePrepProgress {
  const OfflinePrepProgress(this.step, {this.done = 0, this.total = 0});
  final OfflinePrepStep step;
  final int done;
  final int total;
}

@immutable
class OfflinePrepResult {
  const OfflinePrepResult({
    required this.referencesFailed,
    required this.legsMissing,
    required this.routeError,
    required this.tiles,
  });

  final int referencesFailed;
  final int legsMissing;
  final Object? routeError;
  final TilePrefetchResult? tiles;

  bool get complete =>
      referencesFailed == 0 &&
      legsMissing == 0 &&
      (tiles == null || tiles!.failed == 0);
}

/// Prepares group [groupIndex] of [groups] for use without a connection:
/// full reference images, walking legs, and (when the base map allows it)
/// map tiles.
Future<OfflinePrepResult> prepareGroupOffline({
  required PilgrimagePlan plan,
  required List<PlanGroupBucket> groups,
  required int groupIndex,
  required AppSettings settings,
  required PilgrimageRepository repository,
  required ValueChanged<PilgrimagePlan> onPlanUpdated,
  required ValhallaRouteClient routeClient,
  RouteLegCache? legCache,
  MapCachingProvider? tileCache,
  http.Client? tileClient,
  bool Function()? isCancelled,
  ValueChanged<OfflinePrepProgress>? onProgress,
}) async {
  final group = groups[groupIndex];
  final cancelled = isCancelled ?? () => false;

  // 1. Reference images.
  var referencesFailed = 0;
  final groupIds = {for (final p in group.points) p.id};
  await cacheFullReferenceImages(
    plan: plan.copyWith(
      points: [
        for (final p in plan.points)
          if (groupIds.contains(p.id)) p,
      ],
    ),
    repository: repository,
    onPlanUpdated: onPlanUpdated,
    imageSource: settings.anitabiImageSource,
    maxConcurrent: settings.mapThumbnailConcurrentLoads,
    onProgress: (progress) {
      referencesFailed = progress.failed;
      onProgress?.call(
        OfflinePrepProgress(
          OfflinePrepStep.references,
          done: progress.processed,
          total: progress.total,
        ),
      );
    },
  );
  if (cancelled()) {
    return OfflinePrepResult(
      referencesFailed: referencesFailed,
      legsMissing: 0,
      routeError: null,
      tiles: null,
    );
  }

  // 2. Walking legs.
  onProgress?.call(const OfflinePrepProgress(OfflinePrepStep.routes));
  final routes = await cacheGroupRouteLegs(
    groups: groups,
    groupIndex: groupIndex,
    client: routeClient,
    baseUrl: ExtraPrefs.instance.valhallaUrlOrDefault,
    cache: legCache,
    isCancelled: cancelled,
  );

  // 3. Map tiles, only for a base map that may be stored.
  TilePrefetchResult? tiles;
  final bounds = groupTileBounds(group.points);
  if (!cancelled() && offlineCachingAllowed(settings) && bounds != null) {
    final list = tilesFor(bounds).toList(growable: false);
    if (list.length <= offlineTileLimit) {
      tiles = await prefetchTiles(
        tiles: list,
        layer: configuredRasterTileLayer(settings),
        cache: tileCache ?? BuiltInMapCachingProvider.getOrCreateInstance(),
        client: tileClient,
        isCancelled: cancelled,
        onProgress: (done, total) => onProgress?.call(
          OfflinePrepProgress(OfflinePrepStep.map, done: done, total: total),
        ),
      );
    }
  }

  return OfflinePrepResult(
    referencesFailed: referencesFailed,
    legsMissing: routes.requested - routes.cached,
    routeError: routes.error,
    tiles: tiles,
  );
}
