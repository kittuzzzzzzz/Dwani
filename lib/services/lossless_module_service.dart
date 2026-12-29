import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import 'secure_secret_store.dart';
import 'ytmusic_service.dart';
import 'loudness_normalization.dart';

class LosslessModuleTestResult {
  final bool ok;
  final String message;

  const LosslessModuleTestResult({
    required this.ok,
    required this.message,
  });
}

/// Configurable Hi-Res lossless audio resolver module (FLAC / ALAC / WAV).
///
/// Queries a user-configured HTTP(S) module endpoint for lossless streams and
/// returns `null` on miss/error so callers seamlessly fall back to YouTube Music.
class LosslessModuleService {
  LosslessModuleService._();
  static final LosslessModuleService instance = LosslessModuleService._();

  static const String clientTag = 'LOSSLESS_MODULE';
  static const String defaultModuleName = 'Hi-Res Lossless Module';

  static const String _prefEnabled = 'dwani_lossless_module_enabled';
  static const String _prefName = 'dwani_lossless_module_name';
  static const String _prefEndpointUrl = 'dwani_lossless_module_url';
  static const String _prefAuthHeader = 'dwani_lossless_module_auth';

  final http.Client _client = http.Client();
  @visibleForTesting
  http.Client? debugClient;

  bool _enabled = false;
  String _moduleName = defaultModuleName;
  String _endpointUrl = '';
  String _authHeader = '';

  final Map<String, _CachedModuleStream> _streamCache = {};

  http.Client get _http => debugClient ?? _client;

  bool get enabled => _enabled;
  String get moduleName => _moduleName;
  String get endpointUrl => _endpointUrl;
  String get authHeader => _authHeader;

  bool get hasValidUrl => isValidHttpUrl(_endpointUrl);
  bool get isConfigured => _enabled && hasValidUrl;

  @visibleForTesting
  void debugResetState() {
    _enabled = false;
    _moduleName = defaultModuleName;
    _endpointUrl = '';
    _authHeader = '';
    _streamCache.clear();
  }

  static bool isValidHttpUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final sanitized = trimmed
        .replaceAll('{videoId}', 'id')
        .replaceAll('{title}', 'title')
        .replaceAll('{artist}', 'artist')
        .replaceAll('{album}', 'album')
        .replaceAll('{query}', 'query')
        .replaceAll('{format}', 'flac')
        .replaceAll('{quality}', 'lossless');
    final uri = Uri.tryParse(sanitized);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static String normalizeEndpointUrl(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return '';
    var url = trimmed;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    return url;
  }

