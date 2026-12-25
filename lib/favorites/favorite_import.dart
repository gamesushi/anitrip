import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/bangumi_config.dart';
import 'favorites_store.dart';

enum FavoriteSource { bangumi, anilist }

/// Which of the user's lists to read.
enum FavoriteList { wish, watching, done }

class FavoriteImportException implements Exception {
  const FavoriteImportException(this.kind);

  /// `notFound` (no such user, or the list is private), `network`, `format`.
  final String kind;

  @override
  String toString() => 'FavoriteImportException($kind)';
}

/// Reads a user's public anime list from Bangumi or AniList and turns it
/// into favourite works. Nothing is sent but the user name; no sign-in.
class FavoriteImporter {
  FavoriteImporter({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _timeout = Duration(seconds: 20);

  /// Bangumi caps a page at 50 entries.
  static const _bangumiPage = 50;

  /// More than this is almost never a pilgrimage list; stop there.
  static const maxItems = 500;

  Future<List<FavoriteWork>> fetch({
    required FavoriteSource source,
    required String userName,
    required Set<FavoriteList> lists,
  }) {
    final name = userName.trim();
    if (name.isEmpty || lists.isEmpty) return Future.value(const []);
    return switch (source) {
      FavoriteSource.bangumi => _bangumi(name, lists),
      FavoriteSource.anilist => _anilist(name, lists),
    };
  }

  Future<List<FavoriteWork>> _bangumi(
    String user,
    Set<FavoriteList> lists,
  ) async {
    // Bangumi collection types: 1 wish, 2 done, 3 watching.
    const types = {
      FavoriteList.wish: 1,
      FavoriteList.done: 2,
      FavoriteList.watching: 3,
    };
    final result = <FavoriteWork>[];
    for (final list in lists) {
      for (var offset = 0; result.length < maxItems; offset += _bangumiPage) {
        final uri =
            Uri.parse(
              '${BangumiConfig.apiBaseUrl}/v0/users/'
              '${Uri.encodeComponent(user)}/collections',
            ).replace(
              queryParameters: {
                'subject_type': '2',
                'type': '${types[list]}',
                'limit': '$_bangumiPage',
                'offset': '$offset',
              },
            );
        final json = await _get(uri, {
          if (!kIsWeb) 'User-Agent': BangumiConfig.userAgent,
        });
        final data = (json is Map ? json['data'] : null) as List?;
        if (data == null) throw const FavoriteImportException('format');
        for (final entry in data) {
          if (entry is! Map) continue;
          final subject = entry['subject'];
          final id =
              entry['subject_id'] ?? (subject is Map ? subject['id'] : null);
          if (id is! int || subject is! Map) continue;
          final cn = '${subject['name_cn'] ?? ''}'.trim();
          final images = subject['images'];
          result.add(
            FavoriteWork(
              key: FavoriteWork.keyFor(bangumiId: id),
              title: cn.isNotEmpty ? cn : '${subject['name'] ?? id}',
              bangumiId: id,
              imageUrl: images is Map
                  ? (images['common'] ?? images['medium']) as String?
                  : null,
              addedAt:
                  DateTime.tryParse('${entry['updated_at']}') ?? DateTime.now(),
            ),
          );
        }
        final total = json is Map ? json['total'] : null;
        if (data.length < _bangumiPage ||
            (total is int && offset + _bangumiPage >= total)) {
          break;
        }
      }
    }
    return result.take(maxItems).toList(growable: false);
  }

  Future<List<FavoriteWork>> _anilist(
    String user,
    Set<FavoriteList> lists,
  ) async {
    const statuses = {
      FavoriteList.wish: 'PLANNING',
      FavoriteList.watching: 'CURRENT',
      FavoriteList.done: 'COMPLETED',
    };
    const query = r'''
query ($user: String, $status: [MediaListStatus]) {
  MediaListCollection(userName: $user, type: ANIME, status_in: $status) {
    lists { entries { updatedAt media { id title { native romaji } coverImage { large } } } }
  }
}''';
    final body = jsonEncode({
      'query': query,
      'variables': {
        'user': user,
        'status': [for (final l in lists) statuses[l]],
      },
    });
    final Object? json;
    try {
      final response = await _client
          .post(
            Uri.parse('https://graphql.anilist.co'),
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: body,
          )
          .timeout(_timeout);
      if (response.statusCode == 404) {
        throw const FavoriteImportException('notFound');
      }
      json = jsonDecode(utf8.decode(response.bodyBytes));
      final errors = json is Map ? json['errors'] : null;
      final notFound =
          errors is List && errors.any((e) => e is Map && e['status'] == 404);
      if (notFound) throw const FavoriteImportException('notFound');
      if (response.statusCode >= 400) {
        throw const FavoriteImportException('network');
      }
    } on FavoriteImportException {
      rethrow;
    } on FormatException {
      throw const FavoriteImportException('format');
    } catch (_) {
      throw const FavoriteImportException('network');
    }
    final collection = json is Map
        ? ((json['data'] as Map?)?['MediaListCollection'] as Map?)
        : null;
    final groups = collection?['lists'];
    if (groups is! List) throw const FavoriteImportException('format');
    final seen = <int>{};
    final result = <FavoriteWork>[];
    for (final group in groups) {
      for (final entry
          in (group is Map ? group['entries'] : null) as List? ?? const []) {
        if (entry is! Map) continue;
        final media = entry['media'];
        if (media is! Map || media['id'] is! int) continue;
        final id = media['id'] as int;
        if (!seen.add(id)) continue;
        final title = media['title'] as Map? ?? const {};
        final updated = entry['updatedAt'];
        result.add(
          FavoriteWork(
            key: 'anilist:$id',
            title: '${title['native'] ?? title['romaji'] ?? id}',
            imageUrl: (media['coverImage'] as Map?)?['large'] as String?,
            addedAt: updated is int && updated > 0
                ? DateTime.fromMillisecondsSinceEpoch(updated * 1000)
                : DateTime.now(),
          ),
        );
        if (result.length >= maxItems) return result;
      }
    }
    return result;
  }

  Future<Object?> _get(Uri uri, Map<String, String> headers) async {
    http.Response response;
    try {
      response = await _client
          .get(uri, headers: {'Accept': 'application/json', ...headers})
          .timeout(_timeout);
    } catch (_) {
      throw const FavoriteImportException('network');
    }
    if (response.statusCode == 404 || response.statusCode == 403) {
      throw const FavoriteImportException('notFound');
    }
    if (response.statusCode >= 400) {
      throw const FavoriteImportException('network');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FavoriteImportException('format');
    }
  }
}

/// Adds [works] to [store]; returns how many were new.
Future<int> addImportedFavorites(
  FavoritesStore store,
  List<FavoriteWork> works,
) async {
  await store.ensureLoaded();
  final fresh = [
    for (final w in works)
      if (!store.hasWork(w.key)) w,
  ];
  if (fresh.isEmpty) return 0;
  await store.merge({
    'works': [for (final w in fresh) w.toJson()],
  });
  return fresh.length;
}
