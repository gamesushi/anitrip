import 'dart:convert';

import 'package:anitrip/account/account_controller.dart';
import 'package:anitrip/account/session_store.dart';
import 'package:anitrip/account/supabase_api.dart';
import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/favorites/favorites_store.dart';
import 'package:anitrip/submissions/submission_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

const _config = BackendConfig(url: 'https://demo.supabase.co', anonKey: 'anon');

/// Secure storage that is unavailable (locked Keychain, insecure web
/// context, ...): reads find nothing, writes fail.
class _FailingSessionStore implements SessionStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String contents) async =>
      throw StateError('secure storage unavailable');
  @override
  Future<void> delete() async {}
}

/// A tiny fake of the Supabase endpoints the app calls.
class _FakeServer {
  final requests = <http.Request>[];
  Map<String, Object?>? favorites;
  final submissions = <Map<String, Object?>>[];
  bool offline = false;
  bool expired = false;

  late final client = MockClient((request) async {
    requests.add(request);
    if (offline) throw Exception('no network');
    final path = request.url.path;
    final auth = request.headers['Authorization'];
    Map<String, Object?> body() =>
        request.body.isEmpty ? {} : Map.from(jsonDecode(request.body) as Map);
    http.Response json(Object value, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(value)), status);
    final session = {
      'access_token': 'token-1',
      'refresh_token': 'refresh-1',
      'expires_in': expired ? 0 : 3600,
      'user': {
        'id': 'u1',
        'email': 'a@b.co',
        'user_metadata': {'nickname': 'Kumiko'},
      },
    };
    switch (path) {
      case '/auth/v1/otp':
        return json({});
      case '/auth/v1/verify':
        return body()['token'] == '123456'
            ? json(session)
            : json({'msg': 'Token has expired or is invalid'}, 403);
      case '/auth/v1/token':
        expired = false;
        return json({
          ...session,
          'access_token': 'token-2',
          'expires_in': 3600,
        });
      case '/rest/v1/favorites':
        if (auth == 'Bearer anon') return json({'message': 'no'}, 401);
        if (request.method == 'GET') {
          return json(
            favorites == null
                ? []
                : [
                    {'data': favorites},
                  ],
          );
        }
        favorites = Map.from(body()['data'] as Map);
        return http.Response('', 201);
      case '/rest/v1/submissions':
        if (request.method == 'GET') {
          return json([
            for (final s in submissions) {'id': s['id'], 'status': 'approved'},
          ]);
        }
        final row = {...body(), 'id': 'srv-${submissions.length + 1}'};
        submissions.add(row);
        return json([row], 201);
      case '/auth/v1/logout':
        return http.Response('', 204);
    }
    if (path.startsWith('/storage/v1/object/submission-photos/')) {
      return json({'Key': path});
    }
    return json({'message': 'not found $path'}, 404);
  });
}

