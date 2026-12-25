import 'dart:io' show HttpDate;
import 'dart:typed_data';

import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/map/route_leg_cache.dart';
import 'package:anitrip/map/map_tile_config.dart';
import 'package:anitrip/plan/offline_prep.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan/plan_group_utils.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

class _MemoryTiles implements MapCachingProvider {
  final Map<String, CachedMapTile> tiles = {};
  @override
  bool get isSupported => true;
  @override
  Future<CachedMapTile?> getTile(String url) async => tiles[url];
  @override
  Future<void> putTile({
    required String url,
    required CachedMapTileMetadata metadata,
    Uint8List? bytes,
  }) async {
    tiles[url] = (bytes: bytes!, metadata: metadata);
  }
}

class _NoStore implements RouteLegStore {
  @override
  bool get isSupported => true;
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String contents) async {}
  @override
  Future<void> delete() async {}
  @override
  Future<int> byteCount() async => 0;
}

PilgrimagePoint _point(String id, double lat, double lng) =>
    samplePilgrimagePlan.points.first.copyWith(
      id: id,
      position: LatLng(lat, lng),
      referenceImageUrl: null,
    );

void main() {
  final a = _point('a', 34.889, 135.807);
  final b = _point('b', 34.892, 135.810);
  final group = PlanGroupBucket(
    id: 'g',
    name: 'Uji',
    points: [a, b],
    completedCount: 0,
  );

  test('bounds pad the points and tile counts match the list', () {
    final bounds = groupTileBounds(group.points)!;
    expect(bounds.south, lessThan(34.889));
    expect(bounds.north, greaterThan(34.892));
    final count = tileCountFor(bounds);
    expect(tilesFor(bounds).length, count);
    // A walkable area stays well under the limit.
    expect(count, lessThan(offlineTileLimit));
    expect(tilesFor(bounds).first.z, offlineTileMinZoom);
    expect(tilesFor(bounds).last.z, offlineTileMaxZoom);
  });

  test('third-party base maps are never offered for download', () async {
    final legs = RouteLegCache(storeOverride: _NoStore());
    await legs.ensureLoaded();
    final osm = offlineStatusesFor(
      groups: [group],
      legCache: legs,
      settings: const AppSettings(
        mapTileProvider: MapTileProvider.openStreetMap,
      ),
    ).single;
    expect(osm.mapState, OfflineMapState.notAllowed);
    expect(osm.legsTotal, 1);
    expect(osm.legsMissing, 1);
    expect(osm.ready, isFalse);

    final own = offlineStatusesFor(
      groups: [group],
      legCache: legs,
      settings: const AppSettings(
        mapTileProvider: MapTileProvider.customXyz,
        customXyzTileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
        cacheTilesOffline: true,
      ),
    ).single;
    expect(own.mapState, OfflineMapState.available);
    expect(own.tiles, greaterThan(0));
  });

  test('ungrouped points are left out', () async {
    final legs = RouteLegCache(storeOverride: _NoStore());
    final statuses = offlineStatusesFor(
      groups: [
        PlanGroupBucket(
          id: 'ungrouped',
          name: '',
          points: [a],
          completedCount: 0,
          isUngrouped: true,
        ),
      ],
      legCache: legs,
      settings: const AppSettings(),
    );
    expect(statuses, isEmpty);
  });

  test(
    'prefetch saves tiles under the layer URL and skips fresh ones',
    () async {
      const settings = AppSettings(
        mapTileProvider: MapTileProvider.customXyz,
        customXyzTileUrl: 'https://tiles.example.com/{z}/{x}/{y}.png',
        cacheTilesOffline: true,
      );
      final cache = _MemoryTiles();
      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add(request.url.toString());
        if (request.url.path.contains('/17/')) {
          return http.Response('nope', 404);
        }
        return http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {
            'cache-control': 'max-age=86400',
            'date': HttpDate.format(DateTime.now()),
          },
        );
      });
      final tiles = [
        const TileCoordinates(1, 2, 16),
        const TileCoordinates(3, 4, 17),
      ];
      // Same URL template as the app's layer; a cache-free provider keeps the
      // test off the file system.
      final layer = TileLayer(
        urlTemplate: xyzTileUrl(settings),
        tileProvider: NetworkTileProvider(
          cachingProvider: const DisabledMapCachingProvider(),
        ),
      );
      final first = await prefetchTiles(
        tiles: tiles,
        layer: layer,
        cache: cache,
        client: client,
        gap: Duration.zero,
      );
      expect(first.saved, 1);
      expect(first.failed, 1);
      expect(cache.tiles.keys, ['https://tiles.example.com/16/1/2.png']);

      requested.clear();
      final second = await prefetchTiles(
        tiles: tiles,
        layer: layer,
        cache: cache,
        client: client,
        gap: Duration.zero,
      );
      expect(second.saved, 1);
      expect(requested, ['https://tiles.example.com/17/3/4.png']);
    },
  );
}
