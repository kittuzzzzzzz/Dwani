import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'background_playback_service.dart';

enum AppUpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  installing,
  needsInstallPermission,
  error,
}

enum AppUpdateSourceType {
  unconfigured,
  githubReleases,
  customManifest,
}

class AppVersionInfo {
  final String versionName;
  final int buildNumber;
  final String packageName;
  final List<String> supportedAbis;

  const AppVersionInfo({
    this.versionName = '1.4.0',
    this.buildNumber = 11,
    this.packageName = 'com.music.dwani.dwani_music',
    this.supportedAbis = const [],
  });

  String get displayVersion =>
      buildNumber > 0 ? 'v$versionName ($buildNumber)' : 'v$versionName';

  String get shortVersion => 'v$versionName';
}

class ParsedSemver implements Comparable<ParsedSemver> {
  final int major;
  final int minor;
  final int patch;
  final String preRelease;
  final int buildNumber;

  const ParsedSemver({
    required this.major,
    required this.minor,
    required this.patch,
    this.preRelease = '',
    this.buildNumber = 0,
  });

  static ParsedSemver? tryParse(String raw, {int? buildNumberOverride}) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1).trim();
    }

    var parsedBuild = buildNumberOverride ?? 0;
    final plusIdx = s.indexOf('+');
    if (plusIdx >= 0) {
      final buildPart = s.substring(plusIdx + 1).trim();
      final parsed = int.tryParse(buildPart);
      if (parsed != null && buildNumberOverride == null) {
        parsedBuild = parsed;
      }
      s = s.substring(0, plusIdx).trim();
    }

    var preRelease = '';
    final dashIdx = s.indexOf('-');
    if (dashIdx >= 0) {
      preRelease = s.substring(dashIdx + 1).trim();
      s = s.substring(0, dashIdx).trim();
    }

    final parts = s.split('.');
    if (parts.isEmpty) return null;
    final major = int.tryParse(parts[0].replaceAll(RegExp(r'[^0-9]'), ''));
    if (major == null) return null;
    final minor = parts.length > 1
        ? (int.tryParse(parts[1].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        : 0;
    final patch = parts.length > 2
        ? (int.tryParse(parts[2].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        : 0;

    return ParsedSemver(
      major: major,
      minor: minor,
      patch: patch,
      preRelease: preRelease,
      buildNumber: parsedBuild,
    );
  }

  @override
  int compareTo(ParsedSemver other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);

    if (preRelease.isEmpty && other.preRelease.isNotEmpty) return 1;
    if (preRelease.isNotEmpty && other.preRelease.isEmpty) return -1;
    if (preRelease != other.preRelease) {
      return preRelease.compareTo(other.preRelease);
    }

    if (buildNumber > 0 && other.buildNumber > 0 && buildNumber != other.buildNumber) {
      return buildNumber.compareTo(other.buildNumber);
    }
    return 0;
  }

  bool isNewerThan(ParsedSemver other) => compareTo(other) > 0;
}

class AppReleaseInfo {
  final String versionName;
  final int? buildNumber;
  final String tagName;
  final String title;
  final String releaseNotes;
  final String? downloadUrl;
  final String? assetName;
  final int? assetSizeBytes;
  final String? sha256;
  final String? releasePageUrl;
  final DateTime? publishedAt;
  final bool mandatory;
  final AppUpdateSourceType sourceType;

  const AppReleaseInfo({
    required this.versionName,
    this.buildNumber,
    required this.tagName,
    required this.title,
    this.releaseNotes = '',
    this.downloadUrl,
    this.assetName,
    this.assetSizeBytes,
    this.sha256,
    this.releasePageUrl,
    this.publishedAt,
    this.mandatory = false,
    this.sourceType = AppUpdateSourceType.githubReleases,
  });

  String get displayVersion {
    final clean = versionName.trim();
    if (clean.isEmpty) return tagName;
    return clean.startsWith('v') || clean.startsWith('V')
        ? clean
        : 'v$clean';
  }

  String get formattedSize {
    final bytes = assetSizeBytes;
    if (bytes == null || bytes <= 0) return '';
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).round()} KB';
    }
    return '$bytes B';
  }
}

class AppUpdateCheckResult {
  final bool updateAvailable;
  final bool skippedByUser;
  final AppReleaseInfo? release;
  final String? message;

  const AppUpdateCheckResult({
    required this.updateAvailable,
    this.skippedByUser = false,
    this.release,
    this.message,
  });
}

class AppUpdateService extends ChangeNotifier {
  AppUpdateService._() {
    _channel.setMethodCallHandler(_handleMethodCall);
  }
  static final AppUpdateService instance = AppUpdateService._();

  static const MethodChannel _channel =
      MethodChannel('com.music.dwani.dwani_music/app_updater');

  static const String _prefSourceUrl = 'dwani_app_update_source_url';
  static const String _prefAutoCheck = 'dwani_app_update_auto_check';
  static const String _prefUpdateNotifications =
      'dwani_app_update_notifications_enabled';
  static const String _prefNotifiedVersion = 'dwani_app_update_notified_version';
  static const String _prefSkippedVersion = 'dwani_app_update_skipped_version';
  static const String _prefLastCheckedAtMs = 'dwani_app_update_last_checked_ms';

  static const Duration autoCheckInterval = Duration(hours: 12);

  /// Built-in GitHub repository source for in-app updates.
  static const String defaultSourceUrl = 'kittuzzzzzzz/Dwani';

  final http.Client _client = http.Client();

  @visibleForTesting
  http.Client? debugClient;
  @visibleForTesting
  AppVersionInfo? debugCurrentVersion;
  @visibleForTesting
  TargetPlatform? debugPlatformOverride;
  @visibleForTesting
  Future<Directory> Function()? debugCacheDirectoryProvider;
  @visibleForTesting
  Future<void> Function(AppReleaseInfo release)? debugOnNotifyUpdateAvailable;
  @visibleForTesting
  Future<String?> Function(String filePath)? debugAuthenticodeStatusProvider;

  VoidCallback? onOpenUpdateSheetRequested;

