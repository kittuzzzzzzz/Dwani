import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/music_models.dart';
import 'jiosaavn_service.dart';
import 'ytmusic_service.dart';

enum LyricsProviderType {
  auto('Auto (Best Match)', 'Tries all providers, preferring synced lyrics'),
  lrclib('LRCLIB', 'Community synced & plain LRC database'),
  kugou('KuGou', 'Synced LRC lyrics via KuGou'),
  youtubeMusic('YouTube Music', 'Official YouTube Music track lyrics'),
  jiosaavn('JioSaavn', 'JioSaavn lyrics (great for Indian music)'),
  lyricsOvh('Lyrics.ovh', 'Plain lyrics catalog');

  final String label;
  final String description;
  const LyricsProviderType(this.label, this.description);

  bool get supportsSynced =>
      this == auto || this == lrclib || this == kugou;
}

class LyricsService {
  LyricsService._();
  static final LyricsService instance = LyricsService._();

  static const _ytmContext = <String, dynamic>{
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20241127.01.00',
      'hl': 'en',
      'gl': 'US',
    },
  };

  final http.Client _client = http.Client();
  @visibleForTesting
  http.Client? debugClient;

  final Map<String, LyricsResult> _cache = {};

  http.Client get _http => debugClient ?? _client;

  void clearCache() => _cache.clear();

  void invalidateSongCache(String videoId) {
    _cache.removeWhere((key, _) => key.startsWith('$videoId::'));
  }

  Future<LyricsResult?> getLyrics(
    SongItem song, {
    LyricsProviderType provider = LyricsProviderType.auto,
    bool forceRefresh = false,
    bool syncedOnly = false,
  }) async {
    if (syncedOnly && !provider.supportsSynced) {
      return null;
    }

    final cacheKey =
        '${song.videoId}::${provider.name}${syncedOnly ? '::synced' : ''}';
    if (!forceRefresh && _cache.containsKey(cacheKey)) {
      return _cache[cacheKey];
    }

    LyricsResult? result;
    if (provider == LyricsProviderType.auto) {
      result = await _fetchAuto(song, syncedOnly: syncedOnly);
    } else {
      result = await _fetchFromProvider(song, provider);
    }

    final hasValid =
        result != null && (syncedOnly ? result.hasSynced : result.hasAny);
    if (hasValid) {
      if (_cache.length > 200) _cache.clear();
      _cache[cacheKey] = result;
      return result;
    }
    return null;
  }

  Future<LyricsResult?> _fetchAuto(
    SongItem song, {
    bool syncedOnly = false,
  }) async {
    final isSaavn = JioSaavnService.isSaavnSongId(song.videoId);
    if (syncedOnly) {
      final results = await Future.wait<LyricsResult?>([
        _fetchFromLrcLib(song),
        _fetchFromKuGou(song),
      ]);
      final lrcRes = results[0];
      final kugouRes = results[1];
      if (lrcRes != null && lrcRes.hasSynced) return lrcRes;
      if (kugouRes != null && kugouRes.hasSynced) return kugouRes;
      return null;
    }

    final results = await Future.wait<LyricsResult?>([
      _fetchFromLrcLib(song),
      _fetchFromKuGou(song),
      _fetchFromYouTubeMusic(song),
      _fetchFromJioSaavn(song),
      _fetchFromLyricsOvh(song),
    ]);

    final lrcRes = results[0];
    final kugouRes = results[1];
    final ytmRes = results[2];
    final saavnRes = results[3];
    final ovhRes = results[4];

    // 1. Prefer synced lyrics first (LRCLIB -> KuGou)
    if (lrcRes != null && lrcRes.hasSynced) return lrcRes;
    if (kugouRes != null && kugouRes.hasSynced) return kugouRes;

    // 2. Fall back to plain lyrics ordered by provider quality & track source
    final plainCandidates = isSaavn
        ? [saavnRes, lrcRes, kugouRes, ytmRes, ovhRes]
        : [lrcRes, kugouRes, ytmRes, saavnRes, ovhRes];
    for (final candidate in plainCandidates) {
      if (candidate != null && candidate.hasAny) return candidate;
    }
    return null;
  }

  Future<LyricsResult?> _fetchFromProvider(
    SongItem song,
    LyricsProviderType provider,
  ) {
    switch (provider) {
      case LyricsProviderType.auto:
        return _fetchAuto(song);
      case LyricsProviderType.lrclib:
        return _fetchFromLrcLib(song);
      case LyricsProviderType.kugou:
        return _fetchFromKuGou(song);
      case LyricsProviderType.youtubeMusic:
        return _fetchFromYouTubeMusic(song);
      case LyricsProviderType.jiosaavn:
        return _fetchFromJioSaavn(song);
      case LyricsProviderType.lyricsOvh:
        return _fetchFromLyricsOvh(song);
    }
  }

  // ==================== 1. LRCLIB ====================

  Future<LyricsResult?> _fetchFromLrcLib(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty) return null;

    try {
      final params = <String, String>{
        'track_name': cleanTitle,
        if (artist.isNotEmpty) 'artist_name': artist,
        if (song.album?.name.isNotEmpty == true) 'album_name': song.album!.name,
        if (song.durationSeconds != null && song.durationSeconds! > 0)
          'duration': song.durationSeconds.toString(),
      };
      final uri = Uri.https('lrclib.net', '/api/get', params);
      final resp = await _http
          .get(uri, headers: const {'User-Agent': 'DwaniMusic/1.0.0'})
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final parsed = _fromLrcLibJson(data);
        if (parsed.hasAny) return parsed;
      }

      // Fallback to LRCLIB search only when /api/get responded cleanly (not timed out)
      final searchUri = Uri.https('lrclib.net', '/api/search', {
        'q': '$cleanTitle $artist'.trim(),
      });
      final searchResp = await _http
          .get(searchUri, headers: const {'User-Agent': 'DwaniMusic/1.0.0'})
          .timeout(const Duration(seconds: 8));

      if (searchResp.statusCode == 200) {
        final list = jsonDecode(searchResp.body) as List<dynamic>;
        if (list.isNotEmpty) {
          Map<String, dynamic>? best = list.first as Map<String, dynamic>;
          for (final item in list) {
            final map = item as Map<String, dynamic>;
            if ((map['syncedLyrics'] as String?)?.isNotEmpty == true) {
              best = map;
              break;
            }
          }
          final parsed = _fromLrcLibJson(best!);
          if (parsed.hasAny) return parsed;
        }
      }
    } on TimeoutException {
      return null;
    } catch (_) {}
    return null;
  }

  LyricsResult _fromLrcLibJson(Map<String, dynamic> data) {
    final syncedRaw = data['syncedLyrics'] as String?;
    final plain = data['plainLyrics'] as String?;
    final syncedLines = syncedRaw != null && syncedRaw.trim().isNotEmpty
        ? parseLrc(syncedRaw)
        : <LyricLine>[];

    return LyricsResult(
      syncedLines: syncedLines,
      plainLyrics: plain,
      source: 'LRCLIB',
    );
  }

  // ==================== 2. KUGOU ====================

  Future<LyricsResult?> _fetchFromKuGou(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty) return null;

    final keyword =
        artist.isNotEmpty ? '$artist - $cleanTitle' : cleanTitle;
    final durationMs =
        ((song.durationSeconds ?? 0) > 0 ? song.durationSeconds! * 1000 : 0);

    try {
      final searchUri = Uri.https('krcs.kugou.com', '/search', {
        'ver': '1',
        'man': 'yes',
        'client': 'mobi',
        'keyword': keyword,
        if (durationMs > 0) 'duration': '$durationMs',
      });
      final searchResp = await _http
          .get(searchUri, headers: const {'User-Agent': 'DwaniMusic/1.0.0'})
          .timeout(const Duration(seconds: 8));
      if (searchResp.statusCode != 200) return null;

      final searchJson = jsonDecode(searchResp.body) as Map<String, dynamic>;
      final candidates = searchJson['candidates'] as List<dynamic>? ?? const [];
      if (candidates.isEmpty) return null;

      Map<String, dynamic>? best;
      int bestScore = 1 << 30;
      for (final item in candidates) {
        if (item is! Map<String, dynamic>) continue;
        final id = (item['id'] ?? '').toString();
        final key = (item['accesskey'] ?? '').toString();
        if (id.isEmpty || key.isEmpty) continue;
        final cDur = (item['duration'] as num?)?.toInt() ?? 0;
        final diff = durationMs > 0 && cDur > 0 ? (cDur - durationMs).abs() : 0;
        if (best == null || diff < bestScore) {
          best = item;
          bestScore = diff;
        }
      }
      if (best == null) return null;

      final dlUri = Uri.https('lyrics.kugou.com', '/download', {
        'ver': '1',
        'client': 'pc',
        'id': best['id'].toString(),
        'accesskey': best['accesskey'].toString(),
        'fmt': 'lrc',
        'charset': 'utf8',
      });
      final dlResp = await _http
          .get(dlUri, headers: const {'User-Agent': 'DwaniMusic/1.0.0'})
          .timeout(const Duration(seconds: 8));
      if (dlResp.statusCode != 200) return null;

      final dlJson = jsonDecode(dlResp.body) as Map<String, dynamic>;
      final encoded = (dlJson['content'] as String?) ?? '';
      if (encoded.isEmpty) return null;

      final decodedLrc = utf8.decode(base64Decode(encoded), allowMalformed: true);
      final synced = parseLrc(decodedLrc);
      final plain = _lrcToPlain(decodedLrc);
      if (synced.isEmpty && plain.isEmpty) return null;

      return LyricsResult(
        syncedLines: synced,
        plainLyrics: plain.isNotEmpty ? plain : null,
        source: 'KuGou',
      );
    } catch (_) {}
    return null;
  }

  // ==================== 3. YOUTUBE MUSIC ====================

  Future<LyricsResult?> _fetchFromYouTubeMusic(SongItem song) async {
    try {
      String? videoId;
      if (_looksLikeYtmVideoId(song.videoId)) {
        videoId = song.videoId;
      } else {
        final query = '${_cleanTitle(song.title)} ${_primaryArtist(song)}'.trim();
        if (query.isNotEmpty) {
          final res = await YtMusicService.instance.search(
            query,
            filter: SearchFilter.songs,
          );
          if (res.songs.isNotEmpty) {
            videoId = res.songs.first.videoId;
          }
        }
      }
      if (videoId == null || videoId.isEmpty) return null;

      final nextResp = await _http
          .post(
            Uri.https('music.youtube.com', '/youtubei/v1/next', {
              'prettyPrint': 'false',
            }),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'Origin': 'https://music.youtube.com',
            },
            body: jsonEncode({
              'context': _ytmContext,
              'videoId': videoId,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (nextResp.statusCode != 200) return null;

      final nextJson = jsonDecode(nextResp.body) as Map<String, dynamic>;
      final tabs = nextJson['contents']?['singleColumnMusicWatchNextResultsRenderer']
              ?['tabbedRenderer']?['watchNextTabbedResultsRenderer']?['tabs']
          as List<dynamic>?;
      if (tabs == null) return null;

      String? lyricsBrowseId;
      for (final t in tabs) {
        final bid = (t as Map<String, dynamic>?)?['tabRenderer']?['endpoint']
            ?['browseEndpoint']?['browseId'] as String?;
        if (bid != null && bid.startsWith('MPLYt')) {
          lyricsBrowseId = bid;
          break;
        }
      }
      if (lyricsBrowseId == null) return null;

      final browseResp = await _http
          .post(
            Uri.https('music.youtube.com', '/youtubei/v1/browse', {
              'prettyPrint': 'false',
            }),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'Mozilla/5.0',
              'Origin': 'https://music.youtube.com',
            },
            body: jsonEncode({
              'context': _ytmContext,
              'browseId': lyricsBrowseId,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (browseResp.statusCode != 200) return null;

      final browseJson = jsonDecode(browseResp.body) as Map<String, dynamic>;
      final sections = browseJson['contents']?['sectionListRenderer']
          ?['contents'] as List<dynamic>?;
      if (sections == null || sections.isEmpty) return null;

      for (final sec in sections) {
        final shelf = (sec as Map<String, dynamic>?)?['musicDescriptionShelfRenderer']
            as Map<String, dynamic>?;
        if (shelf == null) continue;
        final runs = shelf['description']?['runs'] as List<dynamic>? ?? const [];
        final text = runs
            .whereType<Map<String, dynamic>>()
            .map((r) => (r['text'] ?? '').toString())
            .join()
            .trim();
        if (text.isEmpty) continue;

        final footerRuns = shelf['footer']?['runs'] as List<dynamic>? ?? const [];
        final footer = footerRuns
            .whereType<Map<String, dynamic>>()
            .map((r) => (r['text'] ?? '').toString())
            .join()
            .trim();
        final attr = footer.replaceFirst(RegExp(r'^Source:\s*', caseSensitive: false), '').trim();
        final source = attr.isNotEmpty && attr.length <= 32
            ? 'YouTube Music ($attr)'
            : 'YouTube Music';

        return LyricsResult(
          plainLyrics: text,
          source: source,
        );
      }
    } catch (_) {}
    return null;
  }

  // ==================== 4. JIOSAAVN ====================

  Future<LyricsResult?> _fetchFromJioSaavn(SongItem song) async {
    try {
      String? rawId;
      if (JioSaavnService.isSaavnSongId(song.videoId)) {
        rawId = JioSaavnService.rawSongId(song.videoId);
      } else {
        final query = '${_cleanTitle(song.title)} ${_primaryArtist(song)}'.trim();
        if (query.isNotEmpty) {
          final searchUri = Uri.parse(
            '${JioSaavnService.instance.baseUrl}/api/search/songs',
          ).replace(queryParameters: {'query': query, 'page': '0', 'limit': '3'});
          final searchResp = await _http
              .get(searchUri, headers: const {'Accept': 'application/json'})
              .timeout(const Duration(seconds: 8));
          if (searchResp.statusCode == 200) {
            final decoded = jsonDecode(searchResp.body) as Map<String, dynamic>;
            final results = decoded['data']?['results'] as List<dynamic>? ?? const [];
            for (final item in results) {
              if (item is! Map<String, dynamic>) continue;
              final id = (item['id'] ?? '').toString().trim();
              if (id.isEmpty) continue;
              if (item['hasLyrics'] == true) {
                rawId = id;
                break;
              }
              rawId ??= id;
            }
          }
        }
      }
      if (rawId == null || rawId.isEmpty) return null;

      final uri = Uri.https('www.jiosaavn.com', '/api.php', {
        '__call': 'lyrics.getLyrics',
        'lyrics_id': rawId,
        'ctx': 'web6dot0',
        'api_version': '4',
        '_format': 'json',
        '_marker': '0',
      });
      final resp = await _http
          .get(uri, headers: const {'User-Agent': 'DwaniMusic/1.0.0'})
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final rawLyrics = (data['lyrics'] as String?) ?? '';
      if (rawLyrics.trim().isEmpty) return null;

      final normalized = JioSaavnService.decodeHtmlEntities(
        rawLyrics
            .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
            .replaceAll(RegExp(r'<[^>]+>'), ''),
      ).trim();
      if (normalized.isEmpty) return null;

      return LyricsResult(
        plainLyrics: normalized,
        source: 'JioSaavn',
      );
    } catch (_) {}
    return null;
  }

  // ==================== 5. LYRICS.OVH ====================

  Future<LyricsResult?> _fetchFromLyricsOvh(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty || artist.isEmpty) return null;

    try {
      final safeArtist = artist.replaceAll('/', ' ').trim();
      final safeTitle = cleanTitle.replaceAll('/', ' ').trim();
      final uri = Uri.https('api.lyrics.ovh', '/v1/$safeArtist/$safeTitle');
      final resp = await _http
          .get(uri, headers: const {'User-Agent': 'DwaniMusic/1.0.0'})
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final raw = (data['lyrics'] as String?) ?? '';
      final normalized = raw.replaceAll('\r\n', '\n').trim();
      if (normalized.isEmpty) return null;

      return LyricsResult(
        plainLyrics: normalized,
        source: 'Lyrics.ovh',
      );
    } catch (_) {}
    return null;
  }

  // ==================== HELPERS ====================

  static List<LyricLine> parseLrc(String lrc) {
    final regex = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]');
    final lines = <LyricLine>[];

    for (final rawLine in lrc.split('\n')) {
      final matches = regex.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;
      final text = rawLine.replaceAll(regex, '').trim();
      if (text.isEmpty) continue;

      for (final m in matches) {
        final mins = int.tryParse(m.group(1) ?? '0') ?? 0;
        final secs = int.tryParse(m.group(2) ?? '0') ?? 0;
        final fracStr = (m.group(3) ?? '0').padRight(3, '0');
        final millis = int.tryParse(fracStr.substring(0, 3)) ?? 0;
        final timeMs = (mins * 60 + secs) * 1000 + millis;
        lines.add(LyricLine(timeMs: timeMs, text: text));
      }
    }

    lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    return lines;
  }

  static String _lrcToPlain(String lrc) {
    final tagRegex = RegExp(r'\[[^\]]*\]');
    final out = <String>[];
    for (final raw in lrc.split('\n')) {
      final cleaned = raw.replaceAll(tagRegex, '').trim();
      if (cleaned.isNotEmpty) out.add(cleaned);
    }
    return out.join('\n');
  }

  static bool _looksLikeYtmVideoId(String videoId) {
    return !JioSaavnService.isSaavnSongId(videoId) &&
        !videoId.startsWith('local:') &&
        !videoId.startsWith('spotify:') &&
        videoId.isNotEmpty;
  }

  String _primaryArtist(SongItem song) {
    if (song.artists.isEmpty) return '';
    return song.artists.first.name.trim();
  }

  String _cleanTitle(String title) {
    return title
        .replaceAll(RegExp(r'\(Official.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[Official.*?\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\(Lyric.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\(Audio\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\(feat\..*?\)', caseSensitive: false), '')
        .trim();
  }
}
