import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../account/supabase_api.dart' show BackendConfig;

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

  /// 一行"地区 · 城市"。
  String get area => [region, city].where((e) => e.isNotEmpty).join(' · ');

  /// 从 `drama_scenes` 的一行（内嵌 `kr_locations`）解析。解析不了返回 null。
  static KrSpot? fromSceneRow(Map<String, dynamic> row) {
    final loc = row['kr_locations'];
    if (loc is! Map<String, dynamic>) return null;
    final lat = loc['latitude'];
    final lng = loc['longitude'];
    if (lat is! num || lng is! num || loc['id'] is! String) return null;
    String text(Object? v) => v is String ? v : '';
    final drama = row['dramas'] is Map<String, dynamic>
        ? row['dramas'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return KrSpot(
      locationId: loc['id'] as String,
      slug: text(loc['slug']),
      name: text(loc['name']),
      nameKo: text(loc['name_ko']),
      nameEn: text(loc['name_en']),
      addressKo: text(loc['address_ko']),
      position: LatLng(lat.toDouble(), lng.toDouble()),
      region: text(loc['region']),
      city: text(loc['city']),
      category: text(loc['category']),
      episodeNumber: row['episode_number'] as int?,
      sceneTitle: text(row['scene_title']),
      sceneDescription: text(row['scene_description']),
      dramaTmdbId: drama['tmdb_id'] as int?,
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
      _fetch(tmdbId: tmdbId);

  /// 所有已核实的取景地（地图用）。
  Future<List<KrSpot>> allSpots() => _fetch();

  /// Supabase 单次最多返回 1000 行，所以分页读完。
  static const pageSize = 1000;

  Future<List<KrSpot>> _fetch({int? tmdbId}) async {
    if (!isConfigured) return const [];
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
          final spot = KrSpot.fromSceneRow(row);
          if (spot != null) spots.add(spot);
        }
      }
      if (decoded.length < pageSize) return spots;
    }
  }
}
