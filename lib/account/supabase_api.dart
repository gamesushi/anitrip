import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Where the account service lives. Set at build time:
/// `--dart-define=ANITRIP_SUPABASE_URL=https://xxx.supabase.co`
/// `--dart-define=ANITRIP_SUPABASE_ANON_KEY=...` (the public anon key; data
/// is protected by row-level security, see docs/BACKEND_SETUP.md).
@immutable
class BackendConfig {
  const BackendConfig({required this.url, required this.anonKey});

  factory BackendConfig.fromEnvironment() => BackendConfig(
    url: const String.fromEnvironment(
      'ANITRIP_SUPABASE_URL',
    ).replaceFirst(RegExp(r'/+$'), ''),
    anonKey: const String.fromEnvironment('ANITRIP_SUPABASE_ANON_KEY'),
  );

  final String url;
  final String anonKey;

  bool get isConfigured => url.startsWith('https://') && anonKey.isNotEmpty;
}

class BackendException implements Exception {
  const BackendException(this.message, {this.status, this.offline = false});
  final String message;
  final int? status;

  /// No answer (no network, timeout), as opposed to a refusal.
  final bool offline;

  bool get unauthorized => status == 401 || status == 403;

  @override
  String toString() => message;
}

@immutable
class AuthTokens {
  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.userId,
    required this.email,
    this.nickname,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final String userId;
  final String email;
  final String? nickname;

  bool get expiresSoon =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 2)));

  AuthTokens copyWith({String? nickname}) => AuthTokens(
    accessToken: accessToken,
    refreshToken: refreshToken,
    expiresAt: expiresAt,
    userId: userId,
    email: email,
    nickname: nickname ?? this.nickname,
  );

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toIso8601String(),
    'userId': userId,
    'email': email,
    'nickname': nickname,
  };

  static AuthTokens? tryParse(Object? json) {
    if (json is! Map) return null;
    final access = json['accessToken'];
    final refresh = json['refreshToken'];
    final user = json['userId'];
    final expires = DateTime.tryParse('${json['expiresAt']}');
    if (access is! String || refresh is! String || user is! String) {
      return null;
    }
    return AuthTokens(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: expires ?? DateTime(2000),
      userId: user,
      email: '${json['email'] ?? ''}',
      nickname: json['nickname'] as String?,
    );
  }

  /// From a Supabase Auth session answer.
  static AuthTokens fromSession(Map<String, Object?> json) {
    final user = (json['user'] as Map?) ?? const {};
    final meta = (user['user_metadata'] as Map?) ?? const {};
    final expiresIn = (json['expires_in'] as num?)?.toInt() ?? 3600;
    return AuthTokens(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      userId: '${user['id']}',
      email: '${user['email'] ?? ''}',
      nickname: meta['nickname'] as String?,
    );
  }
}

/// The few Supabase REST calls the app needs (Auth, PostgREST, Storage),
/// over plain HTTP so no SDK is pulled in.
class SupabaseApi {
  SupabaseApi(this.config, {http.Client? client})
    : _client = client ?? http.Client();

  final BackendConfig config;
  final http.Client _client;
  static const _timeout = Duration(seconds: 20);

