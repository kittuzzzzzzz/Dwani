import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Low-level key/value backend for secrets. Injectable so the migration
/// logic in [SecureSecretStore] can be unit-tested with fakes that
/// simulate storage failures.
abstract interface class SecretBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Production backend backed by `flutter_secure_storage`:
/// Android KeyStore-wrapped AES-GCM, iOS/macOS Keychain
/// (`first_unlock_this_device`, so items never migrate to a new device
/// or into a backup), Windows DPAPI.
class _FlutterSecureStorageBackend implements SecretBackend {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Stores credentials (OAuth tokens, session cookies, auth headers) in
/// platform secure storage instead of plaintext [SharedPreferences],
/// migrating any legacy plaintext values on first read.
///
/// Failure behaviour (deliberate, do not "fix" into a plaintext fallback):
/// * Secure-storage read failure with no legacy value -> treated as
///   signed out (`null`); never throws, so startup cannot crash on it.
/// * Legacy plaintext found -> it is written to secure storage and only
///   then removed from [SharedPreferences]. If the secure write fails,
///   the plaintext is kept and migration is retried on the next load, so
///   an existing signed-in user is not logged out by a transient
///   keystore failure. The value is still returned for this session.
///   Plaintext therefore only lingers while secure storage is broken;
///   it is removed by the first successful migration/write, and always
///   by [delete] (sign-out).
/// * If both secure and legacy values exist, the secure value wins
///   (it is the newer one; e.g. a rotated refresh token) and the stale
///   plaintext copy is removed.
/// * [write] never falls back to plaintext. If the secure write fails
///   it returns `false`; callers keep the secret in memory for the
///   session and the user simply has to sign in again next launch.
class SecureSecretStore {
  SecureSecretStore({SecretBackend? backend})
    : _backend = backend ?? _FlutterSecureStorageBackend();

  /// Shared instance used by the providers/services. Tests may swap in
  /// a store with a fake [SecretBackend] and must restore it afterwards.
  static SecureSecretStore instance = SecureSecretStore();

  final SecretBackend _backend;

  /// Reads [key] from secure storage, migrating a legacy plaintext
  /// value stored under the same key in [prefs] if necessary.
  /// Returns `null` when no usable secret exists. Never throws.
  Future<String?> readMigrating(String key, SharedPreferences prefs) async {
    String? secure;
    try {
      secure = await _backend.read(key);
    } catch (e) {
      debugPrint('SecureSecretStore: secure read failed for $key: $e');
      secure = null;
    }

    final legacy = prefs.getString(key);

    if (secure != null && secure.isNotEmpty) {
      if (legacy != null) {
        await _removeLegacy(prefs, key);
      }
      return secure;
    }

    if (legacy == null || legacy.isEmpty) {
      if (legacy != null) {
        await _removeLegacy(prefs, key);
      }
      return null;
    }

    // Migrate legacy plaintext. Only delete it after the secure write
    // succeeds; on failure keep it and retry on the next load.
    try {
      await _backend.write(key, legacy);
      await _removeLegacy(prefs, key);
    } catch (e) {
      debugPrint(
        'SecureSecretStore: migration write failed for $key, '
        'keeping legacy value for retry: $e',
      );
    }
    return legacy;
  }

  /// Writes [value] to secure storage and, on success, removes any
  /// legacy plaintext copy under the same key in [prefs].
  /// Returns whether the secret was persisted. Never throws and never
  /// writes plaintext. An empty [value] deletes the secret instead.
  Future<bool> write(
    String key,
    String value, {
    SharedPreferences? prefs,
  }) async {
    if (value.isEmpty) {
      await delete(key, prefs: prefs);
      return true;
    }
    try {
      await _backend.write(key, value);
    } catch (e) {
      debugPrint('SecureSecretStore: secure write failed for $key: $e');
      return false;
    }
    final legacyPrefs = await _legacyPrefs(prefs);
    if (legacyPrefs != null) {
      await _removeLegacy(legacyPrefs, key);
    }
    return true;
  }

  /// Deletes [key] from secure storage and any legacy plaintext copy
  /// in [prefs] (fetched if not supplied). Best-effort: never throws.
  Future<void> delete(String key, {SharedPreferences? prefs}) async {
    try {
      await _backend.delete(key);
    } catch (e) {
      debugPrint('SecureSecretStore: secure delete failed for $key: $e');
    }
    final legacyPrefs = await _legacyPrefs(prefs);
    if (legacyPrefs != null) {
      await _removeLegacy(legacyPrefs, key);
    }
  }

  Future<SharedPreferences?> _legacyPrefs(SharedPreferences? prefs) async {
    if (prefs != null) return prefs;
    try {
      return await SharedPreferences.getInstance();
    } catch (e) {
      debugPrint('SecureSecretStore: prefs unavailable: $e');
      return null;
    }
  }

  Future<void> _removeLegacy(SharedPreferences prefs, String key) async {
    try {
      await prefs.remove(key);
    } catch (e) {
      debugPrint('SecureSecretStore: legacy remove failed for $key: $e');
    }
  }
}
