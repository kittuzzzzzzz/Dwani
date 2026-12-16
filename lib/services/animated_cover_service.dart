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
    _cache.remove(videoId);
  }

  Future<AnimatedCoverArt?> resolveAnimatedCover(
    SongItem song, {
    String countryCode = 'IN',
  }) async {
    if (song.animatedCoverUrl != null &&
        song.animatedCoverUrl!.trim().isNotEmpty) {
      final direct = song.animatedCoverUrl!.trim();
      return AnimatedCoverArt(
        videoUrl: direct,
        sourceLabel: 'Release Video',
        source: AnimatedCoverSource.custom,
        isHls: direct.toLowerCase().contains('.m3u8'),
      );
    }

    if (_cache.containsKey(song.videoId)) {
      return _cache[song.videoId];
    }

    final spotifyFut = _fetchFromSpotifyCanvas(song);
    final appleFut = _fetchFromAppleMusic(song, countryCode: countryCode);

    final results = await Future.wait<AnimatedCoverArt?>([
      appleFut,
      spotifyFut,
    ]);
    final apple = results[0];
    final spotify = results[1];

    // Prefer 1:1 square Apple Music animated cover when available; fall back to Spotify Canvas.
    final chosen = (apple != null && !apple.isVertical)
        ? apple
        : (spotify ?? apple);

    if (_cache.length > 150) _cache.clear();
    _cache[song.videoId] = chosen;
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

      return AnimatedCoverArt(
        videoUrl: canvas.canvasUrl,
        sourceLabel: 'Spotify Canvas',
        source: AnimatedCoverSource.spotifyCanvas,
        isHls: canvas.canvasUrl.toLowerCase().contains('.m3u8'),
        isVertical: true,
      );
    } catch (_) {
      return null;
    }
  }

  // ==================== APPLE MUSIC MOTION ARTWORK ====================

  Future<AnimatedCoverArt?> _fetchFromAppleMusic(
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
      if (collectionId == null && (collectionViewUrl == null || collectionViewUrl.isEmpty)) {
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
      final picked = _pickEditorialVideoStream(editorialVideo);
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
      final t = _normalize((item['trackName'] ?? '').toString());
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
    try {
      final homeResp = await _http
          .get(
            Uri.parse('https://music.apple.com/us/browse'),
            headers: const {'User-Agent': _webUserAgent},
          )
          .timeout(const Duration(seconds: 6));
      if (homeResp.statusCode != 200) return null;

      final scriptMatch = RegExp(
        r'''<script[^>]+src="(/assets/index[^"]+\.js)"''',
      ).firstMatch(homeResp.body);
      if (scriptMatch == null) return null;

      final jsUri = Uri.parse('https://music.apple.com${scriptMatch.group(1)}');
      final jsResp = await _http
          .get(jsUri, headers: const {'User-Agent': _webUserAgent})
          .timeout(const Duration(seconds: 6));
      if (jsResp.statusCode != 200) return null;

      final tokenMatch = RegExp(
        r'eyJhbGciOiJFUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+',
      ).firstMatch(jsResp.body);
      if (tokenMatch != null) {
        _appleDevToken = tokenMatch.group(0);
        _appleDevTokenFetchedAtMs = now;
        return _appleDevToken;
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
    Map<String, dynamic> editorialVideo,
  ) {
    for (final key in const ['motionDetailSquare', 'motionSquareVideo1x1']) {
      final entry = editorialVideo[key];
      if (entry is Map) {
        final url = (entry['video'] as String?)?.trim() ?? '';
        if (url.isNotEmpty) {
          return (url: url, isVertical: false);
        }
      }
    }
    for (final key in const ['motionDetailTall', 'motionTallVideo3x4']) {
      final entry = editorialVideo[key];
      if (entry is Map) {
        final url = (entry['video'] as String?)?.trim() ?? '';
        if (url.isNotEmpty) {
          return (url: url, isVertical: true);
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
      if (masterResp.statusCode != 200) return rawUrl;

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
        .replaceAll(RegExp(r'\(Audio\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\(feat\..*?\)', caseSensitive: false), '')
        .trim();
  }

  static String _normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}
