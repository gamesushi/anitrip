import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../app_theme.dart';
import '../data/local/gps_track_repository.dart';
import '../data/local/sqlite_pilgrimage_repository.dart';
import '../l10n/app_localizations.dart';
import '../map/gps_track.dart';
import '../map/map_scale_bar.dart';
import '../map/map_tile_config.dart';
import '../plan/pilgrimage_models.dart';
import '../plan/pilgrimage_plan_controller.dart';

/// One check-in placed on the map.
@immutable
class FootprintStop {
  const FootprintStop({required this.record, required this.position});
  final PilgrimageVisitRecord record;
  final LatLng position;
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Check-ins with a known place, grouped by local day, each day in time
/// order; days newest first. A point checked in twice that day shows twice.
Map<DateTime, List<FootprintStop>> footprintsByDay(
  Iterable<PilgrimageVisitRecord> records,
  Map<String, LatLng> positionsByPointId,
) {
  final days = <DateTime, List<FootprintStop>>{};
  for (final record in records) {
    final position = positionsByPointId[record.pointId];
    if (position == null) continue;
    days
        .putIfAbsent(_day(record.capturedAt.toLocal()), () => [])
        .add(FootprintStop(record: record, position: position));
  }
  for (final stops in days.values) {
    stops.sort((a, b) => a.record.capturedAt.compareTo(b.record.capturedAt));
  }
  final keys = days.keys.toList()..sort((a, b) => b.compareTo(a));
  return {for (final k in keys) k: days[k]!};
}

/// Look back at a pilgrimage on the map: pick a day, see the check-ins in
/// the order they were made and the GPS track recorded that day.
class FootprintMapScreen extends StatefulWidget {
  const FootprintMapScreen({
    required this.controller,
    required this.settings,
    this.trackStore,
    super.key,
  });

  final PilgrimagePlanController controller;
  final AppSettings settings;
  final GpsTrackStore? trackStore;

  @override
  State<FootprintMapScreen> createState() => _FootprintMapScreenState();
}

class _FootprintMapScreenState extends State<FootprintMapScreen> {
  final _map = MapController();
  late final Map<DateTime, List<FootprintStop>> _days = footprintsByDay(
    widget.controller.visitRecords,
    {for (final p in widget.controller.points) p.id: p.position},
  );
  DateTime? _selected;
  final Map<DateTime, List<List<LatLng>>> _tracksByDay = {};

  @override
  void initState() {
    super.initState();
    _selected = _days.keys.firstOrNull;
    unawaited(_loadTracks());
  }

  GpsTrackStore? get _store {
    final given = widget.trackStore;
    if (given != null) return given;
    final repository = widget.controller.repository;
    return repository is SqlitePilgrimageRepository
        ? GpsTrackRepository(database: repository.database)
        : null;
  }

  Future<void> _loadTracks() async {
    final store = _store;
    if (store == null) return;
    try {
      final tracks = await store.loadTracks(planId: widget.controller.plan.id);
      for (final track in tracks) {
        final samples = await store.loadSamples(track.id);
        if (samples.length < 2) continue;
        final day = _day(track.startedAt.toLocal());
        _tracksByDay.putIfAbsent(day, () => []).add([
          for (final s in samples) LatLng(s.latitude, s.longitude),
        ]);
      }
      if (mounted) setState(() {});
    } catch (_) {
      // Check-ins still show without the tracks.
    }
  }

  List<FootprintStop> get _stops => _selected == null
      ? [for (final day in _days.values) ...day]
      : _days[_selected] ?? const [];

  List<List<LatLng>> get _tracks => _selected == null
      ? [for (final day in _tracksByDay.values) ...day]
      : _tracksByDay[_selected] ?? const [];

  void _fit() {
    final points = [
      for (final s in _stops) s.position,
      for (final t in _tracks) ...t,
    ];
    if (points.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        if (points.length == 1) {
          _map.move(points.single, 16);
        } else {
          _map.fitCamera(
            CameraFit.coordinates(
              coordinates: points,
              padding: const EdgeInsets.fromLTRB(40, 40, 40, 160),
              maxZoom: 17,
            ),
          );
        }
      } catch (_) {}
    });
  }

  void _select(DateTime? day) {
    setState(() => _selected = day);
    _fit();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final material = MaterialLocalizations.of(context);
    final stops = _stops;
    final dayCount = _selected == null ? null : stops.length;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.footprintMapTitle)),
      body: _days.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  l10n.footprintMapEmpty,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          : Stack(
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter:
                        stops.firstOrNull?.position ??
                        const LatLng(35.0116, 135.7681),
                    initialZoom: 14,
                    maxZoom: 21,
                    onMapReady: _fit,
                    interactionOptions: const InteractionOptions(
                      flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                    ),
                  ),
                  children: [
                    configuredMapTileLayer(widget.settings),
                    PolylineLayer(
                      polylines: [
                        for (final track in _tracks)
                          Polyline(
                            points: track,
                            color: Colors.blue.withValues(alpha: 0.6),
                            strokeWidth: 4,
                          ),
                        if (_selected != null && stops.length > 1)
                          Polyline(
                            points: [for (final s in stops) s.position],
                            color: AppColors.accent.withValues(alpha: 0.8),
                            strokeWidth: 3,
                            pattern: StrokePattern.dashed(segments: [8, 6]),
                          ),
                      ],
                    ),
                    MarkerLayer(
                      markers: [
                        for (var i = 0; i < stops.length; i++)
                          Marker(
                            key: ValueKey('footprint-$i'),
                            point: stops[i].position,
                            width: 30,
                            height: 30,
                            child: Tooltip(
                              message: [
                                stops[i].record.pointName ?? '',
                                TimeOfDay.fromDateTime(
                                  stops[i].record.capturedAt.toLocal(),
                                ).format(context),
                              ].join(' · '),
                              child: _Badge(
                                text: _selected == null ? '' : '${i + 1}',
                              ),
                            ),
                          ),
                      ],
                    ),
                    const MapScaleBar(),
                  ],
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    child: Container(
                      margin: const EdgeInsets.all(12),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: const [
                          BoxShadow(color: Color(0x22000000), blurRadius: 10),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              dayCount == null
                                  ? l10n.footprintMapAll(stops.length)
                                  : l10n.footprintMapDay(dayCount),
                              key: const ValueKey('footprint-summary'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 36,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: ChoiceChip(
                                    label: Text(l10n.footprintMapAllDays),
                                    selected: _selected == null,
                                    onSelected: (_) => _select(null),
                                  ),
                                ),
                                for (final day in _days.keys)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: ChoiceChip(
                                      key: ValueKey('footprint-day-$day'),
                                      label: Text(
                                        material.formatShortMonthDay(day),
                                      ),
                                      selected: _selected == day,
                                      onSelected: (_) => _select(day),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.accent,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
