import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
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
    final rawName = (json['display_name'] as String?)?.trim() ?? '';
    final id = json['id'] as String? ?? '';
    return SpotifyUserProfile(
      id: id,
      displayName: rawName.isNotEmpty
          ? rawName
          : (id.isNotEmpty ? id : 'Spotify User'),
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
  final String ownerId;
  final bool isPublic;
  final bool collaborative;
  final int trackCount;
  final String imageUrl;

  const SpotifyPlaylistItem({
    required this.id,
    required this.uri,
    required this.name,
    this.description = '',
    this.ownerName = '',
    this.ownerId = '',
    this.isPublic = false,
    this.collaborative = false,
    this.trackCount = 0,
    this.imageUrl = '',
  });

  factory SpotifyPlaylistItem.fromWebApi(Map<String, dynamic> json) {
    final images = json['images'] as List<dynamic>? ?? const [];
    final imageUrl = images.isNotEmpty && images.first is Map
        ? (images.first as Map)['url'] as String? ?? ''
        : '';
    final owner = json['owner'] as Map<String, dynamic>?;
    final tracks = (json['tracks'] ?? json['items']) as Map<String, dynamic>?;
    return SpotifyPlaylistItem(
      id: json['id'] as String? ?? '',
      uri: json['uri'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled Playlist',
      description: json['description'] as String? ?? '',
      ownerName: owner?['display_name'] as String? ?? '',
      ownerId: owner?['id'] as String? ?? '',
      isPublic: json['public'] as bool? ?? false,
      collaborative: json['collaborative'] as bool? ?? false,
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

class SpotifyTokenSet {
  final String accessToken;
  final String? refreshToken;
  final int expiresAtMs;

  /// Scopes Spotify granted, from the token response `scope` field.
  /// Empty when unknown (older stored sessions / pasted tokens).
  final List<String> scopes;

  const SpotifyTokenSet({
    required this.accessToken,
    this.refreshToken,
    this.expiresAtMs = 0,
    this.scopes = const [],
  });

  bool get isExpiredOrNearExpiry =>
      expiresAtMs > 0 &&
      DateTime.now().millisecondsSinceEpoch >= expiresAtMs - 60000;
}

class SpotifyAuthExpiredException implements Exception {
  final String message;

  const SpotifyAuthExpiredException([
    this.message = 'Spotify session expired. Please sign in again.',
  ]);

  @override
  String toString() => message;
}

enum SpotifyApiErrorKind {
  /// Development Mode app and this account is not on the allowlist
  /// (User Management in the Spotify Developer Dashboard).
  notAllowlisted,

  /// Playlist contents are only returned for playlists the user owns
  /// or collaborates on (Spotify/editorial and other people's
  /// playlists are metadata-only since the Feb 2026 API changes).
  playlistContentsRestricted,

  /// Token was granted without a scope this endpoint needs.
  insufficientScope,

  /// Playlist is private, deleted, or the link/id is wrong.
  privateOrNotFound,

  rateLimited,
  other,
}

class SpotifyApiException implements Exception {
  final SpotifyApiErrorKind kind;
  final int statusCode;

  /// Sanitized endpoint path (no query, no token) for debug logs.
  final String endpoint;
  final String spotifyMessage;
  final String userMessage;

  const SpotifyApiException({
    required this.kind,
    required this.statusCode,
    required this.endpoint,
    this.spotifyMessage = '',
    required this.userMessage,
  });

  bool get needsReconnect =>
      kind == SpotifyApiErrorKind.insufficientScope;

  @override
  String toString() => userMessage;
}

/// User-facing message for any Spotify failure. Never leaks a raw
/// "Exception: ..." string into the UI.
String spotifyFriendlyError(Object error) {
  if (error is SpotifyApiException) return error.userMessage;
  if (error is SpotifyAuthExpiredException) return error.message;
  final msg = error.toString().replaceFirst('Exception: ', '').trim();
  if (msg.contains('SocketException') ||
      msg.contains('Failed host lookup') ||
      msg.contains('TimeoutException') ||
      msg.contains('timed out')) {
    return 'Network problem. Check your connection and try again.';
  }
  return msg.isEmpty ? 'Spotify request failed. Please try again.' : msg;
}

class SpotifyService {
  SpotifyService._();
  static final SpotifyService instance = SpotifyService._();

  static const String defaultClientId = '928982260ffa452f8932da8c4cb15859';
  static const String defaultRedirectUri = 'dwani-spotify://callback';
  static const String _accountsBase = 'https://accounts.spotify.com';
  static const String _apiBase = 'https://api.spotify.com/v1';

  static const List<String> defaultScopes = [
    'user-read-private',
    'user-read-email',
    'playlist-read-private',
    'playlist-read-collaborative',
    'user-library-read',
  ];

  final http.Client _http = http.Client();
  @visibleForTesting
  http.Client? debugClient;

  /// Test-only override so widget tests can paste a callback URL whose
  /// state matches the sign-in screen's generated state.
  @visibleForTesting
  static String? debugStateOverride;
  http.Client get _client => debugClient ?? _http;

  // ==================== OAUTH 2.0 PKCE ====================

  static String generateCodeVerifier({int length = 64}) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)])
        .join();
  }

  static String generateState({int length = 24}) {
    if (debugStateOverride != null) return debugStateOverride!;
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)])
        .join();
  }

  static String computeCodeChallenge(String verifier) {
    final digest = sha256.convert(ascii.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  static Uri buildAuthorizeUri({
    String clientId = defaultClientId,
    String redirectUri = defaultRedirectUri,
    required String codeChallenge,
    required String state,
    List<String> scopes = defaultScopes,
    bool showDialog = true,
  }) {
    return Uri.parse('$_accountsBase/authorize').replace(
      queryParameters: {
        'client_id': clientId.trim(),
        'response_type': 'code',
        'redirect_uri': redirectUri.trim(),
        'code_challenge_method': 'S256',
        'code_challenge': codeChallenge,
        'state': state,
        'scope': scopes.join(' '),
        if (showDialog) 'show_dialog': 'true',
      },
    );
  }

  static bool isRedirectCallbackUri(
    Uri uri, {
    String redirectUri = defaultRedirectUri,
  }) {
    final expected = Uri.tryParse(redirectUri.trim());
    if (expected == null) return false;
    if (uri.scheme.toLowerCase() != expected.scheme.toLowerCase()) {
      return false;
    }
    if (expected.host.isNotEmpty &&
        uri.host.toLowerCase() != expected.host.toLowerCase()) {
      return false;
    }
    final expectedPath = expected.path.replaceAll(RegExp(r'^/+|/+$'), '');
    final actualPath = uri.path.replaceAll(RegExp(r'^/+|/+$'), '');
    if (expectedPath.isNotEmpty && actualPath != expectedPath) {
      return false;
    }
    return true;
  }

  static ({String? code, String? state, String? error}) extractCallbackParams(
    String rawInput, {
    String redirectUri = defaultRedirectUri,
  }) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return (code: null, state: null, error: null);
    }
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.hasScheme) {
      if (!isRedirectCallbackUri(uri, redirectUri: redirectUri)) {
        return (code: null, state: null, error: null);
      }
      return (
        code: uri.queryParameters['code']?.trim(),
        state: uri.queryParameters['state']?.trim(),
        error: uri.queryParameters['error']?.trim(),
      );
    }
    // Support pasting raw authorization code directly
    if (RegExp(r'^[A-Za-z0-9._-]{20,}$').hasMatch(trimmed)) {
      return (code: trimmed, state: null, error: null);
    }
    return (code: null, state: null, error: null);
  }

  /// The OAuth `state` returned on the callback must exactly match the
  /// state sent with the authorize request. A missing/empty state is a
  /// mismatch, not a pass: accepting it would let a callback that this
  /// sign-in attempt never initiated (login CSRF) complete the flow.
  static bool isValidCallbackState(String? state, String expectedState) {
    return state != null &&
        state.isNotEmpty &&
        expectedState.isNotEmpty &&
        state == expectedState;
  }

  /// Validates a pagination `next` URL from an API response.
  ///
  /// `next` is server-supplied and the follow-up request carries the
  /// user's bearer token, so only follow it when it is https on exactly
  /// `api.spotify.com` (no user-info, no non-443 port). Anything else
  /// returns null, which stops pagination instead of leaking the token
  /// to a lookalike host such as `api.spotify.com.evil.example`.
  static String? validatedApiNextUrl(String? rawNext) {
    if (rawNext == null || rawNext.trim().isEmpty) return null;
    final uri = Uri.tryParse(rawNext.trim());
    if (uri == null) return null;
    if (uri.scheme.toLowerCase() != 'https') return null;
    if (uri.userInfo.isNotEmpty) return null;
    if (uri.hasPort && uri.port != 443) return null;
    var host = uri.host.toLowerCase();
    if (host.endsWith('.')) host = host.substring(0, host.length - 1);
    if (host != 'api.spotify.com') return null;
    return uri.toString();
  }

  Future<SpotifyTokenSet> exchangeCodeForToken({
    required String code,
    required String codeVerifier,
    String clientId = defaultClientId,
    String redirectUri = defaultRedirectUri,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$_accountsBase/api/token'),
          headers: const {
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: {
            'client_id': clientId.trim(),
            'grant_type': 'authorization_code',
            'code': code.trim(),
            'redirect_uri': redirectUri.trim(),
            'code_verifier': codeVerifier,
          },
        )
        .timeout(const Duration(seconds: 15));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      String detail = 'HTTP ${resp.statusCode}';
      try {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final desc = decoded['error_description'] as String? ??
            decoded['error'] as String?;
        if (desc != null && desc.trim().isNotEmpty) {
          detail = desc.trim();
        }
      } catch (_) {}
      throw Exception('Spotify token exchange failed: $detail');
    }

    return _parseTokenResponse(resp.body);
  }

  Future<SpotifyTokenSet> refreshAccessToken({
    required String refreshToken,
    String clientId = defaultClientId,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$_accountsBase/api/token'),
          headers: const {
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: {
            'client_id': clientId.trim(),
            'grant_type': 'refresh_token',
            'refresh_token': refreshToken.trim(),
          },
        )
        .timeout(const Duration(seconds: 15));

    if (resp.statusCode == 400 || resp.statusCode == 401) {
      throw const SpotifyAuthExpiredException();
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Spotify token refresh failed (${resp.statusCode})');
    }

    final parsed = _parseTokenResponse(resp.body);
    return SpotifyTokenSet(
      accessToken: parsed.accessToken,
      refreshToken: (parsed.refreshToken != null && parsed.refreshToken!.isNotEmpty)
          ? parsed.refreshToken
          : refreshToken.trim(),
      expiresAtMs: parsed.expiresAtMs,
      scopes: parsed.scopes,
    );
  }

  static SpotifyTokenSet _parseTokenResponse(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final accessToken = (json['access_token'] as String?)?.trim() ?? '';
    if (accessToken.isEmpty) {
      throw Exception('Spotify token response missing access_token');
    }
    final refreshToken = (json['refresh_token'] as String?)?.trim();
    final expiresInSec = (json['expires_in'] as num?)?.toInt() ?? 3600;
    final expiresAtMs =
        DateTime.now().millisecondsSinceEpoch + expiresInSec * 1000;
    final scopeRaw = (json['scope'] as String?)?.trim() ?? '';
    return SpotifyTokenSet(
      accessToken: accessToken,
      refreshToken:
          (refreshToken != null && refreshToken.isNotEmpty) ? refreshToken : null,
      expiresAtMs: expiresAtMs,
      scopes: scopeRaw.isEmpty
          ? const []
          : scopeRaw.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList(),
    );
  }

  // ==================== SPOTIFY WEB API ====================

  Future<Map<String, dynamic>> _apiGet(
    String pathOrUrl,
    String accessToken,
  ) async {
    // Absolute URLs (pagination `next`) must stay on https://api.spotify.com
    // before the bearer token is attached; relative paths are pinned to
    // _apiBase. Refuse anything else without sending the request.
    final Uri uri;
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      final validated = validatedApiNextUrl(pathOrUrl);
      if (validated == null) {
        throw Exception(
          'Refusing Spotify API request to non-Spotify URL',
        );
      }
      uri = Uri.parse(validated);
    } else {
      uri = Uri.parse('$_apiBase$pathOrUrl');
    }
    final resp = await _client
        .get(
          uri,
          headers: {
            'Authorization': 'Bearer $accessToken',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode == 401) {
      throw const SpotifyAuthExpiredException();
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw _apiException(resp.statusCode, uri.path, resp.body);
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  /// Classify a Spotify error body into a cause the user can act on.
  /// Spotify returns {"error": {"status": 403, "message": "..."}}.
  @visibleForTesting
  static SpotifyApiException classifyApiError(
    int statusCode,
    String endpoint,
    String body,
  ) {
    var message = '';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        message =
            ((decoded['error'] as Map)['message'] as String? ?? '').trim();
      } else if (decoded is Map) {
        message = (decoded['error_description'] as String? ??
                decoded['error'] as String? ??
                '')
            .trim();
      }
    } catch (_) {}
    final lower = message.toLowerCase();
    final isPlaylistItems = RegExp(r'/playlists/[^/]+/items$')
        .hasMatch(endpoint);
    final isPlaylist = endpoint.contains('/playlists/');

    SpotifyApiException make(SpotifyApiErrorKind kind, String user) =>
        SpotifyApiException(
          kind: kind,
          statusCode: statusCode,
          endpoint: endpoint,
          spotifyMessage: message,
          userMessage: user,
        );

    if (statusCode == 429) {
      return make(
        SpotifyApiErrorKind.rateLimited,
        'Spotify is rate-limiting requests right now. '
        'Wait a minute and try again.',
      );
    }
    if (lower.contains('insufficient') && lower.contains('scope') ||
        lower.contains('scope') && statusCode == 403) {
      return make(
        SpotifyApiErrorKind.insufficientScope,
        'Spotify permission is missing for this. '
        'Reconnect Spotify in Spotune to grant playlist access.',
      );
    }
    if (lower.contains('not registered') ||
        lower.contains('user management') ||
        lower.contains('developer dashboard') ||
        lower.contains('allowlist') ||
        lower.contains('not authorized for this app') ||
        (lower.contains('premium') && statusCode == 403)) {
      return make(
        SpotifyApiErrorKind.notAllowlisted,
        'This Spotify account is not allowed to use this app yet. '
        'In the Spotify Developer Dashboard, open the app, go to '
        'User Management, add this account (name + email), '
        'then reconnect Spotify in Spotune.',
      );
    }
    if (statusCode == 404 && isPlaylist) {
      return make(
        SpotifyApiErrorKind.privateOrNotFound,
        'Spotify playlist not found. It may be private, deleted, '
        'or the link is wrong.',
      );
    }
    if (statusCode == 403 && isPlaylistItems) {
      return make(
        SpotifyApiErrorKind.playlistContentsRestricted,
        "Spotify won't share this playlist's songs with Spotune. "
        'Since Spotify\'s 2026 API changes, playlist songs are only '
        'available for playlists you own or collaborate on — '
        'Spotify-made and other people\'s playlists are blocked. '
        'Tip: in Spotify, copy the songs into your own playlist, '
        'or import from YouTube Music / JioSaavn instead.',
      );
    }
    if (statusCode == 403) {
      return make(
        SpotifyApiErrorKind.other,
        'Spotify denied access to this. If this keeps happening, '
        'check User Management in the Spotify Developer Dashboard '
        'and reconnect Spotify in Spotune.',
      );
    }
    return make(
      SpotifyApiErrorKind.other,
      'Spotify request failed ($statusCode). Please try again.',
    );
  }

  SpotifyApiException _apiException(
    int statusCode,
    String endpoint,
    String body,
  ) {
    final error = classifyApiError(statusCode, endpoint, body);
    // Sanitized debug info only: status, path, kind, Spotify's own
    // message. Never the token, query string, or headers.
    debugPrint(
      '[Spotify] $statusCode $endpoint kind=${error.kind.name} '
      'message=${error.spotifyMessage}',
    );
    return error;
  }

  /// Parse one playlist-items / saved-tracks row. Feb 2026 shape uses
  /// `item`; older shape used `track` (which may now be a boolean).
  static SpotifyTrackItem? parseTrackRow(Object? row) {
    if (row is! Map<String, dynamic>) return null;
    final raw = row['item'] ?? row['track'];
    if (raw is! Map<String, dynamic>) return null;
    final type = raw['type'] as String?;
    if (type != null && type.isNotEmpty && type != 'track') return null;
    if ((raw['name'] as String?)?.isNotEmpty != true) return null;
    return SpotifyTrackItem.fromWebApi(raw);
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
    String? nextUrl = '/me/playlists?limit=${limit.clamp(1, 50)}';
    for (int page = 0; page < maxPages && nextUrl != null; page++) {
      final json = await _apiGet(nextUrl, accessToken);
      final items = json['items'] as List<dynamic>? ?? const [];
      for (final item in items.whereType<Map<String, dynamic>>()) {
        playlists.add(SpotifyPlaylistItem.fromWebApi(item));
      }
      // Stop pagination rather than follow a `next` URL off
      // https://api.spotify.com with the bearer token attached.
      nextUrl = validatedApiNextUrl(json['next'] as String?);
    }
    return playlists;
  }

  Future<List<SpotifyTrackItem>> fetchSavedTracks(
    String accessToken, {
    int limit = 50,
    int maxPages = 4,
  }) async {
    final tracks = <SpotifyTrackItem>[];
    String? nextUrl = '/me/tracks?limit=${limit.clamp(1, 50)}';
    for (int page = 0; page < maxPages && nextUrl != null; page++) {
      final json = await _apiGet(nextUrl, accessToken);
      final items = json['items'] as List<dynamic>? ?? const [];
      for (final item in items) {
        final track = parseTrackRow(item);
        if (track != null) tracks.add(track);
      }
      // Stop pagination rather than follow a `next` URL off
      // https://api.spotify.com with the bearer token attached.
      nextUrl = validatedApiNextUrl(json['next'] as String?);
    }
    return tracks;
  }

  Future<List<SpotifyTrackItem>> fetchPlaylistTracks(
    String accessToken,
    String playlistId, {
    int limit = 50,
    int maxPages = 4,
  }) async {
    final id = playlistId.trim();
    final tracks = <SpotifyTrackItem>[];
    // Feb 2026: GET /playlists/{id}/tracks was removed for
    // Development Mode apps and returns 403; /items is the
    // replacement (rows use `item` instead of `track`).
    String? nextUrl =
        '/playlists/${Uri.encodeComponent(id)}/items?limit=${limit.clamp(1, 100)}';
    try {
      for (int page = 0; page < maxPages && nextUrl != null; page++) {
        final json = await _apiGet(nextUrl, accessToken);
        final items = json['items'] as List<dynamic>? ?? const [];
        for (final item in items) {
          final track = parseTrackRow(item);
          if (track != null) tracks.add(track);
        }
        nextUrl = validatedApiNextUrl(json['next'] as String?);
      }
      return tracks;
    } on SpotifyApiException catch (e) {
      if (e.kind != SpotifyApiErrorKind.playlistContentsRestricted ||
          tracks.isNotEmpty) {
        rethrow;
      }
      // Fallback: playlist metadata sometimes embeds the first page
      // of items for owned/collaborative playlists even when the
      // items endpoint is restricted. Use it if present; otherwise
      // surface the clear restricted-playlist message.
      try {
        final meta = await _apiGet(
          '/playlists/${Uri.encodeComponent(id)}',
          accessToken,
        );
        final embedded =
            ((meta['items'] ?? meta['tracks']) as Map<String, dynamic>?)?['items']
                as List<dynamic>?;
        final fallback = <SpotifyTrackItem>[];
        for (final row in embedded ?? const []) {
          final track = parseTrackRow(row);
          if (track != null) fallback.add(track);
        }
        if (fallback.isNotEmpty) return fallback;
      } on SpotifyAuthExpiredException {
        rethrow;
      } catch (_) {
        // Keep the original, clearer error.
      }
      rethrow;
    }
  }

  /// Metadata for one playlist by id (public playlists work with any
  /// signed-in token; private ones only for owner/collaborators).
  Future<SpotifyPlaylistItem> fetchPlaylistById(
    String accessToken,
    String playlistId,
  ) async {
    final id = playlistId.trim();
    if (id.isEmpty) {
      throw const SpotifyApiException(
        kind: SpotifyApiErrorKind.privateOrNotFound,
        statusCode: 404,
        endpoint: '/playlists',
        userMessage: 'Missing Spotify playlist id.',
      );
    }
    final json = await _apiGet(
      '/playlists/${Uri.encodeComponent(id)}',
      accessToken,
    );
    return SpotifyPlaylistItem.fromWebApi(json);
  }

  Future<List<SpotifyTrackItem>> searchTracks(
    String accessToken,
    String query, {
    int limit = 20,
  }) async {
    final q = Uri.encodeQueryComponent(query.trim());
    if (q.isEmpty) return const [];
    final json = await _apiGet(
      '/search?q=$q&type=track&limit=${limit.clamp(1, 10)}',
      accessToken,
    );
    final tracksObj = json['tracks'] as Map<String, dynamic>?;
    final items = tracksObj?['items'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(SpotifyTrackItem.fromWebApi)
        .toList();
  }
}
