import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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

class SpotifyRemoteItem {
  final String id;
  final String uri;
  final String title;
  final String subtitle;
  final bool playable;
  final bool hasChildren;
  final String? imageUri;

  const SpotifyRemoteItem({
    required this.id,
    required this.uri,
    required this.title,
    this.subtitle = '',
    this.playable = false,
    this.hasChildren = false,
    this.imageUri,
  });

  factory SpotifyRemoteItem.fromMap(Map<Object?, Object?> map) {
    return SpotifyRemoteItem(
      id: map['id'] as String? ?? '',
      uri: map['uri'] as String? ?? '',
      title: map['title'] as String? ?? '',
      subtitle: map['subtitle'] as String? ?? '',
      playable: map['playable'] as bool? ?? false,
      hasChildren: map['hasChildren'] as bool? ?? false,
      imageUri: map['imageUri'] as String?,
    );
  }
}

class SpotifyPlayerState {
  final String trackName;
  final String trackUri;
  final String artistName;
  final String albumName;
  final int durationMs;
  final int positionMs;
  final bool isPaused;
  final bool isShuffling;
  final String repeatMode;
  final String? imageUri;

  const SpotifyPlayerState({
    required this.trackName,
    required this.trackUri,
    required this.artistName,
    this.albumName = '',
    this.durationMs = 0,
    this.positionMs = 0,
    this.isPaused = true,
    this.isShuffling = false,
    this.repeatMode = 'off',
    this.imageUri,
  });

  factory SpotifyPlayerState.fromMap(Map<Object?, Object?> map) {
    return SpotifyPlayerState(
      trackName: (map['trackName'] as String?)?.trim().isNotEmpty == true
          ? map['trackName'] as String
          : 'Not Playing',
      trackUri: map['trackUri'] as String? ?? '',
      artistName: map['artistName'] as String? ?? '',
      albumName: map['albumName'] as String? ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      positionMs: (map['positionMs'] as num?)?.toInt() ?? 0,
      isPaused: map['isPaused'] as bool? ?? true,
      isShuffling: map['isShuffling'] as bool? ?? false,
      repeatMode: map['repeatMode'] as String? ?? 'off',
      imageUri: map['imageUri'] as String?,
    );
  }

  SpotifyPlayerState copyWith({
    int? positionMs,
    bool? isPaused,
    bool? isShuffling,
    String? repeatMode,
  }) {
    return SpotifyPlayerState(
      trackName: trackName,
      trackUri: trackUri,
      artistName: artistName,
      albumName: albumName,
      durationMs: durationMs,
      positionMs: positionMs ?? this.positionMs,
      isPaused: isPaused ?? this.isPaused,
      isShuffling: isShuffling ?? this.isShuffling,
      repeatMode: repeatMode ?? this.repeatMode,
      imageUri: imageUri,
    );
  }
}

class SpotifyAuthResult {
  final String? accessToken;
  final int expiresInSeconds;
  final bool cancelled;
  final String? error;

  const SpotifyAuthResult({
    this.accessToken,
    this.expiresInSeconds = 3600,
    this.cancelled = false,
    this.error,
  });

  bool get isSuccess =>
      accessToken != null && accessToken!.isNotEmpty && !cancelled;
}

class SpotifyService {
  SpotifyService._() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static final SpotifyService instance = SpotifyService._();

  static const MethodChannel _channel =
      MethodChannel('com.music.dwani.dwani_music/spotify_sdk');
  static const String defaultRedirectUri = 'dwani-spotify://callback';
  static const String androidPackageName = 'com.music.dwani.dwani_music';
  static const String _apiBase = 'https://api.spotify.com/v1';

  final http.Client _http = http.Client();

  final StreamController<({bool connected, String? error})> _connectionCtrl =
      StreamController<({bool connected, String? error})>.broadcast();
  final StreamController<SpotifyPlayerState> _playerStateCtrl =
      StreamController<SpotifyPlayerState>.broadcast();