  Map<String, String> _headers([String? token]) => {
    'apikey': config.anonKey,
    'Authorization': 'Bearer ${token ?? config.anonKey}',
    'Content-Type': 'application/json',
  };

  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    String? token,
    Map<String, String> extraHeaders = const {},
  }) async {
    if (!config.isConfigured) {
      throw const BackendException('Account service is not configured');
    }
    final request = http.Request(method, Uri.parse('${config.url}$path'))
      ..headers.addAll({..._headers(token), ...extraHeaders});
    if (body != null) request.body = jsonEncode(body);
    http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(_timeout),
      );
    } catch (error) {
      throw BackendException('$error', offline: true);
    }
    final text = utf8.decode(response.bodyBytes);
    if (response.statusCode >= 400) {
      throw BackendException(
        _errorMessage(text) ?? 'HTTP ${response.statusCode}',
        status: response.statusCode,
        offline: response.statusCode >= 500,
      );
    }
    if (text.isEmpty) return null;
    return jsonDecode(text);
  }

  static String? _errorMessage(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map) {
        return (json['msg'] ??
                json['message'] ??
                json['error_description'] ??
                json['error'])
            ?.toString();
      }
    } catch (_) {}
    return null;
  }

  /// Emails a one-time sign-in code (creates the account on first use).
  Future<void> sendEmailCode(String email) => _send(
    'POST',
    '/auth/v1/otp',
    body: {'email': email, 'create_user': true},
  );

  Future<AuthTokens> verifyEmailCode(String email, String code) async {
    final json = await _send(
      'POST',
      '/auth/v1/verify',
      body: {'type': 'email', 'email': email, 'token': code},
    );
    return AuthTokens.fromSession(Map<String, Object?>.from(json as Map));
  }

  Future<AuthTokens> refresh(AuthTokens tokens) async {
    final json = await _send(
      'POST',
      '/auth/v1/token?grant_type=refresh_token',
      body: {'refresh_token': tokens.refreshToken},
    );
    return AuthTokens.fromSession(Map<String, Object?>.from(json as Map));
  }

  Future<void> signOut(AuthTokens tokens) =>
      _send('POST', '/auth/v1/logout', token: tokens.accessToken);

  Future<void> updateNickname(AuthTokens tokens, String nickname) => _send(
    'PUT',
    '/auth/v1/user',
    token: tokens.accessToken,
    body: {
      'data': {'nickname': nickname},
    },
  );

  /// Deletes the account and its data on the server (see the
  /// `delete_my_account` function in docs/BACKEND_SETUP.md).
  Future<void> deleteAccount(AuthTokens tokens) => _send(
    'POST',
    '/rest/v1/rpc/delete_my_account',
    token: tokens.accessToken,
    body: {},
  );

  Future<Map<String, Object?>?> readFavorites(AuthTokens tokens) async {
    final json = await _send(
      'GET',
      '/rest/v1/favorites?select=data&user_id=eq.${tokens.userId}',
      token: tokens.accessToken,
    );
    if (json is List && json.isNotEmpty && json.first is Map) {
      final data = (json.first as Map)['data'];
      return data is Map ? Map<String, Object?>.from(data) : null;
    }
    return null;
  }

  Future<void> writeFavorites(AuthTokens tokens, Map<String, Object?> data) =>
      _send(
        'POST',
        '/rest/v1/favorites',
        token: tokens.accessToken,
        extraHeaders: {'Prefer': 'resolution=merge-duplicates'},
        body: {'user_id': tokens.userId, 'data': data},
      );

  /// Uploads a photo to the `submission-photos` bucket and returns its
  /// object path.
  Future<String> uploadSubmissionPhoto(
    AuthTokens tokens, {
    required String name,
    required Uint8List bytes,
  }) async {
    final path = '${tokens.userId}/$name';
    final request =
        http.Request(
            'POST',
            Uri.parse(
              '${config.url}/storage/v1/object/submission-photos/$path',
            ),
          )
          ..headers.addAll({
            'apikey': config.anonKey,
            'Authorization': 'Bearer ${tokens.accessToken}',
            'Content-Type': 'image/jpeg',
            'x-upsert': 'true',
          })
          ..bodyBytes = bytes;
    http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 60)),
      );
    } catch (error) {
      throw BackendException('$error', offline: true);
    }
    if (response.statusCode >= 400) {
      throw BackendException(
        _errorMessage(response.body) ?? 'HTTP ${response.statusCode}',
        status: response.statusCode,
      );
    }
    return path;
  }

  /// Inserts a submission row and returns its server id.
  Future<String> insertSubmission(
    AuthTokens tokens,
    Map<String, Object?> row,
  ) async {
    final json = await _send(
      'POST',
      '/rest/v1/submissions',
      token: tokens.accessToken,
      extraHeaders: {'Prefer': 'return=representation'},
      body: {...row, 'user_id': tokens.userId},
    );
    if (json is List && json.isNotEmpty && json.first is Map) {
      return '${(json.first as Map)['id']}';
    }
    throw const BackendException('Unexpected answer');
  }

  /// Accepted spots from the `public_spots` view; needs no sign-in. Reads
  /// at most [limit] rows.
  Future<List<Map<String, Object?>>> publicSpots({int limit = 5000}) async {
    final json = await _send(
      'GET',
      '/rest/v1/public_spots'
          '?select=id,name,work_title,bangumi_id,lat,lng,episode,note'
          '&limit=$limit',
    );
    return [
      if (json is List)
        for (final row in json)
          if (row is Map) Map<String, Object?>.from(row),
    ];
  }

  /// The review state of the user's submissions, by server id.
  Future<Map<String, String>> submissionStatuses(AuthTokens tokens) async {
    final json = await _send(
      'GET',
      '/rest/v1/submissions?select=id,status&user_id=eq.${tokens.userId}',
      token: tokens.accessToken,
    );
    return {
      if (json is List)
        for (final row in json)
          if (row is Map) '${row['id']}': '${row['status']}',
    };
  }
}
