import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart' show Locale;
import 'package:http/http.dart' as http;

import '../account/supabase_api.dart' show BackendConfig;
import 'drama.dart';

class TmdbConfig {
  const TmdbConfig._();

  static const apiBaseUrl = 'https://api.themoviedb.org/3';
  static const imageBaseUrl = 'https://image.tmdb.org/t/p';

  /// 构建时用 --dart-define=TMDB_TOKEN=（API 读取访问令牌）注入。不要写进源码。
  static const token = String.fromEnvironment('TMDB_TOKEN');
}

/// 海报、剧照和头像的完整地址。[size] 例如 w185、w500。
String? tmdbImageUrl(String? path, {String size = 'w500'}) =>
    path == null || path.isEmpty
    ? null
    : '${TmdbConfig.imageBaseUrl}/$size$path';

/// TMDB 接口要的语言代码。
String tmdbLanguageFor(Locale locale) {
  if (locale.languageCode == 'zh') {
    return locale.scriptCode == 'Hant' ? 'zh-TW' : 'zh-CN';
  }
  return switch (locale.languageCode) {
    'ko' => 'ko-KR',
    'ja' => 'ja-JP',
    _ => 'en-US',
  };
}

class TmdbNotConfiguredException implements Exception {
  const TmdbNotConfiguredException();
  @override
  String toString() => 'TMDB token is not configured';
}

class TmdbException implements Exception {
  const TmdbException(this.message);
  final String message;
  @override
  String toString() => 'TMDB: $message';
}

/// TMDB 电视剧接口。只取韩国剧。
class TmdbClient {
  /// 有 [token] 就直接问 TMDB（只用于自己开发测试）；没有的话，
  /// 走 Supabase 的 `tmdb` 函数（正式做法，令牌只在服务器上）。
  TmdbClient({
    http.Client? httpClient,
    String? token,
    BackendConfig? backend,
    DateTime Function()? now,
  }) : _http = httpClient ?? http.Client(),
       _token = token ?? TmdbConfig.token,
       _backend = backend ?? BackendConfig.fromEnvironment(),
       _now = now ?? DateTime.now;

  final http.Client _http;
  final String _token;
  final BackendConfig _backend;
  final DateTime Function() _now;

  static const _timeout = Duration(seconds: 12);

  bool get isConfigured => _token.isNotEmpty || _backend.isConfigured;

  /// 搜索韩剧。韩文、英文、中文标题都能搜到（TMDB 会匹配各语言的译名）。
  /// [language] 是界面语言，如 zh-CN、ko-KR、en-US。
  Future<List<Drama>> search(String query, {String language = 'zh-CN'}) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    final json = await _get('/search/tv', {
      'query': text,
      'language': language,
      'include_adult': 'false',
    });
    final results = (json['results'] as List?) ?? const [];
    return [
      for (final item in results)
        if (item is Map<String, dynamic> && _isKorean(item)) _fromSummary(item),
    ];
  }

  /// 作品详情：三种语言名称、简介、演员。
  Future<Drama> detail(int tmdbId, {String language = 'zh-CN'}) async {
    final json = await _get('/tv/$tmdbId', {
      'language': language,
      'append_to_response': 'credits,translations,images',
      // 剧照大多没有语言标记（null），不加这一项会被语言过滤掉。
      'include_image_language': 'null,ko,en,zh',
    });
    return _fromDetail(json);
  }

  /// 某一季每一集的截图：集数 → 图片路径。没有截图的集不在里面。
  Future<Map<int, String>> episodeStills(
    int tmdbId, {
    int season = 1,
    String language = 'zh-CN',
  }) async {
    final json = await _get('/tv/$tmdbId/season/$season', {
      'language': language,
    });
    final episodes = (json['episodes'] as List?) ?? const [];
    return {
      for (final e in episodes)
        if (e is Map &&
            e['episode_number'] is int &&
            e['still_path'] is String &&
            (e['still_path'] as String).isNotEmpty)
          e['episode_number'] as int: e['still_path'] as String,
    };
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> query,
  ) async {
    if (!isConfigured) throw const TmdbNotConfiguredException();
    final Uri uri;
    final Map<String, String> headers;
    if (_token.isNotEmpty) {
      uri = Uri.parse(
        '${TmdbConfig.apiBaseUrl}$path',
      ).replace(queryParameters: query);
      headers = {
        'Authorization': 'Bearer $_token',
        'Accept': 'application/json',
      };
    } else {
      uri = Uri.parse(
        '${_backend.url}/functions/v1/tmdb',
      ).replace(queryParameters: {'path': path, ...query});
      headers = {
        'apikey': _backend.anonKey,
        'Authorization': 'Bearer ${_backend.anonKey}',
        'Accept': 'application/json',
      };
    }
    final http.Response response;
    try {
      response = await _http.get(uri, headers: headers).timeout(_timeout);
    } on TimeoutException {
      throw const TmdbException('request timed out');
    }
    if (response.statusCode != 200) {
      throw TmdbException('HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const TmdbException('unexpected response');
    }
    return decoded;
  }

  static bool _isKorean(Map<String, dynamic> item) {
    final countries = (item['origin_country'] as List?) ?? const [];
    return item['original_language'] == 'ko' || countries.contains('KR');
  }

  Drama _fromSummary(Map<String, dynamic> j) => Drama(
    tmdbId: j['id'] as int,
    name: (j['name'] as String?) ?? '',
    originalName: (j['original_name'] as String?) ?? '',
    overview: (j['overview'] as String?) ?? '',
    posterPath: j['poster_path'] as String?,
    backdropPath: j['backdrop_path'] as String?,
    firstAirDate: _date(j['first_air_date']),
    updatedAt: _now(),
  );

  Drama _fromDetail(Map<String, dynamic> j) {
    final translations =
        ((j['translations'] as Map?)?['translations'] as List?) ?? const [];
    String nameIn(String lang) {
      for (final t in translations) {
        if (t is Map && t['iso_639_1'] == lang) {
          final data = t['data'];
          final name = data is Map ? data['name'] as String? : null;
          if (name != null && name.isNotEmpty) return name;
        }
      }
      return '';
    }

    final original = (j['original_name'] as String?) ?? '';
    final castJson = ((j['credits'] as Map?)?['cast'] as List?) ?? const [];
    final backdrops =
        ((j['images'] as Map?)?['backdrops'] as List?) ?? const [];
    return Drama(
      tmdbId: j['id'] as int,
      name: (j['name'] as String?) ?? original,
      originalName: original,
      nameZh: nameIn('zh'),
      // 韩剧的原名就是韩文名。
      nameKo: original.isNotEmpty ? original : nameIn('ko'),
      nameEn: nameIn('en'),
      overview: (j['overview'] as String?) ?? '',
      posterPath: j['poster_path'] as String?,
      backdropPath: j['backdrop_path'] as String?,
      firstAirDate: _date(j['first_air_date']),
      cast: [
        for (final c in castJson.take(12))
          if (c is Map)
            CastMember(
              name: (c['name'] as String?) ?? '',
              character: (c['character'] as String?) ?? '',
              photoPath: c['profile_path'] as String?,
            ),
      ],
      stills: [
        for (final b in backdrops.take(20))
          if (b is Map && b['file_path'] is String) b['file_path'] as String,
      ],
      updatedAt: _now(),
    );
  }

  static DateTime? _date(Object? value) =>
      value is String && value.isNotEmpty ? DateTime.tryParse(value) : null;
}
