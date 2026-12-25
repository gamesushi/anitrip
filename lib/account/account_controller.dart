import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/local_json_store.dart';
import '../favorites/favorites_store.dart';
import 'supabase_api.dart';

/// The signed-in account, if any. Everything else in the app keeps working
/// without one; an account adds favourite sync and submissions.
///
/// The session is kept in a local JSON file. That is the same protection as
/// the rest of the app's data (the app sandbox), not the Keychain.
class AccountController extends ChangeNotifier {
  AccountController({
    SupabaseApi? api,
    LocalJsonStore? store,
    FavoritesStore? favorites,
  }) : api = api ?? SupabaseApi(BackendConfig.fromEnvironment()),
       _store = store ?? localJsonStore('account'),
       _favorites = favorites ?? FavoritesStore.instance;

  static final instance = AccountController();

  final SupabaseApi api;
  final LocalJsonStore _store;
  final FavoritesStore _favorites;
  AuthTokens? _tokens;
  Future<void>? _loading;
  bool _busy = false;
  DateTime? lastSyncedAt;

  bool get isConfigured => api.config.isConfigured;
  bool get isSignedIn => _tokens != null;
  bool get busy => _busy;
  String? get email => _tokens?.email;
  String? get nickname => _tokens?.nickname;
  String? get userId => _tokens?.userId;

  Future<void> ensureLoaded() => _loading ??= () async {
    try {
      final raw = await _store.read();
      if (raw != null && raw.isNotEmpty) {
        _tokens = AuthTokens.tryParse(jsonDecode(raw));
      }
    } catch (error) {
      debugPrint('Account session could not be read: $error');
    }
    notifyListeners();
  }();

  Future<T> _run<T>(Future<T> Function() body) async {
    _busy = true;
    notifyListeners();
    try {
      return await body();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> sendCode(String email) =>
      _run(() => api.sendEmailCode(email.trim()));

  /// Signs in with the emailed code, then merges favourites both ways.
  Future<void> verifyCode(String email, String code) => _run(() async {
    _tokens = await api.verifyEmailCode(email.trim(), code.trim());
    await _save();
    await _syncFavoritesUnlocked();
  });

  /// A token that is still valid, refreshing it first when needed. Signs
  /// out when the refresh is refused (the session was revoked).
  Future<AuthTokens> validTokens() async {
    await ensureLoaded();
    final tokens = _tokens;
    if (tokens == null) {
      throw const BackendException('Not signed in', status: 401);
    }
    if (!tokens.expiresSoon) return tokens;
    try {
      final fresh = await api.refresh(tokens);
      _tokens = fresh.copyWith(nickname: fresh.nickname ?? tokens.nickname);
      await _save();
      return _tokens!;
    } on BackendException catch (error) {
      if (error.unauthorized || error.status == 400) await _clear();
      rethrow;
    }
  }

  Future<void> setNickname(String nickname) => _run(() async {
    final tokens = await validTokens();
    await api.updateNickname(tokens, nickname.trim());
    _tokens = tokens.copyWith(nickname: nickname.trim());
    await _save();
  });

  Future<void> syncFavorites() => _run(_syncFavoritesUnlocked);

  Future<void> _syncFavoritesUnlocked() async {
    final tokens = await validTokens();
    final remote = await api.readFavorites(tokens);
    if (remote != null) await _favorites.merge(remote);
    await api.writeFavorites(tokens, _favorites.toJson());
    lastSyncedAt = DateTime.now();
  }

  /// Signs out on this device. Local data stays.
  Future<void> signOut() => _run(() async {
    final tokens = _tokens;
    if (tokens != null) {
      try {
        await api.signOut(tokens);
      } catch (_) {
        // The local session is dropped either way.
      }
    }
    await _clear();
  });

  /// Deletes the account on the server, then signs out. Local favourites,
  /// plans and check-ins stay on this device.
  Future<void> deleteAccount() => _run(() async {
    final tokens = await validTokens();
    await api.deleteAccount(tokens);
    await _clear();
  });

  Future<void> _save() async {
    final tokens = _tokens;
    if (tokens == null) {
      await _store.delete();
    } else {
      await _store.write(jsonEncode(tokens.toJson()));
    }
  }

  Future<void> _clear() async {
    _tokens = null;
    lastSyncedAt = null;
    await _save();
    notifyListeners();
  }
}
