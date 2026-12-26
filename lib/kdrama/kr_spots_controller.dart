import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'kr_spots.dart';

/// 地图上的一个地点：同一个地点可能出现在多部剧、多个场景里。
@immutable
class KrPlace {
  const KrPlace(this.scenes);

  /// 同一个地点的所有场景（至少一个）。
  final List<KrSpot> scenes;

  KrSpot get first => scenes.first;
  String get id => first.locationId;
  LatLng get position => first.position;
  String get name => first.name;
  String get region => first.region;

  /// 出现在哪些剧里（去重，保持顺序）。
  List<String> get dramaTitles => {
    for (final s in scenes)
      if (s.dramaTitle.isNotEmpty) s.dramaTitle,
  }.toList(growable: false);
}

/// 韩剧地图用的数据和筛选。地图页、详情页共用一个。
class KrSpotsController extends ChangeNotifier {
  KrSpotsController({KrSpotRepository? repository})
    : _repository = repository ?? KrSpotRepository();

  final KrSpotRepository _repository;

  List<KrSpot> _all = const [];
  bool _loading = false;
  bool _loaded = false;
  int? _dramaFilter;
  String? _regionFilter;

  /// 筛选变了、数据到了，地图要重新对准时置 true，地图用完置回 false。
  bool needsFit = false;

  bool get loading => _loading;
  bool get loaded => _loaded;
  int? get dramaFilter => _dramaFilter;
  String? get regionFilter => _regionFilter;

  Future<void> load({bool force = false}) async {
    if (_loading || (_loaded && !force)) return;
    _loading = true;
    notifyListeners();
    try {
      _all = await _repository.allSpots();
      _loaded = true;
      needsFit = true;
    } catch (_) {
      // 读不到就保持空，下次进地图再试。
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 数据里出现过的剧：tmdb id → 标题。
  Map<int, String> get dramas => {
    for (final s in _all)
      if (s.dramaTmdbId != null) s.dramaTmdbId!: s.dramaTitle,
  };

  List<String> get regions =>
      {
        for (final s in _all)
          if (s.region.isNotEmpty) s.region,
      }.toList(growable: false)..sort();

  void filterDrama(int? tmdbId) {
    _dramaFilter = tmdbId;
    needsFit = true;
    notifyListeners();
  }

  void filterRegion(String? region) {
    _regionFilter = region;
    needsFit = true;
    notifyListeners();
  }

  /// 按当前筛选分组后的地点。
  List<KrPlace> get places {
    final byLocation = <String, List<KrSpot>>{};
    for (final s in _all) {
      if (_dramaFilter != null && s.dramaTmdbId != _dramaFilter) continue;
      if (_regionFilter != null && s.region != _regionFilter) continue;
      byLocation.putIfAbsent(s.locationId, () => []).add(s);
    }
    return [for (final scenes in byLocation.values) KrPlace(scenes)];
  }
}

/// 全局共用的韩剧地点状态。
final KrSpotsController krSpotsController = KrSpotsController();
