import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../account/supabase_api.dart' show BackendConfig;
import 'kr_stills.dart';

/// TMDB has two records for Can't Lose (2011). Our scenes use the older import.
int? krSceneDramaId(int? id) => id == 42015 ? 208164 : id;

/// 一处韩剧取景地（已核实）。
@immutable
class KrSpot {
  const KrSpot({
    required this.locationId,
    required this.slug,
    required this.name,
    required this.position,
    this.nameKo = '',
    this.nameEn = '',
    this.addressKo = '',
    this.region = '',
    this.city = '',
    this.category = '',
    this.episodeNumber,
    this.sceneTitle = '',
    this.sceneDescription = '',
    this.dramaTmdbId,
    this.dramaTitle = '',
    this.still,
    this.guide,
    this.placePhoto,
    this.artwork = const [],
  });

  final String locationId;
  final String slug;
  final String name;
  final String nameKo;
  final String nameEn;
  final String addressKo;
  final LatLng position;
  final String region;
  final String city;
  final String category;

  /// 这个地点在该剧第几集出现；不知道就是 null。
  final int? episodeNumber;
  final String sceneTitle;
  final String sceneDescription;

  /// 这个场景属于哪部剧。
  final int? dramaTmdbId;
  final String dramaTitle;
  final KrFrame? still;
  final KrLocationGuide? guide;
  // Display-only images are kept out of the camera, map filter and plan.
  final KrPlacePhoto? placePhoto;
  final List<KrStill> artwork;
  KrStill? get preview => still ?? placePhoto ?? artwork.firstOrNull;

  /// 一行"地区 · 城市"。
  String get area => [region, city].where((e) => e.isNotEmpty).join(' · ');

  /// 从 `drama_scenes` 的一行（内嵌 `kr_locations`）解析。解析不了返回 null。
  static KrSpot? fromSceneRow(Map<String, dynamic> row, {KrStillIndex? index}) {
    final loc = row['kr_locations'];
    if (loc is! Map<String, dynamic>) return null;
    final lat = loc['latitude'];
    final lng = loc['longitude'];
    if (lat is! num || lng is! num || loc['id'] is! String) return null;
    String text(Object? v) => v is String ? v : '';
    final drama = row['dramas'] is Map<String, dynamic>
        ? row['dramas'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final id = drama['tmdb_id'] as int?;
    final episode =
        row['episode_number'] as int? ??
        index?.knownEpisode(id, text(loc['slug']));
    final frame = index?.lookup(id, episode, text(loc['slug']));
    return KrSpot(
      still: frame,
      placePhoto: frame == null
          ? index?.placePhoto(id, text(loc['slug']))
          : null,
      guide: index?.guide(id, episode, text(loc['slug'])),
      artwork: frame == null
          ? index?.artwork(id, episode) ?? const []
          : const [],
      locationId: loc['id'] as String,
      slug: text(loc['slug']),
      name: loc['name'] == loc['name_ko']
          ? index?.placeNames[loc['name']] ?? text(loc['name'])
          : text(loc['name']),
      nameKo: text(loc['name_ko']),
      nameEn: text(loc['name_en']),
      addressKo: text(loc['address_ko']),
      position: LatLng(lat.toDouble(), lng.toDouble()),
      region: text(loc['region']),
      city: text(loc['city']),
      category: text(loc['category']),
      episodeNumber: episode,
      sceneTitle: text(row['scene_title']),
      sceneDescription: text(row['scene_description']),
      dramaTmdbId: id,
      // 界面上优先显示中文名；没有就用库里的标题。
      dramaTitle: text(drama['translated_title']).isNotEmpty
          ? text(drama['translated_title'])
          : text(drama['title']),
    );
  }
}

/// 从 Supabase 读韩剧取景地。只读；数据库规则保证只会返回已核实的。
class KrSpotRepository {
  KrSpotRepository({http.Client? httpClient, BackendConfig? backend})
    : _http = httpClient ?? http.Client(),
      _backend = backend ?? BackendConfig.fromEnvironment();

  final http.Client _http;
  final BackendConfig _backend;

  bool get isConfigured => _backend.isConfigured;

  /// 某部剧（按 TMDB id）的取景地，按集数排序。没配置后端就返回空。
  Future<List<KrSpot>> spotsForDrama(int tmdbId) =>
      _fetch(tmdbId: krSceneDramaId(tmdbId));

  /// 所有已核实的取景地（地图用）。
  Future<List<KrSpot>> allSpots() => _fetch();

  /// Supabase 单次最多返回 1000 行，所以分页读完。
  static const pageSize = 1000;

  Future<List<KrSpot>> _fetch({int? tmdbId}) async {
    if (!isConfigured) return const [];
    final index = await KrStillIndex.load();
    final spots = <KrSpot>[];
    for (var offset = 0; ; offset += pageSize) {
      final uri = Uri.parse('${_backend.url}/rest/v1/drama_scenes').replace(
        queryParameters: {
          'select':
              'episode_number,scene_title,scene_description,'
              'kr_locations(id,slug,name,name_ko,name_en,address_ko,'
              'latitude,longitude,region,city,category),'
              'dramas!inner(tmdb_id,title,translated_title)',
          if (tmdbId != null) 'dramas.tmdb_id': 'eq.$tmdbId',
          // 翻页要能唯一排序，否则会漏行或重复。
          'order': 'episode_number.asc.nullslast,id.asc',
          'limit': '$pageSize',
          'offset': '$offset',
        },
      );
      final response = await _http
          .get(
            uri,
            headers: {
              'apikey': _backend.anonKey,
              'Authorization': 'Bearer ${_backend.anonKey}',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) return spots;
      for (final row in decoded) {
        if (row is Map<String, dynamic>) {
          final spot = KrSpot.fromSceneRow(row, index: index);
          if (spot != null) spots.add(spot);
        }
      }
      if (decoded.length < pageSize) break;
    }
    // Only extend works returned by this query. Keep the live ID and coordinates
    // when another episode at the same location is already in the database.
    final extras = spots
        .map((s) => s.dramaTmdbId)
        .nonNulls
        .toSet()
        .expand(index.extraScenes);
    for (final row in extras) {
      final loc = row['kr_locations'] as Map<String, dynamic>;
      final matches = spots.where((s) => s.slug == loc['slug']);
      if (matches.any(
        (s) =>
            s.dramaTmdbId == row['dramas']['tmdb_id'] &&
            s.episodeNumber == row['episode_number'],
      )) {
        continue;
      }
      final live = matches.firstOrNull;
      final spot = KrSpot.fromSceneRow({
        ...row,
        if (live != null)
          'kr_locations': {
            ...loc,
            'id': live.locationId,
            'latitude': live.position.latitude,
            'longitude': live.position.longitude,
          },
      }, index: index);
      if (spot != null) {
        final at = spots.indexWhere(
          (s) =>
              (s.episodeNumber ?? double.infinity) >
              (spot.episodeNumber ?? double.infinity),
        );
        spots.insert(at < 0 ? spots.length : at, spot);
      }
    }
    if (tmdbId != null) {
      spots.sort(
        (a, b) => (a.episodeNumber ?? double.infinity).compareTo(
          b.episodeNumber ?? double.infinity,
        ),
      );
    }
    return spots;
  }
}
