import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

const _appName = 'app.anitrip.anitrip';

String _c(double v) => v.toStringAsFixed(6);

/// NAVER 地图 App 的步行导航。App 没装时用 [naverWebUri]。
Uri naverAppUri(LatLng to, String name) => Uri(
  scheme: 'nmap',
  host: 'route',
  path: '/walk',
  queryParameters: {
    'dlat': _c(to.latitude),
    'dlng': _c(to.longitude),
    'dname': name,
    'appname': _appName,
  },
);

/// NAVER 地图网页版：定位到这个坐标。
Uri naverWebUri(LatLng to, String name) => Uri.https(
  'map.naver.com',
  '/p/search/${Uri.encodeComponent(name)}',
  {'c': '${_c(to.longitude)},${_c(to.latitude)},17,0,0,0,dh'},
);

/// Kakao 地图：到这个地点的路线（官方 link 格式，App 和网页都能接）。
Uri kakaoUri(LatLng to, String name) => Uri.parse(
  'https://map.kakao.com/link/to/'
  '${Uri.encodeComponent(name)},${_c(to.latitude)},${_c(to.longitude)}',
);

Uri googleWalkUri(LatLng to) => Uri.https('www.google.com', '/maps/dir/', {
  'api': '1',
  'destination': '${_c(to.latitude)},${_c(to.longitude)}',
  'travelmode': 'walking',
});

/// 多个地点一条路线（Google Maps 支持途经点）。
Uri googleRouteUri(List<LatLng> stops) {
  assert(stops.length >= 2);
  String p(LatLng l) => '${_c(l.latitude)},${_c(l.longitude)}';
  final via = stops.sublist(1, stops.length - 1);
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'travelmode': 'walking',
    'origin': p(stops.first),
    'destination': p(stops.last),
    if (via.isNotEmpty) 'waypoints': via.map(p).join('|'),
  });
}

/// 从 [start]（没有就从第一个）出发，每次走向最近的下一个点。
/// 只按直线距离排顺序，不代表真实交通时间。
List<T> orderByNearest<T>(
  List<T> items,
  LatLng Function(T item) positionOf, {
  LatLng? start,
}) {
  if (items.length < 2) return List.of(items);
  const distance = Distance();
  final remaining = List.of(items);
  final ordered = <T>[];
  var current = start;
  if (current == null) {
    final first = remaining.removeAt(0);
    ordered.add(first);
    current = positionOf(first);
  }
  while (remaining.isNotEmpty) {
    var bestIndex = 0;
    var best = double.infinity;
    for (var i = 0; i < remaining.length; i++) {
      final d = distance(current!, positionOf(remaining[i]));
      if (d < best) {
        best = d;
        bestIndex = i;
      }
    }
    final next = remaining.removeAt(bestIndex);
    ordered.add(next);
    current = positionOf(next);
  }
  return ordered;
}

Future<bool> openNaver(LatLng to, String name) async {
  final app = naverAppUri(to, name);
  try {
    if (await launchUrl(app, mode: LaunchMode.externalApplication)) return true;
  } catch (_) {
    // 没装 NAVER 地图：改开网页版。
  }
  return launchUrl(naverWebUri(to, name), mode: LaunchMode.externalApplication);
}

Future<bool> openKakao(LatLng to, String name) =>
    launchUrl(kakaoUri(to, name), mode: LaunchMode.externalApplication);

Future<bool> openGoogleWalk(LatLng to) =>
    launchUrl(googleWalkUri(to), mode: LaunchMode.externalApplication);

Future<bool> openGoogleRoute(List<LatLng> stops) => stops.length < 2
    ? Future.value(false)
    : launchUrl(googleRouteUri(stops), mode: LaunchMode.externalApplication);
