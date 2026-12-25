import 'dart:convert';

import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/favorites/favorites_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

FavoriteWork _work(String key, DateTime at) =>
    FavoriteWork(key: key, title: key, addedAt: at);

FavoritePoint _point(String id, DateTime at) => FavoritePoint(
  pointId: id,
  name: id,
  workTitle: 'W',
  position: const LatLng(35, 135),
  addedAt: at,
);

void main() {
  test('toggling adds then removes, and survives a reload', () async {
    final disk = MemoryJsonStore();
    final store = FavoritesStore(store: disk);
    expect(await store.toggleWork(_work('bgm:1', DateTime(2026))), isTrue);
    expect(await store.togglePoint(_point('p1', DateTime(2026))), isTrue);
    expect(store.hasWork('bgm:1'), isTrue);

    final reloaded = FavoritesStore(store: disk);
    await reloaded.ensureLoaded();
    expect(reloaded.hasWork('bgm:1'), isTrue);
    expect(reloaded.hasPoint('p1'), isTrue);

    expect(await reloaded.toggleWork(_work('bgm:1', DateTime(2026))), isFalse);
    expect(reloaded.count, 1);
  });

  test('a damaged file starts empty instead of failing', () async {
    final store = FavoritesStore(store: MemoryJsonStore('{oops'));
    await store.ensureLoaded();
    expect(store.count, 0);
    expect(store.isLoaded, isTrue);
  });

  test('merge keeps both sides and the earlier date', () async {
    final store = FavoritesStore(store: MemoryJsonStore());
    await store.toggleWork(_work('bgm:1', DateTime(2026, 5)));
    await store.merge(
      jsonDecode(
            jsonEncode({
              'works': [
                _work('bgm:1', DateTime(2026, 1)).toJson(),
                _work('bgm:2', DateTime(2026, 2)).toJson(),
              ],
              'points': [_point('p', DateTime(2026, 3)).toJson()],
            }),
          )
          as Map<String, Object?>,
    );
    expect(store.works.map((w) => w.key), ['bgm:2', 'bgm:1']);
    expect(store.works.last.addedAt, DateTime(2026, 1));
    expect(store.points.single.pointId, 'p');
  });

  test('work keys prefer the Bangumi id', () {
    expect(FavoriteWork.keyFor(bangumiId: 7, workId: 'x'), 'bgm:7');
    expect(FavoriteWork.keyFor(workId: 'x'), 'work:x');
  });
}