  static Map<String, String> buildAuthHeaders(String rawAuth) {
    final trimmed = rawAuth.trim();
    if (trimmed.isEmpty) return const {};
    final colonIdx = trimmed.indexOf(':');
    if (colonIdx > 0 && !trimmed.toLowerCase().startsWith('http')) {
      final headerName = trimmed.substring(0, colonIdx).trim();
      final headerVal = trimmed.substring(colonIdx + 1).trim();
      if (headerName.isNotEmpty && headerVal.isNotEmpty && !headerName.contains(' ')) {
        return {headerName: headerVal};
      }
    }
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('bearer ') || lower.startsWith('basic ')) {
      return {'Authorization': trimmed};
    }
    return {'Authorization': 'Bearer $trimmed'};
  }

  Future<void> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_prefEnabled) ?? false;
    final savedName = (prefs.getString(_prefName) ?? '').trim();
    _moduleName = savedName.isNotEmpty ? savedName : defaultModuleName;
    _endpointUrl = normalizeEndpointUrl(prefs.getString(_prefEndpointUrl));
    _authHeader =
        (await SecureSecretStore.instance
                    .readMigrating(_prefAuthHeader, prefs) ??
                '')
            .trim();
  }

  Future<void> saveConfig({
    bool? enabled,
    String? moduleName,
    String? endpointUrl,
    String? authHeader,
  }) async {
    if (enabled != null) _enabled = enabled;
    if (moduleName != null) {
      final cleaned = moduleName.trim();
      _moduleName = cleaned.isNotEmpty ? cleaned : defaultModuleName;
    }
    if (endpointUrl != null) {
      _endpointUrl = normalizeEndpointUrl(endpointUrl);
    }
    if (authHeader != null) {
      _authHeader = authHeader.trim();
    }
    _streamCache.clear();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefEnabled, _enabled);
    await prefs.setString(_prefName, _moduleName);
    if (_endpointUrl.isEmpty) {
      await prefs.remove(_prefEndpointUrl);
    } else {
      await prefs.setString(_prefEndpointUrl, _endpointUrl);
    }
    if (_authHeader.isEmpty) {
      await SecureSecretStore.instance.delete(_prefAuthHeader, prefs: prefs);
    } else {
      await SecureSecretStore.instance
          .write(_prefAuthHeader, _authHeader, prefs: prefs);
    }
  }

  Future<void> clearConfig() async {
    await saveConfig(
      enabled: false,
      moduleName: defaultModuleName,
      endpointUrl: '',
      authHeader: '',
    );
  }

  void invalidateStreamCache([String? videoId]) {
    if (videoId == null) {
      _streamCache.clear();
      return;
    }
    _streamCache.removeWhere((k, _) => k.startsWith('$videoId|'));
  }

  Uri buildRequestUri(
    SongItem song, {
    AudioFormatPreference format = AudioFormatPreference.auto,
    AudioQualityTier quality = AudioQualityTier.lossless,
  }) {
    final raw = _endpointUrl.trim();
    final hasTemplate = raw.contains('{videoId}') ||
        raw.contains('{title}') ||
        raw.contains('{artist}') ||
        raw.contains('{album}') ||
        raw.contains('{query}') ||
        raw.contains('{format}') ||
        raw.contains('{quality}');

    if (hasTemplate) {
      final queryText = '${song.title} ${song.artistText}'.trim();
      final substituted = raw
          .replaceAll('{videoId}', Uri.encodeComponent(song.videoId))
          .replaceAll('{title}', Uri.encodeComponent(song.title))
          .replaceAll('{artist}', Uri.encodeComponent(song.artistText))
          .replaceAll('{album}', Uri.encodeComponent(song.album?.name ?? ''))
          .replaceAll('{query}', Uri.encodeComponent(queryText))
          .replaceAll('{format}', Uri.encodeComponent(format.name))
          .replaceAll('{quality}', Uri.encodeComponent(quality.name));
      return Uri.parse(substituted);
    }

    final base = Uri.parse(raw);
    final params = <String, String>{
      ...base.queryParameters,
      'videoId': song.videoId,
      'title': song.title,
      if (song.artistText.isNotEmpty) 'artist': song.artistText,
      if (song.album != null && song.album!.name.isNotEmpty)
        'album': song.album!.name,
      'format': format.name,
      'quality': quality.name,
      'lossless': 'true',
    };
    return base.replace(queryParameters: params);
  }

  Future<AudioStreamInfo?> resolveStream(
    SongItem song, {
    AudioQualityTier quality = AudioQualityTier.lossless,
    AudioFormatPreference format = AudioFormatPreference.auto,
    bool forceRefresh = false,
  }) async {
    if (!isConfigured) return null;

    final cacheKey = '${song.videoId}|${quality.name}|${format.name}';
    if (!forceRefresh) {
      final cached = _streamCache[cacheKey];
      if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
        return cached.info.copyWith(fromCache: true);
      }
    } else {
      _streamCache.remove(cacheKey);
    }

    try {
      final requestUri = buildRequestUri(
        song,
        format: format,
        quality: quality,
      );
      final authHeaders = buildAuthHeaders(_authHeader);
      final reqHeaders = <String, String>{
        'Accept': 'application/json, audio/*;q=0.9',
        ...authHeaders,
      };

      final resp = await _http
          .get(requestUri, headers: reqHeaders)
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return null;
      }

      final contentType =
          (resp.headers['content-type'] ?? '').split(';').first.trim().toLowerCase();
      if (_isDirectAudioContentType(contentType, requestUri.path)) {
        final directInfo = AudioStreamInfo(
          url: requestUri.toString(),
          headers: authHeaders,
          mimeType: contentType.isNotEmpty
              ? contentType
              : _inferMimeType(null, null, requestUri.toString()),
          codec: _inferCodecFromMimeOrPath(contentType, requestUri.path),
          clientTag: clientTag,
        );
        _streamCache[cacheKey] = _CachedModuleStream(
          info: directInfo,
          expiresAt: DateTime.now().add(const Duration(minutes: 15)),
        );
        return directInfo;
      }

      final decoded = jsonDecode(resp.body);
      final candidates = _extractCandidates(
        decoded,
        requestUri: requestUri,
        moduleAuthHeaders: authHeaders,
      );
      if (candidates.isEmpty) return null;

      candidates.sort(
        (a, b) => _scoreCandidate(b, format: format, quality: quality)
            .compareTo(_scoreCandidate(a, format: format, quality: quality)),
      );

      for (final candidate in candidates.take(3)) {
        final reachable = await _probeStream(
          candidate.url,
          headers: candidate.headers,
        );
        if (reachable) {
          final info = candidate.toAudioStreamInfo();
          _streamCache[cacheKey] = _CachedModuleStream(
            info: info,
            expiresAt: DateTime.now().add(const Duration(minutes: 15)),
          );
          return info;
        }
      }
    } catch (_) {
      return null;
    }

    return null;
  }

  Future<LosslessModuleTestResult> testConnection({
    String? endpointUrlOverride,
    String? authHeaderOverride,
  }) async {
    final normalizedUrl = normalizeEndpointUrl(endpointUrlOverride ?? _endpointUrl);
    if (!isValidHttpUrl(normalizedUrl)) {
      return const LosslessModuleTestResult(
        ok: false,
        message: 'Enter a valid http:// or https:// module endpoint URL.',
      );
    }

    final savedUrl = _endpointUrl;
    final savedAuth = _authHeader;
    try {
      final tempUri = _buildTestUri(normalizedUrl);
      final headers = <String, String>{
        'Accept': 'application/json, audio/*;q=0.9',
        ...buildAuthHeaders(authHeaderOverride ?? savedAuth),
      };
      final resp = await _http
          .get(tempUri, headers: headers)
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return LosslessModuleTestResult(
          ok: true,
          message: 'Module reachable (HTTP ${resp.statusCode}).',
        );
      }
      if (resp.statusCode == 404) {
        return const LosslessModuleTestResult(
          ok: true,
          message: 'Server reachable (HTTP 404 on test track query).',
        );
      }
      return LosslessModuleTestResult(
        ok: false,
        message: 'Module returned HTTP ${resp.statusCode}.',
      );
    } on TimeoutException {
      return const LosslessModuleTestResult(
        ok: false,
        message: 'Connection timed out after 6 seconds.',
      );
    } catch (e) {
      return LosslessModuleTestResult(
        ok: false,
        message: 'Connection failed: $e',
      );
    } finally {
      _endpointUrl = savedUrl;
      _authHeader = savedAuth;
    }
  }

  Uri _buildTestUri(String normalizedUrl) {
    const probeSong = SongItem(
      videoId: 'dwani_probe',
      title: 'Test',
      artists: [ArtistRef(name: 'Spotune')],
      thumbnailUrl: '',
    );
    final prev = _endpointUrl;
    _endpointUrl = normalizedUrl;
    try {
      return buildRequestUri(
        probeSong,
        format: AudioFormatPreference.flac,
        quality: AudioQualityTier.lossless,
      );
    } finally {
      _endpointUrl = prev;
    }
  }

  static bool _isDirectAudioContentType(String contentType, String path) {
    if (contentType.startsWith('audio/')) return true;
    if (contentType == 'application/flac' ||
        contentType == 'application/x-flac' ||
        contentType == 'application/ogg') {
      return true;
    }
    if (contentType == 'application/octet-stream') {
      final lowerPath = path.toLowerCase();
      return lowerPath.endsWith('.flac') ||
          lowerPath.endsWith('.wav') ||
          lowerPath.endsWith('.alac') ||
          lowerPath.endsWith('.m4a') ||
          lowerPath.endsWith('.aiff');
    }
    return false;
  }

  List<_ModuleStreamCandidate> _extractCandidates(
    dynamic decoded, {
    required Uri requestUri,
    required Map<String, String> moduleAuthHeaders,
  }) {
    dynamic payload = decoded;
    if (payload is Map<String, dynamic>) {
      if (payload['data'] is Map || payload['data'] is List) {
        final hasDirect = _hasStreamKeys(payload);
        if (!hasDirect) {
          payload = payload['data'];
        }
      } else if (payload['result'] is Map || payload['result'] is List) {
        final hasDirect = _hasStreamKeys(payload);
        if (!hasDirect) {
          payload = payload['result'];
        }
      }
    }

    final candidates = <_ModuleStreamCandidate>[];

    void addFromMap(Map<String, dynamic> map, {String? formatHint}) {
      final rawUrl = (map['url'] ??
              map['streamUrl'] ??
              map['stream_url'] ??
              map['audioUrl'] ??
              map['audio_url'] ??
              map['downloadUrl'] ??
              map['download_url'] ??
              map['src'])
          ?.toString()
          .trim();
      if (rawUrl == null || rawUrl.isEmpty) return;

      final resolvedUri = requestUri.resolve(rawUrl);
      if (resolvedUri.scheme != 'http' && resolvedUri.scheme != 'https') {
        return;
      }

      final rawFormat =
          (map['format'] ?? map['container'] ?? formatHint)?.toString().trim();
      final rawCodec =
          (map['codec'] ?? map['audioCodec'] ?? map['audio_codec'])
              ?.toString()
              .trim();
      final rawMime =
          (map['mimeType'] ?? map['mime_type'] ?? map['contentType'] ?? map['content_type'])
              ?.toString()
              .trim();

      final effectiveCodec =
          (rawCodec != null && rawCodec.isNotEmpty)
              ? rawCodec
              : _inferCodecFromFormat(rawFormat);
      final mimeType = (rawMime != null && rawMime.isNotEmpty)
          ? rawMime
          : _inferMimeType(rawFormat, effectiveCodec, resolvedUri.path);

      final bitDepth = _parseInt(
        map['bitDepth'] ?? map['bit_depth'] ?? map['bitsPerSample'] ?? map['bits_per_sample'],
      );
      final rawSampleRate = _parseInt(
        map['sampleRateHz'] ??
            map['sample_rate_hz'] ??
            map['sampleRate'] ??
            map['sample_rate'],
      );
      final sampleRateHz = rawSampleRate == null
          ? null
          : (rawSampleRate > 0 && rawSampleRate < 1000
              ? rawSampleRate * 1000
              : rawSampleRate);

      int? bitrateBps = _parseInt(
        map['bitrateBps'] ?? map['bitrate_bps'] ?? map['bitrate'],
      );
      final kbpsVal = _parseInt(map['kbps']);
      if (bitrateBps == null && kbpsVal != null && kbpsVal > 0) {
        bitrateBps = kbpsVal * 1000;
      } else if (bitrateBps != null && bitrateBps > 0 && bitrateBps < 10000) {
        bitrateBps = bitrateBps * 1000;
      }

      final channels =
          _parseInt(map['channels'] ?? map['audioChannels'] ?? map['audio_channels']) ??
              2;

      // Optional integrated loudness (dB above the -14 LUFS-ish
      // reference, same convention as YouTube's loudnessDb). Modules
      // that don't report it simply don't normalize.
      final loudnessDb = LoudnessNormalization.parseLoudnessDb(
        map['loudnessDb'] ??
            map['loudness_db'] ??
            map['integratedLoudnessDb'] ??
            map['integrated_loudness_db'],
      );

      final headers = <String, String>{};
      if (resolvedUri.host == requestUri.host &&
          resolvedUri.port == requestUri.port) {
        headers.addAll(moduleAuthHeaders);
      }
      final rawHeaders = map['headers'];
      if (rawHeaders is Map) {
        rawHeaders.forEach((k, v) {
          final key = k.toString().trim();
          final val = v.toString().trim();
          if (key.isNotEmpty && val.isNotEmpty) {
            headers[key] = val;
          }
        });
      }

      candidates.add(
        _ModuleStreamCandidate(
          url: resolvedUri.toString(),
          headers: headers,
          mimeType: mimeType,
          codec: effectiveCodec,
          bitDepth: bitDepth,
          sampleRateHz: sampleRateHz,
          bitrateBps: bitrateBps,
          channels: channels,
          loudnessDb: loudnessDb,
        ),
      );
    }

    if (payload is List) {
      for (final item in payload) {
        if (item is Map<String, dynamic>) {
          addFromMap(item);
        }
      }
    } else if (payload is Map<String, dynamic>) {
      final list = payload['streams'] ??
          payload['formats'] ??
          payload['sources'] ??
          payload['results'];
      if (list is List) {
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            addFromMap(item);
          }
        }
      }
      // Also support direct object fields
      addFromMap(payload);

      // Also support format-keyed maps, e.g. {"flac": "...", "alac": {"url": "..."}}
      for (final key in const ['flac', 'alac', 'wav', 'pcm', 'aac', 'opus']) {
        final val = payload[key];
        if (val is String && val.trim().isNotEmpty) {
          addFromMap({'url': val, 'format': key}, formatHint: key);
        } else if (val is Map<String, dynamic>) {
          addFromMap(val, formatHint: key);
        }
      }
    }

    return candidates;
  }

  static bool _hasStreamKeys(Map<String, dynamic> map) {
    const keys = [
      'url',
      'streamUrl',
      'stream_url',
      'audioUrl',
      'audio_url',
      'downloadUrl',
      'download_url',
      'src',
      'streams',
      'formats',
      'sources',
      'flac',
      'alac',
      'wav',
    ];
    return keys.any(map.containsKey);
  }

  static int? _parseInt(dynamic val) {
    if (val == null) return null;
    if (val is int) return val;
    if (val is num) return val.round();
    final str = val.toString().trim();
    if (str.isEmpty) return null;
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(str);
    if (match == null) return null;
    final parsed = double.tryParse(match.group(0)!);
    return parsed?.round();
  }

  static String? _inferCodecFromFormat(String? format) {
    final f = (format ?? '').toLowerCase();
    if (f.contains('flac')) return 'flac';
    if (f.contains('alac')) return 'alac';
    if (f.contains('wav') || f.contains('pcm')) return 'pcm';
    if (f.contains('opus')) return 'opus';
    if (f.contains('aac') || f.contains('m4a')) return 'mp4a.40.2';
    return null;
  }

  static String? _inferCodecFromMimeOrPath(String mime, String path) {
    final m = mime.toLowerCase();
    final p = path.toLowerCase();
    if (m.contains('flac') || p.endsWith('.flac')) return 'flac';
    if (m.contains('alac') || p.endsWith('.alac')) return 'alac';
    if (m.contains('wav') || m.contains('pcm') || p.endsWith('.wav')) {
      return 'pcm';
    }
    return null;
  }

  static String _inferMimeType(String? format, String? codec, String path) {
    final f = (format ?? '').toLowerCase();
    final c = (codec ?? '').toLowerCase();
    final p = path.toLowerCase();
    if (f.contains('flac') || c.contains('flac') || p.endsWith('.flac')) {
      return 'audio/flac';
    }
    if (f.contains('alac') || c.contains('alac') || p.endsWith('.alac')) {
      return 'audio/mp4';
    }
    if (f.contains('wav') ||
        f.contains('pcm') ||
        c.contains('pcm') ||
        p.endsWith('.wav')) {
      return 'audio/wav';
    }
    if (f.contains('opus') || c.contains('opus') || p.endsWith('.opus') || p.endsWith('.webm')) {
      return 'audio/webm';
    }
    if (f.contains('mp3') || p.endsWith('.mp3')) {
      return 'audio/mpeg';
    }
    return 'audio/mp4';
  }

  static int _scoreCandidate(
    _ModuleStreamCandidate c, {
    required AudioFormatPreference format,
    required AudioQualityTier quality,
  }) {
    final mime = (c.mimeType ?? '').toLowerCase();
    final codec = (c.codec ?? '').toLowerCase();
    final path = (Uri.tryParse(c.url)?.path ?? '').toLowerCase();

    final isFlac = mime.contains('flac') || codec.contains('flac') || path.endsWith('.flac');
    final isAlac = mime.contains('alac') || codec.contains('alac') || path.endsWith('.alac');
    final isWav = mime.contains('wav') ||
        mime.contains('pcm') ||
        codec.contains('pcm') ||
        path.endsWith('.wav');
    final isOpus = mime.contains('opus') || codec.contains('opus') || path.endsWith('.opus');
    final isAac = !isAlac &&
        (mime.contains('aac') ||
            mime.contains('mp4') ||
            codec.contains('mp4a') ||
            codec.contains('aac'));

    var score = 0;
    if (format == AudioFormatPreference.flac && isFlac) score += 50000000;
    if (format == AudioFormatPreference.alac && isAlac) score += 50000000;
    if (format == AudioFormatPreference.wav && isWav) score += 50000000;
    if (format == AudioFormatPreference.aac && isAac) score += 50000000;
    if (format == AudioFormatPreference.opus && isOpus) score += 50000000;

    if (isFlac) {
      score += 20000000;
    } else if (isAlac) {
      score += 18000000;
    } else if (isWav) {
      score += 16000000;
    } else if (isAac) {
      score += 5000000;
    } else if (isOpus) {
      score += 4000000;
    }

    score += (c.bitDepth ?? 16) * 100000;
    score += (c.sampleRateHz ?? 44100) * 10;
    final kbps = (c.bitrateBps ?? 0) ~/ 1000;
    if (quality == AudioQualityTier.standard && format == AudioFormatPreference.auto) {
      score -= (kbps - 320).abs();
    } else {
      score += kbps;
    }
    return score;
  }

  Future<bool> _probeStream(
    String url, {
    required Map<String, String> headers,
  }) async {
    Future<int> sendCheck(Map<String, String> extraHeaders) async {
      final req = http.Request('GET', Uri.parse(url));
      req.headers.addAll(headers);
      req.headers.addAll(extraHeaders);
      final resp = await _http.send(req).timeout(const Duration(seconds: 4));
      final code = resp.statusCode;
      final sub = resp.stream.listen((_) {});
      await sub.cancel();
      return code;
    }

    try {
      final rangedCode = await sendCheck(const {'Range': 'bytes=0-1'});
      if (rangedCode >= 200 && rangedCode < 300) return true;
      if (rangedCode == 416 || rangedCode == 400 || rangedCode == 501) {
        final fullCode = await sendCheck(const {});
        return fullCode >= 200 && fullCode < 300;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}

class _ModuleStreamCandidate {
  final String url;
  final Map<String, String> headers;
  final String? mimeType;
  final String? codec;
  final int? bitDepth;
  final int? sampleRateHz;
  final int? bitrateBps;
  final int? channels;
  final double? loudnessDb;

  const _ModuleStreamCandidate({
    required this.url,
    required this.headers,
    this.mimeType,
    this.codec,
    this.bitDepth,
    this.sampleRateHz,
    this.bitrateBps,
    this.channels,
    this.loudnessDb,
  });

  AudioStreamInfo toAudioStreamInfo() {
    return AudioStreamInfo(
      url: url,
      headers: headers,
      mimeType: mimeType,
      bitrateBps: bitrateBps,
      sampleRateHz: sampleRateHz,
      bitDepth: bitDepth,
      channels: channels,
      codec: codec,
      clientTag: LosslessModuleService.clientTag,
      loudnessDb: loudnessDb,
    );
  }
}

class _CachedModuleStream {
  final AudioStreamInfo info;
  final DateTime expiresAt;
  const _CachedModuleStream({
    required this.info,
    required this.expiresAt,
  });
}
