import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../account/supabase_api.dart';
import '../data/local_json_store.dart';
import '../plan/pilgrimage_models.dart';

/// A spot someone submitted that was accepted in review.
@immutable
class CommunitySpot {
  const CommunitySpot({
    required this.id,
    required this.name,
    required this.workTitle,
    required this.position,
    this.bangumiId,
    this.episode,
    this.note,
  });

  final String id;
  final String name;
  final String workTitle;
  final int? bangumiId;
  final LatLng position;
  final String? episode;
  final String? note;

  /// As a plain point, for navigation and adding to a plan.
  PilgrimagePoint toPoint() => PilgrimagePoint(
    id: 'community-$id',
    work: PilgrimageWork(
      id: bangumiId == null ? 'community-work-$workTitle' : 'bgm-$bangumiId',
      bangumiId: bangumiId,
      title: workTitle,
      subtitle: '',
      city: '',
      source: WorkSource.manual,
    ),
    name: name,
    subtitle: episode ?? '',
    position: position,
    episodeLabel: episode ?? '',
    referenceLabel: '',
    note: note,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'work_title': workTitle,
    'bangumi_id': bangumiId,
    'lat': position.latitude,
    'lng': position.longitude,
    'episode': episode,
    'note': note,
  };

  /// From a row of the server's `public_spots` view (or [toJson]).
  static CommunitySpot? tryParse(Object? json) {
    if (json is! Map) return null;
    final lat = json['lat'];
    final lng = json['lng'];
    final name = json['name'];
    if (lat is! num || lng is! num || name is! String || name.isEmpty) {
      return null;
    }
    if (lat.abs() > 90 || lng.abs() > 180) return null;
    final bgm = json['bangumi_id'];
    return CommunitySpot(
      id: '${json['id']}',
      name: name,
      workTitle: '${json['work_title'] ?? ''}',
      bangumiId: bgm is num ? bgm.toInt() : null,
      position: LatLng(lat.toDouble(), lng.toDouble()),
      episode: json['episode'] as String?,
      note: json['note'] as String?,
    );
  }
}

/// Accepted community spots, read from the server at most every
/// [refreshEvery] and kept here so they also show offline.
class CommunitySpotStore extends ChangeNotifier {
  CommunitySpotStore({
    SupabaseApi? api,
    LocalJsonStore? store,
    this.refreshEvery = const Duration(hours: 6),
  }) : _api = api ?? SupabaseApi(BackendConfig.fromEnvironment()),
       _store = store ?? localJsonStore('community_spots');

  static final instance = CommunitySpotStore();

  final SupabaseApi _api;
  final LocalJsonStore _store;
  final Duration refreshEvery;
  List<CommunitySpot> _spots = const [];
  DateTime? _fetchedAt;
  Future<void>? _loading;
  bool _refreshing = false;

  List<CommunitySpot> get spots => _spots;
  bool get isConfigured => _api.config.isConfigured;

  Future<void> ensureLoaded() => _loading ??= () async {
    try {
      final raw = await _store.read();
      if (raw != null && raw.isNotEmpty) {
        final json = jsonDecode(raw);
        if (json is Map) {
          _fetchedAt = DateTime.tryParse('${json['fetchedAt']}');
          _spots = [
            for (final s in (json['spots'] as List? ?? const []))
              ?CommunitySpot.tryParse(s),
          ];
        }
      }
    } catch (error) {
      debugPrint('Community spots could not be read: $error');
    }
    notifyListeners();
  }();

  /// Reads the server again when the copy here is old (or [force]).
  /// Keeps the old copy when the server cannot be reached.
  Future<void> refresh({bool force = false}) async {
    await ensureLoaded();
    if (!isConfigured || _refreshing) return;
    final fetched = _fetchedAt;
    if (!force &&
        fetched != null &&
        DateTime.now().difference(fetched) < refreshEvery) {
      return;
    }
    _refreshing = true;
    try {
      final rows = await _api.publicSpots();
      _spots = [for (final r in rows) ?CommunitySpot.tryParse(r)];
      _fetchedAt = DateTime.now();
      await _store.write(
        jsonEncode({
          'fetchedAt': _fetchedAt!.toIso8601String(),
          'spots': [for (final s in _spots) s.toJson()],
        }),
      );
      notifyListeners();
    } on BackendException catch (error) {
      debugPrint('Community spots could not be refreshed: $error');
    } finally {
      _refreshing = false;
    }
  }
}
