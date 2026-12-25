import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the signed-in session (access token, refresh token, expiry and
/// user info, as one JSON document) is kept on this device.
///
/// The refresh token is a long-lived credential, so it does not belong in
/// the app's plain JSON files: [SecureSessionStore] puts it in the iOS
/// Keychain (Android KeyStore-backed storage, WebCrypto on the web).
abstract interface class SessionStore {
  Future<String?> read();
  Future<void> write(String contents);
  Future<void> delete();
}

/// The real store: platform secure storage.
///
/// On iOS/macOS the Keychain item is `unlocked_this_device`: readable only
/// while the device is unlocked, and it does not migrate to a new device
/// through a backup restore, so a restored phone has to sign in again.
class SecureSessionStore implements SessionStore {
  SecureSessionStore([FlutterSecureStorage? storage])
    : _storage = storage ?? _defaultStorage;

  static const _key = 'anitrip.account.session.v1';

  static const _defaultStorage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String contents) =>
      _storage.write(key: _key, value: contents);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

/// In-memory store for tests.
class MemorySessionStore implements SessionStore {
  MemorySessionStore([this.value]);
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String contents) async => value = contents;
  @override
  Future<void> delete() async => value = null;
}