void main() {
  test('unconfigured: nothing is sent', () async {
    final api = SupabaseApi(const BackendConfig(url: '', anonKey: ''));
    expect(api.config.isConfigured, isFalse);
    expect(() => api.sendEmailCode('a@b.co'), throwsA(isA<BackendException>()));
  });

  test('sign in with a code, sync favorites, keep the session', () async {
    final server = _FakeServer()
      ..favorites = {
        'works': [
          {'key': 'bgm:9', 'title': 'Remote', 'addedAt': '2026-01-01'},
        ],
      };
    final favorites = FavoritesStore(store: MemoryJsonStore());
    await favorites.toggleWork(
      FavoriteWork(key: 'bgm:1', title: 'Local', addedAt: DateTime(2026, 6)),
    );
    final secure = MemorySessionStore();
    final legacy = MemoryJsonStore();
    final marker = MemoryJsonStore('1');
    final account = AccountController(
      api: SupabaseApi(_config, client: server.client),
      sessionStore: secure,
      legacyStore: legacy,
      installMarkerStore: marker,
      favorites: favorites,
    );

    await account.sendCode('a@b.co');
    await expectLater(
      account.verifyCode('a@b.co', '000000'),
      throwsA(isA<BackendException>()),
    );
    expect(account.isSignedIn, isFalse);

    await account.verifyCode('a@b.co', '123456');
    expect(account.isSignedIn, isTrue);
    expect(account.nickname, 'Kumiko');
    // The session is in secure storage, not in the plain JSON file.
    expect(secure.value, contains('refresh-1'));
    expect(legacy.value, isNull);
    expect(favorites.hasWork('bgm:9'), isTrue);
    final uploaded = server.favorites!['works'] as List;
    expect(
      uploaded.map((w) => (w as Map)['key']),
      containsAll(['bgm:1', 'bgm:9']),
    );

    final again = AccountController(
      api: SupabaseApi(_config, client: server.client),
      sessionStore: secure,
      legacyStore: legacy,
      installMarkerStore: marker,
      favorites: favorites,
    );
    await again.ensureLoaded();
    expect(again.isSignedIn, isTrue);

    await again.signOut();
    expect(again.isSignedIn, isFalse);
    expect(secure.value, isNull);
    expect(legacy.value, isNull);
  });

  test('an expiring token is refreshed before use', () async {
    final server = _FakeServer()..expired = true;
    final account = AccountController(
      api: SupabaseApi(_config, client: server.client),
      sessionStore: MemorySessionStore(),
      legacyStore: MemoryJsonStore(),
      installMarkerStore: MemoryJsonStore('1'),
      favorites: FavoritesStore(store: MemoryJsonStore()),
    );
    await account.verifyCode('a@b.co', '123456');
    final tokens = await account.validTokens();
    expect(tokens.accessToken, 'token-2');
  });

  test('submissions queue offline and send once signed in', () async {
    final server = _FakeServer();
    final account = AccountController(
      api: SupabaseApi(_config, client: server.client),
      sessionStore: MemorySessionStore(),
      legacyStore: MemoryJsonStore(),
      installMarkerStore: MemoryJsonStore('1'),
      favorites: FavoritesStore(store: MemoryJsonStore()),
    );
    final store = SubmissionStore(
      store: MemoryJsonStore(),
      account: account,
      readPhoto: (_) async => Uint8List.fromList([1, 2, 3]),
    );
    await store.add(
      Submission(
        id: 'local-1',
        name: '大吉山展望台',
        workTitle: '吹响吧！上低音号',
        bangumiId: 115908,
        position: const LatLng(34.8925, 135.8167),
        photoPath: 'photo.jpg',
        createdAt: DateTime(2026),
      ),
    );
    expect(await store.sendQueued(), 0, reason: 'not signed in');
    expect(store.pending, 1);

    await account.verifyCode('a@b.co', '123456');
    server.offline = true;
    expect(await store.sendQueued(), 0);
    expect(store.items.single.status, SubmissionStatus.queued);
    expect(store.items.single.error, isNotNull);

    server.offline = false;
    expect(await store.sendQueued(), 1);
    expect(store.items.single.status, SubmissionStatus.sent);
    expect(server.submissions.single['user_id'], 'u1');
    expect(server.submissions.single['photo_path'], 'u1/local-1.jpg');
    expect(server.submissions.single['bangumi_id'], 115908);

    await store.refreshStatuses();
    expect(store.items.single.status, SubmissionStatus.approved);
  });

  test('a session in the old JSON file moves to secure storage', () async {
    final server = _FakeServer();
    final legacy = MemoryJsonStore(
      jsonEncode({
        'accessToken': 'old-access',
        'refreshToken': 'old-refresh',
        'expiresAt': DateTime(2100).toIso8601String(),
        'userId': 'u1',
        'email': 'a@b.co',
        'nickname': 'Kumiko',
      }),
    );
    final secure = MemorySessionStore();
    final account = AccountController(
      api: SupabaseApi(_config, client: server.client),
      sessionStore: secure,
      legacyStore: legacy,
      // No install marker yet: this is the first launch of the version
      // that introduced secure storage, upgrading in place.
      installMarkerStore: MemoryJsonStore(),
      favorites: FavoritesStore(store: MemoryJsonStore()),
    );

    await account.ensureLoaded();
    expect(account.isSignedIn, isTrue);
    expect(account.email, 'a@b.co');
    expect(secure.value, contains('old-refresh'));
    expect(legacy.value, isNull, reason: 'plain copy deleted after migration');

    await account.signOut();
    expect(account.isSignedIn, isFalse);
    expect(secure.value, isNull);
  });

  test('a Keychain leftover from a previous install is dropped', () async {
    final server = _FakeServer();
    // iOS keeps Keychain items after the app is deleted; the install
    // marker file does not survive, so its absence means fresh install.
    final secure = MemorySessionStore(
      jsonEncode({
        'accessToken': 'old-access',
        'refreshToken': 'old-refresh',
        'expiresAt': DateTime(2100).toIso8601String(),
        'userId': 'u1',
        'email': 'a@b.co',
        'nickname': null,
      }),
    );
    final marker = MemoryJsonStore();
    final account = AccountController(
      api: SupabaseApi(_config, client: server.client),
      sessionStore: secure,
      legacyStore: MemoryJsonStore(),
      installMarkerStore: marker,
      favorites: FavoritesStore(store: MemoryJsonStore()),
    );

    await account.ensureLoaded();
    expect(account.isSignedIn, isFalse);
    expect(secure.value, isNull);
    expect(marker.value, isNotNull);
  });

  test('secure storage failure never falls back to the plain file', () async {
    final server = _FakeServer();
    final legacy = MemoryJsonStore();
    final account = AccountController(
      api: SupabaseApi(_config, client: server.client),
      sessionStore: _FailingSessionStore(),
      legacyStore: legacy,
      installMarkerStore: MemoryJsonStore('1'),
      favorites: FavoritesStore(store: MemoryJsonStore()),
    );

    await account.verifyCode('a@b.co', '123456');
    expect(account.isSignedIn, isTrue, reason: 'session kept in memory');
    expect(
      legacy.value,
      isNull,
      reason: 'tokens are not written in plain text',
    );
  });
}
