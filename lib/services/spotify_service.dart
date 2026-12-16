import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class SpotifyUserProfile {
  final String id;
  final String displayName;
  final String email;
  final String avatarUrl;
  final String product;

  const SpotifyUserProfile({
    required this.id,
    required this.displayName,
    this.email = '',
    this.avatarUrl = '',
    this.product = 'free',
  });

  bool get isPremium => product.toLowerCase() == 'premium';

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'email': email,
        'avatarUrl': avatarUrl,
        'product': product,
      };

  factory SpotifyUserProfile.fromJson(Map<String, dynamic> json) {
    return SpotifyUserProfile(
      id: json['id'] as String? ?? '',
      displayName: json['displayName'] as String? ?? 'Spotify User',
      email: json['email'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      product: json['product'] as String? ?? 'free',
    );
  }

  factory SpotifyUserProfile.fromWebApi(Map<String, dynamic> json) {
    final images = json['images'] as List<dynamic>? ?? const [];
    final firstImg = images.isNotEmpty && images.first is Map
        ? (images.first as Map)['url'] as String? ?? ''
        : '';
    return SpotifyUserProfile(
      id: json['id'] as String? ?? '',
      displayName: (json['display_name'] as String?)?.trim().isNotEmpty == true
          ? json['display_name'] as String
          : (json['id'] as String? ?? 'Spotify User'),
      email: json['email'] as String? ?? '',
      avatarUrl: firstImg,
      product: json['product'] as String? ?? 'free',
    );
  }
}

class SpotifyPlaylistItem {
  final String id;
  final String uri;
  final String name;
  final String description;
  final String ownerName;
  final int trackCount;
  final String imageUrl;

  const SpotifyPlaylistItem({
    required this.id,
    required this.uri,
    required this.name,
    this.description = '',
    this.ownerName = '',
    this.trackCount = 0,
    this.imageUrl = '',
  });

  factory SpotifyPlaylistItem.fromWebApi(Map<String, dynamic> json) {
    final images = json['images'] as List<dynamic>? ?? const [];
    final imageUrl = images.isNotEmpty && images.first is Map
        ? (images.first as Map)['url'] as String? ?? ''
        : '';
    final owner = json['owner'] as Map<String, dynamic>?;
    final tracks = json['tracks'] as Map<String, dynamic>?;
    return SpotifyPlaylistItem(
      id: json['id'] as String? ?? '',
      uri: json['uri'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled Playlist',
      description: json['description'] as String? ?? '',
      ownerName: owner?['display_name'] as String? ?? '',
      trackCount: (tracks?['total'] as num?)?.toInt() ?? 0,
      imageUrl: imageUrl,
    );
  }
}

class SpotifyTrackItem {
  final String id;
  final String uri;
  final String title;
  final String artists;
  final String albumName;
  final int durationMs;
  final String imageUrl;
  final bool isExplicit;

  const SpotifyTrackItem({
    required this.id,
    required this.uri,
    required this.title,
    required this.artists,
    this.albumName = '',
    this.durationMs = 0,
    this.imageUrl = '',
    this.isExplicit = false,
  });

  String get formattedDuration {
    if (durationMs <= 0) return '';
    final totalSec = durationMs ~/ 1000;
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String get searchQuery => '$title $artists'.trim();

  factory SpotifyTrackItem.fromWebApi(Map<String, dynamic> json) {
    final rawArtists = json['artists'] as List<dynamic>? ?? const [];
    final artistNames = rawArtists
        .whereType<Map>()
        .map((a) => a['name'] as String? ?? '')
        .where((n) => n.isNotEmpty)
        .join(', ');
    final album = json['album'] as Map<String, dynamic>?;
    final images = album?['images'] as List<dynamic>? ?? const [];
    final imageUrl = images.isNotEmpty && images.first is Map
        ? (images.first as Map)['url'] as String? ?? ''
        : '';
    return SpotifyTrackItem(
      id: json['id'] as String? ?? '',
      uri: json['uri'] as String? ?? '',
      title: json['name'] as String? ?? 'Unknown Track',
      artists: artistNames.isNotEmpty ? artistNames : 'Unknown Artist',
      albumName: album?['name'] as String? ?? '',
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
      imageUrl: imageUrl,
      isExplicit: json['explicit'] as bool? ?? false,
    );
  }
}

class SpotifyWebTokenResult {
  final String accessToken;
  final int expirationTimestampMs;
  final String? clientId;
  final bool isAnonymous;

