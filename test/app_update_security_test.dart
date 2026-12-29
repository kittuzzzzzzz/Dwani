import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/services/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const updaterChannel = MethodChannel(
    'com.music.dwani.dwani_music/app_updater',
  );

  final apkBytes = <int>[0x50, 0x4B, 0x03, 0x04, 1, 2, 3, 4, 5, 6];
  final apkSha = sha256.convert(apkBytes).toString();

  tearDown(() {
    final updater = AppUpdateService.instance;
    updater.debugClient = null;
    updater.debugCurrentVersion = null;
    updater.debugPlatformOverride = null;
    updater.debugCacheDirectoryProvider = null;
    updater.debugResetState();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(updaterChannel, null);
  });

  Future<Directory> tempCacheDir() async {
    final dir = await Directory.systemTemp.createTemp('dwani_upd_sec_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    return dir;
  }

  /// Wires the updater to a custom manifest at
  /// https://updates.dwani.app/version.json serving [manifest], with
  /// [onDownload] handling any other request. Returns requested URLs.
  Future<List<String>> setupCustomManifest(
    Map<String, Object?> manifest, {
    required Directory cacheDir,
    TargetPlatform platform = TargetPlatform.android,
    http.Response Function(http.Request request)? onDownload,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final requested = <String>[];
    final updater = AppUpdateService.instance;
    updater.debugResetState();
    updater.debugPlatformOverride = platform;
    updater.debugCacheDirectoryProvider = () async => cacheDir;
    updater.debugCurrentVersion = const AppVersionInfo(
      versionName: '1.0.0',
      buildNumber: 1,
    );
    updater.debugClient = MockClient((request) async {
      requested.add(request.url.toString());
      if (request.url.toString().endsWith('version.json')) {
        return http.Response(jsonEncode(manifest), 200);
      }
      if (onDownload != null) return onDownload(request);
      return http.Response.bytes(apkBytes, 200);
    });
    await updater.loadConfig();
    expect(
      await updater.setSourceUrl('https://updates.dwani.app/version.json'),
      isTrue,
    );
    return requested;
  }

  test('normalizeSourceInput rejects non-HTTPS manifest sources', () {
    for (final raw in [
      'http://updates.dwani.app/version.json',
      'http://github.com/dwani/app',
      'ftp://updates.dwani.app/version.json',
      'HTTP://updates.dwani.app/version.json',
    ]) {
      final result = AppUpdateService.normalizeSourceInput(raw);
      expect(result.type, AppUpdateSourceType.unconfigured, reason: raw);
      expect(result.endpointUrl, isEmpty, reason: raw);
    }

    // HTTPS, scheme-less (upgraded to HTTPS), and shorthand still work.
    expect(
      AppUpdateService.normalizeSourceInput(
        'https://updates.dwani.app/version.json',
      ).type,
      AppUpdateSourceType.customManifest,
    );
    // (A two-segment scheme-less input is the owner/repo shorthand, so
    // use a three-segment path here.)
    expect(
      AppUpdateService.normalizeSourceInput(
        'updates.dwani.app/releases/version.json',
      ).endpointUrl,
      'https://updates.dwani.app/releases/version.json',
    );
    expect(
      AppUpdateService.normalizeSourceInput('HTTPS://github.com/dwani/app')
          .endpointUrl,
      'https://api.github.com/repos/dwani/app/releases/latest',
    );
    expect(
      AppUpdateService.normalizeSourceInput('dwani/app').endpointUrl,
      'https://api.github.com/repos/dwani/app/releases/latest',
    );
  });

  test('isHttpsUrl / normalizeSha256 / authenticode classifier', () {
    expect(AppUpdateService.isHttpsUrl('https://example.com/a.apk'), isTrue);
    expect(AppUpdateService.isHttpsUrl('http://example.com/a.apk'), isFalse);
    expect(AppUpdateService.isHttpsUrl('https:///a.apk'), isFalse);
    expect(AppUpdateService.isHttpsUrl(''), isFalse);
    expect(AppUpdateService.isHttpsUrl(null), isFalse);

    expect(AppUpdateService.normalizeSha256(apkSha), apkSha);
    expect(
      AppUpdateService.normalizeSha256('sha256:${apkSha.toUpperCase()}'),
      apkSha,
    );
    expect(AppUpdateService.normalizeSha256(null), isNull);
    expect(AppUpdateService.normalizeSha256(''), isNull);
    expect(AppUpdateService.normalizeSha256('abc123'), isNull);
    expect(AppUpdateService.normalizeSha256('g' * 64), isNull);

    // Only HashMismatch proves tampering; unsigned releases (the
    // current Windows state) must not be rejected.
    expect(
      AppUpdateService.isTamperedAuthenticodeStatus('HashMismatch'),
      isTrue,
    );
    expect(AppUpdateService.isTamperedAuthenticodeStatus('Valid'), isFalse);
    expect(AppUpdateService.isTamperedAuthenticodeStatus('NotSigned'), isFalse);
    expect(
      AppUpdateService.isTamperedAuthenticodeStatus('NotTrusted'),
      isFalse,
    );
    expect(AppUpdateService.isTamperedAuthenticodeStatus(null), isFalse);
  });

  test(
    'download refuses an HTTP download URL from a custom manifest',
    () async {
      final cacheDir = await tempCacheDir();
      final requested = await setupCustomManifest({
        'version': '1.0.5',
        'apkUrl': 'http://updates.dwani.app/dwani-1.0.5.apk',
        'sha256': apkSha,
      }, cacheDir: cacheDir);
      final updater = AppUpdateService.instance;
      final check = await updater.checkForUpdates(manual: true);
      expect(check.updateAvailable, isTrue);

      expect(await updater.downloadUpdate(), isFalse);
      expect(updater.status, AppUpdateStatus.error);
      expect(updater.errorMessage, contains('HTTPS'));
      // The plaintext URL was never fetched.
      expect(requested.where((u) => u.endsWith('.apk')), isEmpty);
    },
  );

  test(
    'download refuses a release with missing or malformed SHA-256',
    () async {
      for (final manifest in [
        {'version': '1.0.5', 'apkUrl': 'https://updates.dwani.app/a.apk'},
        {
          'version': '1.0.5',
          'apkUrl': 'https://updates.dwani.app/a.apk',
          'sha256': 'not-a-hash',
        },
      ]) {
        final cacheDir = await tempCacheDir();
        final requested = await setupCustomManifest(
          manifest,
          cacheDir: cacheDir,
        );
        final updater = AppUpdateService.instance;
        await updater.checkForUpdates(manual: true);

        expect(await updater.downloadUpdate(), isFalse, reason: '$manifest');
        expect(updater.status, AppUpdateStatus.error);
        expect(updater.errorMessage, contains('SHA-256'));
        expect(requested.where((u) => u.endsWith('.apk')), isEmpty);
      }
    },
  );

  test('manifest redirect downgrading to HTTP is refused', () async {
    SharedPreferences.setMockInitialValues({});
    final updater = AppUpdateService.instance;
    updater.debugResetState();
    updater.debugPlatformOverride = TargetPlatform.android;
    updater.debugCurrentVersion = const AppVersionInfo(
      versionName: '1.0.0',
      buildNumber: 1,
    );
    updater.debugClient = MockClient((request) async {
      return http.Response(
        '',
        302,
        headers: {'location': 'http://updates.dwani.app/version.json'},
      );
    });
    await updater.loadConfig();
    await updater.setSourceUrl('https://updates.dwani.app/version.json');

    final check = await updater.checkForUpdates(manual: true);
    expect(check.updateAvailable, isFalse);
    expect(check.message, contains('HTTPS'));
  });

  test('download redirect downgrading to HTTP is refused', () async {
    final cacheDir = await tempCacheDir();
    await setupCustomManifest(
      {
        'version': '1.0.5',
        'apkUrl': 'https://updates.dwani.app/dwani-1.0.5.apk',
        'sha256': apkSha,
      },
      cacheDir: cacheDir,
      onDownload: (_) => http.Response(
        '',
        302,
        headers: {'location': 'http://cdn.example.com/dwani-1.0.5.apk'},
      ),
    );
    final updater = AppUpdateService.instance;
    await updater.checkForUpdates(manual: true);

    expect(await updater.downloadUpdate(), isFalse);
    expect(updater.errorMessage, contains('HTTPS'));
  });

  test(
    'cached file with matching size but wrong hash is not trusted',
    () async {
      final cacheDir = await tempCacheDir();
      // Pre-seed the updates cache with same-length, wrong bytes.
      final updatesDir = Directory('${cacheDir.path}/updates');
      await updatesDir.create(recursive: true);
      final cached = File('${updatesDir.path}/dwani-1.0.5.apk');
      await cached.writeAsBytes(List<int>.filled(apkBytes.length, 0xFF));

      await setupCustomManifest({
        'version': '1.0.5',
        'apkUrl': 'https://updates.dwani.app/dwani-1.0.5.apk',
        'assetName': 'dwani-1.0.5.apk',
        'sizeBytes': apkBytes.length,
        'sha256': apkSha,
      }, cacheDir: cacheDir);
      final updater = AppUpdateService.instance;
      final check = await updater.checkForUpdates(manual: true);

      expect(check.updateAvailable, isTrue);
      expect(updater.status, AppUpdateStatus.available);
      expect(updater.downloadedFilePath, isNull);
      // Tampered cache entry was deleted.
      expect(await cached.exists(), isFalse);
    },
  );

  test('cached file with matching hash is ready to install', () async {
    final cacheDir = await tempCacheDir();
    final updatesDir = Directory('${cacheDir.path}/updates');
    await updatesDir.create(recursive: true);
    await File('${updatesDir.path}/dwani-1.0.5.apk').writeAsBytes(apkBytes);

    await setupCustomManifest({
      'version': '1.0.5',
      'apkUrl': 'https://updates.dwani.app/dwani-1.0.5.apk',
      'assetName': 'dwani-1.0.5.apk',
      'sizeBytes': apkBytes.length,
      'sha256': apkSha,
    }, cacheDir: cacheDir);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(updaterChannel, (call) async {
          if (call.method == 'canRequestPackageInstalls') return true;
          return null;
        });
    final updater = AppUpdateService.instance;
    await updater.checkForUpdates(manual: true);

    expect(updater.status, AppUpdateStatus.readyToInstall);
    expect(updater.downloadedFilePath, isNotNull);
  });

  test(
    'install re-verifies hash and refuses a file tampered after download',
    () async {
      final cacheDir = await tempCacheDir();
      await setupCustomManifest({
        'version': '1.0.5',
        'apkUrl': 'https://updates.dwani.app/dwani-1.0.5.apk',
        'sha256': apkSha,
      }, cacheDir: cacheDir);
      var installApkCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(updaterChannel, (call) async {
            switch (call.method) {
              case 'canRequestPackageInstalls':
                return true;
              case 'installApk':
                installApkCalled = true;
                return <String, Object?>{'started': true};
              default:
                return null;
            }
          });
      final updater = AppUpdateService.instance;
      await updater.checkForUpdates(manual: true);
      expect(await updater.downloadUpdate(), isTrue);

      // Tamper with the downloaded file, keeping the same length.
      final downloaded = File(updater.downloadedFilePath!);
      await downloaded.writeAsBytes(List<int>.filled(apkBytes.length, 0xEE));

      expect(await updater.installDownloadedUpdate(), isFalse);
      expect(updater.status, AppUpdateStatus.error);
      expect(updater.errorMessage, contains('SHA-256'));
      expect(installApkCalled, isFalse);
    },
  );

  test('Windows install refuses an exe with HashMismatch signature', () async {
    final cacheDir = await tempCacheDir();
    final exeBytes = <int>[0x4D, 0x5A, 1, 2, 3, 4, 5, 6];
    final exeSha = sha256.convert(exeBytes).toString();
    await setupCustomManifest(
      {
        'version': '1.0.5',
        'windowsUrl': 'https://updates.dwani.app/Dwani-1.0.5-Setup.exe',
        'sha256': exeSha,
      },
      cacheDir: cacheDir,
      platform: TargetPlatform.windows,
      onDownload: (_) => http.Response.bytes(exeBytes, 200),
    );
    final updater = AppUpdateService.instance;
    updater.debugAuthenticodeStatusProvider = (_) async => 'HashMismatch';
    await updater.checkForUpdates(manual: true);
    expect(await updater.downloadUpdate(), isTrue);

    expect(await updater.installDownloadedUpdate(), isFalse);
    expect(updater.status, AppUpdateStatus.error);
    expect(updater.errorMessage, contains('signature'));
  });
}
