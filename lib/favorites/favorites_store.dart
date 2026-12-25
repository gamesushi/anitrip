import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../data/local_json_store.dart';
import '../plan/pilgrimage_models.dart';

/// A favourite work. [key] is the Bangumi id when known (so the same work
/// from another plan or the catalog matches), else the local work id.
@immutable
class FavoriteWork {
  const FavoriteWork({
    required this.key,
    required this.title,
    required this.addedAt,
    this.bangumiId,
    this.imageUrl,
    this.city,
  });

  final String key;
  final String title;
  final int? bangumiId;
  final String? imageUrl;
  final String? city;
  final DateTime addedAt;

  static String keyFor({int? bangumiId, String? workId}) =>
      bangumiId != null ? 'bgm:$bangumiId' : 'work:${workId ?? ''}';

  Map<String, Object?> toJson() => {
    'key': key,
    'title': title,
    'bangumiId': bangumiId,
    'imageUrl': imageUrl,
    'city': city,
    'addedAt': addedAt.toIso8601String(),
  };

  static FavoriteWork? tryParse(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    final title = json['title'];
    if (key is! String || key.isEmpty || title is! String) return null;
    return FavoriteWork(
      key: key,
      title: title,
      bangumiId: json['bangumiId'] is int ? json['bangumiId'] as int : null,
      imageUrl: json['imageUrl'] as String?,
      city: json['city'] as String?,
      addedAt: DateTime.tryParse('${json['addedAt']}') ?? DateTime(2000),
    );
  }
}

/// A favourite spot, with enough of a copy to show it after the plan that
/// held it is gone.
@immutable
class FavoritePoint {
  const FavoritePoint({
    required this.pointId,
    required this.name,
    required this.workTitle,
    required this.position,
    required this.addedAt,
    this.planId,
    this.imageUrl,
    this.episode,
  });

  final String pointId;
  final String? planId;
  final String name;
  final String workTitle;
  final LatLng position;
  final String? imageUrl;
  final String? episode;
  final DateTime addedAt;

  factory FavoritePoint.fromPoint(PilgrimagePoint point, {String? planId}) =>
      FavoritePoint(
        pointId: point.id,
        planId: planId,
        name: point.name,
        workTitle: point.work.title,
        position: point.position,
        imageUrl: point.referenceImageUrl,
        episode: point.episodeLabel.isEmpty ? null : point.episodeLabel,
        addedAt: DateTime.now(),
      );

  Map<String, Object?> toJson() => {
    'pointId': pointId,
    'planId': planId,
    'name': name,
    'workTitle': workTitle,
    'lat': position.latitude,
    'lng': position.longitude,
    'imageUrl': imageUrl,
    'episode': episode,
    'addedAt': addedAt.toIso8601String(),
  };

  static FavoritePoint? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['pointId'];
    final lat = json['lat'];
    final lng = json['lng'];
    if (id is! String || lat is! num || lng is! num) return null;
    return FavoritePoint(
      pointId: id,
      planId: json['planId'] as String?,
      name: '${json['name'] ?? ''}',
      workTitle: '${json['workTitle'] ?? ''}',
      position: LatLng(lat.toDouble(), lng.toDouble()),
      imageUrl: json['imageUrl'] as String?,
      episode: json['episode'] as String?,
      addedAt: DateTime.tryParse('${json['addedAt']}') ?? DateTime(2000),
    );
  }
}

/// Favourite works and spots, kept on this device. Newest first.
class FavoritesStore extends ChangeNotifier {
  FavoritesStore({LocalJsonStore? store})
    : _store = store ?? localJsonStore('favorites');

  static final instance = FavoritesStore();

  final LocalJsonStore _store;
  final Map<String, FavoriteWork> _works = {};
  final Map<String, FavoritePoint> _points = {};
  Future<void>? _loading;
  bool _loaded = false;
  Future<void> _writing = Future.value();

  bool get isLoaded => _loaded;

  List<FavoriteWork> get works =>
      _works.values.toList()..sort((a, b) => b.addedAt.compareTo(a.addedAt));
  List<FavoritePoint> get points =>
      _points.values.toList()..sort((a, b) => b.addedAt.compareTo(a.addedAt));
  int get count => _works.length + _points.length;

  bool hasWork(String key) => _works.containsKey(key);
  bool hasPoint(String pointId) => _points.containsKey(pointId);

  Future<void> ensureLoaded() => _loading ??= () async {
    try {
      final raw = await _store.read();
      if (raw != null && raw.isNotEmpty) {
        final json = jsonDecode(raw);
        if (json is Map) {
          for (final w in (json['works'] as List? ?? const [])) {
            final work = FavoriteWork.tryParse(w);
            if (work != null) _works[work.key] = work;
          }
          for (final p in (json['points'] as List? ?? const [])) {
            final point = FavoritePoint.tryParse(p);
            if (point != null) _points[point.pointId] = point;
          }
        }
      }
    } catch (error) {
      debugPrint('Favorites could not be read: $error');
    }
    _loaded = true;
    notifyListeners();
  }();

  /// Adds [work] when it is not a favourite, removes it when it is.
  /// Returns whether it is a favourite afterwards.
  Future<bool> toggleWork(FavoriteWork work) async {
    await ensureLoaded();
    final added = _works.remove(work.key) == null;
    if (added) _works[work.key] = work;
    await _changed();
    return added;
  }

  Future<bool> togglePoint(FavoritePoint point) async {
    await ensureLoaded();
    final added = _points.remove(point.pointId) == null;
    if (added) _points[point.pointId] = point;
    await _changed();
    return added;
  }

  Future<void> removeWork(String key) async {
    await ensureLoaded();
    if (_works.remove(key) != null) await _changed();
  }

  Future<void> removePoint(String pointId) async {
    await ensureLoaded();
    if (_points.remove(pointId) != null) await _changed();
  }

  /// Everything as JSON, also used to sync with an account.
  Map<String, Object?> toJson() => {
    'version': 1,
    'works': [for (final w in works) w.toJson()],
    'points': [for (final p in points) p.toJson()],
  };

  /// Adds favourites from elsewhere (an account) without dropping local
  /// ones; the earlier date wins for an item both sides have.
  Future<void> merge(Map<String, Object?> json) async {
    await ensureLoaded();
    for (final w in (json['works'] as List? ?? const [])) {
      final work = FavoriteWork.tryParse(w);
      if (work == null) continue;
      final mine = _works[work.key];
      if (mine == null || work.addedAt.isBefore(mine.addedAt)) {
        _works[work.key] = work;
      }
    }
    for (final p in (json['points'] as List? ?? const [])) {
      final point = FavoritePoint.tryParse(p);
      if (point == null) continue;
      final mine = _points[point.pointId];
      if (mine == null || point.addedAt.isBefore(mine.addedAt)) {
        _points[point.pointId] = point;
      }
    }
    await _changed();
  }

  Future<void> _changed() {
    notifyListeners();
    final contents = jsonEncode(toJson());
    final next = _writing.then((_) => _store.write(contents));
    _writing = next.catchError((Object error) {
      debugPrint('Favorites could not be saved: $error');
    });
    return _writing;
  }
}