  const SpotifyWebTokenResult({
    required this.accessToken,
    required this.expirationTimestampMs,
    this.clientId,
    this.isAnonymous = false,
  });

  bool get isExpired =>
      expirationTimestampMs > 0 &&
      DateTime.now().millisecondsSinceEpoch >= expirationTimestampMs - 30000;
}

class SpotifyCanvasResult {
  final String trackUri;
  final String canvasUrl;
  final String? artistName;

  const SpotifyCanvasResult({
    required this.trackUri,
    required this.canvasUrl,
    this.artistName,
  });
}

class SpotifyService {
  SpotifyService._();

  static final SpotifyService instance = SpotifyService._();

  static const String defaultSpDcCookie =
      'AQCA29RjK9TPyxdOfJfzVyG4eEn3yrdvU97WGS3PhivRYoSFtf2ovfbcTKTI71RsoBYtJYUdk4yCACLpN0RyUHPdSoN9nG_nkp2y32M0yGQyDBkNxDGC6Au8hDO3VgpG_elW_s5bgQYDuUQB7SKHz1a6pAne-RK32XQjCiffMoXvB3baheoiA0Z48tjIVJWmw5YiQ744FQUw7CEeHA';
  static const String _defaultWebPlayerClientId =
      'd8a5ed958d274c2e8ee717e6a4b0971d';
  static const String _canvasPersistedQueryHash =
      '575138ab27cd5c1b3e54da54d0a7cc8d85485402de26340c2145f0f6bb5e7a9f';
  static const String _webUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const String _apiBase = 'https://api.spotify.com/v1';

  final http.Client _http = http.Client();
  @visibleForTesting
  http.Client? debugClient;
  http.Client get _client => debugClient ?? _http;

  String _spDcCookie = defaultSpDcCookie;
  String? _oauthAccessToken;
  SpotifyWebTokenResult? _spDcTokenCache;
  String? _clientTokenCache;
  int _clientTokenExpiryMs = 0;
  final Map<String, SpotifyCanvasResult?> _canvasCache = {};

  String get spDcCookie => _spDcCookie;
  bool get hasSpDcCookie => _spDcCookie.isNotEmpty;
  bool get hasAuthForCanvas =>
      hasSpDcCookie ||
      (_oauthAccessToken != null && _oauthAccessToken!.isNotEmpty) ||
      (_spDcTokenCache != null && !_spDcTokenCache!.isExpired);

  void setSpDcCookie(String? rawCookie) {
    final normalized = normalizeSpDcCookie(rawCookie ?? '');
    if (_spDcCookie != normalized) {
      _spDcCookie = normalized;
      _spDcTokenCache = null;
      _canvasCache.clear();
    }
  }

  void setOAuthAccessToken(String? token) {
    _oauthAccessToken = token?.trim().isNotEmpty == true ? token!.trim() : null;
  }

  @visibleForTesting
  void debugResetSpDcCache() {
    _spDcTokenCache = null;
    _clientTokenCache = null;
    _clientTokenExpiryMs = 0;
    _canvasCache.clear();
  }

  static String normalizeSpDcCookie(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('Cookie:')) {
      trimmed = trimmed.substring('Cookie:'.length).trim();
    }
    final match = RegExp(r'(?:^|;\s*)sp_dc=([^;\s]+)').firstMatch(trimmed);
    if (match != null) {
      return match.group(1)!.trim();
    }
    return trimmed.replaceAll(RegExp(r'^sp_dc='), '').split(';').first.trim();
  }

