import 'dart:async';

import '../settings/extra_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_models.dart';
import 'current_location_marker.dart';
import 'map_location_follower.dart';
import 'map_scale_bar.dart';
import 'map_tile_config.dart';
import 'navigation_progress.dart';
import 'route_leg_cache.dart';
import 'valhalla_route_client.dart';

/// Distance the user walks from the start before the camera stops showing
/// the whole route and follows them.
const overviewReleaseMeters = 25.0;

/// How the user's starting position is found; replaced in tests.
typedef NavigationLocator = Future<LatLng> Function();

/// Why no starting position could be found.
enum NavigationLocateFailure { serviceOff, denied, failed }

class NavigationLocateException implements Exception {
  const NavigationLocateException(this.failure);
  final NavigationLocateFailure failure;
}

Future<LatLng> locateForNavigation() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const NavigationLocateException(NavigationLocateFailure.serviceOff);
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    throw const NavigationLocateException(NavigationLocateFailure.denied);
  }
  try {
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 12),
      ),
    );
    return LatLng(position.latitude, position.longitude);
  } catch (_) {
    throw const NavigationLocateException(NavigationLocateFailure.failed);
  }
}

/// Walking navigation to one point, inside the app: plans a route from the
/// current position, follows the user along it, plans again when they leave
/// it, and tells them when they arrive. With no network it uses the cached
/// walking legs (see [RouteLegCache]).
class InAppNavigationScreen extends StatefulWidget {
  InAppNavigationScreen({
    required PilgrimagePoint point,
    required this.settings,
    List<PilgrimagePoint>? stops,
    this.onArrive,
    this.onOpenExternal,
    this.locator = locateForNavigation,
    this.client,
    this.cache,
    this.follower,
    this.rerouteInterval = const Duration(seconds: 20),
    super.key,
  }) : stops = (stops == null || stops.isEmpty) ? [point] : stops;

  /// The points to walk to, in order; the first is where navigation starts.
  final List<PilgrimagePoint> stops;
  final AppSettings settings;

  /// Called when the user reaches a stop (for example to mark it visited).
  final ValueChanged<PilgrimagePoint>? onArrive;

  PilgrimagePoint get point => stops.first;

  /// Hands the trip to another map app; the button is hidden when null.
  final VoidCallback? onOpenExternal;
  final NavigationLocator locator;
  final ValhallaRouteClient? client;
  final RouteLegCache? cache;
  final MapLocationFollower? follower;

  /// Least time between two automatic route plans.
  final Duration rerouteInterval;

  @override
  State<InAppNavigationScreen> createState() => _InAppNavigationScreenState();
}

enum _Phase { locating, routing, navigating, failed }

class _InAppNavigationScreenState extends State<InAppNavigationScreen> {
  final MapController _map = MapController();
  late final ValhallaRouteClient _client =
      widget.client ??
      ValhallaRouteClient(
        language: valhallaLanguageFor(Localizations.localeOf(context)),
      );
  late final RouteLegCache _cache = widget.cache ?? RouteLegCache.instance;
  late final MapLocationFollower _follower =
      widget.follower ?? MapLocationFollower();

  _Phase _phase = _Phase.locating;
  String? _failure;
  NavigationRoute? _route;
  List<double> _cumulative = const [];
  bool _offlineRoute = false;
  RouteProgress? _progress;
  LatLng? _position;
  double? _heading;
  double _accuracy = 0;
  bool _arrived = false;
  bool _rerouting = false;
  bool _followCamera = true;

  /// Where the user was when the whole route was framed. The camera keeps
  /// that overview until they walk [overviewReleaseMeters] away from it (or
  /// tap the recenter button), so the first fixes do not snap it back.
  LatLng? _overviewAnchor;
  DateTime? _lastPlanAt;
  int _attempt = 0;

  int _stopIndex = 0;
  PilgrimagePoint get _stop => widget.stops[_stopIndex];
  bool get _hasNextStop => _stopIndex + 1 < widget.stops.length;
  LatLng get _destination => _stop.position;