  http.Client get _http => debugClient ?? _client;
  TargetPlatform get _platform =>
      debugPlatformOverride ?? defaultTargetPlatform;

  AppVersionInfo _currentVersion = const AppVersionInfo();
  AppUpdateStatus _status = AppUpdateStatus.idle;
  String _rawSourceInput = defaultSourceUrl;
  String _resolvedEndpointUrl = '';
  AppUpdateSourceType _sourceType = AppUpdateSourceType.unconfigured;
  bool _autoCheckEnabled = true;
  bool _updateNotificationsEnabled = true;
  String? _lastNotifiedVersion;
  String? _skippedVersion;
  int _lastCheckedAtMs = 0;

  AppReleaseInfo? _availableRelease;
  String? _downloadedFilePath;
  double _downloadProgress = 0.0;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  bool _incompatibleSignature = false;
  bool _cancelRequested = false;
  bool _configLoaded = false;
  bool _bannerDismissed = false;

  AppVersionInfo get currentVersion => _currentVersion;
  AppUpdateStatus get status => _status;
  String get rawSourceInput => _rawSourceInput;
  String get resolvedEndpointUrl => _resolvedEndpointUrl;
  AppUpdateSourceType get sourceType => _sourceType;
  bool get hasConfiguredSource =>
      _sourceType != AppUpdateSourceType.unconfigured &&
      _resolvedEndpointUrl.isNotEmpty;
  bool get autoCheckEnabled => _autoCheckEnabled;
  bool get updateNotificationsEnabled => _updateNotificationsEnabled;
  String? get lastNotifiedVersion => _lastNotifiedVersion;
  String? get skippedVersion => _skippedVersion;
  bool get isUpdateBannerDismissed => _bannerDismissed;
  DateTime? get lastCheckedAt => _lastCheckedAtMs > 0
      ? DateTime.fromMillisecondsSinceEpoch(_lastCheckedAtMs)
      : null;

