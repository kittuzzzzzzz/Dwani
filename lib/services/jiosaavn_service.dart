import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import 'lossless_audio_service.dart';
import 'ytmusic_service.dart';

class JioSaavnHomeFeed {
  final List<SongItem> songs;
  final List<HomeCardItem> playlists;
  final List<HomeCardItem> albums;

  const JioSaavnHomeFeed({
    this.songs = const [],
    this.playlists = const [],
    this.albums = const [],
  });

  bool get isEmpty => songs.isEmpty && playlists.isEmpty && albums.isEmpty;
}

class JioSaavnService {
  JioSaavnService._();
  static final JioSaavnService instance = JioSaavnService._();

  static const String defaultBaseUrl = 'https://saavn.sumit.co';
  static const String _prefBaseUrl = 'dwani_jiosaavn_base_url';

  static const String songPrefix = 'saavn:';
  static const String albumPrefix = 'saavn:album:';
  static const String playlistPrefix = 'saavn:playlist:';
  static const String artistPrefix = 'saavn:artist:';

  static const List<String> exploreCategories = [
    'Trending',
    'Hindi',
    'Punjabi',
    'English',
    'Tamil',
    'Telugu',
    '90s',
    'Lo-fi',
    'Workout',
  ];

  final http.Client _client = http.Client();
  @visibleForTesting
  http.Client? debugClient;
  String _baseUrl = defaultBaseUrl;

  /// Maps raw JioSaavn song ID -> available `(bitrateKbps, url)` pairs.
  final Map<String, List<({int bitrateKbps, String url})>> _downloadUrlCache =
      {};

  String get baseUrl => _baseUrl;
  bool get isUsingCustomServer => _baseUrl != defaultBaseUrl;

  static bool isSaavnSongId(String? id) =>
      id != null && id.startsWith(songPrefix) && !isSaavnBrowseId(id);

  static bool isSaavnBrowseId(String? browseId) =>
      browseId != null &&
      (browseId.startsWith(albumPrefix) ||
          browseId.startsWith(playlistPrefix) ||
          browseId.startsWith(artistPrefix));

  static String rawSongId(String id) =>
      id.startsWith(songPrefix) ? id.substring(songPrefix.length) : id;

  static String makeSongId(String rawId) =>
      rawId.startsWith(songPrefix) ? rawId : '$songPrefix$rawId';

  static String makeAlbumBrowseId(String rawId) =>
      rawId.startsWith(albumPrefix) ? rawId : '$albumPrefix$rawId';

  static String makePlaylistBrowseId(String rawId) =>
      rawId.startsWith(playlistPrefix) ? rawId : '$playlistPrefix$rawId';

  static String makeArtistBrowseId(String rawId) =>
      rawId.startsWith(artistPrefix) ? rawId : '$artistPrefix$rawId';

  static String normalizeBaseUrl(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return defaultBaseUrl;
    var url = trimmed;
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url.isEmpty ? defaultBaseUrl : url;
  }