  Stream<({bool connected, String? error})> get connectionStream =>
      _connectionCtrl.stream;
  Stream<SpotifyPlayerState> get playerStateStream => _playerStateCtrl.stream;

  bool get isAndroidSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onConnectionChanged':
        final args = call.arguments as Map<Object?, Object?>?;
        final connected = args?['connected'] as bool? ?? false;
        final error = args?['error'] as String?;
        _connectionCtrl.add((connected: connected, error: error));
      case 'onPlayerStateChanged':
        final args = call.arguments as Map<Object?, Object?>?;
        if (args != null) {
          _playerStateCtrl.add(SpotifyPlayerState.fromMap(args));
        }
    }
    return null;
  }

  Future<bool> isSpotifyInstalled() async {
    if (!isAndroidSupported) return false;
    try {
      final res =
          await _channel.invokeMapMethod<String, dynamic>('isSpotifyInstalled');
      return res?['installed'] as bool? ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isConnected() async {
    if (!isAndroidSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isConnected') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<SpotifyAuthResult> authorize({
    required String clientId,
    String redirectUri = defaultRedirectUri,
    List<String>? scopes,
  }) async {
    if (!isAndroidSupported) {
      return const SpotifyAuthResult(
        error: 'Spotify Android SDK requires an Android device.',
      );
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('authorize', {
        'clientId': clientId.trim(),
        'redirectUri':
            redirectUri.trim().isNotEmpty ? redirectUri.trim() : defaultRedirectUri,
        'scopes': ?scopes,
      });
      if (res == null || res['cancelled'] == true) {
        return const SpotifyAuthResult(cancelled: true);
      }
      return SpotifyAuthResult(
        accessToken: res['accessToken'] as String?,
        expiresInSeconds: (res['expiresIn'] as num?)?.toInt() ?? 3600,
      );
    } on PlatformException catch (e) {
      return SpotifyAuthResult(error: e.message ?? e.code);
    } catch (e) {
      return SpotifyAuthResult(error: e.toString());
    }
  }

  Future<({bool connected, String? error})> connect({
    required String clientId,
    String redirectUri = defaultRedirectUri,
    bool showAuthView = true,
  }) async {
    if (!isAndroidSupported) {
      return (
        connected: false,
        error: 'Spotify App Remote requires an Android device.',
      );
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('connect', {
        'clientId': clientId.trim(),
        'redirectUri':
            redirectUri.trim().isNotEmpty ? redirectUri.trim() : defaultRedirectUri,
        'showAuthView': showAuthView,
      });
      final ok = res?['connected'] as bool? ?? false;
      return (connected: ok, error: ok ? null : 'Connection failed');
    } on PlatformException catch (e) {
      return (connected: false, error: e.message ?? e.code);
    } catch (e) {
      return (connected: false, error: e.toString());
    }
  }

  Future<void> disconnect() async {
    if (!isAndroidSupported) return;
    try {
      await _channel.invokeMethod<bool>('disconnect');
    } catch (_) {}
  }

  Future<SpotifyPlayerState?> getPlayerState() async {
    if (!isAndroidSupported) return null;
    try {
      final res =
          await _channel.invokeMapMethod<Object?, Object?>('getPlayerState');
      return res != null ? SpotifyPlayerState.fromMap(res) : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> getCanPlayOnDemand() async {
    if (!isAndroidSupported) return false;
    try {
      final res = await _channel
          .invokeMapMethod<String, dynamic>('getUserCapabilities');
      return res?['canPlayOnDemand'] as bool? ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> playUri(String uri) async {
    if (!isAndroidSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('playUri', {'uri': uri}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> pause() async {
    if (!isAndroidSupported) return;
    try {
      await _channel.invokeMethod<bool>('pause');
    } catch (_) {}
  }

  Future<void> resume() async {
    if (!isAndroidSupported) return;
    try {
      await _channel.invokeMethod<bool>('resume');
    } catch (_) {}
  }

  Future<void> skipNext() async {
    if (!isAndroidSupported) return;
    try {
      await _channel.invokeMethod<bool>('skipNext');
    } catch (_) {}
  }

  Future<void> skipPrevious() async {
    if (!isAndroidSupported) return;
    try {
      await _channel.invokeMethod<bool>('skipPrevious');
    } catch (_) {}
  }

  Future<void> seekTo(Duration position) async {
    if (!isAndroidSupported) return;
    try {
      await _channel.invokeMethod<bool>('seekTo', {
        'positionMs': position.inMilliseconds,
      });
    } catch (_) {}
  }

  Future<void> toggleShuffle() async {
    if (!isAndroidSupported) return;
    try {
      await _channel.invokeMethod<bool>('toggleShuffle');
    } catch (_) {}
  }

  Future<void> toggleRepeat() async {
    if (!isAndroidSupported) return;
    try {
      await _channel.invokeMethod<bool>('toggleRepeat');
    } catch (_) {}
  }

  Future<List<SpotifyRemoteItem>> getRecommendedItems({
    String type = 'default',
  }) async {
    if (!isAndroidSupported) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'getRecommendedItems',
        {'type': type},
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(SpotifyRemoteItem.fromMap)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<SpotifyRemoteItem>> getChildrenOfItem(
    String uri, {
    int perPage = 25,
    int offset = 0,
  }) async {
    if (!isAndroidSupported) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'getChildrenOfItem',
        {'uri': uri, 'perPage': perPage, 'offset': offset},
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(SpotifyRemoteItem.fromMap)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Uint8List?> getTrackImage(String imageUri) async {
    if (!isAndroidSupported || imageUri.isEmpty) return null;
    try {
      return await _channel.invokeMethod<Uint8List>(
        'getTrackImage',
        {'imageUri': imageUri},
      );
    } catch (_) {
      return null;
    }
  }

  // ==================== SPOTIFY WEB API ====================

  Future<Map<String, dynamic>> _apiGet(
    String path,
    String accessToken,
  ) async {
    final resp = await _http
        .get(
          Uri.parse('$_apiBase$path'),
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
    int limit = 30,
  }) async {
    final json = await _apiGet('/me/playlists?limit=$limit', accessToken);
    final items = json['items'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(SpotifyPlaylistItem.fromWebApi)
        .toList();
  }

  Future<List<SpotifyTrackItem>> fetchSavedTracks(
    String accessToken, {
    int limit = 30,
  }) async {
    final json = await _apiGet('/me/tracks?limit=$limit', accessToken);
    final items = json['items'] as List<dynamic>? ?? const [];
    final tracks = <SpotifyTrackItem>[];
    for (final item in items) {
      if (item is! Map<String, dynamic>) continue;
      final track = item['track'] as Map<String, dynamic>?;
      if (track != null) {
        tracks.add(SpotifyTrackItem.fromWebApi(track));
      }
    }
    return tracks;
  }

  Future<List<SpotifyTrackItem>> fetchPlaylistTracks(
    String accessToken,
    String playlistId, {
    int limit = 50,
  }) async {
    final json = await _apiGet(
      '/playlists/$playlistId/tracks?limit=$limit',
      accessToken,
    );
    final items = json['items'] as List<dynamic>? ?? const [];
    final tracks = <SpotifyTrackItem>[];
    for (final item in items) {
      if (item is! Map<String, dynamic>) continue;
      final track = item['track'] as Map<String, dynamic>?;
      if (track != null && (track['id'] as String?)?.isNotEmpty == true) {
        tracks.add(SpotifyTrackItem.fromWebApi(track));
      }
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

  @visibleForTesting
  Future<void> debugHandleMethodCall(MethodCall call) =>
      _handleNativeCall(call);
}

class SpotifyAuthExpiredException implements Exception {
  const SpotifyAuthExpiredException();
}