  static String? extractSpotifyTrackId(String trackIdOrUri) {
    final s = trackIdOrUri.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('spotify:track:')) {
      final id = s.substring('spotify:track:'.length).split(':').first.trim();
      return id.isNotEmpty ? id : null;
    }
    final urlMatch = RegExp(r'open\.spotify\.com/(?:intl-[^/]+/)?track/([A-Za-z0-9]+)')
        .firstMatch(s);
    if (urlMatch != null) {
      return urlMatch.group(1);
    }
    if (RegExp(r'^[A-Za-z0-9]{16,32}$').hasMatch(s)) {
      return s;
    }
    return null;
  }

  // ==================== SPOTIFY WEB API ====================

  Future<Map<String, dynamic>> _apiGet(
    String pathOrUrl,
    String accessToken,
  ) async {
    final uri = pathOrUrl.startsWith('http://') ||
            pathOrUrl.startsWith('https://')
        ? Uri.parse(pathOrUrl)
        : Uri.parse('$_apiBase$pathOrUrl');
    final resp = await _client
        .get(
          uri,
          headers: {'Authorization': 'Bearer $accessToken'},
        )
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode == 401) {
      throw const SpotifyAuthExpiredException();
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Spotify Web API error ${resp.statusCode}');
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<SpotifyUserProfile> fetchCurrentUser(String accessToken) async {
    final json = await _apiGet('/me', accessToken);
    return SpotifyUserProfile.fromWebApi(json);
  }

  Future<List<SpotifyPlaylistItem>> fetchUserPlaylists(
    String accessToken, {
    int limit = 50,
    int maxPages = 4,
  }) async {
    final playlists = <SpotifyPlaylistItem>[];
    String? nextUrl = '/me/playlists?limit=$limit';
    for (int page = 0; page < maxPages && nextUrl != null; page++) {
      final json = await _apiGet(nextUrl, accessToken);
      final items = json['items'] as List<dynamic>? ?? const [];
      for (final item in items.whereType<Map<String, dynamic>>()) {
        playlists.add(SpotifyPlaylistItem.fromWebApi(item));
      }
      final rawNext = json['next'] as String?;
      nextUrl = (rawNext != null && rawNext.isNotEmpty) ? rawNext : null;
    }
    return playlists;
  }

  Future<List<SpotifyTrackItem>> fetchSavedTracks(
    String accessToken, {
    int limit = 50,
    int maxPages = 4,
  }) async {
    final tracks = <SpotifyTrackItem>[];
    String? nextUrl = '/me/tracks?limit=$limit';
    for (int page = 0; page < maxPages && nextUrl != null; page++) {
      final json = await _apiGet(nextUrl, accessToken);
      final items = json['items'] as List<dynamic>? ?? const [];
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final track = item['track'] as Map<String, dynamic>?;
        if (track != null) {
          tracks.add(SpotifyTrackItem.fromWebApi(track));
        }
      }
      final rawNext = json['next'] as String?;
      nextUrl = (rawNext != null && rawNext.isNotEmpty) ? rawNext : null;
    }
    return tracks;
  }

