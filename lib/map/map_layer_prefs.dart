import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'map_layer_prefs_store_stub.dart'
    if (dart.library.io) 'map_layer_prefs_store_io.dart'
    as store;

/// The map's display switches, kept between launches.
@immutable
class MapLayerPrefs {
  const MapLayerPrefs({
    this.thumbnails = false,
    this.routes = false,
    this.hideCompleted = false,
    this.gpsTrack = true,
    this.communitySpots = true,
  });

  /// Reference thumbnails instead of pins.
  final bool thumbnails;

  /// The plan's itinerary lines.
  final bool routes;

  /// Leave out spots whose every point is visited.
  final bool hideCompleted;

  /// The line of the GPS track being recorded.
  final bool gpsTrack;

  /// Accepted spots other people submitted.
  final bool communitySpots;

  MapLayerPrefs copyWith({
    bool? thumbnails,
    bool? routes,
    bool? hideCompleted,
    bool? gpsTrack,
    bool? communitySpots,
  }) => MapLayerPrefs(
    thumbnails: thumbnails ?? this.thumbnails,
    routes: routes ?? this.routes,
    hideCompleted: hideCompleted ?? this.hideCompleted,
    gpsTrack: gpsTrack ?? this.gpsTrack,
    communitySpots: communitySpots ?? this.communitySpots,
  );

  Map<String, Object?> toJson() => {
    'thumbnails': thumbnails,
    'routes': routes,
    'hideCompleted': hideCompleted,
    'gpsTrack': gpsTrack,
    'communitySpots': communitySpots,
  };

  /// Unknown or damaged values fall back to the defaults one by one.
  factory MapLayerPrefs.fromJson(Object? json) {
    const d = MapLayerPrefs();
    if (json is! Map) return d;
    bool read(String key, bool fallback) {
      final value = json[key];
      return value is bool ? value : fallback;
    }

    return MapLayerPrefs(
      thumbnails: read('thumbnails', d.thumbnails),
      routes: read('routes', d.routes),
      hideCompleted: read('hideCompleted', d.hideCompleted),
      gpsTrack: read('gpsTrack', d.gpsTrack),
      communitySpots: read('communitySpots', d.communitySpots),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MapLayerPrefs &&
      other.thumbnails == thumbnails &&
      other.routes == routes &&
      other.hideCompleted == hideCompleted &&
      other.gpsTrack == gpsTrack &&
      other.communitySpots == communitySpots;

  @override
  int get hashCode =>
      Object.hash(thumbnails, routes, hideCompleted, gpsTrack, communitySpots);
}

/// Where [MapLayerPrefs] is kept; replaced in tests.
abstract interface class MapLayerPrefsStore {
  Future<String?> read();
  Future<void> write(String contents);
}

class _DefaultStore implements MapLayerPrefsStore {
  const _DefaultStore();
  @override
  Future<String?> read() => store.readMapLayerPrefs();
  @override
  Future<void> write(String contents) => store.writeMapLayerPrefs(contents);
}

Future<MapLayerPrefs> loadMapLayerPrefs([MapLayerPrefsStore? override]) async {
  try {
    final raw = await (override ?? const _DefaultStore()).read();
    if (raw == null || raw.isEmpty) return const MapLayerPrefs();
    return MapLayerPrefs.fromJson(jsonDecode(raw));
  } catch (_) {
    return const MapLayerPrefs();
  }
}

/// Never throws: a failed save only means the switch is not remembered.
Future<void> saveMapLayerPrefs(
  MapLayerPrefs prefs, [
  MapLayerPrefsStore? override,
]) async {
  try {
    await (override ?? const _DefaultStore()).write(jsonEncode(prefs.toJson()));
  } catch (_) {}
}
