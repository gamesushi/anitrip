import 'dart:async';

import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/map/in_app_navigation_screen.dart';
import 'package:anitrip/map/map_location_follower.dart';
import 'package:anitrip/map/route_leg_cache.dart';
import 'package:anitrip/map/valhalla_route_client.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class _FakeClient extends ValhallaRouteClient {
  _FakeClient(this.answer);
  final Future<NavigationRoute> Function() answer;
  int calls = 0;

  @override
  Future<NavigationRoute> route({
    required String baseUrl,
    required List<LatLng> locations,
  }) {
    calls++;
    return answer();
  }
}

class _EmptyStore implements RouteLegStore {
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

Position _fix(LatLng p, {double speed = 0, double heading = -1}) => Position(
  latitude: p.latitude,
  longitude: p.longitude,
  timestamp: DateTime(2026),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: heading,
  headingAccuracy: 0,
  speed: speed,
  speedAccuracy: 0,
);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

void main() {
  const start = LatLng(35.0, 135.0);
  const end = LatLng(35.002, 135.0); // about 222 m north
  final point = samplePilgrimagePlan.points.first.copyWith(position: end);
  final route = NavigationRoute(
    shape: const [start, LatLng(35.001, 135.0), end],
    maneuvers: const [
      NavigationManeuver(
        type: 1,
        instruction: 'Walk north.',
        distanceKm: 0.222,
        beginShapeIndex: 0,
        endShapeIndex: 2,
      ),
      NavigationManeuver(
        type: 4,
        instruction: 'You have arrived.',
        distanceKm: 0,
        beginShapeIndex: 2,
        endShapeIndex: 2,
      ),
    ],
    distanceKm: 0.222,
    duration: const Duration(minutes: 3),
  );

  Future<StreamController<Position>> open(
    WidgetTester tester, {
    required _FakeClient client,
    NavigationLocator? locator,
  }) async {
    final stream = StreamController<Position>();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: InAppNavigationScreen(
          point: point,
          settings: const AppSettings(),
          locator: locator ?? () async => start,
          client: client,
          cache: RouteLegCache(storeOverride: _EmptyStore()),
          follower: MapLocationFollower(streamFactory: (_) => stream.stream),
          rerouteInterval: Duration.zero,
        ),
      ),
    );
    await settle(tester);
    return stream;
  }

  testWidgets('shows the route, the next instruction and what is left', (
    tester,
  ) async {
    final client = _FakeClient(() async => route);
    final stream = await open(tester, client: client);
    expect(find.byKey(const ValueKey('navigation-remaining')), findsOneWidget);
    // The card shows the next step to take, not the one under way.
    expect(find.text('You have arrived.'), findsOneWidget);
    expect(find.textContaining('222 米'), findsOneWidget);

    stream.add(_fix(const LatLng(35.001, 135.0), speed: 1.4, heading: 0));
    await settle(tester);
    expect(find.textContaining('111 米'), findsOneWidget);
    expect(find.byKey(const ValueKey('navigation-arrived')), findsNothing);
    unawaited(stream.close());
  });

  testWidgets('the route overview stays until the user walks away', (
    tester,
  ) async {
    final stream = await open(tester, client: _FakeClient(() async => route));
    const recenter = ValueKey('navigation-recenter');
    final map = find.byType(FlutterMap);
    MapCamera camera() =>
        MapCamera.of(tester.element(find.byType(PolylineLayer).first));
    final overviewZoom = camera().zoom;
    final overviewCenter = camera().center;
    expect(find.byKey(recenter), findsOneWidget);

    // A fix a few metres from the start keeps the overview.
    stream.add(_fix(const LatLng(35.00005, 135.0)));
    await settle(tester);
    expect(camera().zoom, overviewZoom);
    // Still the route overview, not moved onto the user.
    expect(camera().center.latitude, closeTo(overviewCenter.latitude, 1e-7));
    expect(find.byKey(recenter), findsOneWidget);

    // About 55 m on, the camera follows the user.
    stream.add(_fix(const LatLng(35.0005, 135.0), speed: 1.4, heading: 0));
    await settle(tester);
    expect(find.byKey(recenter), findsNothing);
    expect(camera().center.latitude, closeTo(35.0005, 0.0001));
    expect(map, findsOneWidget);
    unawaited(stream.close());
  });

  testWidgets('arriving shows the arrival card', (tester) async {
    final stream = await open(tester, client: _FakeClient(() async => route));
    stream.add(_fix(const LatLng(35.00195, 135.0)));
    await settle(tester);
    expect(find.byKey(const ValueKey('navigation-arrived')), findsOneWidget);
    unawaited(stream.close());
  });

  testWidgets('walking off the route plans a new one', (tester) async {
    final client = _FakeClient(() async => route);
    final stream = await open(tester, client: client);
    expect(client.calls, 1);
    stream.add(_fix(const LatLng(35.0005, 135.003))); // about 270 m east
    await settle(tester);
    expect(client.calls, 2);
    unawaited(stream.close());
  });

  testWidgets('no network: a near stop gets a straight offline route', (
    tester,
  ) async {
    final client = _FakeClient(
      () async => throw const ValhallaRouteException('x', unreachable: true),
    );
    final stream = await open(tester, client: client);
    expect(find.text('离线路线（来自缓存）'), findsOneWidget);
    unawaited(stream.close());
  });

  testWidgets('a refused route shows a retry', (tester) async {
    final client = _FakeClient(
      () async => throw const ValhallaRouteException('找不到可步行的路线'),
    );
    final stream = await open(tester, client: client);
    expect(find.byKey(const ValueKey('navigation-failure')), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    unawaited(stream.close());
  });

  testWidgets('a refused location shows the reason', (tester) async {
    final stream = await open(
      tester,
      client: _FakeClient(() async => route),
      locator: () async =>
          throw const NavigationLocateException(NavigationLocateFailure.denied),
    );
    expect(find.byKey(const ValueKey('navigation-failure')), findsOneWidget);
    unawaited(stream.close());
  });

  testWidgets('a group is walked stop by stop', (tester) async {
    final second = samplePilgrimagePlan.points[1].copyWith(
      position: const LatLng(35.004, 135.0),
    );
    final arrivals = <String>[];
    final client = _FakeClient(() async => route);
    final stream = StreamController<Position>();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: InAppNavigationScreen(
          point: point,
          stops: [point, second],
          settings: const AppSettings(),
          locator: () async => start,
          client: client,
          cache: RouteLegCache(storeOverride: _EmptyStore()),
          follower: MapLocationFollower(streamFactory: (_) => stream.stream),
          onArrive: (p) => arrivals.add(p.id),
          rerouteInterval: Duration.zero,
        ),
      ),
    );
    await settle(tester);
    expect(find.text('第 1/2 站'), findsOneWidget);
    stream.add(_fix(const LatLng(35.00195, 135.0)));
    await settle(tester);
    expect(arrivals, [point.id]);
    await tester.tap(find.byKey(const ValueKey('navigation-next-stop')));
    await settle(tester);
    expect(client.calls, 2);
    expect(find.text('第 2/2 站'), findsOneWidget);
    expect(find.text('导航到 ${second.name}'), findsOneWidget);
    unawaited(stream.close());
  });
}
