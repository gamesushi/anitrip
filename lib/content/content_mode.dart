import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../data/local_json_store.dart';

/// 一个经纬度矩形。
class GeoBox {
  const GeoBox(this.south, this.west, this.north, this.east);
  final double south;
  final double west;
  final double north;
  final double east;

  bool contains(LatLng p) =>
      p.latitude >= south &&
      p.latitude <= north &&
      p.longitude >= west &&
      p.longitude <= east;
}

/// 内容板块：动漫圣地 / 韩剧圣地。共用地图、计划、账号和收藏。
enum ContentMode {
  anime(
    id: 'anime',
    // 京都附近，动漫圣地最密集的地区之一。
    fallbackCenter: LatLng(34.9671, 135.7727),
    // 日本：本州、四国、九州、北海道一个框，冲绳一个框（南, 西, 北, 东）。
    regions: [
      GeoBox(30.9, 129.5, 45.8, 146.0),
      GeoBox(24.0, 122.5, 28.5, 131.5),
    ],
  ),
  kDrama(
    id: 'k_drama',
    // 首尔。
    fallbackCenter: LatLng(37.5665, 126.9780),
    // 韩国半岛和济州（南, 西, 北, 东）。
    regions: [GeoBox(33.0, 124.5, 38.7, 129.5)],
  );

  const ContentMode({
    required this.id,
    required this.fallbackCenter,
    required this.regions,
  });

  final String id;
  final LatLng fallbackCenter;
  final List<GeoBox> regions;

  /// [point] 是否落在本板块的地区内。
  bool containsPoint(LatLng point) => regions.any((box) => box.contains(point));

  /// 地图默认中心：用户所在位置在本板块地区内就用它，否则用板块的默认城市。
  LatLng defaultMapCenter(LatLng? userLocation) =>
      userLocation != null && containsPoint(userLocation)
      ? userLocation
      : fallbackCenter;

  static ContentMode fromId(String? id) => ContentMode.values.firstWhere(
    (mode) => mode.id == id,
    orElse: () => ContentMode.anime,
  );
}

/// 当前板块，切换后保存在本机，下次启动沿用。
class ContentModeController extends ValueNotifier<ContentMode> {
  ContentModeController({LocalJsonStore? store})
    : _store = store ?? localJsonStore('content_mode'),
      super(ContentMode.anime);

  final LocalJsonStore _store;

  /// 每个板块上次用的计划：板块 id → 计划 id。
  final Map<String, String> _lastPlanIds = {};

  String? lastPlanId(ContentMode mode) => _lastPlanIds[mode.id];

  Future<void> rememberPlan(ContentMode mode, String planId) async {
    if (_lastPlanIds[mode.id] == planId) return;
    _lastPlanIds[mode.id] = planId;
    await _save();
  }

  Future<void> _save() async {
    try {
      await _store.write(jsonEncode({'mode': value.id, 'plans': _lastPlanIds}));
    } catch (_) {
      // 保存失败不影响本次使用。
    }
  }

  Future<void> restore() async {
    try {
      final raw = await _store.read();
      if (raw == null) return;
      final json = jsonDecode(raw);
      if (json is Map) {
        final plans = json['plans'];
        if (plans is Map) {
          for (final entry in plans.entries) {
            if (entry.key is String && entry.value is String) {
              _lastPlanIds[entry.key as String] = entry.value as String;
            }
          }
        }
        value = ContentMode.fromId(json['mode'] as String?);
      }
    } catch (_) {
      // 读不到就保持默认的动漫板块。
    }
  }

  Future<void> select(ContentMode mode) async {
    if (value == mode) return;
    value = mode;
    await _save();
  }
}

/// 全局共用的板块状态（探索页、地图页、将来的路线页都读它）。
final ContentModeController contentModeController = ContentModeController();
