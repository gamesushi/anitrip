import 'dart:convert';

import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/favorites/favorite_import.dart';
import 'package:anitrip/favorites/favorites_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object value, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(value)), status);

void main() {
  test('Bangumi lists are paged and turned into favourite works', () async {
    final asked = <Uri>[];
    final client = MockClient((request) async {
      asked.add(request.url);
      final offset = int.parse(request.url.queryParameters['offset']!);
      final type = request.url.queryParameters['type'];
      if (type == '1') {
        final count = offset == 0 ? 50 : 3;
        return _json({
          'total': 53,
          'data': [
            for (var i = 0; i < count; i++)
              {
                'subject_id': 1000 + offset + i,
                'updated_at': '2026-01-01T00:00:00+08:00',
                'subject': {
                  'id': 1000 + offset + i,
                  'name': 'jp$i',
                  'name_cn': i == 0 ? '' : '中文$i',
                  'images': {'common': 'https://img/$i.jpg'},
                },
              },
          ],
        });
      }
      return _json({'total': 0, 'data': []});
    });
    final works = await FavoriteImporter(client: client).fetch(
      source: FavoriteSource.bangumi,
      userName: 'kumiko',
      lists: {FavoriteList.wish, FavoriteList.done},
    );
    expect(works, hasLength(53));
    expect(works.first.key, 'bgm:1000');
    expect(works.first.title, 'jp0', reason: 'falls back to the original name');
    expect(works[1].title, '中文1');
    expect(asked.first.path, '/v0/users/kumiko/collections');
    expect(asked.where((u) => u.queryParameters['type'] == '1'), hasLength(2));
  });

  test('a missing user is reported as notFound', () async {
    final client = MockClient((_) async => _json({'title': 'Not Found'}, 404));
    expect(
      () => FavoriteImporter(client: client).fetch(
        source: FavoriteSource.bangumi,
        userName: 'nobody',
        lists: {FavoriteList.wish},
      ),
      throwsA(
        isA<FavoriteImportException>().having(
          (e) => e.kind,
          'kind',
          'notFound',
        ),
      ),
    );
  });

  test('AniList entries are deduplicated across lists', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map;
      expect((body['variables'] as Map)['status'], contains('COMPLETED'));
      final entry = {
        'updatedAt': 1767225600,
        'media': {
          'id': 7,
          'title': {'native': '響け！ユーフォニアム', 'romaji': 'Hibike'},
          'coverImage': {'large': 'https://a/7.jpg'},
        },
      };
      return _json({
        'data': {
          'MediaListCollection': {
            'lists': [
              {
                'entries': [entry],
              },
              {
                'entries': [entry],
              },
            ],
          },
        },
      });
    });
    final works = await FavoriteImporter(client: client).fetch(
      source: FavoriteSource.anilist,
      userName: 'kumiko',
      lists: {FavoriteList.done},
    );
    expect(works.single.key, 'anilist:7');
    expect(works.single.title, '響け！ユーフォニアム');
  });

  test('only new works are added', () async {
    final store = FavoritesStore(store: MemoryJsonStore());
    final a = FavoriteWork(key: 'bgm:1', title: 'A', addedAt: DateTime(2026));
    final b = FavoriteWork(key: 'bgm:2', title: 'B', addedAt: DateTime(2026));
    expect(await addImportedFavorites(store, [a]), 1);
    expect(await addImportedFavorites(store, [a, b]), 1);
    expect(store.works, hasLength(2));
  });
}
