import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/screens/detail_screens.dart';
import 'package:dwani_music/services/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  const updaterChannel =
      MethodChannel('com.music.dwani.dwani_music/app_updater');

  tearDown(() {
    final updater = AppUpdateService.instance;
    updater.debugClient = null;
    updater.debugCurrentVersion = null;
    updater.debugPlatformOverride = null;
    updater.debugCacheDirectoryProvider = null;
    updater.debugResetState();
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(updaterChannel, null);
  });

  test('ParsedSemver compares versions, prereleases, and build numbers accurately',
      () {
    final v100 = ParsedSemver.tryParse('1.0.0+1')!;
    final v100b2 = ParsedSemver.tryParse('1.0.0+2')!;
    final v110Beta = ParsedSemver.tryParse('v1.1.0-beta.1')!;
    final v110 = ParsedSemver.tryParse('v1.1.0')!;
    final v200 = ParsedSemver.tryParse('2.0.0')!;

    expect(v100b2.isNewerThan(v100), isTrue);
    expect(v110Beta.isNewerThan(v100b2), isTrue);
    expect(v110.isNewerThan(v110Beta), isTrue);
    expect(v200.isNewerThan(v110), isTrue);
    expect(v100.isNewerThan(v110), isFalse);
  });

  test('AppUpdateService.normalizeSourceInput supports GitHub & custom URLs', () {
    final ghShort = AppUpdateService.normalizeSourceInput('sumit/dwani-music');
    expect(ghShort.type, AppUpdateSourceType.githubReleases);
    expect(
      ghShort.endpointUrl,
      'https://api.github.com/repos/sumit/dwani-music/releases/latest',
    );
    expect(ghShort.displayInput, 'sumit/dwani-music');

    final ghWeb = AppUpdateService.normalizeSourceInput(
      'https://github.com/sumit/dwani-music/releases',
    );
    expect(ghWeb.type, AppUpdateSourceType.githubReleases);
    expect(
      ghWeb.endpointUrl,
      'https://api.github.com/repos/sumit/dwani-music/releases/latest',
    );

    final custom = AppUpdateService.normalizeSourceInput(
      'https://updates.dwani.app/version.json',
    );
    expect(custom.type, AppUpdateSourceType.customManifest);
    expect(custom.endpointUrl, 'https://updates.dwani.app/version.json');
  });

  test('AppUpdateService selects matching Android ABI APK from GitHub release',
      () async {
    SharedPreferences.setMockInitialValues({});
    final tempDir = await Directory.systemTemp.createTemp('dwani_upd_test_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final updater = AppUpdateService.instance;
    updater.debugResetState();
    updater.debugPlatformOverride = TargetPlatform.android;
    updater.debugCacheDirectoryProvider = () async => tempDir;
    updater.debugCurrentVersion = const AppVersionInfo(
      versionName: '1.0.0',
      buildNumber: 1,
      supportedAbis: ['arm64-v8a', 'armeabi-v7a'],
    );

    final fakeApkBytes = <int>[0x50, 0x4B, 0x03, 0x04, 1, 2, 3, 4, 5, 6];
    final expectedSha = sha256.convert(fakeApkBytes).toString();

    updater.debugClient = MockClient((request) async {
      if (request.url.toString().contains('api.github.com/repos/')) {
        return http.Response(
          jsonEncode({
            'tag_name': 'v1.2.0',
            'name': 'Spotune v1.2.0',
            'body': 'Added Liquid Glass & Lossless updates.',
            'html_url': 'https://github.com/dwani/app/releases/tag/v1.2.0',
            'published_at': '2026-12-01T10:00:00Z',
            'assets': [
              {
                'name': 'dwani-armeabi-v7a.apk',
                'browser_download_url':
                    'https://github.com/dwani/app/releases/download/v1.2.0/dwani-armeabi-v7a.apk',
                'size': 10,
              },
              {
                'name': 'dwani-arm64-v8a.apk',
                'browser_download_url':
                    'https://github.com/dwani/app/releases/download/v1.2.0/dwani-arm64-v8a.apk',
                'size': fakeApkBytes.length,
                'digest': 'sha256:$expectedSha',
              },
            ],
          }),
          200,
        );
      }
      if (request.url.toString().endsWith('dwani-arm64-v8a.apk')) {
        return http.Response.bytes(fakeApkBytes, 200);
      }
      return http.Response('Not found', 404);
    });

    String? installedPath;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(updaterChannel, (call) async {
      switch (call.method) {
        case 'canRequestPackageInstalls':
          return true;
        case 'installApk':
          final args = call.arguments as Map<Object?, Object?>?;
          installedPath = args?['filePath'] as String?;
          return <String, Object?>{'started': true, 'needsPermission': false};
        default:
          return null;
      }
    });

    await updater.loadConfig();
    expect(await updater.setSourceUrl('dwani/app'), isTrue);

    final check = await updater.checkForUpdates(manual: true);
    expect(check.updateAvailable, isTrue);
    expect(check.release?.versionName, '1.2.0');
    expect(check.release?.assetName, 'dwani-arm64-v8a.apk');
    expect(check.release?.sha256, expectedSha);

    final downloaded = await updater.downloadUpdate();
    expect(downloaded, isTrue);
    expect(updater.status, AppUpdateStatus.readyToInstall);
    expect(updater.downloadedFilePath, isNotNull);

    final installed = await updater.installDownloadedUpdate();
    expect(installed, isTrue);
    expect(installedPath, updater.downloadedFilePath);
  });

  test('AppUpdateService rejects corrupted downloads on SHA-256 mismatch',
      () async {
    SharedPreferences.setMockInitialValues({});
    final tempDir = await Directory.systemTemp.createTemp('dwani_upd_sha_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final updater = AppUpdateService.instance;
    updater.debugResetState();
    updater.debugPlatformOverride = TargetPlatform.android;
    updater.debugCacheDirectoryProvider = () async => tempDir;
    updater.debugCurrentVersion =
        const AppVersionInfo(versionName: '1.0.0', buildNumber: 1);

    final badApkBytes = <int>[0x50, 0x4B, 0x03, 0x04, 9, 9, 9, 9];
    updater.debugClient = MockClient((request) async {
      if (request.url.toString().endsWith('version.json')) {
        return http.Response(
          jsonEncode({
            'version': '1.0.5',
            'apkUrl': 'https://updates.dwani.app/dwani-1.0.5.apk',
            'sha256':
                '0000000000000000000000000000000000000000000000000000000000000000',
          }),
          200,
        );
      }
      return http.Response.bytes(badApkBytes, 200);
    });

    await updater.loadConfig();
    await updater.setSourceUrl('https://updates.dwani.app/version.json');
    final check = await updater.checkForUpdates(manual: true);
    expect(check.updateAvailable, isTrue);

    final ok = await updater.downloadUpdate();
    expect(ok, isFalse);
    expect(updater.status, AppUpdateStatus.error);
    expect(updater.errorMessage, contains('SHA-256'));
  });

  testWidgets('SettingsScreen displays App Updates and opens AppUpdateSheet',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final updater = AppUpdateService.instance;
    updater.debugResetState();
    updater.debugCurrentVersion =
        const AppVersionInfo(versionName: '1.0.0', buildNumber: 1);
    await updater.loadConfig();

    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();
    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    await tester.scrollUntilVisible(find.text('App Updates'), 220, maxScrolls: 100);
    await tester.scrollUntilVisible(find.text('Auto-Check on Launch'), 220, maxScrolls: 100);
    // 'App Updates' header scrolled off-screen in the lazy list by now;
    // scrollUntilVisible above already proved it exists.
    expect(find.text('Check for Updates'), findsOneWidget);
    expect(find.text('Auto-Check on Launch'), findsOneWidget);

    await tester.ensureVisible(find.text('Check for Updates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check for Updates'));
    await tester.pumpAndSettle();

    expect(find.text('In-App Updates'), findsOneWidget);
    expect(find.text('Ready to check for updates'), findsOneWidget);
    expect(find.textContaining('kittuzzzzzzz/Dwani'), findsWidgets);

    await updater.setSourceUrl('');
    await tester.pumpAndSettle();
    expect(find.text('Configure an Update Source'), findsOneWidget);
  });

  test('AppUpdateService surfaces incompatibleSignature when installer rejects key mismatch',
      () async {
    SharedPreferences.setMockInitialValues({});
    final tempDir = await Directory.systemTemp.createTemp('dwani_upd_sig_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final updater = AppUpdateService.instance;
    updater.debugResetState();
    updater.debugPlatformOverride = TargetPlatform.android;
    updater.debugCacheDirectoryProvider = () async => tempDir;
    updater.debugCurrentVersion =
        const AppVersionInfo(versionName: '1.0.1', buildNumber: 2);

    final apkBytes = <int>[0x50, 0x4B, 0x03, 0x04, 1, 2, 3, 4];
    updater.debugClient = MockClient((request) async {
      if (request.url.toString().endsWith('version.json')) {
        return http.Response(
          jsonEncode({
            'version': '1.0.2',
            'apkUrl': 'https://updates.dwani.app/dwani-1.0.2.apk',
            'sha256': sha256.convert(apkBytes).toString(),
          }),
          200,
        );
      }
      return http.Response.bytes(apkBytes, 200);
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(updaterChannel, (call) async {
      switch (call.method) {
        case 'canRequestPackageInstalls':
          return true;
        case 'installApk':
          return <String, Object?>{
            'started': false,
            'needsPermission': false,
            'incompatibleSignature': true,
            'error': 'Signing key mismatch',
          };
        default:
          return null;
      }
    });

    await updater.loadConfig();
    await updater.setSourceUrl('https://updates.dwani.app/version.json');
    await updater.checkForUpdates(manual: true);
    expect(await updater.downloadUpdate(), isTrue);

    final installed = await updater.installDownloadedUpdate();
    expect(installed, isFalse);
    expect(updater.status, AppUpdateStatus.error);
    expect(updater.incompatibleSignature, isTrue);
    expect(updater.errorMessage, contains('Signing key mismatch'));
  });

  test('AppUpdateService selects IPA on iOS and disables in-app self-install',
      () async {
    SharedPreferences.setMockInitialValues({});
    final updater = AppUpdateService.instance;
    updater.debugResetState();
    updater.debugPlatformOverride = TargetPlatform.iOS;
    updater.debugCurrentVersion = const AppVersionInfo(
      versionName: '1.0.3',
      buildNumber: 4,
      supportedAbis: ['arm64'],
    );
    updater.debugClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'tag_name': 'v1.0.4',
          'name': 'Spotune v1.0.4',
          'html_url': 'https://github.com/kittuzzzzzzz/Dwani/releases/tag/v1.0.4',
          'assets': [
            {
              'name': 'dwani-v1.0.4-arm64-v8a.apk',
              'browser_download_url':
                  'https://github.com/kittuzzzzzzz/Dwani/releases/download/v1.0.4/dwani-v1.0.4-arm64-v8a.apk',
              'size': 22000000,
            },
            {
              'name': 'dwani-v1.0.4-ios-unsigned.ipa',
              'browser_download_url':
                  'https://github.com/kittuzzzzzzz/Dwani/releases/download/v1.0.4/dwani-v1.0.4-ios-unsigned.ipa',
              'size': 18000000,
            },
          ],
        }),
        200,
      );
    });

    await updater.loadConfig();
    final check = await updater.checkForUpdates(manual: true);
    expect(check.updateAvailable, isTrue);
    expect(check.release?.assetName, 'dwani-v1.0.4-ios-unsigned.ipa');
    expect(updater.isSelfInstallSupported, isFalse);

    String? openedUrl;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(updaterChannel, (call) async {
      if (call.method == 'openUrl') {
        final args = call.arguments as Map<Object?, Object?>?;
        openedUrl = args?['url'] as String?;
        return true;
      }
      return null;
    });
    expect(await updater.openReleasePage(), isTrue);
    expect(
      openedUrl,
      'https://github.com/kittuzzzzzzz/Dwani/releases/tag/v1.0.4',
    );
  });
}
