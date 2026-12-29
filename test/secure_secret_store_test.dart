import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/lossless_module_service.dart';
import 'package:dwani_music/services/secure_secret_store.dart';
import 'package:dwani_music/services/ytmusic_service.dart';

class _FakeBackend implements SecretBackend {
  final Map<String, String> values = {};
  bool failRead = false;
  bool failWrite = false;
  bool failDelete = false;

  @override
  Future<String?> read(String key) async {
    if (failRead) throw Exception('keystore unavailable');
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrite) throw Exception('keystore unavailable');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    if (failDelete) throw Exception('keystore unavailable');
    values.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const key = 'dwani_spotify_refresh_token';
  late _FakeBackend backend;
  late SecureSecretStore store;

  setUp(() {
    backend = _FakeBackend();
    store = SecureSecretStore(backend: backend);
  });

  Future<SharedPreferences> prefsWith(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  group('SecureSecretStore.readMigrating', () {
    test(
      'migrates legacy plaintext into secure storage and deletes it',
      () async {
        final prefs = await prefsWith({key: 'legacy-secret'});

        final value = await store.readMigrating(key, prefs);

        expect(value, 'legacy-secret');
        expect(backend.values[key], 'legacy-secret');
        expect(prefs.getString(key), isNull);
      },
    );

    test(
      'secure value wins over stale legacy copy, which is removed',
      () async {
        backend.values[key] = 'rotated-secret';
        final prefs = await prefsWith({key: 'stale-secret'});

        final value = await store.readMigrating(key, prefs);

        expect(value, 'rotated-secret');
        expect(backend.values[key], 'rotated-secret');
        expect(prefs.getString(key), isNull);
      },
    );

    test('returns null when no secret exists anywhere', () async {
      final prefs = await prefsWith({});

      expect(await store.readMigrating(key, prefs), isNull);
    });

    test(
      'secure read failure with no legacy value is signed out, no throw',
      () async {
        backend.failRead = true;
        final prefs = await prefsWith({});

        expect(await store.readMigrating(key, prefs), isNull);
      },
    );

    test(
      'secure read failure still migrates legacy value if write works',
      () async {
        backend.failRead = true;
        final prefs = await prefsWith({key: 'legacy-secret'});

        final value = await store.readMigrating(key, prefs);

        expect(value, 'legacy-secret');
        expect(backend.values[key], 'legacy-secret');
        expect(prefs.getString(key), isNull);
      },
    );

    test('failed migration write keeps plaintext for retry and still '
        'returns the value for this session', () async {
      backend.failWrite = true;
      final prefs = await prefsWith({key: 'legacy-secret'});

      final value = await store.readMigrating(key, prefs);

      expect(value, 'legacy-secret');
      expect(backend.values.containsKey(key), isFalse);
      // Not deleted until the secure write succeeds.
      expect(prefs.getString(key), 'legacy-secret');

      // Next load, once secure storage works again, completes migration.
      backend.failWrite = false;
      final retried = await store.readMigrating(key, prefs);
      expect(retried, 'legacy-secret');
      expect(backend.values[key], 'legacy-secret');
      expect(prefs.getString(key), isNull);
    });

    test(
      'empty legacy value is cleaned up and treated as signed out',
      () async {
        final prefs = await prefsWith({key: ''});

        expect(await store.readMigrating(key, prefs), isNull);
        expect(prefs.getString(key), isNull);
        expect(backend.values.containsKey(key), isFalse);
      },
    );
  });

  group('SecureSecretStore.write/delete', () {
    test(
      'write persists to secure storage and removes legacy plaintext',
      () async {
        final prefs = await prefsWith({key: 'legacy-secret'});

        final ok = await store.write(key, 'new-secret', prefs: prefs);

        expect(ok, isTrue);
        expect(backend.values[key], 'new-secret');
        expect(prefs.getString(key), isNull);
      },
    );

    test(
      'write failure returns false and never falls back to plaintext',
      () async {
        backend.failWrite = true;
        final prefs = await prefsWith({});

        final ok = await store.write(key, 'new-secret', prefs: prefs);

        expect(ok, isFalse);
        expect(backend.values.containsKey(key), isFalse);
        expect(prefs.getString(key), isNull);
      },
    );

    test('delete removes both secure and legacy copies', () async {
      backend.values[key] = 'secure-secret';
      final prefs = await prefsWith({key: 'legacy-secret'});

      await store.delete(key, prefs: prefs);

      expect(backend.values.containsKey(key), isFalse);
      expect(prefs.getString(key), isNull);
    });

    test(
      'delete still removes legacy plaintext if secure delete fails',
      () async {
        backend.values[key] = 'secure-secret';
        backend.failDelete = true;
        final prefs = await prefsWith({key: 'legacy-secret'});

        await store.delete(key, prefs: prefs);

        expect(prefs.getString(key), isNull);
      },
    );
  });

  group('provider/service integration', () {
    late SecureSecretStore originalStore;

    setUp(() {
      originalStore = SecureSecretStore.instance;
      SecureSecretStore.instance = store;
    });

    tearDown(() {
      SecureSecretStore.instance = originalStore;
      YtMusicService.instance.setAuthCookie(null);
      LosslessModuleService.instance.debugResetState();
    });

    test(
      'DwaniAuthProvider.load migrates YTM cookie; signOut clears it',
      () async {
        final prefs = await prefsWith({
          'dwani_ytm_cookie': 'SAPISID=abc123; SID=xyz',
          'dwani_ytm_account': jsonEncode({
            'name': 'Test User',
            'handle': 'test@example.com',
            'avatarUrl': '',
          }),
        });

        final auth = DwaniAuthProvider();
        await auth.load();

        expect(auth.isSignedIn, isTrue);
        expect(auth.account?.name, 'Test User');
        expect(backend.values['dwani_ytm_cookie'], 'SAPISID=abc123; SID=xyz');
        expect(prefs.getString('dwani_ytm_cookie'), isNull);
        // Non-secret account info stays in prefs.
        expect(prefs.getString('dwani_ytm_account'), isNotNull);

        await auth.signOut();

        expect(auth.isSignedIn, isFalse);
        expect(backend.values.containsKey('dwani_ytm_cookie'), isFalse);
        expect(prefs.getString('dwani_ytm_cookie'), isNull);
        auth.dispose();
      },
    );

    test(
      'LosslessModuleService migrates, updates and clears auth header',
      () async {
        final prefs = await prefsWith({
          'dwani_lossless_module_enabled': true,
          'dwani_lossless_module_url': 'https://module.example.com/stream',
          'dwani_lossless_module_auth': 'Bearer legacy-token',
        });
        final mod = LosslessModuleService.instance;
        mod.debugResetState();

        await mod.loadConfig();

        expect(mod.authHeader, 'Bearer legacy-token');
        expect(
          backend.values['dwani_lossless_module_auth'],
          'Bearer legacy-token',
        );
        expect(prefs.getString('dwani_lossless_module_auth'), isNull);

        await mod.saveConfig(authHeader: 'Bearer new-token');
        expect(
          backend.values['dwani_lossless_module_auth'],
          'Bearer new-token',
        );
        expect(prefs.getString('dwani_lossless_module_auth'), isNull);

        await mod.clearConfig();
        expect(mod.authHeader, isEmpty);
        expect(
          backend.values.containsKey('dwani_lossless_module_auth'),
          isFalse,
        );
        expect(prefs.getString('dwani_lossless_module_auth'), isNull);
      },
    );
  });
}
