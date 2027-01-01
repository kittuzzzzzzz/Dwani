import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/music_models.dart';

/// Live internet radio via the public Radio Browser directory
/// (https://www.radio-browser.info).
///
/// Radio Browser is a free, community-maintained index with several
/// mirror hosts and no API key. Its usage guidelines ask clients to
/// send a descriptive User-Agent and to call the click-counting
/// endpoint (`/json/url/<stationuuid>`) when a station is actually
/// played, so popularity ordering stays meaningful. Both are done
/// here. Stream URLs always come from the directory at runtime;
/// [curatedFallbackStations] is only surfaced when every mirror is
/// unreachable, and the UI labels it as such.
class RadioStation {
  final String uuid;
  final String name;

  /// Resolved stream URL (playlists/redirects already followed by the
  /// directory when it could). Preferred for playback.
  final String streamUrl;

  /// URL as originally submitted to the directory; kept as an
  /// alternate when [streamUrl] fails.
  final String rawUrl;
  final String homepage;
  final String favicon;
  final List<String> tags;
  final String country;
  final String countryCode;
  final String state;
  final String language;
  final String codec;
  final int bitrate;
  final int votes;
  final int clickCount;
  final bool hls;
  final bool lastCheckOk;

  /// True only for the small built-in list shown when the directory
  /// is unreachable. Never set for directory results.
  final bool isCuratedFallback;

  const RadioStation({
    required this.uuid,
    required this.name,
    required this.streamUrl,
    this.rawUrl = '',
    this.homepage = '',
    this.favicon = '',
    this.tags = const [],
    this.country = '',
    this.countryCode = '',
    this.state = '',
    this.language = '',
    this.codec = '',
    this.bitrate = 0,
    this.votes = 0,
    this.clickCount = 0,
    this.hls = false,
    this.lastCheckOk = true,
    this.isCuratedFallback = false,
  });

  /// Stable identity for favorites/recents and the pseudo-track the
  /// player queues. Falls back to the stream URL for curated entries
  /// without a directory UUID.
  String get id => uuid.isNotEmpty ? uuid : 'url:$streamUrl';

  bool get isHlsStream =>
      hls ||
      codec.toUpperCase().contains('HLS') ||
      Uri.tryParse(streamUrl)?.path.toLowerCase().endsWith('.m3u8') == true;

  bool get isHttps => streamUrl.toLowerCase().startsWith('https://');

