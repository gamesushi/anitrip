import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/local_json_store.dart';
import '../favorites/favorites_store.dart';
import 'session_store.dart';
import 'supabase_api.dart';

/// The signed-in account, if any. Everything else in the app keeps working
/// without one; an account adds favourite sync and submissions.
///
/// The session lives in platform secure storage (the iOS Keychain, see
/// [SecureSessionStore]). Versions before that kept it in a plain JSON file
/// in the app sandbox; that file is still read once, migrated into secure
/// storage and then deleted, so nobody is signed out by the upgrade.
class AccountController extends ChangeNotifier {
  AccountController({
    SupabaseApi? api,
    SessionStore? sessionStore,
    LocalJsonStore? legacyStore,
    LocalJsonStore? installMarkerStore,
    FavoritesStore? favorites,
  }) : api = api ?? SupabaseApi(BackendConfig.fromEnvironment()),
       _sessionStore = sessionStore ?? SecureSessionStore(),
       _legacyStore = legacyStore ?? localJsonStore('account'),
       _installMarkerStore =
           installMarkerStore ?? localJsonStore('account_install_marker'),
       _favorites = favorites ?? FavoritesStore.instance;

  static final instance = AccountController();

  final SupabaseApi api;
  final SessionStore _sessionStore;

  /// The pre-Keychain session file (`account.json`). Only used to migrate
  /// an existing session into [_sessionStore] and to make sure no plain
  /// copy of the tokens is left behind; never written to.
  final LocalJsonStore _legacyStore;

  /// A plain marker file that exists only while the app is installed.
  /// iOS Keychain items survive uninstalling the app, so a missing marker
  /// means a fresh install and any session found in secure storage is a
  /// leftover from a previous install: it is deleted, not restored.
  final LocalJsonStore _installMarkerStore;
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
    await _load();
    notifyListeners();
  }();

  Future<void> _load() async {
    try {
      if (await _installMarkerStore.read() == null) {
        await _deleteSecureQuietly();
        await _installMarkerStore.write('1');
      }
    } catch (error) {
      debugPrint('Account install marker could not be checked: $error');
    }

    String? secureRaw;
    try {
      secureRaw = await _sessionStore.read();
    } catch (error) {
      debugPrint('Account session could not be read securely: $error');
    }
    final secureTokens = _tryParse(secureRaw);
    if (secureTokens != null) {
      _tokens = secureTokens;
      // A plain copy should not exist any more; remove it if one does.
      await _deleteLegacyQuietly();
      return;
    }
    if (secureRaw != null && secureRaw.isNotEmpty) {
      // An unreadable entry must not shadow a legacy session or a new
      // sign-in.
      await _deleteSecureQuietly();
    }

    String? legacyRaw;
    try {
      legacyRaw = await _legacyStore.read();
    } catch (error) {
      debugPrint('Legacy account session could not be read: $error');
    }
    final legacyTokens = _tryParse(legacyRaw);
    if (legacyTokens == null) return;
    _tokens = legacyTokens;

    // Migrate: only drop the plain file once the secure copy is written
    // and read back intact. If secure storage is unavailable the session
    // stays where it was and migration is retried on the next launch.
    try {
      await _sessionStore.write(legacyRaw!);
      if (await _sessionStore.read() == legacyRaw) {
        await _legacyStore.delete();
      }
    } catch (error) {
      debugPrint('Account session migration deferred: $error');
    }
  }

  static AuthTokens? _tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return AuthTokens.tryParse(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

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
      await _deleteSecureQuietly();
      await _deleteLegacyQuietly();
      return;
    }
    try {
      await _sessionStore.write(jsonEncode(tokens.toJson()));
    } catch (error) {
      // Never fall back to the plain JSON file: the session then lives in
      // memory only and the user signs in again next launch.
      debugPrint('Account session could not be saved securely: $error');
      return;
    }
    await _deleteLegacyQuietly();
  }

  Future<void> _deleteSecureQuietly() async {
    try {
      await _sessionStore.delete();
    } catch (error) {
      debugPrint('Account session could not be deleted securely: $error');
    }
  }

  Future<void> _deleteLegacyQuietly() async {
    try {
      await _legacyStore.delete();
    } catch (error) {
      debugPrint('Legacy account session could not be deleted: $error');
    }
  }

  Future<void> _clear() async {
    _tokens = null;
    lastSyncedAt = null;
    await _save();
    notifyListeners();
  }
}