  Future<List<SpotifyTrackItem>> fetchPlaylistTracks(
    String accessToken,
    String playlistId, {
    int limit = 50,
    int maxPages = 4,
  }) async {
    final tracks = <SpotifyTrackItem>[];
    String? nextUrl = '/playlists/$playlistId/tracks?limit=$limit';
    for (int page = 0; page < maxPages && nextUrl != null; page++) {
      final json = await _apiGet(nextUrl, accessToken);
      final items = json['items'] as List<dynamic>? ?? const [];
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final track = item['track'] as Map<String, dynamic>?;
        if (track != null && (track['id'] as String?)?.isNotEmpty == true) {
          tracks.add(SpotifyTrackItem.fromWebApi(track));
        }
      }
      final rawNext = json['next'] as String?;
      nextUrl = (rawNext != null && rawNext.isNotEmpty) ? rawNext : null;
    }
    return tracks;
  }

  Future<List<SpotifyTrackItem>> searchTracks(
    String accessToken,
    String query, {
    int limit = 20,
  }) async {
    final q = Uri.encodeQueryComponent(query.trim());
    final json = await _apiGet(
      '/search?q=$q&type=track&limit=$limit',
      accessToken,
    );
    final tracksObj = json['tracks'] as Map<String, dynamic>?;
    final items = tracksObj?['items'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(SpotifyTrackItem.fromWebApi)
        .toList();
  }

  // ==================== SP_DC COOKIE & CANVAS ====================

  Future<SpotifyWebTokenResult?> fetchWebPlayerTokenFromSpDc({
    String? spDcCookie,
    bool forceRefresh = false,
  }) async {
    final cookie = normalizeSpDcCookie(spDcCookie ?? _spDcCookie);
    if (cookie.isEmpty) return null;

    final cached = _spDcTokenCache;
    if (!forceRefresh &&
        spDcCookie == null &&
        cached != null &&
        !cached.isExpired &&
        cached.accessToken.isNotEmpty) {
      return cached;
    }

    final headers = <String, String>{
      'Cookie': 'sp_dc=$cookie',
      'User-Agent': _webUserAgent,
      'App-Platform': 'WebPlayer',
      'Spotify-App-Version': '1.2.52.442.g04d63467',
      'Accept': 'application/json',
    };

    // 1. Try open.spotify.com/get_access_token
    try {
      final resp = await _client
          .get(
            Uri.parse(
              'https://open.spotify.com/get_access_token?reason=transport&productType=web_player',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          final parsed = _parseWebPlayerSessionJson(decoded);
          if (parsed != null && !parsed.isAnonymous) {
            if (spDcCookie == null) _spDcTokenCache = parsed;
            return parsed;
          }
        }
      }
    } catch (_) {}

    // 2. Fallback: parse session payload embedded in open.spotify.com HTML
    try {
      final resp = await _client
          .get(
            Uri.parse('https://open.spotify.com/'),
            headers: {
              'Cookie': 'sp_dc=$cookie',
              'User-Agent': _webUserAgent,
              'Accept': 'text/html,application/xhtml+xml',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        for (final scriptId in const ['session', 'appServerConfig']) {
          final sessionMatch = RegExp(
            '<script[^>]*id="$scriptId"[^>]*>([\\s\\S]*?)</script>',
            caseSensitive: false,
          ).firstMatch(resp.body);
          if (sessionMatch == null) continue;
          try {
            final decoded = jsonDecode(sessionMatch.group(1) ?? '');
            if (decoded is Map<String, dynamic>) {
              final parsed = _parseWebPlayerSessionJson(decoded);
              if (parsed != null && !parsed.isAnonymous) {
                if (spDcCookie == null) _spDcTokenCache = parsed;
                return parsed;
              }
            }
          } catch (_) {}
        }
      }
    } catch (_) {}

    return null;
  }

  static SpotifyWebTokenResult? _parseWebPlayerSessionJson(
    Map<String, dynamic> json,
  ) {
    final token = (json['accessToken'] as String?)?.trim() ?? '';
    if (token.isEmpty) return null;
    final exp = (json['accessTokenExpirationTimestampMs'] as num?)?.toInt() ?? 0;
    final clientId = (json['clientId'] as String?)?.trim();
    final isAnon = json['isAnonymous'] as bool? ?? false;
    return SpotifyWebTokenResult(
      accessToken: token,
      expirationTimestampMs: exp,
      clientId: clientId?.isNotEmpty == true ? clientId : null,
      isAnonymous: isAnon,
    );
  }

  Future<String?> fetchClientToken({
    String? clientId,
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!forceRefresh &&
        _clientTokenCache != null &&
        _clientTokenCache!.isNotEmpty &&
        (_clientTokenExpiryMs == 0 || now < _clientTokenExpiryMs - 30000)) {
      return _clientTokenCache;
    }

    final cid = (clientId ?? _spDcTokenCache?.clientId ?? '').trim().isNotEmpty
        ? (clientId ?? _spDcTokenCache?.clientId ?? '').trim()
        : _defaultWebPlayerClientId;

    try {
      final resp = await _client
          .post(
            Uri.parse('https://clienttoken.spotify.com/v1/clienttoken'),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'User-Agent': _webUserAgent,
            },
            body: jsonEncode({
              'client_data': {
                'client_version': '1.2.52.442.g04d63467',
                'client_id': cid,
                'js_sdk_data': {
                  'device_brand': 'unknown',
                  'device_model': 'unknown',
                  'os': 'windows',
                  'os_version': 'NT 10.0',
                  'device_id': 'dwani-music-webplayer-01',
                  'device_type': 'computer',
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final granted = data['granted_token'] as Map<String, dynamic>?;
        final token = (granted?['token'] as String?)?.trim() ?? '';
        if (token.isNotEmpty) {
          final ttlSec = (granted?['expires_after_seconds'] as num?)?.toInt() ?? 3600;
          _clientTokenCache = token;
          _clientTokenExpiryMs = now + ttlSec * 1000;
          return token;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> resolveActiveBearerToken({
    String? explicitAccessToken,
    String? spDcCookie,
    bool forceRefresh = false,
  }) async {
    if (explicitAccessToken != null && explicitAccessToken.trim().isNotEmpty) {
      return explicitAccessToken.trim();
    }
    final webTok = await fetchWebPlayerTokenFromSpDc(
      spDcCookie: spDcCookie,
      forceRefresh: forceRefresh,
    );
    if (webTok != null && webTok.accessToken.isNotEmpty) {
      return webTok.accessToken;
    }
    if (_oauthAccessToken != null && _oauthAccessToken!.isNotEmpty) {
      return _oauthAccessToken;
    }
    return null;
  }

  static String _cleanTrackQueryTitle(String title) {
    return title
        .replaceAll(RegExp(r'\(Official.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[Official.*?\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\(Lyric.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[Lyric.*?\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\((?:Audio|Video|Music Video|Visualizer)\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[(?:Audio|Video|Music Video|Visualizer)\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\((?:feat|ft|with)\..*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*-\s*Remastered.*$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalizeMatchText(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static SpotifyTrackItem? _pickBestTrackMatch(
    List<SpotifyTrackItem> items,
    String cleanTitle,
    String artist,
  ) {
    if (items.isEmpty) return null;
    final normTitle = _normalizeMatchText(cleanTitle);
    final normArtist = _normalizeMatchText(artist);

    SpotifyTrackItem best = items.first;
    var bestScore = -1.0;

    for (final item in items) {
      var score = 0.0;
      final t = _normalizeMatchText(_cleanTrackQueryTitle(item.title));
      final a = _normalizeMatchText(item.artists);
      if (normTitle.isNotEmpty && t.isNotEmpty) {
        if (t == normTitle) {
          score += 50;
        } else if (t.contains(normTitle) || normTitle.contains(t)) {
          score += 25;
        }
      }
      if (normArtist.isNotEmpty && a.isNotEmpty) {
        if (a == normArtist || a.contains(normArtist) || normArtist.contains(a)) {
          score += 35;
        }
      }
      if (score > bestScore) {
        best = item;
        bestScore = score;
      }
    }
    return best;
  }

  Future<SpotifyTrackItem?> searchTrackForCanvas(
    String title,
    String artist, {
    String? accessToken,
    String? spDcCookie,
  }) async {
    var token = await resolveActiveBearerToken(
      explicitAccessToken: accessToken,
      spDcCookie: spDcCookie,
    );
    if (token == null || token.isEmpty) return null;

    final cleanTitle = _cleanTrackQueryTitle(title);
    if (cleanTitle.isEmpty) return null;

    final query = artist.trim().isNotEmpty
        ? 'track:$cleanTitle artist:${artist.trim()}'
        : cleanTitle;
    try {
      var results = await searchTracks(token, query, limit: 5);
      if (results.isEmpty && artist.trim().isNotEmpty) {
        results = await searchTracks(token, '$cleanTitle $artist', limit: 5);
      }
      return _pickBestTrackMatch(results, cleanTitle, artist);
    } on SpotifyAuthExpiredException {
      if (accessToken == null && spDcCookie == null) {
        _spDcTokenCache = null;
        token = await resolveActiveBearerToken(forceRefresh: true);
        if (token != null && token.isNotEmpty) {
          try {
            var results = await searchTracks(token, query, limit: 5);
            if (results.isEmpty && artist.trim().isNotEmpty) {
              results = await searchTracks(token, '$cleanTitle $artist', limit: 5);
            }
            return _pickBestTrackMatch(results, cleanTitle, artist);
          } catch (_) {}
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<SpotifyCanvasResult?> fetchCanvasUrl(
    String trackIdOrUri, {
    String? spDcCookie,
    String? accessToken,
    String? clientToken,
  }) async {
    final trackId = extractSpotifyTrackId(trackIdOrUri);
    if (trackId == null) return null;

    if (spDcCookie == null &&
        accessToken == null &&
        _canvasCache.containsKey(trackId)) {
      return _canvasCache[trackId];
    }

    final trackUri = 'spotify:track:$trackId';
    var bearer = await resolveActiveBearerToken(
      explicitAccessToken: accessToken,
      spDcCookie: spDcCookie,
    );
    if (bearer == null || bearer.isEmpty) return null;

    var resolvedClientToken = clientToken ?? await fetchClientToken();
    var attempt = await _fetchCanvasWithTokens(
      trackUri: trackUri,
      bearer: bearer,
      resolvedClientToken: resolvedClientToken,
    );

    if (attempt.result == null &&
        attempt.gotUnauthorized &&
        spDcCookie == null &&
        accessToken == null) {
      _spDcTokenCache = null;
      _clientTokenCache = null;
      _clientTokenExpiryMs = 0;
      bearer = await resolveActiveBearerToken(forceRefresh: true);
      if (bearer != null && bearer.isNotEmpty) {
        resolvedClientToken = clientToken ?? await fetchClientToken(forceRefresh: true);
        attempt = await _fetchCanvasWithTokens(
          trackUri: trackUri,
          bearer: bearer,
          resolvedClientToken: resolvedClientToken,
        );
      }
    }

    if (attempt.result != null) {
      _canvasCache[trackId] = attempt.result;
      return attempt.result;
    }
    if (attempt.hadDefinitiveResponse) {
      _canvasCache[trackId] = null;
    }
    return null;
  }

  Future<({
    SpotifyCanvasResult? result,
    bool gotUnauthorized,
    bool hadDefinitiveResponse,
  })> _fetchCanvasWithTokens({
    required String trackUri,
    required String bearer,
    required String? resolvedClientToken,
  }) async {
    var gotUnauthorized = false;
    var hadDefinitiveResponse = false;

    // 1. Pathfinder GraphQL `canvas` query
    try {
      final headers = <String, String>{
        'Authorization': 'Bearer $bearer',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'App-Platform': 'WebPlayer',
        'User-Agent': _webUserAgent,
        if (resolvedClientToken != null && resolvedClientToken.isNotEmpty)
          'Client-Token': resolvedClientToken,
      };
      final resp = await _client
          .post(
            Uri.parse('https://api-partner.spotify.com/pathfinder/v2/query'),
            headers: headers,
            body: jsonEncode({
              'variables': {'trackUri': trackUri},
              'operationName': 'canvas',
              'extensions': {
                'persistedQuery': {
                  'version': 1,
                  'sha256Hash': _canvasPersistedQueryHash,
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        hadDefinitiveResponse = true;
        final decoded = jsonDecode(resp.body);
        final url = _extractCanvasMp4UrlFromJson(decoded);
        if (url != null) {
          return (
            result: SpotifyCanvasResult(trackUri: trackUri, canvasUrl: url),
            gotUnauthorized: false,
            hadDefinitiveResponse: true,
          );
        }
      } else if (resp.statusCode == 401) {
        gotUnauthorized = true;
      } else if (resp.statusCode == 404) {
        hadDefinitiveResponse = true;
      }
    } catch (_) {}

    // 2. Fallback: Legacy Protobuf canvaz-cache endpoint
    try {
      final headers = <String, String>{
        'Authorization': 'Bearer $bearer',
        'Accept': 'application/protobuf',
        'Content-Type': 'application/protobuf',
        'User-Agent': _webUserAgent,
        if (resolvedClientToken != null && resolvedClientToken.isNotEmpty)
          'Client-Token': resolvedClientToken,
      };
      final resp = await _client
          .post(
            Uri.parse('https://spclient.wg.spotify.com/canvaz-cache/v0/canvases'),
            headers: headers,
            body: encodeCanvasRequestProtobuf(trackUri),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        hadDefinitiveResponse = true;
        if (resp.bodyBytes.isNotEmpty) {
          final url = extractCanvasMp4UrlFromProtobufBytes(resp.bodyBytes);
          if (url != null) {
            return (
              result: SpotifyCanvasResult(trackUri: trackUri, canvasUrl: url),
              gotUnauthorized: false,
              hadDefinitiveResponse: true,
            );
          }
        }
      } else if (resp.statusCode == 401) {
        gotUnauthorized = true;
      } else if (resp.statusCode == 404) {
        hadDefinitiveResponse = true;
      }
    } catch (_) {}

    return (
      result: null,
      gotUnauthorized: gotUnauthorized,
      hadDefinitiveResponse: hadDefinitiveResponse,
    );
  }

  /// Encodes `CanvasRequest { repeated Track tracks = 1; }` with
  /// `Track { string track_uri = 1; }` as minimal Protobuf wire bytes.
  static Uint8List encodeCanvasRequestProtobuf(String trackUri) {
    final uriBytes = utf8.encode(trackUri);
    final trackMsg = <int>[
      0x0A,
      ..._encodeVarint(uriBytes.length),
      ...uriBytes,
    ];
    return Uint8List.fromList([
      0x0A,
      ..._encodeVarint(trackMsg.length),
      ...trackMsg,
    ]);
  }

  static List<int> _encodeVarint(int value) {
    var v = value;
    final out = <int>[];
    while (v >= 0x80) {
      out.add((v & 0x7F) | 0x80);
      v >>= 7;
    }
    out.add(v & 0x7F);
    return out;
  }

  static String? extractCanvasMp4UrlFromProtobufBytes(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final match = RegExp(r'https://[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+\.mp4')
        .firstMatch(text);
    return match?.group(0);
  }

  static String? _extractCanvasMp4UrlFromJson(dynamic node) {
    if (node is Map) {
      for (final key in const ['canvasUrl', 'canvas_url', 'url']) {
        final val = node[key];
        if (val is String &&
            val.startsWith('https://') &&
            (val.contains('.mp4') || val.contains('canvaz'))) {
          return val;
        }
      }
      for (final val in node.values) {
        final found = _extractCanvasMp4UrlFromJson(val);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final item in node) {
        final found = _extractCanvasMp4UrlFromJson(item);
        if (found != null) return found;
      }
    }
    return null;
  }

}

class SpotifyAuthExpiredException implements Exception {
  const SpotifyAuthExpiredException();
}
