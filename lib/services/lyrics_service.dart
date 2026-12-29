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
  lrcRed('lrc.red', 'Word & line-synced TTML/LRC database (credit: lrc.red)'),
  binilyrics('BiniLyrics', 'Apple-style synced TTML lyrics via BiniLyrics'),
  betterLyrics('BetterLyrics', 'Word-synced TTML lyrics via BetterLyrics'),
  lyricsPlus('LyricsPlus', 'Multi-source synced lyrics via LyricsPlus'),
  simpMusic('SimpMusic', 'Community synced LRC lyrics via SimpMusic'),
  unison('Unison', 'Crowdsourced synced TTML/LRC via Unison'),
  megalobiz('Megalobiz', 'Synced LRC archive via Megalobiz'),
  kugou('KuGou', 'Synced LRC lyrics via KuGou'),
  genius('Genius', 'Verified lyrics catalog via Genius'),
  youtubeMusic('YouTube Music', 'Official YouTube Music track lyrics'),
  jiosaavn('JioSaavn', 'JioSaavn lyrics (great for Indian music)'),
  lyricsOvh('Lyrics.ovh', 'Plain lyrics catalog');

  final String label;
  final String description;
  const LyricsProviderType(this.label, this.description);

  bool get supportsSynced =>
      this == auto ||
      this == lrclib ||
      this == lrcRed ||
      this == binilyrics ||
      this == betterLyrics ||
      this == lyricsPlus ||
      this == simpMusic ||
      this == unison ||
      this == megalobiz ||
      this == kugou;
}

class LyricsService {
  LyricsService._();
  static final LyricsService instance = LyricsService._();

  static const String _userAgent =
      'DwaniMusic/1.0.0 (https://github.com/kittuzzzzzzz/Dwani)';