  Future<void> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    _baseUrl = normalizeBaseUrl(prefs.getString(_prefBaseUrl));
  }

  Future<void> setBaseUrl(String? url) async {
    final normalized = normalizeBaseUrl(url);
    _baseUrl = normalized;
    _downloadUrlCache.clear();
    final prefs = await SharedPreferences.getInstance();
    if (normalized == defaultBaseUrl) {
      await prefs.remove(_prefBaseUrl);
    } else {
      await prefs.setString(_prefBaseUrl, normalized);
    }
  }

  static String decodeHtmlEntities(String input) {
    if (input.isEmpty || !input.contains('&')) return input;
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
  }

  static String bestImageUrl(dynamic images) {
    if (images is String) return images;
    if (images is! List || images.isEmpty) return '';
    String? best500;
    String? best150;
    String fallback = '';
    for (final item in images) {
      if (item is! Map<String, dynamic>) continue;
      final url = (item['url'] ?? item['link'] ?? '') as String;
      if (url.isEmpty) continue;
      fallback = url;
      final quality = (item['quality'] ?? '') as String;
      if (quality.contains('500')) {
        best500 = url;
      } else if (quality.contains('150')) {
        best150 = url;
      }
    }
    return best500 ?? best150 ?? fallback;
  }

  static int? _parseInt(dynamic val) {
    if (val is int) return val;
    if (val is num) return val.toInt();
    if (val is String) return int.tryParse(val.trim());
    return null;
  }

  static List<({int bitrateKbps, String url})> _extractDownloadUrls(
    dynamic rawList,
  ) {
    if (rawList is! List) return const [];
    final out = <({int bitrateKbps, String url})>[];
    for (final entry in rawList) {
      if (entry is! Map<String, dynamic>) continue;
      final url = (entry['url'] ?? entry['link'] ?? '') as String;
      if (url.isEmpty) continue;
      final q = (entry['quality'] ?? '').toString();
      final match = RegExp(r'(\d+)').firstMatch(q);
      final kbps = match != null ? int.tryParse(match.group(1)!) ?? 160 : 160;
      out.add((bitrateKbps: kbps, url: url));
    }
    out.sort((a, b) => a.bitrateKbps.compareTo(b.bitrateKbps));
    return out;
  }

  ({int bitrateKbps, String url})? _pickQualityUrl(
    List<({int bitrateKbps, String url})> urls,
    AudioQualityTier quality,
  ) {
    if (urls.isEmpty) return null;
    switch (quality) {
      case AudioQualityTier.lossless:
      case AudioQualityTier.high:
        return urls.last; // Highest available (typically 320 kbps AAC)
      case AudioQualityTier.standard:
        return urls.firstWhere(
          (u) => u.bitrateKbps >= 160,
          orElse: () => urls.firstWhere(
            (u) => u.bitrateKbps >= 96,
            orElse: () => urls.last,
          ),
        );
    }
  }

  void invalidateStreamCache(String songId) {
    _downloadUrlCache.remove(rawSongId(songId));
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final uri = Uri.parse('$_baseUrl$path').replace(
      queryParameters: queryParameters,
    );
    final resp = await (debugClient ?? _client)
        .get(
          uri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'DwaniMusic/1.0',
          },
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode != 200) {
      throw Exception('JioSaavn API returned ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    if (decoded['success'] == false) {
      throw Exception(
        decoded['message']?.toString() ?? 'JioSaavn API request failed',
      );
    }
    return decoded;
  }

  // ==================== PARSERS ====================

  SongItem? parseSongJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final rawTitle = (json['name'] ?? json['title'] ?? '').toString().trim();
    if (id.isEmpty || rawTitle.isEmpty) return null;

    final title = decodeHtmlEntities(rawTitle);
    final artists = <ArtistRef>[];

    final artistsObj = json['artists'];
    if (artistsObj is Map<String, dynamic>) {
      final primary = artistsObj['primary'] as List<dynamic>? ?? const [];
      for (final a in primary) {
        if (a is! Map<String, dynamic>) continue;
        final name = decodeHtmlEntities((a['name'] ?? '').toString().trim());
        final aId = (a['id'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        artists.add(
          ArtistRef(
            name: name,
            browseId: aId.isNotEmpty ? makeArtistBrowseId(aId) : null,
          ),
        );
      }
      if (artists.isEmpty) {
        final featured = artistsObj['featured'] as List<dynamic>? ?? const [];
        for (final a in featured) {
          if (a is! Map<String, dynamic>) continue;
          final name = decodeHtmlEntities((a['name'] ?? '').toString().trim());
          final aId = (a['id'] ?? '').toString().trim();
          if (name.isEmpty) continue;
          artists.add(
            ArtistRef(
              name: name,
              browseId: aId.isNotEmpty ? makeArtistBrowseId(aId) : null,
            ),
          );
        }
      }
    }

    if (artists.isEmpty) {
      final primaryStr = decodeHtmlEntities(
        (json['primaryArtists'] ?? json['singers'] ?? '').toString().trim(),
      );
      if (primaryStr.isNotEmpty) {
        for (final part in primaryStr.split(',')) {
          final name = part.trim();
          if (name.isNotEmpty) artists.add(ArtistRef(name: name));
        }
      }
    }

    AlbumRef? album;
    final albumRaw = json['album'];
    if (albumRaw is Map<String, dynamic>) {
      final albName = decodeHtmlEntities((albumRaw['name'] ?? '').toString().trim());
      final albId = (albumRaw['id'] ?? '').toString().trim();
      if (albName.isNotEmpty) {
        album = AlbumRef(
          name: albName,
          browseId: albId.isNotEmpty ? makeAlbumBrowseId(albId) : null,
        );
      }
    } else if (albumRaw is String && albumRaw.trim().isNotEmpty) {
      album = AlbumRef(name: decodeHtmlEntities(albumRaw.trim()));
    }

    final durationSec = _parseInt(json['duration']);
    final thumb = bestImageUrl(json['image']);
    final explicit = json['explicitContent'] == true;
    final playCount = _parseInt(json['playCount']);

    final downloads = _extractDownloadUrls(json['downloadUrl']);
    if (downloads.isNotEmpty) {
      if (_downloadUrlCache.length > 400) _downloadUrlCache.clear();
      _downloadUrlCache[id] = downloads;
    }

    return SongItem(
      videoId: makeSongId(id),
      title: title,
      artists: artists,
      album: album,
      durationSeconds: durationSec,
      thumbnailUrl: thumb,
      isExplicit: explicit,
      views: playCount != null ? _formatPlays(playCount) : null,
    );
  }

  static String _formatPlays(int plays) {
    if (plays >= 1000000) {
      return '${(plays / 1000000).toStringAsFixed(1)}M plays';
    }
    if (plays >= 1000) {
      return '${(plays / 1000).toStringAsFixed(0)}K plays';
    }
    return '$plays plays';
  }

  HomeCardItem? _parseAlbumCard(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final title = decodeHtmlEntities((json['name'] ?? json['title'] ?? '').toString().trim());
    if (id.isEmpty || title.isEmpty) return null;

    var subtitle = '';
    final artistsObj = json['artists'];
    if (artistsObj is Map<String, dynamic>) {
      final primary = artistsObj['primary'] as List<dynamic>? ?? const [];
      subtitle = primary
          .whereType<Map<String, dynamic>>()
          .map((a) => decodeHtmlEntities((a['name'] ?? '').toString().trim()))
          .where((n) => n.isNotEmpty)
          .join(', ');
    }
    if (subtitle.isEmpty) {
      subtitle = decodeHtmlEntities(
        (json['artist'] ?? json['description'] ?? json['year'] ?? '').toString().trim(),
      );
    }

    return HomeCardItem(
      type: HomeCardType.album,
      title: title,
      subtitle: subtitle.isNotEmpty ? subtitle : 'JioSaavn Album',
      thumbnailUrl: bestImageUrl(json['image']),
      browseId: makeAlbumBrowseId(id),
    );
  }

  HomeCardItem? _parsePlaylistCard(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final title = decodeHtmlEntities((json['name'] ?? json['title'] ?? '').toString().trim());
    if (id.isEmpty || title.isEmpty) return null;

    final songCount = _parseInt(json['songCount']);
    final lang = (json['language'] ?? '').toString().trim();
    final desc = decodeHtmlEntities((json['description'] ?? '').toString().trim());
    final subtitleParts = <String>[
      if (songCount != null && songCount > 0) '$songCount songs',
      if (lang.isNotEmpty) '${lang[0].toUpperCase()}${lang.substring(1)}',
      if (songCount == null && desc.isNotEmpty) desc,
    ];

    return HomeCardItem(
      type: HomeCardType.playlist,
      title: title,
      subtitle: subtitleParts.isNotEmpty ? subtitleParts.join(' • ') : 'JioSaavn Playlist',
      thumbnailUrl: bestImageUrl(json['image']),
      browseId: makePlaylistBrowseId(id),
    );
  }

  HomeCardItem? _parseArtistCard(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final title = decodeHtmlEntities((json['name'] ?? json['title'] ?? '').toString().trim());
    if (id.isEmpty || title.isEmpty) return null;

    final role = decodeHtmlEntities(
      (json['role'] ?? json['description'] ?? 'Artist').toString().trim(),
    );

    return HomeCardItem(
      type: HomeCardType.artist,
      title: title,
      subtitle: role.isNotEmpty ? role : 'Artist',
      thumbnailUrl: bestImageUrl(json['image']),
      browseId: makeArtistBrowseId(id),
    );
  }

  // ==================== SEARCH ====================

  Future<List<SongItem>> searchSongs(
    String query, {
    int page = 0,
    int limit = 20,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final json = await _get(
      '/api/search/songs',
      queryParameters: {
        'query': trimmed,
        'page': '$page',
        'limit': '$limit',
      },
    );
    final results = json['data']?['results'] as List<dynamic>? ?? const [];
    return results
        .whereType<Map<String, dynamic>>()
        .map(parseSongJson)
        .whereType<SongItem>()
        .toList();
  }

  Future<List<HomeCardItem>> searchAlbums(
    String query, {
    int page = 0,
    int limit = 15,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final json = await _get(
      '/api/search/albums',
      queryParameters: {
        'query': trimmed,
        'page': '$page',
        'limit': '$limit',
      },
    );
    final results = json['data']?['results'] as List<dynamic>? ?? const [];
    return results
        .whereType<Map<String, dynamic>>()
        .map(_parseAlbumCard)
        .whereType<HomeCardItem>()
        .toList();
  }

  Future<List<HomeCardItem>> searchPlaylists(
    String query, {
    int page = 0,
    int limit = 15,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final json = await _get(
      '/api/search/playlists',
      queryParameters: {
        'query': trimmed,
        'page': '$page',
        'limit': '$limit',
      },
    );
    final results = json['data']?['results'] as List<dynamic>? ?? const [];
    return results
        .whereType<Map<String, dynamic>>()
        .map(_parsePlaylistCard)
        .whereType<HomeCardItem>()
        .toList();
  }

  Future<List<HomeCardItem>> searchArtists(
    String query, {
    int page = 0,
    int limit = 15,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final json = await _get(
      '/api/search/artists',
      queryParameters: {
        'query': trimmed,
        'page': '$page',
        'limit': '$limit',
      },
    );
    final results = json['data']?['results'] as List<dynamic>? ?? const [];
    return results
        .whereType<Map<String, dynamic>>()
        .map(_parseArtistCard)
        .whereType<HomeCardItem>()
        .toList();
  }

  Future<SearchResults> search(
    String query, {
    SearchFilter filter = SearchFilter.all,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchResults();

    switch (filter) {
      case SearchFilter.songs:
      case SearchFilter.videos:
        final songs = await searchSongs(trimmed, limit: 25);
        return SearchResults(songs: songs);
      case SearchFilter.albums:
        final albums = await searchAlbums(trimmed, limit: 20);
        return SearchResults(albums: albums);
      case SearchFilter.playlists:
        final playlists = await searchPlaylists(trimmed, limit: 20);
        return SearchResults(playlists: playlists);
      case SearchFilter.artists:
        final artists = await searchArtists(trimmed, limit: 20);
        return SearchResults(artists: artists);
      case SearchFilter.all:
        final results = await Future.wait([
          searchSongs(trimmed, limit: 15).catchError((_) => <SongItem>[]),
          searchAlbums(trimmed, limit: 8).catchError((_) => <HomeCardItem>[]),
          searchPlaylists(trimmed, limit: 8).catchError((_) => <HomeCardItem>[]),
          searchArtists(trimmed, limit: 6).catchError((_) => <HomeCardItem>[]),
        ]);
        return SearchResults(
          songs: results[0] as List<SongItem>,
          albums: results[1] as List<HomeCardItem>,
          playlists: results[2] as List<HomeCardItem>,
          artists: results[3] as List<HomeCardItem>,
        );
    }
  }

  // ==================== AUDIO STREAM RESOLUTION ====================

  Future<AudioStreamInfo> getAudioStreamInfo(
    String songId, {
    AudioQualityTier quality = AudioQualityTier.lossless,
    bool forceRefresh = false,
  }) async {
    final rawId = rawSongId(songId);
    List<({int bitrateKbps, String url})>? urls =
        forceRefresh ? null : _downloadUrlCache[rawId];

    if (urls == null || urls.isEmpty) {
      final json = await _get('/api/songs/$rawId');
      final data = json['data'];
      Map<String, dynamic>? songObj;
      if (data is List && data.isNotEmpty && data.first is Map<String, dynamic>) {
        songObj = data.first as Map<String, dynamic>;
      } else if (data is Map<String, dynamic>) {
        songObj = data;
      }
      if (songObj != null) {
        urls = _extractDownloadUrls(songObj['downloadUrl']);
        if (urls.isNotEmpty) {
          _downloadUrlCache[rawId] = urls;
        }
      }
    }

    final picked = urls != null ? _pickQualityUrl(urls, quality) : null;
    if (picked == null || picked.url.isEmpty) {
      throw Exception('No JioSaavn audio stream found for $rawId');
    }

    return AudioStreamInfo(
      url: picked.url,
      headers: const {'User-Agent': 'DwaniMusic/1.0'},
      mimeType: 'audio/mp4',
      bitrateBps: picked.bitrateKbps * 1000,
      sampleRateHz: 44100,
      channels: 2,
      codec: 'mp4a.40.2',
      clientTag: 'JIOSAAVN',
    );
  }

  // ==================== BROWSE ALBUM / PLAYLIST / ARTIST ====================

  Future<BrowseDetail> getBrowseDetail(String browseId) async {
    if (browseId.startsWith(albumPrefix)) {
      final id = browseId.substring(albumPrefix.length);
      final json = await _get('/api/albums', queryParameters: {'id': id});
      final data = json['data'] as Map<String, dynamic>? ?? const {};
      final title = decodeHtmlEntities(
        (data['name'] ?? data['title'] ?? 'Album').toString(),
      );
      final desc = decodeHtmlEntities((data['description'] ?? '').toString());
      final thumb = bestImageUrl(data['image']);
      final songsRaw = data['songs'] as List<dynamic>? ?? const [];
      final tracks = songsRaw
          .whereType<Map<String, dynamic>>()
          .map(parseSongJson)
          .whereType<SongItem>()
          .toList();
      final year = (data['year'] ?? '').toString();
      final subtitle = [
        if (year.isNotEmpty) year,
        '${tracks.length} tracks',
        'JioSaavn',
      ].join(' • ');

      return BrowseDetail(
        browseId: browseId,
        title: title,
        subtitle: subtitle,
        description: desc,
        thumbnailUrl: thumb,
        isAlbum: true,
        tracks: tracks,
      );
    }

    if (browseId.startsWith(playlistPrefix)) {
      final id = browseId.substring(playlistPrefix.length);
      final json = await _get(
        '/api/playlists',
        queryParameters: {'id': id, 'limit': '60'},
      );
      final data = json['data'] as Map<String, dynamic>? ?? const {};
      final title = decodeHtmlEntities(
        (data['name'] ?? data['title'] ?? 'Playlist').toString(),
      );
      final desc = decodeHtmlEntities((data['description'] ?? '').toString());
      final thumb = bestImageUrl(data['image']);
      final songsRaw = data['songs'] as List<dynamic>? ?? const [];
      final tracks = songsRaw
          .whereType<Map<String, dynamic>>()
          .map(parseSongJson)
          .whereType<SongItem>()
          .toList();

      return BrowseDetail(
        browseId: browseId,
        title: title,
        subtitle: '${tracks.length} tracks • JioSaavn',
        description: desc,
        thumbnailUrl: thumb,
        isAlbum: false,
        tracks: tracks,
      );
    }

    throw Exception('Unsupported JioSaavn browseId: $browseId');
  }

  Future<ArtistDetail> getArtistDetail(String browseId) async {
    final id = browseId.startsWith(artistPrefix)
        ? browseId.substring(artistPrefix.length)
        : browseId;
    final json = await _get(
      '/api/artists',
      queryParameters: {
        'id': id,
        'songCount': '20',
        'albumCount': '12',
      },
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    final name = decodeHtmlEntities((data['name'] ?? 'Artist').toString());
    final followerCount = _parseInt(data['followerCount']);
    final fanCount = _parseInt(data['fanCount']);
    final followers = followerCount ?? fanCount;
    final subscribers = followers != null && followers > 0
        ? '${_formatPlays(followers).replaceAll(' plays', '')} listeners • JioSaavn'
        : 'JioSaavn Artist';

    final topSongsRaw = data['topSongs'] as List<dynamic>? ?? const [];
    final topSongs = topSongsRaw
        .whereType<Map<String, dynamic>>()
        .map(parseSongJson)
        .whereType<SongItem>()
        .toList();

    final topAlbumsRaw = data['topAlbums'] as List<dynamic>? ?? const [];
    final albums = topAlbumsRaw
        .whereType<Map<String, dynamic>>()
        .map(_parseAlbumCard)
        .whereType<HomeCardItem>()
        .toList();

    final singlesRaw = data['singles'] as List<dynamic>? ?? const [];
    final singles = singlesRaw
        .whereType<Map<String, dynamic>>()
        .map(_parseAlbumCard)
        .whereType<HomeCardItem>()
        .toList();

    return ArtistDetail(
      browseId: makeArtistBrowseId(id),
      name: name,
      description: decodeHtmlEntities((data['dominantType'] ?? '').toString()),
      subscribers: subscribers,
      thumbnailUrl: bestImageUrl(data['image']),
      topSongs: topSongs,
      albums: albums,
      singles: singles,
    );
  }

  // ==================== EXPLORE & RADIO ====================

  Future<JioSaavnHomeFeed> getExploreFeed({String category = 'Trending'}) async {
    final cleanCat = category.trim().isEmpty ? 'Trending' : category.trim();
    final songQuery =
        cleanCat == 'Trending' ? 'Trending Hindi' : '$cleanCat top songs';
    final playlistQuery =
        cleanCat == 'Trending' ? 'Top Hindi' : 'Top $cleanCat';
    final albumQuery =
        cleanCat == 'Trending' ? 'New Hindi' : '$cleanCat hits';

    final res = await Future.wait([
      searchSongs(songQuery, limit: 16).catchError((_) => <SongItem>[]),
      searchPlaylists(playlistQuery, limit: 12).catchError((_) => <HomeCardItem>[]),
      searchAlbums(albumQuery, limit: 12).catchError((_) => <HomeCardItem>[]),
    ]);

    return JioSaavnHomeFeed(
      songs: res[0] as List<SongItem>,
      playlists: res[1] as List<HomeCardItem>,
      albums: res[2] as List<HomeCardItem>,
    );
  }

  Future<List<SongItem>> getRelatedTracks(SongItem song) async {
    final rawId = rawSongId(song.videoId);
    try {
      final json = await _get(
        '/api/songs/$rawId/suggestions',
        queryParameters: {'limit': '12'},
      );
      final data = json['data'] as List<dynamic>? ?? const [];
      final suggestions = data
          .whereType<Map<String, dynamic>>()
          .map(parseSongJson)
          .whereType<SongItem>()
          .where((s) => s.videoId != song.videoId)
          .toList();
      if (suggestions.isNotEmpty) return suggestions;
    } catch (_) {}

    final artistQuery = song.artists.isNotEmpty
        ? song.artists.first.name
        : song.title;
    final fallback = await searchSongs(artistQuery, limit: 12);
    return fallback.where((s) => s.videoId != song.videoId).toList();
  }

  Future<bool> testConnection() async {
    try {
      final songs = await searchSongs('kesariya', limit: 1);
      return songs.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    _client.close();
  }
}