  /// Ordered, de-duplicated playback candidates: resolved URL first,
  /// then the raw submitted URL when it differs.
  List<String> get streamUrls {
    final seen = <String>{};
    final urls = <String>[];
    for (final candidate in [streamUrl, rawUrl]) {
      final url = candidate.trim();
      if (url.isEmpty || !seen.add(url)) continue;
      final uri = Uri.tryParse(url);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        continue;
      }
      urls.add(url);
    }
    return urls;
  }

  String get subtitle {
    final parts = <String>[
      if (language.trim().isNotEmpty) _titleCase(language.trim()),
      if (state.trim().isNotEmpty)
        state.trim()
      else if (country.trim().isNotEmpty)
        country.trim(),
      if (codec.trim().isNotEmpty && codec.trim().toUpperCase() != 'UNKNOWN')
        codec.trim().toUpperCase(),
      if (bitrate > 0) '$bitrate kbps',
    ];
    return parts.isEmpty ? 'Live radio' : parts.join(' · ');
  }

  static String _titleCase(String value) => value
      .split(RegExp(r'[\s,]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
      .join(' ');

  /// Pseudo-track so the existing mini player / now-playing /
  /// notification surfaces work unchanged. The `live-radio:` id
  /// prefix keeps it out of YouTube-Music resolution, downloads,
  /// lyrics and listening-stats paths (the player checks
  /// `isLiveRadio` before any of those).
  SongItem toSongItem({String? nowPlaying}) {
    final artist = (nowPlaying != null && nowPlaying.trim().isNotEmpty)
        ? nowPlaying.trim()
        : subtitle;
    return SongItem(
      videoId: 'live-radio:$id',
      title: name,
      artists: [ArtistRef(name: artist)],
      album: const AlbumRef(name: 'Live Radio'),
      durationText: 'LIVE',
      thumbnailUrl: favicon,
    );
  }

  factory RadioStation.fromRadioBrowserJson(Map<String, dynamic> json) {
    String str(String key) => (json[key] as String? ?? '').trim();
    int intVal(String key) {
      final v = json[key];
      if (v is num) return v.toInt();
      return int.tryParse('$v') ?? 0;
    }

    final resolved = str('url_resolved');
    final raw = str('url');
    return RadioStation(
      uuid: str('stationuuid'),
      name: str('name').isEmpty ? 'Unknown station' : str('name'),
      streamUrl: resolved.isNotEmpty ? resolved : raw,
      rawUrl: raw,
      homepage: str('homepage'),
      favicon: str('favicon'),
      tags: str('tags')
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList(growable: false),
      country: str('country'),
      countryCode: str('countrycode'),
      state: str('state'),
      language: str('language'),
      codec: str('codec'),
      bitrate: intVal('bitrate'),
      votes: intVal('votes'),
      clickCount: intVal('clickcount'),
      hls: intVal('hls') == 1,
      // The directory reports 1/0; treat a missing field as ok so
      // older mirrors do not empty the list.
      lastCheckOk: json['lastcheckok'] == null || intVal('lastcheckok') == 1,
    );
  }

  Map<String, dynamic> toJson() => {
    'stationuuid': uuid,
    'name': name,
    'url_resolved': streamUrl,
    'url': rawUrl,
    'homepage': homepage,
    'favicon': favicon,
    'tags': tags.join(','),
    'country': country,
    'countrycode': countryCode,
    'state': state,
    'language': language,
    'codec': codec,
    'bitrate': bitrate,
    'votes': votes,
    'clickcount': clickCount,
    'hls': hls ? 1 : 0,
    'lastcheckok': lastCheckOk ? 1 : 0,
    if (isCuratedFallback) 'curatedFallback': true,
  };

  factory RadioStation.fromJson(Map<String, dynamic> json) {
    final station = RadioStation.fromRadioBrowserJson(json);
    if (json['curatedFallback'] != true) return station;
    return RadioStation(
      uuid: station.uuid,
      name: station.name,
      streamUrl: station.streamUrl,
      rawUrl: station.rawUrl,
      homepage: station.homepage,
      favicon: station.favicon,
      tags: station.tags,
      country: station.country,
      countryCode: station.countryCode,
      state: station.state,
      language: station.language,
      codec: station.codec,
      bitrate: station.bitrate,
      votes: station.votes,
      clickCount: station.clickCount,
      hls: station.hls,
      lastCheckOk: station.lastCheckOk,
      isCuratedFallback: true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RadioStation && other.id == id && other.streamUrl == streamUrl;

  @override
  int get hashCode => Object.hash(id, streamUrl);
}

/// Shown only when every Radio Browser mirror is unreachable, and
/// labeled in the UI as a built-in fallback. Kept deliberately tiny;
/// the directory is the real source. The Malayalam entry is an
/// Akashvani (All India Radio) HLS stream as listed in the directory.
const List<RadioStation> curatedFallbackStations = [
  RadioStation(
    uuid: '',
    name: 'Akashvani Manjeri',
    streamUrl:
        'https://radio.wavespb.com/live/58390a2ed33cea4a/58390a2ed33cea4a.m3u8',
    homepage: 'https://akashvani.gov.in/radio/live.php',
    tags: ['akashvani', 'all india radio', 'public radio'],
    country: 'India',
    countryCode: 'IN',
    state: 'Kerala',
    language: 'malayalam',
    codec: 'AAC',
    hls: true,
    isCuratedFallback: true,
  ),
  RadioStation(
    uuid: '',
    name: 'BBC World Service',
    streamUrl: 'https://stream.live.vc.bbcmedia.co.uk/bbc_world_service',
    homepage: 'https://www.bbc.co.uk/worldservice',
    tags: ['news', 'talk'],
    country: 'United Kingdom',
    countryCode: 'GB',
    language: 'english',
    codec: 'MP3',
    isCuratedFallback: true,
  ),
  RadioStation(
    uuid: '',
    name: 'SomaFM Groove Salad',
    streamUrl: 'https://ice1.somafm.com/groovesalad-128-mp3',
    homepage: 'https://somafm.com/groovesalad/',
    tags: ['ambient', 'chillout'],
    country: 'United States',
    countryCode: 'US',
    language: 'english',
    codec: 'MP3',
    bitrate: 128,
    isCuratedFallback: true,
  ),
];

class RadioBrowserException implements Exception {
  final String message;
  const RadioBrowserException(this.message);
  @override
  String toString() => message;
}

enum RadioSearchField { name, language, country }

class RadioBrowserClient {
  RadioBrowserClient({
    http.Client? client,
    List<String>? mirrors,
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       mirrors = mirrors ?? defaultMirrors;

  /// Known Radio Browser mirrors, tried in order; the first that
  /// answers is remembered and tried first next time.
  static const List<String> defaultMirrors = [
    'https://de1.api.radio-browser.info',
    'https://de2.api.radio-browser.info',
    'https://nl1.api.radio-browser.info',
    'https://at1.api.radio-browser.info',
  ];

  static const String userAgent =
      'Spotune/1.4.0 (live radio; +https://github.com/kittuzzzzzzz/Dwani)';

  final http.Client _client;
  final bool _ownsClient;
  final List<String> mirrors;
  final Duration timeout;

  String? _preferredMirror;

  @visibleForTesting
  String? get debugPreferredMirror => _preferredMirror;

  List<String> get _orderedMirrors {
    final preferred = _preferredMirror;
    if (preferred == null || !mirrors.contains(preferred)) return mirrors;
    return [preferred, ...mirrors.where((m) => m != preferred)];
  }

  static Uri searchUri(
    String mirror, {
    String? name,
    String? language,
    String? country,
    String? countryCode,
    int limit = 60,
  }) {
    final params = <String, String>{
      'hidebroken': 'true',
      'order': 'clickcount',
      'reverse': 'true',
      'limit': '$limit',
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (language != null && language.trim().isNotEmpty)
        'language': language.trim().toLowerCase(),
      if (country != null && country.trim().isNotEmpty)
        'country': country.trim(),
      if (countryCode != null && countryCode.trim().isNotEmpty)
        'countrycode': countryCode.trim().toUpperCase(),
    };
    return Uri.parse('$mirror/json/stations/search')
        .replace(queryParameters: params);
  }

  static Uri clickUri(String mirror, String stationUuid) =>
      Uri.parse('$mirror/json/url/${Uri.encodeComponent(stationUuid)}');

  /// Parses a directory response body. Broken stations (failed the
  /// directory's own stream check) and entries without a playable
  /// http(s) URL are dropped; duplicates collapse by station id.
  /// HTTPS streams sort ahead of HTTP ones at equal popularity
  /// because some platforms restrict cleartext media.
  static List<RadioStation> parseStations(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! List) {
      throw const RadioBrowserException(
        'Radio directory returned an unexpected response.',
      );
    }
    final seen = <String>{};
    final stations = <RadioStation>[];
    for (final entry in decoded) {
      if (entry is! Map) continue;
      final station = RadioStation.fromRadioBrowserJson(
        entry.cast<String, dynamic>(),
      );
      if (!station.lastCheckOk) continue;
      if (station.streamUrls.isEmpty) continue;
      if (!seen.add(station.id)) continue;
      stations.add(station);
    }
    stations.sort((a, b) {
      final byClicks = b.clickCount.compareTo(a.clickCount);
      if (byClicks != 0) return byClicks;
      if (a.isHttps != b.isHttps) return a.isHttps ? -1 : 1;
      return b.votes.compareTo(a.votes);
    });
    return stations;
  }

  Future<List<RadioStation>> _search({
    String? name,
    String? language,
    String? country,
    String? countryCode,
    int limit = 60,
  }) async {
    Object? lastError;
    for (final mirror in _orderedMirrors) {
      try {
        final response = await _client
            .get(
              searchUri(
                mirror,
                name: name,
                language: language,
                country: country,
                countryCode: countryCode,
                limit: limit,
              ),
              headers: const {
                'User-Agent': userAgent,
                'Accept': 'application/json',
              },
            )
            .timeout(timeout);
        if (response.statusCode != 200) {
          lastError = RadioBrowserException(
            'Radio directory mirror answered ${response.statusCode}.',
          );
          continue;
        }
        final stations = parseStations(response.body);
        _preferredMirror = mirror;
        return stations;
      } catch (e) {
        lastError = e;
      }
    }
    if (kDebugMode && lastError != null) {
      debugPrint('[live-radio] all mirrors failed: $lastError');
    }
    throw const RadioBrowserException(
      'Could not reach the Radio Browser directory. '
      'Check your connection and try again.',
    );
  }

  /// Malayalam FM first: the home section for this app's audience.
  Future<List<RadioStation>> malayalamStations({int limit = 60}) =>
      _search(language: 'malayalam', limit: limit);

  /// Popular Indian stations across languages.
  Future<List<RadioStation>> popularIndianStations({int limit = 60}) =>
      _search(countryCode: 'IN', limit: limit);

  Future<List<RadioStation>> search(
    String query, {
    RadioSearchField field = RadioSearchField.name,
    int limit = 60,
  }) {
    final q = query.trim();
    if (q.isEmpty) return Future.value(const []);
    return switch (field) {
      RadioSearchField.name => _search(name: q, limit: limit),
      RadioSearchField.language => _search(language: q, limit: limit),
      RadioSearchField.country => _search(country: q, limit: limit),
    };
  }

  /// Counts a play with the directory (its requested etiquette) and
  /// returns the stream URL it resolves for the station, which the
  /// player keeps as an extra alternate. Best-effort: any failure
  /// returns null and playback proceeds with the listed URLs.
  /// Curated fallback entries have no UUID and are skipped.
  Future<String?> registerClick(RadioStation station) async {
    if (station.uuid.isEmpty || station.isCuratedFallback) return null;
    for (final mirror in _orderedMirrors) {
      try {
        final response = await _client
            .get(
              clickUri(mirror, station.uuid),
              headers: const {
                'User-Agent': userAgent,
                'Accept': 'application/json',
              },
            )
            .timeout(timeout);
        if (response.statusCode != 200) continue;
        _preferredMirror = mirror;
        final decoded = jsonDecode(response.body);
        if (decoded is Map) {
          final url = (decoded['url'] as String? ?? '').trim();
          final uri = Uri.tryParse(url);
          if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
            return url;
          }
        }
        return null;
      } catch (_) {
        // Try the next mirror; click counting must never block play.
      }
    }
    return null;
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