  AppReleaseInfo? get availableRelease => _availableRelease;
  String? get downloadedFilePath => _downloadedFilePath;
  double get downloadProgress => _downloadProgress;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  String? get errorMessage => _errorMessage;
  bool get incompatibleSignature => _incompatibleSignature;
  bool get isSelfInstallSupported =>
      !kIsWeb && _platform != TargetPlatform.iOS;

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'openUpdateSheet') {
      onOpenUpdateSheetRequested?.call();
    }
    return null;
  }

  @visibleForTesting
  Future<void> debugHandleChannelCall(String method) async {
    await _handleMethodCall(MethodCall(method));
  }

  bool get hasUpdate =>
      _availableRelease != null &&
      (_status == AppUpdateStatus.available ||
          _status == AppUpdateStatus.downloading ||
          _status == AppUpdateStatus.readyToInstall ||
          _status == AppUpdateStatus.installing ||
          _status == AppUpdateStatus.needsInstallPermission);

  bool get isBusy =>
      _status == AppUpdateStatus.checking ||
      _status == AppUpdateStatus.downloading ||
      _status == AppUpdateStatus.installing;

  static ({String endpointUrl, AppUpdateSourceType type, String displayInput})
      normalizeSourceInput(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) {
      return (
        endpointUrl: '',
        type: AppUpdateSourceType.unconfigured,
        displayInput: '',
      );
    }

    // Shorthand: "owner/repo"
    final repoShorthand = RegExp(r'^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$');
    final shorthandMatch = repoShorthand.firstMatch(trimmed);
    if (shorthandMatch != null) {
      final owner = shorthandMatch.group(1)!;
      final repo = shorthandMatch.group(2)!;
      return (
        endpointUrl:
            'https://api.github.com/repos/$owner/$repo/releases/latest',
        type: AppUpdateSourceType.githubReleases,
        displayInput: '$owner/$repo',
      );
    }

    // HTTPS only: an explicit non-HTTPS scheme (e.g. http://) is rejected
    // outright rather than silently upgraded, so a plaintext manifest
    // source can never be configured. There is no localhost/dev exception:
    // no local update-server flow exists in this codebase, and a debug
    // build must not become a downgrade path. Scheme-less input is
    // treated as an HTTPS host/path.
    final schemeMatch =
        RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*)://').firstMatch(trimmed);
    final String withScheme;
    if (schemeMatch != null) {
      if (schemeMatch.group(1)!.toLowerCase() != 'https') {
        return (
          endpointUrl: '',
          type: AppUpdateSourceType.unconfigured,
          displayInput: trimmed,
        );
      }
      withScheme = trimmed;
    } else if (trimmed.startsWith('//')) {
      withScheme = 'https:$trimmed';
    } else {
      withScheme = 'https://$trimmed';
    }

    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.isEmpty) {
      return (
        endpointUrl: '',
        type: AppUpdateSourceType.unconfigured,
        displayInput: trimmed,
      );
    }

    final hostLower = uri.host.toLowerCase();
    final segments =
        uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();

    // GitHub web URL: https://github.com/owner/repo(/releases...)
    if (hostLower == 'github.com' || hostLower == 'www.github.com') {
      if (segments.length >= 2) {
        final owner = segments[0];
        final repo = segments[1].replaceAll(RegExp(r'\.git$'), '');
        return (
          endpointUrl:
              'https://api.github.com/repos/$owner/$repo/releases/latest',
          type: AppUpdateSourceType.githubReleases,
          displayInput: '$owner/$repo',
        );
      }
    }

    // GitHub API URL: https://api.github.com/repos/owner/repo/releases(/latest)
    if (hostLower == 'api.github.com' &&
        segments.length >= 4 &&
        segments[0] == 'repos') {
      final owner = segments[1];
      final repo = segments[2];
      final normalized =
          'https://api.github.com/repos/$owner/$repo/releases/latest';
      return (
        endpointUrl: normalized,
        type: AppUpdateSourceType.githubReleases,
        displayInput: '$owner/$repo',
      );
    }

    return (
      endpointUrl: uri.toString(),
      type: AppUpdateSourceType.customManifest,
      displayInput: uri.toString(),
    );
  }

  /// True only for an absolute HTTPS URL with a host. Used for the
  /// manifest endpoint, every redirect hop, and the download URL, for
  /// both GitHub and custom-manifest sources.
  static bool isHttpsUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty) return false;
    final uri = Uri.tryParse(raw.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }

  /// Normalizes a SHA-256 hex digest (optional `sha256:` prefix, any
  /// case) or returns null when missing/malformed. A null result means
  /// the update must be refused: checksum verification is mandatory,
  /// never optional.
  static String? normalizeSha256(String? raw) {
    var value = raw?.trim().toLowerCase() ?? '';
    if (value.startsWith('sha256:')) {
      value = value.substring('sha256:'.length).trim();
    }
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(value)) return null;
    return value;
  }

  /// True only when [file] exists and its SHA-256 equals the expected
  /// (valid) digest. Missing/malformed expected digest => false.
  static Future<bool> verifyFileSha256(
      File file, String? expectedSha256) async {
    final expected = normalizeSha256(expectedSha256);
    if (expected == null) return false;
    try {
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString().toLowerCase() == expected;
    } catch (_) {
      return false;
    }
  }

  /// Whether a Windows Authenticode status proves the file was modified
  /// after signing. Only `HashMismatch` is unambiguous tampering.
  /// Dwani's Windows releases are not Authenticode-signed (no signtool /
  /// certificate step in the installer build or release CI), so a
  /// legitimate installer reports `NotSigned`; `NotTrusted` can also be
  /// a self-signed or expired-cert build. Requiring `Valid` would break
  /// every real update, so HTTPS + mandatory SHA-256 (from the GitHub
  /// API digest / HTTPS manifest) is the authoritative integrity check
  /// and this is defense-in-depth against a tampered signed binary.
  /// Residual gap: a compromised manifest could pair a malicious
  /// unsigned exe with a matching hash; closing that needs signed
  /// Windows releases plus a pinned publisher check.
  static bool isTamperedAuthenticodeStatus(String? status) =>
      status?.trim().toLowerCase() == 'hashmismatch';

  /// GET that follows redirects manually so every hop is re-validated
  /// as HTTPS. The default client would silently follow an
  /// https -> http downgrade redirect, letting a network attacker
  /// supply both the manifest (with its hash) and the payload.
  Future<http.StreamedResponse> _sendHttpsGet(
    Uri uri,
    Map<String, String> headers, {
    required Duration timeout,
  }) async {
    var current = uri;
    for (var hop = 0; hop <= 5; hop++) {
      if (!isHttpsUrl(current.toString())) {
        throw FormatException(
          'Refusing non-HTTPS update URL: $current. '
          'Update sources and downloads must use HTTPS.',
        );
      }
      final request = http.Request('GET', current)
        ..headers.addAll(headers)
        ..followRedirects = false;
      final streamed = await _http.send(request).timeout(timeout);
      if (streamed.statusCode < 300 || streamed.statusCode >= 400) {
        return streamed;
      }
      final location = streamed.headers['location'];
      // Drain the redirect body so the connection can be released.
      try {
        await streamed.stream.drain<void>();
      } catch (_) {}
      if (location == null || location.trim().isEmpty) {
        throw HttpException(
          'Update server returned HTTP ${streamed.statusCode} '
          'without a redirect location.',
          uri: current,
        );
      }
      current = current.resolve(location.trim());
    }
    throw const FormatException('Too many redirects from update server.');
  }

  Future<void> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final savedSource = prefs.getString(_prefSourceUrl);
    final normalized = normalizeSourceInput(savedSource ?? defaultSourceUrl);
    _rawSourceInput = normalized.displayInput;
    _resolvedEndpointUrl = normalized.endpointUrl;
    _sourceType = normalized.type;

    _autoCheckEnabled = prefs.getBool(_prefAutoCheck) ?? true;
    _updateNotificationsEnabled =
        prefs.getBool(_prefUpdateNotifications) ?? true;
    _lastNotifiedVersion = prefs.getString(_prefNotifiedVersion);
    _skippedVersion = prefs.getString(_prefSkippedVersion);
    _lastCheckedAtMs = prefs.getInt(_prefLastCheckedAtMs) ?? 0;

    await refreshCurrentVersion();
    _configLoaded = true;
    notifyListeners();
  }

  Future<AppVersionInfo> refreshCurrentVersion() async {
    if (debugCurrentVersion != null) {
      _currentVersion = debugCurrentVersion!;
      return _currentVersion;
    }
    if (!kIsWeb &&
        (_platform == TargetPlatform.android ||
            _platform == TargetPlatform.iOS)) {
      try {
        final raw =
            await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
        if (raw != null) {
          final abisRaw = raw['supportedAbis'];
          final abis = abisRaw is List
              ? abisRaw.whereType<String>().toList()
              : const <String>[];
          _currentVersion = AppVersionInfo(
            versionName: (raw['versionName'] as String?)?.trim().isNotEmpty == true
                ? (raw['versionName'] as String).trim()
                : '1.4.0',
            buildNumber: (raw['versionCode'] as num?)?.toInt() ?? 11,
            packageName: (raw['packageName'] as String?) ??
                'com.music.dwani.dwani_music',
            supportedAbis: abis,
          );
          return _currentVersion;
        }
      } catch (_) {
        // Fallback to default version info when native channel is unavailable.
      }
    }
    _currentVersion = const AppVersionInfo();
    return _currentVersion;
  }

  Future<bool> setSourceUrl(String rawInput) async {
    final normalized = normalizeSourceInput(rawInput);
    final prefs = await SharedPreferences.getInstance();
    if (rawInput.trim().isEmpty) {
      await prefs.remove(_prefSourceUrl);
      _rawSourceInput = '';
      _resolvedEndpointUrl = '';
      _sourceType = AppUpdateSourceType.unconfigured;
      _availableRelease = null;
      _downloadedFilePath = null;
      _errorMessage = null;
      _incompatibleSignature = false;
      _status = AppUpdateStatus.idle;
      notifyListeners();
      return true;
    }

    if (normalized.type == AppUpdateSourceType.unconfigured ||
        normalized.endpointUrl.isEmpty) {
      return false;
    }

    await prefs.setString(_prefSourceUrl, normalized.displayInput);
    _rawSourceInput = normalized.displayInput;
    _resolvedEndpointUrl = normalized.endpointUrl;
    _sourceType = normalized.type;
    _availableRelease = null;
    _downloadedFilePath = null;
    _errorMessage = null;
    _incompatibleSignature = false;
    _status = AppUpdateStatus.idle;
    notifyListeners();
    return true;
  }

  Future<void> setAutoCheckEnabled(bool enabled) async {
    _autoCheckEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAutoCheck, enabled);
  }

  Future<void> setUpdateNotificationsEnabled(bool enabled) async {
    _updateNotificationsEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefUpdateNotifications, enabled);
    if (!enabled) {
      await cancelUpdateNotification();
    }
  }

  void dismissUpdateBanner() {
    if (_bannerDismissed) return;
    _bannerDismissed = true;
    notifyListeners();
  }

  Future<bool> consumePendingOpenUpdateSheet() async {
    if (kIsWeb || _platform != TargetPlatform.android) return false;
    try {
      final pending =
          await _channel.invokeMethod<bool>('consumePendingOpenUpdateSheet');
      return pending ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> notifyUpdateAvailable(
    AppReleaseInfo release, {
    bool force = false,
  }) async {
    if (!_updateNotificationsEnabled) return;
    final normalized = _normalizeVersionTag(release.versionName);
    if (!force &&
        _lastNotifiedVersion != null &&
        _normalizeVersionTag(_lastNotifiedVersion!) == normalized) {
      return;
    }

    if (debugOnNotifyUpdateAvailable != null) {
      await debugOnNotifyUpdateAvailable!(release);
      _lastNotifiedVersion = normalized;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefNotifiedVersion, normalized);
      return;
    }

    if (kIsWeb || _platform != TargetPlatform.android) return;
    try {
      final hasPerm =
          await BackgroundPlaybackService.instance.hasNotificationPermission();
      if (!hasPerm) {
        final granted = await BackgroundPlaybackService.instance
            .requestNotificationPermission();
        if (!granted) return;
      }
      final body = release.releaseNotes.trim().isNotEmpty
          ? release.releaseNotes.trim().split('\n').first.trim()
          : 'Spotune ${release.displayVersion} is ready to download. Tap to update.';
      final shown = await _channel.invokeMethod<bool>(
        'showUpdateAvailableNotification',
        {
          'versionName': release.displayVersion,
          'title': 'Spotune ${release.displayVersion} Available',
          'body': body,
        },
      );
      if (shown == true) {
        _lastNotifiedVersion = normalized;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefNotifiedVersion, normalized);
      }
    } catch (_) {}
  }

  Future<void> _notifyDownloadProgress(
    AppReleaseInfo release,
    int progressPercent,
  ) async {
    if (!_updateNotificationsEnabled) return;
    if (kIsWeb || _platform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>(
        'showUpdateDownloadProgressNotification',
        {
          'versionName': release.displayVersion,
          'progress': progressPercent.clamp(0, 100),
        },
      );
    } catch (_) {}
  }

  Future<void> _notifyUpdateReady(AppReleaseInfo release) async {
    if (!_updateNotificationsEnabled) return;
    if (kIsWeb || _platform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>(
        'showUpdateReadyNotification',
        {'versionName': release.displayVersion},
      );
    } catch (_) {}
  }

  Future<void> cancelUpdateNotification() async {
    if (kIsWeb || _platform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('cancelUpdateNotification');
    } catch (_) {}
  }

  Future<void> skipVersion(String versionName) async {
    _skippedVersion = versionName.trim();
    _bannerDismissed = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefSkippedVersion, _skippedVersion!);
    await cancelUpdateNotification();
    notifyListeners();
  }

  Future<void> clearSkippedVersion() async {
    _skippedVersion = null;
    _bannerDismissed = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefSkippedVersion);
    notifyListeners();
  }

  bool get shouldAutoCheckNow {
    if (!_autoCheckEnabled || !hasConfiguredSource) return false;
    if (_lastCheckedAtMs <= 0) return true;
    final elapsed = DateTime.now().millisecondsSinceEpoch - _lastCheckedAtMs;
    return elapsed >= autoCheckInterval.inMilliseconds;
  }

  Future<AppUpdateCheckResult> checkForUpdates({bool manual = true}) async {
    if (!_configLoaded) {
      await loadConfig();
    }

    if (!manual && !shouldAutoCheckNow) {
      return const AppUpdateCheckResult(updateAvailable: false);
    }

    if (!hasConfiguredSource) {
      if (manual) {
        _status = AppUpdateStatus.error;
        _errorMessage =
            'Set a GitHub repository (owner/repo) or JSON update manifest URL first.';
        notifyListeners();
      }
      return AppUpdateCheckResult(
        updateAvailable: false,
        message: _errorMessage,
      );
    }

    _status = AppUpdateStatus.checking;
    _errorMessage = null;
    _incompatibleSignature = false;
    notifyListeners();

    try {
      await refreshCurrentVersion();
      final uri = Uri.parse(_resolvedEndpointUrl);
      final headers = <String, String>{
        'User-Agent': 'Spotune-Music/${_currentVersion.versionName}',
        if (_sourceType == AppUpdateSourceType.githubReleases)
          'Accept': 'application/vnd.github+json',
      };

      if (!isHttpsUrl(_resolvedEndpointUrl)) {
        throw const FormatException(
          'Update source must use HTTPS. Plain-HTTP update sources are refused.',
        );
      }
      final streamed = await _sendHttpsGet(
        uri,
        headers,
        timeout: const Duration(seconds: 20),
      );
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Update server returned HTTP ${response.statusCode}',
          uri: uri,
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Update response is not a JSON object.');
      }

      final release = _sourceType == AppUpdateSourceType.githubReleases
          ? _parseGithubRelease(decoded)
          : _parseCustomManifest(decoded);

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      _lastCheckedAtMs = nowMs;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefLastCheckedAtMs, nowMs);

      if (release == null) {
        _availableRelease = null;
        _status = AppUpdateStatus.upToDate;
        notifyListeners();
        return const AppUpdateCheckResult(
          updateAvailable: false,
          message: 'No release metadata found.',
        );
      }

      final currentSemver = ParsedSemver.tryParse(
        _currentVersion.versionName,
        buildNumberOverride: _currentVersion.buildNumber,
      );
      final remoteSemver = ParsedSemver.tryParse(
        release.versionName,
        buildNumberOverride: release.buildNumber,
      );

      final isNewer = currentSemver != null &&
          remoteSemver != null &&
          remoteSemver.isNewerThan(currentSemver);

      if (!isNewer) {
        _availableRelease = null;
        _downloadedFilePath = null;
        _status = AppUpdateStatus.upToDate;
        unawaited(cancelUpdateNotification());
        notifyListeners();
        return AppUpdateCheckResult(
          updateAvailable: false,
          release: release,
          message: 'You are on the latest version (${_currentVersion.shortVersion}).',
        );
      }

      final isSkipped = !manual &&
          !release.mandatory &&
          _skippedVersion != null &&
          _skippedVersion!.isNotEmpty &&
          _normalizeVersionTag(_skippedVersion!) ==
              _normalizeVersionTag(release.versionName);

      _availableRelease = release;
      _bannerDismissed = false;

      // Check if already downloaded on disk
      final existingPath = await _findExistingDownloadedAsset(release);
      if (existingPath != null) {
        _downloadedFilePath = existingPath;
        final canInstall = await canRequestPackageInstalls();
        _status = canInstall
            ? AppUpdateStatus.readyToInstall
            : AppUpdateStatus.needsInstallPermission;
      } else {
        _downloadedFilePath = null;
        _status = AppUpdateStatus.available;
      }

      if (!isSkipped) {
        unawaited(notifyUpdateAvailable(release));
      }

      notifyListeners();
      return AppUpdateCheckResult(
        updateAvailable: true,
        skippedByUser: isSkipped,
        release: release,
      );
    } catch (e) {
      if (manual) {
        _status = AppUpdateStatus.error;
        _errorMessage = _friendlyError(e);
        notifyListeners();
      } else {
        _status = AppUpdateStatus.idle;
        notifyListeners();
      }
      return AppUpdateCheckResult(
        updateAvailable: false,
        message: _friendlyError(e),
      );
    }
  }

  Future<bool> downloadUpdate() async {
    final release = _availableRelease;
    final downloadUrl = release?.downloadUrl;
    if (release == null || downloadUrl == null || downloadUrl.isEmpty) {
      _status = AppUpdateStatus.error;
      _errorMessage = 'No compatible installer asset found for this platform.';
      notifyListeners();
      return false;
    }

    // Same enforcement for GitHub and custom-manifest sources: HTTPS
    // download URL and a well-formed SHA-256 are both mandatory. A
    // release without a checksum is refused before any bytes are
    // fetched, not installed unverified.
    if (!isHttpsUrl(downloadUrl)) {
      _status = AppUpdateStatus.error;
      _errorMessage =
          'Refusing update download over a non-HTTPS URL. '
          'Update downloads must use HTTPS.';
      notifyListeners();
      return false;
    }
    if (normalizeSha256(release.sha256) == null) {
      _status = AppUpdateStatus.error;
      _errorMessage =
          'Refusing update: release is missing a valid SHA-256 checksum, '
          'so the download cannot be verified.';
      notifyListeners();
      return false;
    }

    _cancelRequested = false;
    _status = AppUpdateStatus.downloading;
    _downloadProgress = 0.0;
    _downloadedBytes = 0;
    _totalBytes = release.assetSizeBytes ?? 0;
    _errorMessage = null;
    _incompatibleSignature = false;
    notifyListeners();

    IOSink? sink;
    File? tempFile;
    try {
      final dir = await _getUpdatesDirectory();
      final fileName = _sanitizeFileName(
        release.assetName ?? _inferFileName(release, downloadUrl),
      );
      final targetFile = File('${dir.path}/$fileName');
      tempFile = File('${targetFile.path}.part');
      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      final streamed = await _sendHttpsGet(
        Uri.parse(downloadUrl),
        {'User-Agent': 'Spotune-Music/${_currentVersion.versionName}'},
        timeout: const Duration(seconds: 30),
      );

      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw HttpException(
          'Download failed with HTTP ${streamed.statusCode}',
          uri: Uri.parse(downloadUrl),
        );
      }

      final contentLength = streamed.contentLength ?? _totalBytes;
      if (contentLength > 0) {
        _totalBytes = contentLength;
      }

      sink = tempFile.openWrite();
      var received = 0;
      var lastNotifyMs = 0;
      var lastNotifPct = -5;
      unawaited(_notifyDownloadProgress(release, 0));

      await for (final chunk in streamed.stream) {
        if (_cancelRequested) {
          throw const _DownloadCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;
        _downloadedBytes = received;
        if (_totalBytes > 0) {
          _downloadProgress = (received / _totalBytes).clamp(0.0, 1.0);
        }
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastNotifyMs >= 80) {
          lastNotifyMs = nowMs;
          notifyListeners();
          final pct = (_downloadProgress * 100).round();
          if (pct - lastNotifPct >= 5) {
            lastNotifPct = pct;
            unawaited(_notifyDownloadProgress(release, pct));
          }
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (received <= 0) {
        throw const FormatException('Downloaded update file is empty.');
      }

      // Verify APK ZIP magic header ("PK\x03\x04") on Android APKs
      if (fileName.toLowerCase().endsWith('.apk')) {
        final raf = await tempFile.open();
        try {
          final header = await raf.read(4);
          if (header.length < 4 ||
              header[0] != 0x50 ||
              header[1] != 0x4B ||
              header[2] != 0x03 ||
              header[3] != 0x04) {
            throw const FormatException(
              'Downloaded file is not a valid Android APK archive.',
            );
          }
        } finally {
          await raf.close();
        }
      }

      // Mandatory SHA-256 verification (presence/format already
      // enforced above; a mismatch discards the download).
      if (!await verifyFileSha256(tempFile, release.sha256)) {
        throw const FormatException(
          'Security verification failed: SHA-256 checksum mismatch.',
        );
      }

      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetFile.path);

      _downloadedFilePath = targetFile.path;
      _downloadProgress = 1.0;

      final canInstall = await canRequestPackageInstalls();
      _status = canInstall
          ? AppUpdateStatus.readyToInstall
          : AppUpdateStatus.needsInstallPermission;
      unawaited(_notifyUpdateReady(release));
      notifyListeners();
      return true;
    } on _DownloadCancelledException {
      await _cleanupTemp(sink, tempFile);
      _status = AppUpdateStatus.available;
      _downloadProgress = 0.0;
      _downloadedBytes = 0;
      unawaited(cancelUpdateNotification());
      notifyListeners();
      return false;
    } catch (e) {
      await _cleanupTemp(sink, tempFile);
      _status = AppUpdateStatus.error;
      _errorMessage = _friendlyError(e);
      unawaited(cancelUpdateNotification());
      notifyListeners();
      return false;
    }
  }

  void cancelDownload() {
    if (_status == AppUpdateStatus.downloading) {
      _cancelRequested = true;
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    if (kIsWeb || _platform != TargetPlatform.android) return true;
    try {
      final allowed = await _channel
          .invokeMethod<bool>('canRequestPackageInstalls');
      return allowed ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> openInstallPermissionSettings() async {
    if (kIsWeb || _platform != TargetPlatform.android) return true;
    try {
      final opened = await _channel
          .invokeMethod<bool>('openInstallPermissionSettings');
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshInstallPermissionStatus() async {
    if (_downloadedFilePath == null) return;
    if (_status != AppUpdateStatus.needsInstallPermission &&
        _status != AppUpdateStatus.readyToInstall) {
      return;
    }
    final canInstall = await canRequestPackageInstalls();
    final next = canInstall
        ? AppUpdateStatus.readyToInstall
        : AppUpdateStatus.needsInstallPermission;
    if (next != _status) {
      _status = next;
      notifyListeners();
    }
  }

  /// Authenticode status of a Windows exe via PowerShell, or null when
  /// it cannot be determined. The path is passed through the
  /// environment, never interpolated into the command string.
  Future<String?> _windowsAuthenticodeStatus(String filePath) async {
    if (debugAuthenticodeStatusProvider != null) {
      return debugAuthenticodeStatusProvider!(filePath);
    }
    try {
      final result = await Process.run(
        'powershell.exe',
        const [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r'(Get-AuthenticodeSignature -LiteralPath $env:DWANI_UPDATE_FILE).Status.ToString()',
        ],
        environment: {'DWANI_UPDATE_FILE': filePath},
      ).timeout(const Duration(seconds: 20));
      if (result.exitCode != 0) return null;
      final status = (result.stdout as String).trim();
      return status.isEmpty ? null : status;
    } catch (_) {
      return null;
    }
  }

  Future<bool> installDownloadedUpdate() async {
    final path = _downloadedFilePath;
    if (path == null || path.isEmpty || !await File(path).exists()) {
      _status = AppUpdateStatus.error;
      _errorMessage = 'Update installer file not found. Please download again.';
      _downloadedFilePath = null;
      notifyListeners();
      return false;
    }

    // Re-verify the on-disk file immediately before install: it may
    // have been cached by an earlier check or replaced/tampered with
    // since download, so size/existence alone is never trusted.
    final release = _availableRelease;
    if (release == null ||
        !await verifyFileSha256(File(path), release.sha256)) {
      _status = AppUpdateStatus.error;
      _errorMessage =
          'Security verification failed: downloaded update is missing a '
          'valid SHA-256 checksum or does not match it. '
          'Please download again.';
      _downloadedFilePath = null;
      notifyListeners();
      return false;
    }

    if (!kIsWeb && _platform == TargetPlatform.android) {
      _status = AppUpdateStatus.installing;
      _incompatibleSignature = false;
      notifyListeners();
      try {
        final res = await _channel.invokeMapMethod<String, dynamic>(
          'installApk',
          {'filePath': path},
        );
        final started = res?['started'] as bool? ?? false;
        final needsPermission = res?['needsPermission'] as bool? ?? false;
        final incompatibleSig =
            res?['incompatibleSignature'] as bool? ?? false;
        final error = res?['error'] as String?;

        if (needsPermission) {
          _status = AppUpdateStatus.needsInstallPermission;
          notifyListeners();
          return false;
        }
        if (started) {
          _status = AppUpdateStatus.readyToInstall;
          notifyListeners();
          return true;
        }
        _status = AppUpdateStatus.error;
        _incompatibleSignature = incompatibleSig;
        _errorMessage = error ?? 'Could not launch Android package installer.';
        notifyListeners();
        return false;
      } catch (e) {
        _status = AppUpdateStatus.error;
        _incompatibleSignature = false;
        _errorMessage = _friendlyError(e);
        notifyListeners();
        return false;
      }
    }

    if (!kIsWeb && _platform == TargetPlatform.windows) {
      // Defense-in-depth on top of the mandatory hash check above:
      // refuse an exe whose Authenticode signature proves post-signing
      // tampering. Unsigned (the current release state) is allowed;
      // see isTamperedAuthenticodeStatus. If the status cannot be
      // determined, the verified SHA-256 remains the gate.
      if (path.toLowerCase().endsWith('.exe')) {
        final sigStatus = await _windowsAuthenticodeStatus(path);
        if (isTamperedAuthenticodeStatus(sigStatus)) {
          _status = AppUpdateStatus.error;
          _errorMessage =
              'Security verification failed: update installer signature '
              'is invalid (file modified after signing). '
              'Please download again.';
          _downloadedFilePath = null;
          notifyListeners();
          return false;
        }
      }
      try {
        final lower = path.toLowerCase();
        if (lower.endsWith('.exe') || lower.endsWith('.msix')) {
          await Process.start(path, const [], mode: ProcessStartMode.detached);
        } else {
          await Process.start(
            'explorer.exe',
            ['/select,${path.replaceAll('/', '\\')}'],
            mode: ProcessStartMode.detached,
          );
        }
        _status = AppUpdateStatus.readyToInstall;
        notifyListeners();
        return true;
      } catch (e) {
        _status = AppUpdateStatus.error;
        _errorMessage = _friendlyError(e);
        notifyListeners();
        return false;
      }
    }

    return openReleasePage();
  }

  Future<bool> openReleasePage() async {
    final url = _availableRelease?.releasePageUrl ?? _availableRelease?.downloadUrl;
    if (url == null) return false;
    return openExternalUrl(url);
  }

  /// Opens an external HTTPS URL in the system browser.
  /// Non-HTTPS URLs are refused.
  Future<bool> openExternalUrl(String url) async {
    if (url.isEmpty || !isHttpsUrl(url)) return false;
    if (!kIsWeb &&
        (_platform == TargetPlatform.android ||
            _platform == TargetPlatform.iOS)) {
      try {
        final opened =
            await _channel.invokeMethod<bool>('openUrl', {'url': url});
        return opened ?? false;
      } catch (_) {
        return false;
      }
    }
    if (!kIsWeb && _platform == TargetPlatform.windows) {
      try {
        await Process.start(
          'cmd',
          ['/c', 'start', '', url],
          mode: ProcessStartMode.detached,
        );
        return true;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  AppReleaseInfo? _parseGithubRelease(Map<String, dynamic> json) {
    final tagName = (json['tag_name'] as String? ?? '').trim();
    final name = (json['name'] as String? ?? '').trim();
    final body = (json['body'] as String? ?? '').trim();
    final htmlUrl = (json['html_url'] as String?)?.trim();
    final publishedAtRaw = json['published_at'] as String?;
    final publishedAt =
        publishedAtRaw != null ? DateTime.tryParse(publishedAtRaw) : null;

    final versionSource = tagName.isNotEmpty ? tagName : name;
    final parsed = ParsedSemver.tryParse(versionSource);
    if (parsed == null) return null;

    final cleanVersion = _normalizeVersionTag(versionSource);
    final assetsRaw = json['assets'];
    final selectedAsset =
        assetsRaw is List ? _selectBestGithubAsset(assetsRaw) : null;

    String? sha = selectedAsset?.sha256;
    sha ??= _extractSha256FromBody(body);

    return AppReleaseInfo(
      versionName: cleanVersion,
      buildNumber: parsed.buildNumber > 0 ? parsed.buildNumber : null,
      tagName: tagName.isNotEmpty ? tagName : 'v$cleanVersion',
      title: name.isNotEmpty ? name : 'Spotune v$cleanVersion',
      releaseNotes: body,
      downloadUrl: selectedAsset?.downloadUrl,
      assetName: selectedAsset?.name,
      assetSizeBytes: selectedAsset?.sizeBytes,
      sha256: sha,
      releasePageUrl: htmlUrl,
      publishedAt: publishedAt,
      mandatory: body.toLowerCase().contains('[mandatory]'),
      sourceType: AppUpdateSourceType.githubReleases,
    );
  }

  AppReleaseInfo? _parseCustomManifest(Map<String, dynamic> json) {
    final rawVersion = (json['version'] as String? ??
            json['versionName'] as String? ??
            json['latestVersion'] as String? ??
            json['tag_name'] as String? ??
            '')
        .trim();
    if (rawVersion.isEmpty) return null;

    final buildNum = (json['buildNumber'] as num?)?.toInt() ??
        (json['versionCode'] as num?)?.toInt() ??
        (json['build'] as num?)?.toInt();

    final parsed = ParsedSemver.tryParse(
      rawVersion,
      buildNumberOverride: buildNum,
    );
    if (parsed == null) return null;

    String? downloadUrl;
    if (_platform == TargetPlatform.windows) {
      downloadUrl = (json['windowsUrl'] as String?)?.trim() ??
          (json['downloadUrl'] as String?)?.trim() ??
          (json['url'] as String?)?.trim();
    } else if (_platform == TargetPlatform.iOS) {
      downloadUrl = (json['iosUrl'] as String?)?.trim() ??
          (json['ipaUrl'] as String?)?.trim() ??
          (json['downloadUrl'] as String?)?.trim() ??
          (json['url'] as String?)?.trim();
    } else {
      downloadUrl = (json['apkUrl'] as String?)?.trim() ??
          (json['downloadUrl'] as String?)?.trim() ??
          (json['url'] as String?)?.trim();
    }

    final cleanVersion = _normalizeVersionTag(rawVersion);
    final releaseNotes = (json['releaseNotes'] as String? ??
            json['changelog'] as String? ??
            json['notes'] as String? ??
            json['body'] as String? ??
            '')
        .trim();

    final publishedRaw = json['publishedAt'] as String?;

    return AppReleaseInfo(
      versionName: cleanVersion,
      buildNumber: parsed.buildNumber > 0 ? parsed.buildNumber : buildNum,
      tagName: (json['tag_name'] as String?)?.trim() ?? 'v$cleanVersion',
      title: (json['title'] as String?)?.trim().isNotEmpty == true
          ? (json['title'] as String).trim()
          : 'Spotune v$cleanVersion',
      releaseNotes: releaseNotes,
      downloadUrl: downloadUrl?.isNotEmpty == true ? downloadUrl : null,
      assetName: (json['assetName'] as String?)?.trim(),
      assetSizeBytes: (json['sizeBytes'] as num?)?.toInt() ??
          (json['fileSizeBytes'] as num?)?.toInt(),
      sha256: (json['sha256'] as String?)?.trim() ??
          (json['checksum'] as String?)?.trim(),
      releasePageUrl: (json['releasePageUrl'] as String?)?.trim() ??
          (json['htmlUrl'] as String?)?.trim(),
      publishedAt:
          publishedRaw != null ? DateTime.tryParse(publishedRaw) : null,
      mandatory:
          (json['mandatory'] as bool?) ?? (json['forceUpdate'] as bool?) ?? false,
      sourceType: AppUpdateSourceType.customManifest,
    );
  }

  ({String downloadUrl, String name, int? sizeBytes, String? sha256})?
      _selectBestGithubAsset(List<dynamic> assets) {
    final candidates =
        <({String downloadUrl, String name, int? sizeBytes, String? sha256})>[];
    for (final raw in assets) {
      if (raw is! Map) continue;
      final name = (raw['name'] as String? ?? '').trim();
      final url = (raw['browser_download_url'] as String? ?? '').trim();
      if (name.isEmpty || url.isEmpty) continue;
      final size = (raw['size'] as num?)?.toInt();
      final digestRaw = (raw['digest'] as String? ?? '').trim();
      String? sha;
      if (digestRaw.toLowerCase().startsWith('sha256:')) {
        sha = digestRaw.substring(7).trim();
      }
      candidates.add((
        downloadUrl: url,
        name: name,
        sizeBytes: size,
        sha256: sha,
      ));
    }
    if (candidates.isEmpty) return null;

    if (_platform == TargetPlatform.windows) {
      for (final ext in const ['.msix', '.exe', '.zip']) {
        for (final asset in candidates) {
          if (asset.name.toLowerCase().endsWith(ext)) return asset;
        }
      }
      return null;
    }

    if (_platform == TargetPlatform.iOS) {
      for (final asset in candidates) {
        if (asset.name.toLowerCase().endsWith('.ipa')) return asset;
      }
      return null;
    }

    final apks = candidates
        .where((c) => c.name.toLowerCase().endsWith('.apk'))
        .toList();
    if (apks.isEmpty) return null;
    if (apks.length == 1) return apks.first;

    // Match device primary ABI first
    for (final abi in _currentVersion.supportedAbis) {
      final abiLower = abi.toLowerCase();
      final tokens = switch (abiLower) {
        'arm64-v8a' => const ['arm64-v8a', 'arm64', 'aarch64'],
        'armeabi-v7a' => const ['armeabi-v7a', 'armeabi', 'arm-v7a'],
        'x86_64' => const ['x86_64', 'x64'],
        'x86' => const ['x86'],
        _ => [abiLower],
      };
      for (final apk in apks) {
        final lowerName = apk.name.toLowerCase();
        if (tokens.any(lowerName.contains)) {
          return apk;
        }
      }
    }

    // Fallback to universal APK
    for (final apk in apks) {
      final lowerName = apk.name.toLowerCase();
      if (lowerName.contains('universal') || lowerName.contains('release')) {
        return apk;
      }
    }
    return apks.first;
  }

  static String? _extractSha256FromBody(String body) {
    final match = RegExp(
      r'sha[-_ ]?256\s*[:=]\s*([a-fA-F0-9]{64})',
      caseSensitive: false,
    ).firstMatch(body);
    return match?.group(1)?.toLowerCase();
  }

  static String _normalizeVersionTag(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1).trim();
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx >= 0) {
      v = v.substring(0, plusIdx).trim();
    }
    return v;
  }

  Future<Directory> _getUpdatesDirectory() async {
    final base = debugCacheDirectoryProvider != null
        ? await debugCacheDirectoryProvider!()
        : await getTemporaryDirectory();
    final dir = Directory('${base.path}/updates');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<String?> _findExistingDownloadedAsset(AppReleaseInfo release) async {
    try {
      final url = release.downloadUrl;
      if (url == null || url.isEmpty) return null;
      final dir = await _getUpdatesDirectory();
      final fileName = _sanitizeFileName(
        release.assetName ?? _inferFileName(release, url),
      );
      final file = File('${dir.path}/$fileName');
      if (!await file.exists()) return null;
      final len = await file.length();
      if (len <= 0) return null;
      if (release.assetSizeBytes != null &&
          release.assetSizeBytes! > 0 &&
          len != release.assetSizeBytes!) {
        return null;
      }
      // A cached file is only trusted when its SHA-256 matches the
      // release checksum; matching size alone proves nothing. A
      // mismatching cache entry is deleted so it can never be
      // installed later.
      if (normalizeSha256(release.sha256) == null) return null;
      if (!await verifyFileSha256(file, release.sha256)) {
        try {
          await file.delete();
        } catch (_) {}
        return null;
      }
      return file.path;
    } catch (_) {
      return null;
    }
  }

  String _inferFileName(AppReleaseInfo release, String url) {
    final uri = Uri.tryParse(url);
    final last = uri?.pathSegments.isNotEmpty == true
        ? uri!.pathSegments.last.trim()
        : '';
    if (last.isNotEmpty && last.contains('.')) return last;
    final ext = switch (_platform) {
      TargetPlatform.windows => 'exe',
      TargetPlatform.iOS => 'ipa',
      _ => 'apk',
    };
    return 'dwani-${release.versionName}.$ext';
  }

  String _sanitizeFileName(String name) =>
      name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  Future<void> _cleanupTemp(IOSink? sink, File? tempFile) async {
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (tempFile != null && await tempFile.exists()) {
        await tempFile.delete();
      }
    } catch (_) {}
  }

  String _friendlyError(Object e) {
    if (e is TimeoutException) {
      return 'Connection timed out while contacting update server.';
    }
    if (e is SocketException) {
      return 'Network unavailable. Check your internet connection.';
    }
    if (e is HttpException) {
      return e.message;
    }
    if (e is FormatException) {
      return e.message;
    }
    return e.toString();
  }

  @visibleForTesting
  void debugResetState() {
    _currentVersion = const AppVersionInfo();
    _status = AppUpdateStatus.idle;
    _rawSourceInput = defaultSourceUrl;
    _resolvedEndpointUrl = '';
    _sourceType = AppUpdateSourceType.unconfigured;
    _autoCheckEnabled = true;
    _skippedVersion = null;
    _lastCheckedAtMs = 0;
    _availableRelease = null;
    _downloadedFilePath = null;
    _downloadProgress = 0.0;
    _downloadedBytes = 0;
    _totalBytes = 0;
    _errorMessage = null;
    _incompatibleSignature = false;
    _cancelRequested = false;
    _configLoaded = false;
    debugAuthenticodeStatusProvider = null;
    notifyListeners();
  }
}

class _DownloadCancelledException implements Exception {
  const _DownloadCancelledException();
}
