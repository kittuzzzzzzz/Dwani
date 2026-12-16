import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/music_models.dart';
import 'spotify_service.dart';

class AnimatedCoverService {
  AnimatedCoverService._();
  static final AnimatedCoverService instance = AnimatedCoverService._();

  static const String _webUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const int _maxLocalMp4Bytes = 15 * 1024 * 1024;

  final http.Client _client = http.Client();
  @visibleForTesting
  http.Client? debugClient;
  @visibleForTesting
  bool? debugIsWindowsOverride;
  @visibleForTesting
  Future<Directory> Function()? debugTempDirProvider;

  http.Client get _http => debugClient ?? _client;
  bool get _isWindows =>
      debugIsWindowsOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);

  final Map<String, AnimatedCoverArt?> _cache = {};
  final Map<String, String> _localMp4Cache = {};
  String? _appleDevToken;
  int _appleDevTokenFetchedAtMs = 0;

  void clearCache() {
    _cache.clear();
    _localMp4Cache.clear();
    _appleDevToken = null;
    _appleDevTokenFetchedAtMs = 0;
  }

  void invalidate(String videoId) {
    _cache.removeWhere((k, _) => k == videoId || k.startsWith('$videoId|'));
  }

  static String _cacheKey(
    String videoId,
    AnimatedCoverProviderPreference provider,
    bool preferVertical,
  ) =>
      '$videoId|${provider.name}|${preferVertical ? 'v' : 's'}';

  Future<AnimatedCoverArt?> resolveAnimatedCover(
    SongItem song, {
    String countryCode = 'IN',
    AnimatedCoverProviderPreference provider =
        AnimatedCoverProviderPreference.auto,
    bool preferVertical = false,
  }) async {
    if (song.animatedCoverUrl != null &&
        song.animatedCoverUrl!.trim().isNotEmpty) {
      final direct = song.animatedCoverUrl!.trim();
      return AnimatedCoverArt(
        videoUrl: direct,
        sourceLabel: 'Release Video',
        source: AnimatedCoverSource.custom,
        isHls: direct.toLowerCase().contains('.m3u8'),
        isVertical: preferVertical,
      );
    }

    final key = _cacheKey(song.videoId, provider, preferVertical);
    if (_cache.containsKey(key)) {
      return _cache[key];
    }

    AnimatedCoverArt? chosen;
    switch (provider) {
      case AnimatedCoverProviderPreference.appleMusic:
        chosen = await _fetchFromAppleMusic(
          song,
          countryCode: countryCode,
          preferVertical: preferVertical,
        );
      case AnimatedCoverProviderPreference.spotifyCanvas:
        chosen = await _fetchFromSpotifyCanvas(song);
      case AnimatedCoverProviderPreference.betterLyrics:
        chosen = await _fetchFromBetterLyrics(
          song,
          preferVertical: preferVertical,
        );
      case AnimatedCoverProviderPreference.itunesMusicVideo:
        chosen = await _fetchFromItunesMusicVideo(
          song,
          countryCode: countryCode,
        );
      case AnimatedCoverProviderPreference.auto:
        final results = await Future.wait<AnimatedCoverArt?>([
          _fetchFromAppleMusic(
            song,
            countryCode: countryCode,
            preferVertical: preferVertical,
          ),
          _fetchFromBetterLyrics(
            song,
            preferVertical: preferVertical,
          ),
          _fetchFromSpotifyCanvas(song),
          _fetchFromItunesMusicVideo(
            song,
            countryCode: countryCode,
          ),
        ]);
        final apple = results[0];
        final betterLyrics = results[1];
        final spotify = results[2];
        final itunesVideo = results[3];

        if (preferVertical) {
          // Edge-to-edge Full Cover Art: prefer vertical 9:16 Spotify Canvas or 3:4 motion sleeves
          if (spotify != null) {
            chosen = spotify;
          } else if (apple != null && apple.isVertical) {
            chosen = apple;
          } else if (betterLyrics != null && betterLyrics.isVertical) {
            chosen = betterLyrics;
          } else {
            chosen = apple ?? betterLyrics ?? itunesVideo;
          }
        } else {
          // Square sleeve: prefer 1:1 Apple Music / BetterLyrics first, then Spotify Canvas, then iTunes Video
          if (apple != null && !apple.isVertical) {
            chosen = apple;
          } else if (betterLyrics != null && !betterLyrics.isVertical) {
            chosen = betterLyrics;
          } else {
            chosen = spotify ?? apple ?? betterLyrics ?? itunesVideo;
          }
        }
    }

    if (_cache.length > 150) _cache.clear();
    _cache[key] = chosen;
    return chosen;
  }

  // ==================== SPOTIFY CANVAS ====================

  Future<AnimatedCoverArt?> _fetchFromSpotifyCanvas(SongItem song) async {
    try {
      final spotify = SpotifyService.instance;
      if (!spotify.hasAuthForCanvas) return null;

      String? trackIdOrUri = SpotifyService.extractSpotifyTrackId(song.videoId);
      if (trackIdOrUri == null) {
        final cleanTitle = _cleanTitle(song.title);
        final artist = song.artists.isNotEmpty ? song.artists.first.name : '';
        if (cleanTitle.isEmpty) return null;
        final matched = await spotify.searchTrackForCanvas(cleanTitle, artist);
        trackIdOrUri = matched?.uri.isNotEmpty == true
            ? matched!.uri
            : matched?.id;
      }
      if (trackIdOrUri == null || trackIdOrUri.isEmpty) return null;

      final canvas = await spotify.fetchCanvasUrl(trackIdOrUri);
      if (canvas == null || canvas.canvasUrl.isEmpty) return null;

      final resolvedUrl = await _prepareVideoUrlForPlatform(canvas.canvasUrl);
      if (resolvedUrl == null || resolvedUrl.isEmpty) return null;

      return AnimatedCoverArt(
        videoUrl: resolvedUrl,
        sourceLabel: 'Spotify Canvas',
        source: AnimatedCoverSource.spotifyCanvas,
        isHls: resolvedUrl.toLowerCase().contains('.m3u8'),
        isVertical: true,
      );
    } catch (_) {
      return null;
    }
  }

  // ==================== BETTERLYRICS ARTWORK ====================

  Future<AnimatedCoverArt?> _fetchFromBetterLyrics(
    SongItem song, {
    required bool preferVertical,
  }) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = song.artists.isNotEmpty ? song.artists.first.name.trim() : '';
    if (cleanTitle.isEmpty) return null;

    try {
      final uri = Uri.https('artwork.boidu.dev', '/artwork', {
        's': cleanTitle,
        if (artist.isNotEmpty) 'a': artist,
      });
      final resp = await _http
          .get(uri, headers: const {'User-Agent': _webUserAgent})
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;

      final candidates = <({String url, bool isVertical})>[];
      void addCandidate(dynamic raw, bool isVertical) {
        final url = (raw as String?)?.trim() ?? '';
        if (url.startsWith('http://') || url.startsWith('https://')) {
          candidates.add((url: url, isVertical: isVertical));
        }
      }

      if (preferVertical) {
        addCandidate(decoded['animatedVertical'], true);
        addCandidate(decoded['videoUrlVertical'], true);
        addCandidate(decoded['animated'], false);
        addCandidate(decoded['videoUrl'], false);
      } else {
        addCandidate(decoded['animated'], false);
        addCandidate(decoded['videoUrl'], false);
        addCandidate(decoded['animatedVertical'], true);
        addCandidate(decoded['videoUrlVertical'], true);
      }

      for (final candidate in candidates) {
        final resolvedUrl = await _prepareVideoUrlForPlatform(candidate.url);
        if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
          return AnimatedCoverArt(
            videoUrl: resolvedUrl,
            sourceLabel: 'BetterLyrics Artwork',
            source: AnimatedCoverSource.betterLyrics,
            isHls: resolvedUrl.toLowerCase().contains('.m3u8'),
            isVertical: candidate.isVertical,
          );
        }
      }
      return null;
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  // ==================== APPLE MUSIC MOTION ARTWORK ====================

  Future<AnimatedCoverArt?> _fetchFromAppleMusic(
    SongItem song, {
    required String countryCode,
    required bool preferVertical,
  }) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = song.artists.isNotEmpty ? song.artists.first.name.trim() : '';
    if (cleanTitle.isEmpty) return null;

    final cc = (countryCode.trim().isEmpty || countryCode.toUpperCase() == 'ZZ')
        ? 'us'
        : countryCode.trim().toLowerCase();

    try {
      final searchUri = Uri.https('itunes.apple.com', '/search', {
        'term': '$cleanTitle $artist'.trim(),
        'entity': 'song',
        'limit': '6',
        'country': cc,
      });
      final searchResp = await _http
          .get(searchUri, headers: const {'User-Agent': _webUserAgent})
          .timeout(const Duration(seconds: 6));
      if (searchResp.statusCode != 200) return null;

      final searchJson = jsonDecode(searchResp.body);
      if (searchJson is! Map<String, dynamic>) return null;
      final items = (searchJson['results'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (items.isEmpty) return null;

      final best = _pickBestItunesMatch(
        items,
        cleanTitle: cleanTitle,
        artist: artist,
        album: song.album?.name,
      );
      if (best == null) return null;

      final collectionId = (best['collectionId'] as num?)?.toInt();
      final collectionViewUrl = (best['collectionViewUrl'] as String?)?.trim();
      if (collectionId == null &&
          (collectionViewUrl == null || collectionViewUrl.isEmpty)) {
        return null;
      }

      Map<String, dynamic>? editorialVideo;

      // 1. Try public Apple Music album page serialized server data
      final pageUrl = collectionViewUrl ??
          'https://music.apple.com/$cc/album/$collectionId';
      editorialVideo = await _extractEditorialVideoFromAlbumPage(pageUrl);

      // 2. Fallback: Apple Music catalog API via anonymous WebPlayKit JWT
      if (editorialVideo == null && collectionId != null) {
        final devToken = await _fetchAppleMusicDevToken();
        if (devToken != null) {
          editorialVideo = await _fetchEditorialVideoFromAmpApi(
            collectionId: collectionId,
            country: cc,
            bearerToken: devToken,
          );
        }
      }

      if (editorialVideo == null) return null;
      final picked = _pickEditorialVideoStream(
        editorialVideo,
        preferVertical: preferVertical,
      );
      if (picked == null) return null;

      final resolvedUrl = await _prepareVideoUrlForPlatform(picked.url);
      if (resolvedUrl == null || resolvedUrl.isEmpty) return null;

      return AnimatedCoverArt(
        videoUrl: resolvedUrl,
        sourceLabel: 'Apple Music Motion',
        source: AnimatedCoverSource.appleMusic,
        isHls: resolvedUrl.toLowerCase().contains('.m3u8'),
        isVertical: picked.isVertical,
      );
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  // ==================== ITUNES MUSIC VIDEO FALLBACK ====================

  Future<AnimatedCoverArt?> _fetchFromItunesMusicVideo(
    SongItem song, {
    required String countryCode,
  }) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = song.artists.isNotEmpty ? song.artists.first.name.trim() : '';
    if (cleanTitle.isEmpty) return null;

    final cc = (countryCode.trim().isEmpty || countryCode.toUpperCase() == 'ZZ')
        ? 'us'
        : countryCode.trim().toLowerCase();

    try {
      final searchUri = Uri.https('itunes.apple.com', '/search', {
        'term': '$cleanTitle $artist'.trim(),
        'entity': 'musicVideo',
        'limit': '6',
        'country': cc,
      });
      final resp = await _http
          .get(searchUri, headers: const {'User-Agent': _webUserAgent})
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;
      final items = (decoded['results'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .where((item) {
            final url = (item['previewUrl'] as String?)?.trim() ?? '';
            return url.startsWith('http://') || url.startsWith('https://');
          })
          .toList();
      if (items.isEmpty) return null;

      final best = _pickBestItunesMatch(
        items,
        cleanTitle: cleanTitle,
        artist: artist,
        album: song.album?.name,
      );
      if (best == null) return null;

      final previewUrl = (best['previewUrl'] as String?)?.trim() ?? '';
      if (previewUrl.isEmpty) return null;

      return AnimatedCoverArt(
        videoUrl: previewUrl,
        sourceLabel: 'iTunes Music Video',
        source: AnimatedCoverSource.itunesMusicVideo,
        isHls: previewUrl.toLowerCase().contains('.m3u8'),
        isVertical: false,
      );
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _pickBestItunesMatch(
    List<Map<String, dynamic>> items, {
    required String cleanTitle,
    required String artist,
    String? album,
  }) {
    final normTitle = _normalize(cleanTitle);
    final normArtist = _normalize(artist);
    final normAlbum = album != null ? _normalize(album) : '';

    Map<String, dynamic>? best;
    var bestScore = -1.0;

    for (final item in items) {
      var score = 0.0;
      final t = _normalize(_cleanTitle((item['trackName'] ?? '').toString()));
      final a = _normalize((item['artistName'] ?? '').toString());
      final col = _normalize((item['collectionName'] ?? '').toString());

      if (normTitle.isNotEmpty && t.isNotEmpty) {
        if (t == normTitle) {
          score += 50;
        } else if (t.contains(normTitle) || normTitle.contains(t)) {
          score += 25;
        }
      }
      if (normArtist.isNotEmpty && a.isNotEmpty) {
        if (a == normArtist) {
          score += 40;
        } else if (a.contains(normArtist) || normArtist.contains(a)) {
          score += 20;
        }
      }
      if (normAlbum.isNotEmpty && col.isNotEmpty) {
        if (col == normAlbum) {
          score += 15;
        } else if (col.contains(normAlbum) || normAlbum.contains(col)) {
          score += 8;
        }
      }

      if (best == null || score > bestScore) {
        best = item;
        bestScore = score;
      }
    }
    return bestScore >= 30 ? best : null;
  }

  Future<Map<String, dynamic>?> _extractEditorialVideoFromAlbumPage(
    String pageUrl,
  ) async {
    try {
      final resp = await _http
          .get(
            Uri.parse(pageUrl),
            headers: const {
              'User-Agent': _webUserAgent,
              'Accept': 'text/html,application/xhtml+xml',
            },
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;
      return extractEditorialVideoFromHtml(resp.body);
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static Map<String, dynamic>? extractEditorialVideoFromHtml(String html) {
    final keyMatch = RegExp(r'"editorialVideo"\s*:\s*\{').firstMatch(html);
    if (keyMatch == null) return null;
    final startIdx = html.indexOf('{', keyMatch.start);
    if (startIdx < 0) return null;

    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = startIdx; i < html.length; i++) {
      final ch = html.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5C) {
          escaped = true;
        } else if (ch == 0x22) {
          inString = false;
        }
        continue;
      }
      if (ch == 0x22) {
        inString = true;
      } else if (ch == 0x7B) {
        depth++;
      } else if (ch == 0x7D) {
        depth--;
        if (depth == 0) {
          final slice = html.substring(startIdx, i + 1);
          try {
            final decoded = jsonDecode(slice);
            if (decoded is Map<String, dynamic>) return decoded;
          } catch (_) {
            return null;
          }
          return null;
        }
      }
    }
    return null;
  }

  Future<String?> _fetchAppleMusicDevToken() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_appleDevToken != null &&
        now - _appleDevTokenFetchedAtMs < 6 * 3600 * 1000) {
      return _appleDevToken;
    }

    // 1. Scrape public WebPlayKit JWT from music.apple.com JS bundle
    try {
      final homeResp = await _http
          .get(
            Uri.parse('https://music.apple.com/us/browse'),
            headers: const {'User-Agent': _webUserAgent},
          )
          .timeout(const Duration(seconds: 6));
      if (homeResp.statusCode == 200) {
        final scriptMatch = RegExp(
          r'''<script[^>]+src="(/assets/index[^"]+\.js)"''',
        ).firstMatch(homeResp.body);
        if (scriptMatch != null) {
          final jsUri = Uri.parse(
            'https://music.apple.com${scriptMatch.group(1)}',
          );
          final jsResp = await _http
              .get(jsUri, headers: const {'User-Agent': _webUserAgent})
              .timeout(const Duration(seconds: 6));
          if (jsResp.statusCode == 200) {
            final tokenMatch = RegExp(
              r'eyJhbGciOiJFUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+',
            ).firstMatch(jsResp.body);
            if (tokenMatch != null) {
              _appleDevToken = tokenMatch.group(0);
              _appleDevTokenFetchedAtMs = now;
              return _appleDevToken;
            }
          }
        }
      }
    } catch (_) {}

    // 2. Fallback: public Apple Music JWT mint endpoint
    try {
      final mintResp = await _http
          .get(
            Uri.parse('https://am-mint.binimum.org/token'),
            headers: const {'User-Agent': _webUserAgent},
          )
          .timeout(const Duration(seconds: 6));
      if (mintResp.statusCode == 200) {
        final decoded = jsonDecode(mintResp.body);
        if (decoded is Map<String, dynamic>) {
          final token = (decoded['token'] as String?)?.trim() ?? '';
          if (token.startsWith('eyJ') && token.contains('.')) {
            _appleDevToken = token;
            _appleDevTokenFetchedAtMs = now;
            return _appleDevToken;
          }
        }
      }
    } catch (_) {}

    return null;
  }

  Future<Map<String, dynamic>?> _fetchEditorialVideoFromAmpApi({
    required int collectionId,
    required String country,
    required String bearerToken,
  }) async {
    try {
      final uri = Uri.https(
        'amp-api.music.apple.com',
        '/v1/catalog/$country/albums/$collectionId',
        {'extend': 'editorialVideo'},
      );
      final resp = await _http
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $bearerToken',
              'Origin': 'https://music.apple.com',
              'Referer': 'https://music.apple.com/',
              'User-Agent': _webUserAgent,
            },
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final data = decoded['data'] as List<dynamic>?;
      if (data == null || data.isEmpty) return null;
      final first = data.first as Map<String, dynamic>;
      final attrs = first['attributes'] as Map<String, dynamic>?;
      final ev = attrs?['editorialVideo'];
      return ev is Map<String, dynamic> ? ev : null;
    } catch (_) {
      return null;
    }
  }

  ({String url, bool isVertical})? _pickEditorialVideoStream(
    Map<String, dynamic> editorialVideo, {
    bool preferVertical = false,
  }) {
    final squareKeys = const ['motionDetailSquare', 'motionSquareVideo1x1'];
    final tallKeys = const ['motionDetailTall', 'motionTallVideo3x4'];
    final orderedGroups = preferVertical
        ? [(keys: tallKeys, isVertical: true), (keys: squareKeys, isVertical: false)]
        : [(keys: squareKeys, isVertical: false), (keys: tallKeys, isVertical: true)];

    for (final group in orderedGroups) {
      for (final key in group.keys) {
        final entry = editorialVideo[key];
        if (entry is Map) {
          final url = (entry['video'] as String?)?.trim() ?? '';
          if (url.isNotEmpty) {
            return (url: url, isVertical: group.isVertical);
          }
        }
      }
    }
    return null;
  }

  // ==================== HLS / WINDOWS MP4 PREPARATION ====================

  Future<String?> _prepareVideoUrlForPlatform(String rawUrl) async {
    if (!rawUrl.toLowerCase().contains('.m3u8')) {
      return rawUrl;
    }

    try {
      final masterUri = Uri.parse(rawUrl);
      final masterResp = await _http
          .get(masterUri, headers: const {'User-Agent': _webUserAgent})
          .timeout(const Duration(seconds: 6));
      if (masterResp.statusCode != 200) return null;

      final variantUri = _pickBestAvcVariantUri(masterUri, masterResp.body);
      final targetUri = variantUri ?? masterUri;

      if (!_isWindows) {
        return targetUri.toString();
      }

      // Windows Media Foundation (video_player_win) requires a direct MP4 file
      // rather than an .m3u8 playlist. Unwrap the variant HLS into a cached MP4.
      if (_localMp4Cache.containsKey(rawUrl)) {
        final existing = File(_localMp4Cache[rawUrl]!);
        if (await existing.exists()) return existing.path;
      }

      final mediaResp = await _http
          .get(targetUri, headers: const {'User-Agent': _webUserAgent})
          .timeout(const Duration(seconds: 6));
      if (mediaResp.statusCode != 200) return null;

      final parsed = parseHlsMediaSegments(targetUri, mediaResp.body);
      if (parsed.segments.isEmpty) return null;

      // Single direct un-segmented MP4 URL
      if (parsed.initMapUrl == null &&
          parsed.segments.length == 1 &&
          parsed.segments.first.byteRangeLength == null &&
          parsed.segments.first.url.toLowerCase().contains('.mp4')) {
        return parsed.segments.first.url;
      }

      final builder = BytesBuilder(copy: false);
      if (parsed.initMapUrl != null) {
        final initResp = await _http
            .get(
              Uri.parse(parsed.initMapUrl!),
              headers: const {'User-Agent': _webUserAgent},
            )
            .timeout(const Duration(seconds: 6));
        if (initResp.statusCode != 200) return null;
        builder.add(initResp.bodyBytes);
      }

      for (final seg in parsed.segments) {
        if (builder.length > _maxLocalMp4Bytes) return null;
        final headers = <String, String>{'User-Agent': _webUserAgent};
        if (seg.byteRangeLength != null && seg.byteRangeOffset != null) {
          final end = seg.byteRangeOffset! + seg.byteRangeLength! - 1;
          headers['Range'] = 'bytes=${seg.byteRangeOffset}-$end';
        }
        final segResp = await _http
            .get(Uri.parse(seg.url), headers: headers)
            .timeout(const Duration(seconds: 6));
        if (segResp.statusCode != 200 && segResp.statusCode != 206) {
          return null;
        }
        builder.add(segResp.bodyBytes);
      }

      final mp4Bytes = builder.takeBytes();
      if (mp4Bytes.isEmpty) return null;

      final tempDir = debugTempDirProvider != null
          ? await debugTempDirProvider!()
          : await getTemporaryDirectory();
      final hash = rawUrl.hashCode.toUnsigned(32).toRadixString(16);
      final outFile = File(
        '${tempDir.path}${Platform.pathSeparator}dwani_cover_$hash.mp4',
      );
      await outFile.writeAsBytes(mp4Bytes, flush: true);
      _localMp4Cache[rawUrl] = outFile.path;
      return outFile.path;
    } catch (_) {
      return _isWindows ? null : rawUrl;
    }
  }

  @visibleForTesting
  static Uri? pickBestAvcVariantUriForTest(Uri baseUri, String masterBody) =>
      _pickBestAvcVariantUri(baseUri, masterBody);

  static Uri? _pickBestAvcVariantUri(Uri baseUri, String masterBody) {
    if (!masterBody.contains('#EXT-X-STREAM-INF:')) return null;
    final lines = masterBody.split(RegExp(r'\r?\n'));

    final candidates = <({String url, int width, bool isAvc, int bw})>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;

      final codecsMatch = RegExp(r'CODECS="([^"]+)"').firstMatch(line);
      final codecs = (codecsMatch?.group(1) ?? '').toLowerCase();
      final isAvc = codecs.contains('avc1') || !codecs.contains('hvc1');
      final resMatch = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
      final width = int.tryParse(resMatch?.group(1) ?? '') ?? 0;
      final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
      final bw = int.tryParse(bwMatch?.group(1) ?? '') ?? 0;

      for (var j = i + 1; j < lines.length; j++) {
        final next = lines[j].trim();
        if (next.isEmpty || next.startsWith('#')) continue;
        candidates.add((url: next, width: width, isAvc: isAvc, bw: bw));
        break;
      }
    }
    if (candidates.isEmpty) return null;

    final avcOnly = candidates.where((c) => c.isAvc).toList();
    final pool = avcOnly.isNotEmpty ? avcOnly : candidates;
    pool.sort((a, b) {
      // Prefer 720p-1080p for crisp sleeve without wasting memory on 4K
      final aIdeal = (a.width >= 600 && a.width <= 1200) ? 1 : 0;
      final bIdeal = (b.width >= 600 && b.width <= 1200) ? 1 : 0;
      if (aIdeal != bIdeal) return bIdeal.compareTo(aIdeal);
      final wCmp = b.width.compareTo(a.width);
      if (wCmp != 0) return wCmp;
      return b.bw.compareTo(a.bw);
    });
    return baseUri.resolve(pool.first.url);
  }

  @visibleForTesting
  static ({String? initMapUrl, List<({String url, int? byteRangeLength, int? byteRangeOffset})> segments})
      parseHlsMediaSegments(Uri playlistUri, String body) {
    String? initMapUrl;
    final segments = <({String url, int? byteRangeLength, int? byteRangeOffset})>[];
    int? nextLen;
    int? nextOffset;
    var runningOffset = 0;

    for (final rawLine in body.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-MAP:')) {
        final m = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (m != null) {
          initMapUrl = playlistUri.resolve(m.group(1)!).toString();
        }
        continue;
      }
      if (line.startsWith('#EXT-X-BYTERANGE:')) {
        final spec = line.substring('#EXT-X-BYTERANGE:'.length).trim();
        final parts = spec.split('@');
        nextLen = int.tryParse(parts[0]);
        if (parts.length > 1) {
          nextOffset = int.tryParse(parts[1]);
        } else {
          nextOffset = runningOffset;
        }
        if (nextLen != null && nextOffset != null) {
          runningOffset = nextOffset + nextLen;
        }
        continue;
      }
      if (line.startsWith('#')) continue;
      segments.add((
        url: playlistUri.resolve(line).toString(),
        byteRangeLength: nextLen,
        byteRangeOffset: nextOffset,
      ));
      nextLen = null;
      nextOffset = null;
    }
    return (initMapUrl: initMapUrl, segments: segments);
  }

  static String _cleanTitle(String title) {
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

  static String _normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}