  /// Walks on to the next stop from where the user stands.
  Future<void> _goToNextStop() async {
    if (!_hasNextStop) return;
    final attempt = ++_attempt;
    setState(() {
      _stopIndex++;
      _arrived = false;
      _route = null;
      _progress = null;
      _followCamera = true;
    });
    final from = _position;
    if (from == null) {
      await _begin();
      return;
    }
    await _plan(from, attempt);
  }

  @override
  void initState() {
    super.initState();
    _follower.addListener(_onFollower);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_begin());
    });
  }

  @override
  void dispose() {
    _attempt++;
    _follower.removeListener(_onFollower);
    _follower.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    final attempt = ++_attempt;
    setState(() {
      _phase = _Phase.locating;
      _failure = null;
      _arrived = false;
    });
    final l10n = AppLocalizations.of(context)!;
    LatLng start;
    try {
      start = await widget.locator();
    } on NavigationLocateException catch (e) {
      if (!mounted || attempt != _attempt) return;
      _fail(switch (e.failure) {
        NavigationLocateFailure.serviceOff => l10n.gpsDisabled,
        NavigationLocateFailure.denied => l10n.gpsPermissionRequired,
        NavigationLocateFailure.failed => l10n.gpsFailed,
      });
      return;
    } catch (_) {
      if (!mounted || attempt != _attempt) return;
      _fail(l10n.gpsFailed);
      return;
    }
    if (!mounted || attempt != _attempt) return;
    _position = start;
    _follower.seed(start);
    await _plan(start, attempt);
    if (!mounted || attempt != _attempt || _route == null) return;
    _follower.start();
  }

  void _fail(String reason) {
    setState(() {
      _phase = _Phase.failed;
      _failure = reason;
    });
  }

  /// Plans from [start]; the answer is dropped when a newer attempt began.
  Future<void> _plan(LatLng start, int attempt) async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _phase = _Phase.routing);
    NavigationRoute? route;
    var offline = false;
    String? error;
    try {
      route = await _client.route(
        baseUrl: ExtraPrefs.instance.valhallaUrlOrDefault,
        locations: [start, _destination],
      );
    } on ValhallaRouteException catch (e) {
      if (e.unreachable) {
        await _cache.ensureLoaded();
        route = offlineRouteFromCache(
          start: start,
          stops: [_destination],
          cache: _cache,
        );
        offline = route != null;
        error = route == null ? l10n.navNoOfflineRoute : null;
      } else {
        error = e.message;
      }
    } catch (e) {
      error = '$e';
    }
    if (!mounted || attempt != _attempt) return;
    if (route == null) {
      _fail(l10n.navRouteFailed(error ?? ''));
      return;
    }
    setState(() {
      _route = route;
      _cumulative = cumulativeRouteDistances(route!.shape);
      _offlineRoute = offline;
      _progress = routeProgressFor(
        start,
        route.shape,
        cumulativeDistances: _cumulative,
      );
      _phase = _Phase.navigating;
      _lastPlanAt = DateTime.now();
      _overviewAnchor = start;
    });
    _fitRoute();
  }

  void _fitRoute() {
    final route = _route;
    if (route == null || route.shape.length < 2) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _map.fitCamera(
          CameraFit.coordinates(
            coordinates: route.shape,
            padding: const EdgeInsets.fromLTRB(40, 60, 40, 280),
            maxZoom: 18,
          ),
        );
      } catch (_) {
        // The map is not laid out yet; the next fix recentres it.
      }
    });
  }

  void _onFollower() {
    final position = _follower.position;
    final route = _route;
    if (!mounted || position == null) return;
    _accuracy = _follower.accuracy ?? 0;
    _heading = _follower.heading;
    _position = position;
    if (route == null || _phase != _Phase.navigating) {
      setState(() {});
      return;
    }
    final progress = routeProgressFor(
      position,
      route.shape,
      previousAlongRouteMeters: _progress?.distanceAlongRouteMeters,
      cumulativeDistances: _cumulative,
    );
    final reliable = _accuracy <= maxDecisionAccuracyMeters;
    final distanceToStop = const Distance()(position, _destination);
    final arrived =
        reliable &&
        (distanceToStop <= arrivalRadiusMeters(_accuracy) ||
            (progress.remainingDistanceMeters <= legEndArrivalMeters &&
                distanceToStop <= maxLegEndArrivalDistanceMeters));
    final newlyArrived = arrived && !_arrived;
    setState(() {
      _progress = progress;
      if (arrived) _arrived = true;
    });
    if (newlyArrived) widget.onArrive?.call(_stop);
    final anchor = _overviewAnchor;
    if (anchor != null &&
        const Distance()(anchor, position) >= overviewReleaseMeters) {
      setState(() => _overviewAnchor = null);
    }
    if (_followCamera && _overviewAnchor == null) {
      _map.move(position, _map.camera.zoom < 16 ? 17 : _map.camera.zoom);
    }
    if (!arrived &&
        reliable &&
        progress.distanceFromRouteMeters > offRouteLimitMeters(_accuracy)) {
      unawaited(_reroute(position));
    }
  }

  Future<void> _reroute(LatLng from) async {
    final last = _lastPlanAt;
    if (_rerouting ||
        (last != null &&
            DateTime.now().difference(last) < widget.rerouteInterval)) {
      return;
    }
    _rerouting = true;
    _lastPlanAt = DateTime.now();
    final attempt = _attempt;
    try {
      final route = await _client.route(
        baseUrl: ExtraPrefs.instance.valhallaUrlOrDefault,
        locations: [from, _destination],
      );
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _route = route;
        _cumulative = cumulativeRouteDistances(route.shape);
        _offlineRoute = false;
        _progress = routeProgressFor(
          from,
          route.shape,
          cumulativeDistances: _cumulative,
        );
      });
    } catch (_) {
      // Keep the old route; the next fix tries again after the interval.
    } finally {
      _rerouting = false;
    }
  }

  String _distance(AppLocalizations l10n, double meters) => meters < 1000
      ? l10n.navDistanceM('${meters.round()}')
      : l10n.navDistanceKm((meters / 1000).toStringAsFixed(1));

  NavigationManeuver? _nextManeuver() {
    final route = _route;
    final progress = _progress;
    if (route == null || progress == null || route.maneuvers.isEmpty) {
      return null;
    }
    final index = upcomingManeuverIndex(
      segmentIndex: progress.segmentIndex,
      beginShapeIndices: [for (final m in route.maneuvers) m.beginShapeIndex],
    );
    return route.maneuvers[index];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final route = _route;
    final progress = _progress;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.navTitle(_stop.name)),
        actions: [
          if (widget.onOpenExternal != null)
            IconButton(
              tooltip: l10n.navExternal,
              icon: const Icon(Icons.open_in_new),
              onPressed: widget.onOpenExternal,
            ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _position ?? _destination,
              initialZoom: 16,
              maxZoom: 22,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _followCamera) {
                  setState(() => _followCamera = false);
                }
              },
            ),
            children: [
              configuredMapTileLayer(widget.settings),
              if (route != null && progress != null)
                PolylineLayer(
                  key: const ValueKey('navigation-route'),
                  polylines: _polylines(route, progress),
                ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: _destination,
                    width: 40,
                    height: 40,
                    alignment: Alignment.topCenter,
                    child: const Icon(
                      Icons.place,
                      size: 40,
                      color: Colors.redAccent,
                    ),
                  ),
                  if (_position != null)
                    Marker(
                      point: _position!,
                      width: 44,
                      height: 44,
                      child: CurrentLocationMarker(heading: _heading),
                    ),
                ],
              ),
              const MapScaleBar(
                alignment: Alignment.topLeft,
                padding: EdgeInsets.fromLTRB(16, 12, 0, 0),
              ),
            ],
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(child: _panel(l10n)),
          ),
          if ((!_followCamera || _overviewAnchor != null) &&
              _phase == _Phase.navigating)
            Positioned(
              right: 12,
              bottom: 200,
              child: FloatingActionButton.small(
                key: const ValueKey('navigation-recenter'),
                tooltip: l10n.navRecenter,
                onPressed: () {
                  setState(() {
                    _followCamera = true;
                    _overviewAnchor = null;
                  });
                  final p = _position;
                  if (p != null) _map.move(p, 17);
                },
                child: const Icon(Icons.my_location),
              ),
            ),
        ],
      ),
    );
  }

  List<Polyline> _polylines(NavigationRoute route, RouteProgress progress) {
    final shape = route.shape;
    final split = (progress.segmentIndex + 1).clamp(0, shape.length);
    final here = _position;
    return [
      if (split > 0)
        Polyline(
          points: [...shape.take(split), ?here],
          color: AppColors.textSecondary.withValues(alpha: 0.5),
          strokeWidth: 5,
        ),
      if (split < shape.length)
        Polyline(
          points: [?here, ...shape.skip(split)],
          color: AppColors.accent,
          strokeWidth: 6,
          borderColor: Colors.white,
          borderStrokeWidth: 1.5,
        ),
    ];
  }

  Widget _panel(AppLocalizations l10n) {
    Widget card(List<Widget> children) => Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );

    switch (_phase) {
      case _Phase.locating:
      case _Phase.routing:
        return card([
          Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Text(
                _phase == _Phase.locating ? l10n.navLocating : l10n.navRouting,
              ),
            ],
          ),
        ]);
      case _Phase.failed:
        return card([
          Text(_failure ?? '', key: const ValueKey('navigation-failure')),
          const SizedBox(height: 10),
          FilledButton(onPressed: _begin, child: Text(l10n.navRetry)),
        ]);
      case _Phase.navigating:
        final route = _route!;
        final remaining = _progress?.remainingDistanceMeters ?? 0;
        final total = _cumulative.isEmpty ? 0.0 : _cumulative.last;
        if (_arrived) {
          return card([
            Text(
              l10n.navArrived(_stop.name),
              key: const ValueKey('navigation-arrived'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            if (_hasNextStop) ...[
              FilledButton(
                key: const ValueKey('navigation-next-stop'),
                onPressed: _goToNextStop,
                child: Text(
                  l10n.navNextStop(widget.stops[_stopIndex + 1].name),
                ),
              ),
              const SizedBox(height: 6),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.navEnd),
              ),
            ] else
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.navDone),
              ),
          ]);
        }
        final minutes = total <= 0
            ? 0
            : (route.duration.inSeconds * (remaining / total) / 60).ceil();
        final next = _nextManeuver();
        final offRoute =
            _rerouting ||
            ((_progress?.distanceFromRouteMeters ?? 0) >
                    offRouteLimitMeters(_accuracy) &&
                _accuracy <= maxDecisionAccuracyMeters);
        return card([
          if (widget.stops.length > 1)
            Text(
              l10n.navStopProgress(_stopIndex + 1, widget.stops.length),
              key: const ValueKey('navigation-stop-progress'),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (_offlineRoute)
            Text(
              l10n.navOfflineRoute,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          if (offRoute)
            Text(
              l10n.navOffRoute,
              key: const ValueKey('navigation-off-route'),
              style: const TextStyle(color: Colors.redAccent),
            )
          else if (next != null && next.instruction.isNotEmpty)
            Text(
              next.instruction,
              key: const ValueKey('navigation-instruction'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          const SizedBox(height: 6),
          Text(
            '${l10n.navRemaining(_distance(l10n, remaining))} · ${l10n.navEta('$minutes')}',
            key: const ValueKey('navigation-remaining'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.navEnd),
          ),
        ]);
    }
  }
}
