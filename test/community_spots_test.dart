import 'dart:convert';

import 'package:anitrip/account/supabase_api.dart';
import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/map/map_layer_prefs.dart';
import 'package:anitrip/submissions/community_spots.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _config = BackendConfig(url: 'https://demo.supabase.co', anonKey: 'anon');

void main() {
  test('accepted spots are read with the public key and kept', () async {
    var calls = 0;
    var offline = false;
    final client = MockClient((request) async {
      calls++;
      if (offline) throw Exception('no network');
      expect(request.url.path, '/rest/v1/public_spots');
      expect(request.headers['Authorization'], 'Bearer anon');
      return http.Response.bytes(
        utf8.encode(
          jsonEncode([
            {
              'id': 'a1',
              'name': '大吉山展望台',
              'work_title': '吹响吧！上低音号',
              'bangumi_id': 115908,
              'lat': 34.8925,
              'lng': 135.8167,
              'episode': '第 8 话',
            },
            {'id': 'bad', 'name': 'x', 'lat': 200, 'lng': 0},
          ]),
        ),
        200,
      );
    });
    final disk = MemoryJsonStore();
    final store = CommunitySpotStore(
      api: SupabaseApi(_config, client: client),
      store: disk,
    );
    await store.refresh();
    expect(store.spots.single.name, '大吉山展望台');
    expect(store.spots.single.toPoint().work.bangumiId, 115908);

    await store.refresh(); // fresh copy: no second request
    expect(calls, 1);

    offline = true;
    await store.refresh(force: true);
    expect(store.spots, hasLength(1), reason: 'the old copy stays offline');

    final again = CommunitySpotStore(
      api: SupabaseApi(_config, client: client),
      store: MemoryJsonStore(disk.value),
    );
    await again.ensureLoaded();
    expect(again.spots.single.id, 'a1');
  });

  test('unconfigured: nothing is asked', () async {
    final store = CommunitySpotStore(
      api: SupabaseApi(const BackendConfig(url: '', anonKey: '')),
      store: MemoryJsonStore(),
    );
    await store.refresh(force: true);
    expect(store.spots, isEmpty);
  });

  test('the community layer switch is remembered', () async {
    final disk = _Store();
    await saveMapLayerPrefs(const MapLayerPrefs(communitySpots: false), disk);
    expect((await loadMapLayerPrefs(disk)).communitySpots, isFalse);
    expect(const MapLayerPrefs().communitySpots, isTrue);
  });
}

class _Store implements MapLayerPrefsStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String contents) async => value = contents;
}