  static const _ytmContext = <String, dynamic>{
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20241127.01.00',
      'hl': 'en',
      'gl': 'US',
    },
  };

  static const List<String> _lyricsPlusHosts = [
    'lyricsplus.prjktla.workers.dev',
    'lyricsplus.binimum.org',
    'lyricsplus.atomix.one',
    'lyricsplus.prjktla.my.id',
  ];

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
    if (syncedOnly) {
      final results = await Future.wait<LyricsResult?>([
        _fetchFromLrcLib(song),
        _fetchFromLrcRed(song),
        _fetchFromBetterLyrics(song),
        _fetchFromUnison(song),
        _fetchFromLyricsPlus(song),
        _fetchFromSimpMusic(song),
        _fetchFromBiniLyrics(song),
        _fetchFromMegalobiz(song),
        _fetchFromKuGou(song),
      ]);
      for (final res in results) {
        if (res != null && res.hasSynced) return res;
      }
      return null;
    }

    final results = await Future.wait<LyricsResult?>([
      _fetchFromLrcLib(song),
      _fetchFromLrcRed(song),
      _fetchFromBetterLyrics(song),
      _fetchFromUnison(song),
      _fetchFromLyricsPlus(song),
      _fetchFromSimpMusic(song),
      _fetchFromBiniLyrics(song),
      _fetchFromMegalobiz(song),
      _fetchFromKuGou(song),
      _fetchFromGenius(song),
      _fetchFromYouTubeMusic(song),
      _fetchFromJioSaavn(song),
      _fetchFromLyricsOvh(song),
    ]);

    final lrcRes = results[0];
    final lrcRedRes = results[1];
    final betterRes = results[2];
    final unisonRes = results[3];
    final plusRes = results[4];
    final simpRes = results[5];
    final biniRes = results[6];
    final megaRes = results[7];
    final kugouRes = results[8];
    final geniusRes = results[9];
    final ytmRes = results[10];
    final saavnRes = results[11];
    final ovhRes = results[12];

    // 1. Prefer synced lyrics first across synced-capable providers
    final syncedOrder = [
      lrcRes,
      lrcRedRes,
      betterRes,
      unisonRes,
      plusRes,
      simpRes,
      biniRes,
      megaRes,
      kugouRes,
    ];
    for (final candidate in syncedOrder) {
      if (candidate != null && candidate.hasSynced) return candidate;
    }

    // 2. Fall back to plain lyrics ordered by provider quality
    final plainCandidates = [
      lrcRes,
      geniusRes,
      ytmRes,
      lrcRedRes,
      betterRes,
      unisonRes,
      plusRes,
      simpRes,
      biniRes,
      megaRes,
      kugouRes,
      saavnRes,
      ovhRes,
    ];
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
      case LyricsProviderType.lrcRed:
        return _fetchFromLrcRed(song);
      case LyricsProviderType.binilyrics:
        return _fetchFromBiniLyrics(song);
      case LyricsProviderType.betterLyrics:
        return _fetchFromBetterLyrics(song);
      case LyricsProviderType.lyricsPlus:
        return _fetchFromLyricsPlus(song);
      case LyricsProviderType.simpMusic:
        return _fetchFromSimpMusic(song);
      case LyricsProviderType.unison:
        return _fetchFromUnison(song);
      case LyricsProviderType.megalobiz:
        return _fetchFromMegalobiz(song);
      case LyricsProviderType.kugou:
        return _fetchFromKuGou(song);
      case LyricsProviderType.genius:
        return _fetchFromGenius(song);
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
          .get(uri, headers: const {'User-Agent': _userAgent})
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
          .get(searchUri, headers: const {'User-Agent': _userAgent})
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
      attribution: 'Lyrics by LRCLIB',
      attributionUrl: 'https://lrclib.net',
    );
  }

  // ==================== 2. LRC.RED ====================

  Future<LyricsResult?> _fetchFromLrcRed(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty) return null;

    try {
      final matchParams = <String, String>{
        'title': cleanTitle,
        if (artist.isNotEmpty) 'artist': artist,
        if (song.album?.name.isNotEmpty == true) 'album': song.album!.name,
        if ((song.durationSeconds ?? 0) > 0)
          'duration': song.durationSeconds.toString(),
      };
      final matchUri = Uri.https('lrc.red', '/match.json', matchParams);
      final matchResp = await _http
          .get(matchUri, headers: const {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 8));

      Map<String, dynamic>? matched;
      if (matchResp.statusCode == 200) {
        final decoded = jsonDecode(matchResp.body);
        matched = _pickBestTrackCandidate(
          decoded,
          cleanTitle: cleanTitle,
          artist: artist,
          durationSeconds: song.durationSeconds,
        );
      }

      if (matched == null) {
        final q = '$cleanTitle $artist'.trim();
        final searchUri = Uri.https('lrc.red', '/search.json', {'query': q, 'q': q});
        final searchResp = await _http
            .get(searchUri, headers: const {'User-Agent': _userAgent})
            .timeout(const Duration(seconds: 8));
        if (searchResp.statusCode == 200) {
          final decoded = jsonDecode(searchResp.body);
          matched = _pickBestTrackCandidate(
            decoded,
            cleanTitle: cleanTitle,
            artist: artist,
            durationSeconds: song.durationSeconds,
          );
        }
      }

      if (matched == null) return null;

      final isrc = _readStringField(matched, const ['isrc', 'ISRC']);
      final pageUrl =
          isrc != null ? 'https://lrc.red/s/$isrc' : 'https://lrc.red';

      final inline = _parseStructuredLyricsPayload(
        matched,
        source: 'lrc.red',
        attribution: 'Lyrics by lrc.red',
        attributionUrl: pageUrl,
      );
      if (inline != null) return inline;

      final directUrl = _readStringField(
        matched,
        const ['lyricsUrl', 'ttmlUrl', 'url'],
      );
      if (directUrl != null &&
          (directUrl.endsWith('.ttml') ||
              directUrl.endsWith('.lrc') ||
              directUrl.endsWith('.json'))) {
        final res = await _fetchLyricsFromUrl(
          directUrl,
          source: 'lrc.red',
          attribution: 'Lyrics by lrc.red',
          attributionUrl: pageUrl,
        );
        if (res != null) return res;
      }

      if (isrc != null) {
        final songJsonResp = await _http
            .get(
              Uri.https('lrc.red', '/s/$isrc.song.json'),
              headers: const {'User-Agent': _userAgent},
            )
            .timeout(const Duration(seconds: 8));
        if (songJsonResp.statusCode == 200) {
          final decoded = jsonDecode(songJsonResp.body);
          if (decoded is Map<String, dynamic>) {
            final parsed = _parseStructuredLyricsPayload(
              decoded,
              source: 'lrc.red',
              attribution: 'Lyrics by lrc.red',
              attributionUrl: pageUrl,
            );
            if (parsed != null) return parsed;
          }
        }

        final ttmlRes = await _fetchLyricsFromUrl(
          'https://lrc.red/s/$isrc.ttml',
          source: 'lrc.red',
          attribution: 'Lyrics by lrc.red',
          attributionUrl: pageUrl,
        );
        if (ttmlRes != null) return ttmlRes;
      }
    } on TimeoutException {
      return null;
    } catch (_) {}
    return null;
  }

  // ==================== 3. BINILYRICS ====================

  Future<LyricsResult?> _fetchFromBiniLyrics(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty) return null;

    try {
      final params = <String, String>{
        'track': cleanTitle,
        if (artist.isNotEmpty) 'artist': artist,
        if (song.album?.name.isNotEmpty == true) 'album': song.album!.name,
        if ((song.durationSeconds ?? 0) > 0)
          'duration': song.durationSeconds.toString(),
      };
      var resp = await _http
          .get(
            Uri.https('lyrics-api.binimum.org', '/', params),
            headers: const {'User-Agent': _userAgent},
          )
          .timeout(const Duration(seconds: 8));

      if (resp.statusCode != 200) {
        resp = await _http
            .get(
              Uri.https('lyrics-api.binimum.org', '/getLyrics', {
                'q': '$cleanTitle $artist'.trim(),
              }),
              headers: const {'User-Agent': _userAgent},
            )
            .timeout(const Duration(seconds: 8));
      }
      if (resp.statusCode != 200) return null;

      final body = resp.body.trim();
      if (body.startsWith('<')) {
        return _resultFromTtmlOrLrc(
          body,
          source: 'BiniLyrics',
          attribution: 'Lyrics via BiniLyrics',
          attributionUrl: 'https://lyrics-api.binimum.org',
        );
      }

      final decoded = jsonDecode(body);
      final candidate = _pickBestTrackCandidate(
        decoded,
        cleanTitle: cleanTitle,
        artist: artist,
        durationSeconds: song.durationSeconds,
      );
      if (candidate == null) return null;

      final inline = _parseStructuredLyricsPayload(
        candidate,
        source: 'BiniLyrics',
        attribution: 'Lyrics via BiniLyrics',
        attributionUrl: 'https://lyrics-api.binimum.org',
      );
      if (inline != null) return inline;

      final lyricsUrl = _readStringField(
        candidate,
        const ['lyricsUrl', 'ttmlUrl', 'url'],
      );
      if (lyricsUrl != null) {
        return await _fetchLyricsFromUrl(
          lyricsUrl,
          source: 'BiniLyrics',
          attribution: 'Lyrics via BiniLyrics',
          attributionUrl: lyricsUrl,
        );
      }
    } on TimeoutException {
      return null;
    } catch (_) {}
    return null;
  }

  // ==================== 4. BETTERLYRICS ====================

  Future<LyricsResult?> _fetchFromBetterLyrics(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty || artist.isEmpty) return null;

    final fullParams = <String, String>{
      's': cleanTitle,
      'a': artist,
      if (song.album?.name.isNotEmpty == true) 'al': song.album!.name,
      if ((song.durationSeconds ?? 0) > 0)
        'd': song.durationSeconds.toString(),
    };
    final minimalParams = <String, String>{
      's': cleanTitle,
      'a': artist,
    };

    try {
      final attempts = <(String, Map<String, String>)>[
        ('/ttml/getLyrics', fullParams),
        if (fullParams.length > 2) ('/ttml/getLyrics', minimalParams),
        ('/getLyrics', minimalParams),
      ];

      for (final (path, params) in attempts) {
        final uri = Uri.https('api.betterlyrics.org', path, params);
        final resp = await _http
            .get(uri, headers: const {'User-Agent': _userAgent})
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode != 200) {
          if (resp.statusCode == 401 || resp.statusCode == 404) {
            continue;
          }
          return null;
        }

        final rawBody = resp.body.trim();
        if (rawBody.isEmpty) continue;
        if (rawBody.startsWith('<')) {
          final res = _resultFromTtmlOrLrc(
            rawBody,
            source: 'BetterLyrics',
            attribution: 'Lyrics via BetterLyrics',
            attributionUrl: 'https://betterlyrics.org',
          );
          if (res != null) return res;
          continue;
        }

        final decoded = jsonDecode(rawBody);
        if (decoded is Map<String, dynamic>) {
          final parsed = _parseStructuredLyricsPayload(
            decoded,
            source: 'BetterLyrics',
            attribution: 'Lyrics via BetterLyrics',
            attributionUrl: 'https://betterlyrics.org',
          );
          if (parsed != null) return parsed;
        }
      }
    } on TimeoutException {
      return null;
    } catch (_) {}
    return null;
  }

  // ==================== 5. LYRICSPLUS ====================

  Future<LyricsResult?> _fetchFromLyricsPlus(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty || artist.isEmpty) return null;

    final params = <String, String>{
      'title': cleanTitle,
      'artist': artist,
      if (song.album?.name.isNotEmpty == true) 'album': song.album!.name,
      if ((song.durationSeconds ?? 0) > 0)
        'duration': song.durationSeconds.toString(),
      'source': 'apple,lyricsplus,musixmatch,spotify,musixmatch-word',
    };

    final results = await Future.wait<LyricsResult?>(
      _lyricsPlusHosts.map((host) async {
        try {
          final uri = Uri.https(host, '/v2/lyrics/get', params);
          final resp = await _http
              .get(uri, headers: const {'User-Agent': _userAgent})
              .timeout(const Duration(seconds: 7));
          if (resp.statusCode != 200) return null;

          final decoded = jsonDecode(resp.body);
          if (decoded is! Map<String, dynamic>) return null;

          final typeStr = (decoded['type'] ?? '').toString().toLowerCase();
          final rawLines = decoded['lyrics'];
          if (rawLines is! List || rawLines.isEmpty) return null;

          final synced = <LyricLine>[];
          final plainBuf = <String>[];

          for (final item in rawLines) {
            if (item is! Map<String, dynamic>) continue;
            final text = (item['text'] ?? '').toString().trim();
            final timeMs = (item['time'] as num?)?.toInt();
            final durationMs = (item['duration'] as num?)?.toInt();
            if (text.isEmpty) {
              if (timeMs != null &&
                  timeMs >= 0 &&
                  typeStr != 'none' &&
                  synced.isNotEmpty &&
                  synced.last.endTimeMs == null &&
                  timeMs > synced.last.timeMs) {
                synced[synced.length - 1] =
                    synced.last.copyWith(endTimeMs: timeMs);
              }
              continue;
            }
            plainBuf.add(text);
            if (timeMs != null && timeMs >= 0 && typeStr != 'none') {
              synced.add(
                LyricLine(
                  timeMs: timeMs,
                  endTimeMs: (durationMs != null && durationMs > 0)
                      ? timeMs + durationMs
                      : null,
                  text: text,
                  isInstrumental: isInstrumentalText(text),
                  words: _parseLyricsPlusWords(item),
                ),
              );
            }
          }

          if (synced.isEmpty && plainBuf.isEmpty) return null;
          synced.sort((a, b) => a.timeMs.compareTo(b.timeMs));
          final hasMeaningfulTiming =
              synced.length > 1 && synced.any((l) => l.timeMs > 0);

          final upstreamSource =
              (decoded['metadata']?['source'] ?? '').toString().trim();
          final attr = upstreamSource.isNotEmpty
              ? 'Lyrics via LyricsPlus ($upstreamSource)'
              : 'Lyrics via LyricsPlus';

          return LyricsResult(
            syncedLines: hasMeaningfulTiming ? synced : const [],
            plainLyrics: plainBuf.join('\n'),
            source: 'LyricsPlus',
            attribution: attr,
            attributionUrl: 'https://github.com/ibratabian17/LyricsPlus',
          );
        } catch (_) {
          return null;
        }
      }),
    );

    for (final r in results) {
      if (r != null && r.hasSynced) return r;
    }
    for (final r in results) {
      if (r != null && r.hasAny) return r;
    }
    return null;
  }

  // ==================== 6. SIMPMUSIC ====================

  Future<LyricsResult?> _fetchFromSimpMusic(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);

    try {
      Map<String, dynamic>? item;
      if (_looksLikeYtmVideoId(song.videoId)) {
        final directUri = Uri.https(
          'api-lyrics.simpmusic.org',
          '/v1/${song.videoId}',
        );
        final directResp = await _http
            .get(directUri, headers: const {'User-Agent': _userAgent})
            .timeout(const Duration(seconds: 8));
        if (directResp.statusCode == 200) {
          final decoded = jsonDecode(directResp.body);
          item = _pickBestTrackCandidate(
            decoded,
            cleanTitle: cleanTitle,
            artist: artist,
            durationSeconds: song.durationSeconds,
          );
        }
      }

      if (item == null && cleanTitle.isNotEmpty) {
        final q = '$cleanTitle $artist'.trim();
        final searchUri = Uri.https(
          'api-lyrics.simpmusic.org',
          '/v1/search',
          {'q': q, 'limit': '5'},
        );
        final searchResp = await _http
            .get(searchUri, headers: const {'User-Agent': _userAgent})
            .timeout(const Duration(seconds: 8));
        if (searchResp.statusCode == 200) {
          final decoded = jsonDecode(searchResp.body);
          item = _pickBestTrackCandidate(
            decoded,
            cleanTitle: cleanTitle,
            artist: artist,
            durationSeconds: song.durationSeconds,
          );
        }
      }

      if (item == null) return null;

      final richLrc = _readStringField(item, const ['richSyncLyrics']);
      final syncedLrc = _readStringField(item, const ['syncedLyrics']);
      final plain = _readStringField(item, const ['plainLyric', 'plainLyrics']);

      final lrcRaw = richLrc ?? syncedLrc;
      final synced = lrcRaw != null ? parseLrc(lrcRaw) : <LyricLine>[];
      final plainText = plain ?? (lrcRaw != null ? _lrcToPlain(lrcRaw) : null);

      if (synced.isEmpty && (plainText == null || plainText.trim().isEmpty)) {
        return null;
      }

      return LyricsResult(
        syncedLines: synced,
        plainLyrics: plainText,
        source: 'SimpMusic',
        attribution: 'Lyrics via SimpMusic',
        attributionUrl: 'https://lyrics.simpmusic.org',
      );
    } on TimeoutException {
      return null;
    } catch (_) {}
    return null;
  }

  // ==================== 7. UNISON ====================

  Future<LyricsResult?> _fetchFromUnison(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);

    try {
      http.Response? resp;
      if (_looksLikeYtmVideoId(song.videoId)) {
        resp = await _http
            .get(
              Uri.https('unison.betterlyrics.org', '/lyrics', {
                'v': song.videoId,
              }),
              headers: const {'User-Agent': _userAgent},
            )
            .timeout(const Duration(seconds: 8));
      }
      if ((resp == null || resp.statusCode != 200) && cleanTitle.isNotEmpty) {
        resp = await _http
            .get(
              Uri.https('unison.betterlyrics.org', '/lyrics', {
                'song': cleanTitle,
                if (artist.isNotEmpty) 'artist': artist,
              }),
              headers: const {'User-Agent': _userAgent},
            )
            .timeout(const Duration(seconds: 8));
      }
      if (resp == null || resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;
      final data = decoded['data'] is Map<String, dynamic>
          ? decoded['data'] as Map<String, dynamic>
          : decoded;

      final vid = _readStringField(data, const ['videoId']) ??
          (_looksLikeYtmVideoId(song.videoId) ? song.videoId : null);
      final submitterName = _readStringField(
        data['submitter'] is Map<String, dynamic>
            ? data['submitter'] as Map<String, dynamic>
            : const {},
        const ['displayName'],
      );
      final attr = submitterName != null
          ? 'Lyrics from Unison • submitted by $submitterName'
          : 'Lyrics from Unison';
      final attrUrl = vid != null
          ? 'https://unison.betterlyrics.org/song/$vid'
          : 'https://unison.betterlyrics.org';

      final format = (_readStringField(data, const ['format']) ?? '').toLowerCase();
      final rawLyrics = _readStringField(data, const ['lyrics', 'ttml', 'lrc']);
      if (rawLyrics == null) return null;

      if (format == 'ttml' || rawLyrics.trimLeft().startsWith('<')) {
        final synced = parseTtml(rawLyrics);
        final plain = synced.map((l) => l.text).join('\n');
        if (synced.isEmpty) return null;
        return LyricsResult(
          syncedLines: synced,
          plainLyrics: plain.isNotEmpty ? plain : null,
          source: 'Unison',
          attribution: attr,
          attributionUrl: attrUrl,
        );
      }

      if (format == 'lrc' || RegExp(r'\[\d{1,2}:\d{2}').hasMatch(rawLyrics)) {
        final synced = parseLrc(rawLyrics);
        final plain = _lrcToPlain(rawLyrics);
        if (synced.isEmpty && plain.isEmpty) return null;
        return LyricsResult(
          syncedLines: synced,
          plainLyrics: plain.isNotEmpty ? plain : null,
          source: 'Unison',
          attribution: attr,
          attributionUrl: attrUrl,
        );
      }

      return LyricsResult(
        plainLyrics: rawLyrics.trim(),
        source: 'Unison',
        attribution: attr,
        attributionUrl: attrUrl,
      );
    } on TimeoutException {
      return null;
    } catch (_) {}
    return null;
  }

  // ==================== 8. MEGALOBIZ ====================

  Future<LyricsResult?> _fetchFromMegalobiz(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty) return null;

    try {
      final params = <String, String>{
        'title': cleanTitle,
        if (artist.isNotEmpty) 'artist': artist,
        if ((song.durationSeconds ?? 0) > 0)
          'duration': song.durationSeconds.toString(),
        'limit': '5',
      };
      final searchUri = Uri.https(
        'api.megalobiz.com',
        '/api/public/v1/search',
        params,
      );
      final searchResp = await _http
          .get(searchUri, headers: const {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 8));
      if (searchResp.statusCode != 200) return null;

      final searchJson = jsonDecode(searchResp.body);
      final best = _pickBestTrackCandidate(
        searchJson,
        cleanTitle: cleanTitle,
        artist: artist,
        durationSeconds: song.durationSeconds,
      );
      if (best == null) return null;

      final id = best['id']?.toString();
      final pageUrl =
          _readStringField(best, const ['url']) ?? 'https://megalobiz.com';
      final lrcUrl = _readStringField(best, const ['lrc_url']);

      Uri fetchUri;
      if (id != null && id.isNotEmpty) {
        fetchUri = Uri.https('api.megalobiz.com', '/api/public/v1/lrc/$id');
      } else if (lrcUrl != null) {
        fetchUri = Uri.parse(lrcUrl);
      } else {
        return null;
      }

      final lrcResp = await _http
          .get(fetchUri, headers: const {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 8));
      if (lrcResp.statusCode != 200) return null;

      final rawBody = lrcResp.body.trim();
      if (rawBody.isEmpty) return null;

      if (!rawBody.startsWith('{')) {
        final synced = parseLrc(rawBody);
        final plain = _lrcToPlain(rawBody);
        if (synced.isEmpty && plain.isEmpty) return null;
        return LyricsResult(
          syncedLines: synced,
          plainLyrics: plain.isNotEmpty ? plain : null,
          source: 'Megalobiz',
          attribution: 'Lyrics via Megalobiz',
          attributionUrl: pageUrl,
        );
      }

      final lrcJson = jsonDecode(rawBody) as Map<String, dynamic>;
      final syncedBy = _readStringField(lrcJson, const ['synced_by']);
      final resolvedUrl = _readStringField(lrcJson, const ['url']) ?? pageUrl;
      final attr = syncedBy != null
          ? 'Lyrics via Megalobiz • synced by $syncedBy'
          : 'Lyrics via Megalobiz';

      final lrcStr = _readStringField(lrcJson, const ['lrc']);
      var synced = lrcStr != null ? parseLrc(lrcStr) : <LyricLine>[];

      if (synced.isEmpty && lrcJson['lines'] is List) {
        final rawLines = lrcJson['lines'] as List<dynamic>;
        for (final entry in rawLines) {
          if (entry is! Map<String, dynamic>) continue;
          final text = (entry['text'] ?? '').toString().trim();
          final timeMs = (entry['time_ms'] as num?)?.toInt();
          if (text.isNotEmpty && timeMs != null && timeMs >= 0) {
            synced.add(LyricLine(timeMs: timeMs, text: text));
          }
        }
        synced.sort((a, b) => a.timeMs.compareTo(b.timeMs));
      }

      final plain = lrcStr != null
          ? _lrcToPlain(lrcStr)
          : synced.map((l) => l.text).join('\n');
      if (synced.isEmpty && plain.isEmpty) return null;

      return LyricsResult(
        syncedLines: synced,
        plainLyrics: plain.isNotEmpty ? plain : null,
        source: 'Megalobiz',
        attribution: attr,
        attributionUrl: resolvedUrl,
      );
    } on TimeoutException {
      return null;
    } catch (_) {}
    return null;
  }

  // ==================== 9. KUGOU ====================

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
          .get(searchUri, headers: const {'User-Agent': _userAgent})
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
          .get(dlUri, headers: const {'User-Agent': _userAgent})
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
        attribution: 'Lyrics via KuGou',
        attributionUrl: 'https://www.kugou.com',
      );
    } catch (_) {}
    return null;
  }

  // ==================== 10. GENIUS ====================

  Future<LyricsResult?> _fetchFromGenius(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty) return null;

    final query = '$cleanTitle $artist'.trim();
    try {
      final searchUri = Uri.https('genius.com', '/api/search/multi', {
        'per_page': '5',
        'q': query,
      });
      final searchResp = await _http
          .get(
            searchUri,
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (searchResp.statusCode != 200) return null;

      final decoded = jsonDecode(searchResp.body) as Map<String, dynamic>;
      final sections = decoded['response']?['sections'] as List<dynamic>? ?? const [];

      String? songUrl;
      for (final sec in sections) {
        if (sec is! Map<String, dynamic>) continue;
        final type = (sec['type'] ?? '').toString();
        if (type != 'song' && type != 'top_hit') continue;
        final hits = sec['hits'] as List<dynamic>? ?? const [];
        for (final hit in hits) {
          if (hit is! Map<String, dynamic>) continue;
          if ((hit['type'] ?? '').toString() != 'song') continue;
          final result = hit['result'] as Map<String, dynamic>?;
          if (result == null) continue;
          final url = _readStringField(result, const ['url']);
          if (url != null && url.contains('genius.com')) {
            songUrl = url;
            break;
          }
          final path = _readStringField(result, const ['path']);
          if (path != null) {
            songUrl = 'https://genius.com$path';
            break;
          }
        }
        if (songUrl != null) break;
      }

      if (songUrl == null) return null;

      final pageResp = await _http
          .get(
            Uri.parse(songUrl),
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
              'Accept': 'text/html',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (pageResp.statusCode != 200) return null;

      final extracted = _extractGeniusLyricsFromHtml(pageResp.body);
      if (extracted == null || extracted.isEmpty) return null;

      return LyricsResult(
        plainLyrics: extracted,
        source: 'Genius',
        attribution: 'Lyrics via Genius',
        attributionUrl: songUrl,
      );
    } on TimeoutException {
      return null;
    } catch (_) {}
    return null;
  }

  static String? _extractGeniusLyricsFromHtml(String html) {
    final openContainerRegex = RegExp(
      r'<div\b[^>]*data-lyrics-container="true"[^>]*>',
      caseSensitive: false,
    );
    final divTagRegex = RegExp(r'<(/?)div\b[^>]*>', caseSensitive: false);

    final chunks = <String>[];
    var searchStart = 0;
    while (true) {
      final openMatch = openContainerRegex.firstMatch(html.substring(searchStart));
      if (openMatch == null) break;

      final contentStart = searchStart + openMatch.end;
      var depth = 1;
      var contentEnd = -1;
      for (final tag in divTagRegex.allMatches(html, contentStart)) {
        final isClosing = tag.group(1) == '/';
        final isSelfClosing = tag.group(0)!.trimRight().endsWith('/>');
        if (isClosing) {
          depth--;
          if (depth == 0) {
            contentEnd = tag.start;
            searchStart = tag.end;
            break;
          }
        } else if (!isSelfClosing) {
          depth++;
        }
      }
      if (contentEnd < 0) break;

      var fragment = html.substring(contentStart, contentEnd);
      // Remove Genius header/contributor chrome if embedded inside container
      fragment = _stripBalancedDivs(
        fragment,
        RegExp(
          r'<div\b[^>]*data-exclude-from-selection="true"[^>]*>',
          caseSensitive: false,
        ),
      );
      fragment = fragment.replaceAll(
        RegExp(r'<br\s*/?>', caseSensitive: false),
        '\n',
      );
      fragment = fragment.replaceAll(RegExp(r'<[^>]+>'), '');
      fragment = _decodeXmlEntities(fragment);
      final cleaned = fragment
          .split('\n')
          .map((l) => l.trimRight())
          .join('\n')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim();
      if (cleaned.isNotEmpty) {
        chunks.add(cleaned);
      }
    }
    if (chunks.isEmpty) return null;
    return chunks.join('\n\n').trim();
  }

  static String _stripBalancedDivs(String html, RegExp openTagRegex) {
    final divTagRegex = RegExp(r'<(/?)div\b[^>]*>', caseSensitive: false);
    var out = html;
    while (true) {
      final openMatch = openTagRegex.firstMatch(out);
      if (openMatch == null) break;
      var depth = 1;
      var endIdx = -1;
      for (final tag in divTagRegex.allMatches(out, openMatch.end)) {
        final isClosing = tag.group(1) == '/';
        final isSelfClosing = tag.group(0)!.trimRight().endsWith('/>');
        if (isClosing) {
          depth--;
          if (depth == 0) {
            endIdx = tag.end;
            break;
          }
        } else if (!isSelfClosing) {
          depth++;
        }
      }
      if (endIdx < 0) {
        out = out.replaceRange(openMatch.start, openMatch.end, '');
      } else {
        out = out.replaceRange(openMatch.start, endIdx, '');
      }
    }
    return out;
  }

  // ==================== 11. YOUTUBE MUSIC ====================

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
          attribution: 'Lyrics via $source',
        );
      }
    } catch (_) {}
    return null;
  }

  // ==================== 12. JIOSAAVN ====================

  Future<LyricsResult?> _fetchFromJioSaavn(SongItem song) async {
    try {
      String? rawId;
      final query = '${_cleanTitle(song.title)} ${_primaryArtist(song)}'.trim();
      if (query.isNotEmpty) {
        final searchUri = Uri.https('www.jiosaavn.com', '/api.php', {
          '__call': 'search.getResults',
          'q': query,
          'p': '1',
          'n': '3',
          'ctx': 'web6dot0',
          'api_version': '4',
          '_format': 'json',
          '_marker': '0',
        });
        final searchResp = await _http
            .get(searchUri, headers: const {'User-Agent': _userAgent})
            .timeout(const Duration(seconds: 8));
        if (searchResp.statusCode == 200) {
          final decoded = jsonDecode(searchResp.body) as Map<String, dynamic>;
          final results = decoded['results'] as List<dynamic>? ?? const [];
          for (final item in results) {
            if (item is! Map<String, dynamic>) continue;
            final id = (item['id'] ?? '').toString().trim();
            if (id.isEmpty) continue;
            final moreInfo = item['more_info'] as Map<String, dynamic>?;
            final hasLyrics = item['has_lyrics'] == true ||
                item['has_lyrics'] == 'true' ||
                moreInfo?['has_lyrics'] == true ||
                moreInfo?['has_lyrics'] == 'true';
            if (hasLyrics) {
              rawId = id;
              break;
            }
            rawId ??= id;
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
          .get(uri, headers: const {'User-Agent': _userAgent})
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
        attribution: 'Lyrics via JioSaavn',
      );
    } catch (_) {}
    return null;
  }

  // ==================== 13. LYRICS.OVH ====================

  Future<LyricsResult?> _fetchFromLyricsOvh(SongItem song) async {
    final cleanTitle = _cleanTitle(song.title);
    final artist = _primaryArtist(song);
    if (cleanTitle.isEmpty || artist.isEmpty) return null;

    try {
      final safeArtist = artist.replaceAll('/', ' ').trim();
      final safeTitle = cleanTitle.replaceAll('/', ' ').trim();
      final uri = Uri.https('api.lyrics.ovh', '/v1/$safeArtist/$safeTitle');
      final resp = await _http
          .get(uri, headers: const {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final raw = (data['lyrics'] as String?) ?? '';
      final normalized = raw.replaceAll('\r\n', '\n').trim();
      if (normalized.isEmpty) return null;

      return LyricsResult(
        plainLyrics: normalized,
        source: 'Lyrics.ovh',
        attribution: 'Lyrics via Lyrics.ovh',
      );
    } catch (_) {}
    return null;
  }

  // ==================== PARSING & MATCHING HELPERS ====================

  Future<LyricsResult?> _fetchLyricsFromUrl(
    String url, {
    required String source,
    required String attribution,
    required String attributionUrl,
  }) async {
    final resp = await _http
        .get(Uri.parse(url), headers: const {'User-Agent': _userAgent})
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return null;
    final body = resp.body.trim();
    if (body.isEmpty) return null;
    if (body.startsWith('{')) {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return _parseStructuredLyricsPayload(
          decoded,
          source: source,
          attribution: attribution,
          attributionUrl: attributionUrl,
        );
      }
    }
    return _resultFromTtmlOrLrc(
      body,
      source: source,
      attribution: attribution,
      attributionUrl: attributionUrl,
    );
  }

  LyricsResult? _parseStructuredLyricsPayload(
    Map<String, dynamic> map, {
    required String source,
    required String attribution,
    required String attributionUrl,
  }) {
    final ttml = _readStringField(map, const ['ttml', 'ttmlLyrics']);
    if (ttml != null) {
      final res = _resultFromTtmlOrLrc(
        ttml,
        source: source,
        attribution: attribution,
        attributionUrl: attributionUrl,
      );
      if (res != null) return res;
    }

    final lrc = _readStringField(
      map,
      const ['lrc', 'syncedLyrics', 'richSyncLyrics'],
    );
    if (lrc != null) {
      final synced = parseLrc(lrc);
      final plain = _lrcToPlain(lrc);
      if (synced.isNotEmpty || plain.isNotEmpty) {
        return LyricsResult(
          syncedLines: synced,
          plainLyrics: plain.isNotEmpty ? plain : null,
          source: source,
          attribution: attribution,
          attributionUrl: attributionUrl,
        );
      }
    }

    final generic = _readStringField(map, const ['lyrics']);
    if (generic != null) {
      final res = _resultFromTtmlOrLrc(
        generic,
        source: source,
        attribution: attribution,
        attributionUrl: attributionUrl,
      );
      if (res != null) return res;
    }

    final plain = _readStringField(map, const ['plainLyrics', 'plainLyric']);
    if (plain != null) {
      return LyricsResult(
        plainLyrics: plain,
        source: source,
        attribution: attribution,
        attributionUrl: attributionUrl,
      );
    }
    return null;
  }

  LyricsResult? _resultFromTtmlOrLrc(
    String raw, {
    required String source,
    required String attribution,
    required String attributionUrl,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('<')) {
      final synced = parseTtml(trimmed);
      if (synced.isEmpty) return null;
      return LyricsResult(
        syncedLines: synced,
        plainLyrics: synced.map((l) => l.text).join('\n'),
        source: source,
        attribution: attribution,
        attributionUrl: attributionUrl,
      );
    }
    if (RegExp(r'\[\d{1,2}:\d{2}').hasMatch(trimmed)) {
      final synced = parseLrc(trimmed);
      final plain = _lrcToPlain(trimmed);
      if (synced.isEmpty && plain.isEmpty) return null;
      return LyricsResult(
        syncedLines: synced,
        plainLyrics: plain.isNotEmpty ? plain : null,
        source: source,
        attribution: attribution,
        attributionUrl: attributionUrl,
      );
    }
    return LyricsResult(
      plainLyrics: trimmed,
      source: source,
      attribution: attribution,
      attributionUrl: attributionUrl,
    );
  }

  Map<String, dynamic>? _pickBestTrackCandidate(
    dynamic decoded, {
    required String cleanTitle,
    required String artist,
    int? durationSeconds,
  }) {
    List<Map<String, dynamic>> items = const [];
    if (decoded is List) {
      items = decoded.whereType<Map<String, dynamic>>().toList();
    } else if (decoded is Map<String, dynamic>) {
      final list = decoded['results'] ?? decoded['data'] ?? decoded['tracks'];
      if (list is List) {
        items = list.whereType<Map<String, dynamic>>().toList();
      } else {
        return decoded;
      }
    }
    if (items.isEmpty) return null;

    final normTitle = _normalizeCompare(cleanTitle);
    final normArtist = _normalizeCompare(artist);

    Map<String, dynamic>? best;
    double bestScore = -1e9;
    for (final item in items) {
      var score = 0.0;
      final itemTitle = _normalizeCompare(
        _readStringField(item, const ['title', 'songTitle', 'track', 'name']) ?? '',
      );
      final itemArtist = _normalizeCompare(
        _readStringField(item, const ['artist', 'artistName']) ?? '',
      );
      if (normTitle.isNotEmpty && itemTitle.isNotEmpty) {
        if (itemTitle == normTitle) {
          score += 50;
        } else if (itemTitle.contains(normTitle) || normTitle.contains(itemTitle)) {
          score += 25;
        }
      }
      if (normArtist.isNotEmpty && itemArtist.isNotEmpty) {
        if (itemArtist == normArtist) {
          score += 40;
        } else if (itemArtist.contains(normArtist) || normArtist.contains(itemArtist)) {
          score += 20;
        }
      }
      final rawDur = item['duration'] ?? item['durationSeconds'];
      if (durationSeconds != null && durationSeconds > 0 && rawDur is num) {
        final itemSecs = rawDur > 2000 ? rawDur / 1000.0 : rawDur.toDouble();
        final diff = (itemSecs - durationSeconds).abs();
        if (diff <= 3.5) {
          score += 30 - diff;
        } else {
          score -= diff;
        }
      }
      if (_readStringField(item, const ['richSyncLyrics', 'syncedLyrics', 'ttml', 'lrc']) != null) {
        score += 10;
      }
      if (best == null || score > bestScore) {
        best = item;
        bestScore = score;
      }
    }
    return best;
  }

  static String? _readStringField(
    Map<String, dynamic> map,
    List<String> keys,
  ) {
    for (final key in keys) {
      final val = map[key];
      if (val is String && val.trim().isNotEmpty) {
        return val.trim();
      }
    }
    return null;
  }

  static String _normalizeCompare(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static bool isInstrumentalText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (RegExp(
      r'^([\[(]\s*(instrumental|bgm|interlude|music|music break|instrumental break|guitar solo|solo)\s*[\])]|instrumental|bgm|interlude)$',
    ).hasMatch(lower)) {
      return true;
    }
    if (RegExp(r'^[♪♫♩♬🎵🎶•·.…~\-—–_\s]+$').hasMatch(trimmed)) {
      return true;
    }
    return false;
  }

  /// Word/syllable timing from a LyricsPlus line item, when the
  /// upstream source is word-synced (`syllabus`/`syllables`/`words`
  /// arrays of {time, duration, text}). Syllable segments that end
  /// with a space mark a word boundary; glued segments do not.
  @visibleForTesting
  static List<LyricWord> parseLyricsPlusWords(Map<String, dynamic> item) =>
      _parseLyricsPlusWords(item);

  static List<LyricWord> _parseLyricsPlusWords(Map<String, dynamic> item) {
    final raw = item['syllabus'] ?? item['syllables'] ?? item['words'];
    if (raw is! List || raw.length < 2) return const [];
    final words = <LyricWord>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final rawText = (entry['text'] ?? '').toString();
      final text = rawText.replaceAll(RegExp(r'\s+'), ' ').trim();
      final timeMs = (entry['time'] as num?)?.toInt();
      if (text.isEmpty || timeMs == null || timeMs < 0) continue;
      final durationMs = (entry['duration'] as num?)?.toInt();
      words.add(LyricWord(
        timeMs: timeMs,
        endTimeMs: (durationMs != null && durationMs > 0)
            ? timeMs + durationMs
            : null,
        text: text,
        spaceAfter: rawText.endsWith(' ') || rawText.endsWith('\t'),
      ));
    }
    if (words.length < 2) return const [];
    words.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    final last = words.last;
    words[words.length - 1] = LyricWord(
      timeMs: last.timeMs,
      endTimeMs: last.endTimeMs,
      text: last.text,
      spaceAfter: false,
    );
    return words;
  }

  static int _lrcTagMs(String mins, String secs, String? frac) {
    final fracStr = (frac ?? '0').padRight(3, '0');
    return ((int.tryParse(mins) ?? 0) * 60 + (int.tryParse(secs) ?? 0)) *
            1000 +
        (int.tryParse(fracStr.substring(0, 3)) ?? 0);
  }

  /// Word timing from enhanced LRC: `<mm:ss.xx>word` tags inside the
  /// line. Text before the first tag (when present) starts at the
  /// line time. Returns empty when the line has no word tags.
  static List<LyricWord> _parseEnhancedLrcWords(
    String content,
    int lineTimeMs,
  ) {
    final tagRegex = RegExp(r'<(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?>');
    final tags = tagRegex.allMatches(content).toList();
    if (tags.isEmpty) return const [];

    final segments = <({int timeMs, String raw})>[];
    final head = content.substring(0, tags.first.start);
    if (head.trim().isNotEmpty) {
      segments.add((timeMs: lineTimeMs, raw: head));
    }
    for (var i = 0; i < tags.length; i++) {
      final start = tags[i].end;
      final end = i + 1 < tags.length ? tags[i + 1].start : content.length;
      segments.add((
        timeMs: _lrcTagMs(
          tags[i].group(1) ?? '0',
          tags[i].group(2) ?? '0',
          tags[i].group(3),
        ),
        raw: content.substring(start, end),
      ));
    }

    final words = <LyricWord>[];
    for (var i = 0; i < segments.length; i++) {
      final raw = segments[i].raw;
      final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      words.add(LyricWord(
        timeMs: segments[i].timeMs,
        endTimeMs: i + 1 < segments.length ? segments[i + 1].timeMs : null,
        text: text,
        // A trailing space in the raw segment (or a multi-word
        // segment) means a word boundary follows; glued syllable
        // segments have none.
        spaceAfter: raw.endsWith(' ') || raw.endsWith('\t'),
      ));
    }
    if (words.length < 2) return const [];
    // The final word never needs a trailing space.
    final last = words.last;
    words[words.length - 1] = LyricWord(
      timeMs: last.timeMs,
      endTimeMs: last.endTimeMs,
      text: last.text,
      spaceAfter: false,
    );
    return words;
  }

  static List<LyricLine> parseLrc(String lrc) {
    final regex = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]');
    final wordTagRegex = RegExp(r'<\d{1,2}:\d{2}(?:\.\d{1,3})?>');
    final rawEntries =
        <({int timeMs, String text, List<LyricWord> words})>[];

    for (final rawLine in lrc.split('\n')) {
      final matches = regex.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;
      final content = rawLine.replaceAll(regex, '');
      final text = content
          .replaceAll(wordTagRegex, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      final firstTimeMs = _lrcTagMs(
        matches.first.group(1) ?? '0',
        matches.first.group(2) ?? '0',
        matches.first.group(3),
      );
      final baseWords = _parseEnhancedLrcWords(content, firstTimeMs);

      for (final m in matches) {
        final timeMs = _lrcTagMs(
          m.group(1) ?? '0',
          m.group(2) ?? '0',
          m.group(3),
        );
        // A repeated line ([t1][t2]same words) shifts its word tags
        // by the same delta as the line time.
        final shift = timeMs - firstTimeMs;
        final words = shift == 0
            ? baseWords
            : baseWords
                .map((w) => LyricWord(
                      timeMs: w.timeMs + shift,
                      endTimeMs:
                          w.endTimeMs == null ? null : w.endTimeMs! + shift,
                      text: w.text,
                      spaceAfter: w.spaceAfter,
                    ))
                .toList();
        rawEntries.add((timeMs: timeMs, text: text, words: words));
      }
    }

    rawEntries.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    final lines = <LyricLine>[];
    for (final entry in rawEntries) {
      if (entry.text.isEmpty) {
        if (lines.isNotEmpty &&
            lines.last.endTimeMs == null &&
            entry.timeMs > lines.last.timeMs) {
          lines[lines.length - 1] =
              lines.last.copyWith(endTimeMs: entry.timeMs);
        }
        continue;
      }
      lines.add(
        LyricLine(
          timeMs: entry.timeMs,
          text: entry.text,
          isInstrumental: isInstrumentalText(entry.text),
          words: entry.words,
        ),
      );
    }
    return lines;
  }

  static List<LyricLine> parseTtml(String ttmlXml) {
    final pRegex = RegExp(
      r'<p\b([^>]*)>([\s\S]*?)</p>',
      caseSensitive: false,
    );
    final beginAttrRegex = RegExp(
      r'\bbegin\s*=\s*["\x27]([^"\x27]+)["\x27]',
      caseSensitive: false,
    );
    final endAttrRegex = RegExp(
      r'\bend\s*=\s*["\x27]([^"\x27]+)["\x27]',
      caseSensitive: false,
    );
    final lines = <LyricLine>[];

    for (final match in pRegex.allMatches(ttmlXml)) {
      final attrs = match.group(1) ?? '';
      final beginMatch = beginAttrRegex.firstMatch(attrs);
      if (beginMatch == null) continue;
      final timeMs = _parseTtmlTimestamp(beginMatch.group(1) ?? '');
      if (timeMs == null) continue;
      final endMatch = endAttrRegex.firstMatch(attrs);
      final parsedEndMs =
          endMatch != null ? _parseTtmlTimestamp(endMatch.group(1) ?? '') : null;
      final endTimeMs =
          (parsedEndMs != null && parsedEndMs > timeMs) ? parsedEndMs : null;

      final rawInner = match.group(2) ?? '';
      var inner = rawInner.replaceAll(
        RegExp(r'<br\s*/?>', caseSensitive: false),
        ' ',
      );
      inner = inner.replaceAll(RegExp(r'<[^>]+>'), '');
      inner = _decodeXmlEntities(inner)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (inner.isEmpty) continue;

      lines.add(
        LyricLine(
          timeMs: timeMs,
          endTimeMs: endTimeMs,
          text: inner,
          isInstrumental: isInstrumentalText(inner),
          words: _parseTtmlSpanWords(rawInner),
        ),
      );
    }

    lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    return lines;
  }

  /// Word/syllable timing from TTML `<span begin="…" end="…">` leaves
  /// inside one `<p>`. Wrapper spans (e.g. background-vocal groups)
  /// carry no direct text and are skipped; their leaf spans are
  /// captured. Returns empty for line-synced TTML without timed spans.
  static List<LyricWord> _parseTtmlSpanWords(String inner) {
    final spanRegex = RegExp(
      r'<span\b([^>]*)>([^<]*)',
      caseSensitive: false,
    );
    final beginAttrRegex = RegExp(
      r'\bbegin\s*=\s*["\x27]([^"\x27]+)["\x27]',
      caseSensitive: false,
    );
    final endAttrRegex = RegExp(
      r'\bend\s*=\s*["\x27]([^"\x27]+)["\x27]',
      caseSensitive: false,
    );
    final durAttrRegex = RegExp(
      r'\bdur\s*=\s*["\x27]([^"\x27]+)["\x27]',
      caseSensitive: false,
    );

    final words = <LyricWord>[];
    for (final match in spanRegex.allMatches(inner)) {
      final attrs = match.group(1) ?? '';
      final beginMatch = beginAttrRegex.firstMatch(attrs);
      if (beginMatch == null) continue;
      final timeMs = _parseTtmlTimestamp(beginMatch.group(1) ?? '');
      if (timeMs == null) continue;
      final rawText = match.group(2) ?? '';
      final text = _decodeXmlEntities(rawText)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;

      int? endTimeMs;
      final endMatch = endAttrRegex.firstMatch(attrs);
      if (endMatch != null) {
        final parsed = _parseTtmlTimestamp(endMatch.group(1) ?? '');
        if (parsed != null && parsed > timeMs) endTimeMs = parsed;
      }
      if (endTimeMs == null) {
        final durMatch = durAttrRegex.firstMatch(attrs);
        if (durMatch != null) {
          final dur = _parseTtmlTimestamp(durMatch.group(1) ?? '');
          if (dur != null && dur > 0) endTimeMs = timeMs + dur;
        }
      }

      // A word boundary follows when the span text itself ends with
      // whitespace or whitespace sits between this span's closing
      // tag(s) and the next tag. Glued syllables have neither.
      var rest = inner.substring(match.end);
      rest = rest.replaceFirst(
        RegExp(r'^(\s*</span>)+', caseSensitive: false),
        '',
      );
      final spaceAfter = rawText.endsWith(' ') ||
          rawText.endsWith('\t') ||
          rest.startsWith(' ') ||
          rest.startsWith('\t') ||
          rest.startsWith('\n');

      words.add(LyricWord(
        timeMs: timeMs,
        endTimeMs: endTimeMs,
        text: text,
        spaceAfter: spaceAfter,
      ));
    }
    if (words.length < 2) return const [];
    words.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    final last = words.last;
    words[words.length - 1] = LyricWord(
      timeMs: last.timeMs,
      endTimeMs: last.endTimeMs,
      text: last.text,
      spaceAfter: false,
    );
    return words;
  }

  static int? _parseTtmlTimestamp(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (s.endsWith('ms')) {
      final v = double.tryParse(s.substring(0, s.length - 2));
      return v?.round();
    }
    if (s.endsWith('s')) {
      final v = double.tryParse(s.substring(0, s.length - 1));
      return v != null ? (v * 1000).round() : null;
    }
    final parts = s.split(':');
    if (parts.length == 3) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final sec = double.tryParse(parts[2]);
      if (h == null || m == null || sec == null) return null;
      return ((h * 3600 + m * 60) * 1000 + sec * 1000).round();
    }
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]);
      final sec = double.tryParse(parts[1]);
      if (m == null || sec == null) return null;
      return (m * 60 * 1000 + sec * 1000).round();
    }
    final sec = double.tryParse(s);
    return sec != null ? (sec * 1000).round() : null;
  }

  static String _decodeXmlEntities(String input) {
    var out = input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&nbsp;', ' ');
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    return out;
  }

  static String _lrcToPlain(String lrc) {
    final tagRegex = RegExp(r'\[[^\]]*\]');
    final wordTagRegex = RegExp(r'<\d{1,2}:\d{2}(?:\.\d{1,3})?>');
    final out = <String>[];
    for (final raw in lrc.split('\n')) {
      final cleaned = raw
          .replaceAll(tagRegex, '')
          .replaceAll(wordTagRegex, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (cleaned.isNotEmpty) out.add(cleaned);
    }
    return out.join('\n');
  }

  static bool _looksLikeYtmVideoId(String videoId) {
    return !videoId.startsWith('local:') &&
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
