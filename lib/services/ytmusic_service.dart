import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

import '../models/music_models.dart';
import 'loudness_normalization.dart';

class HomeMoodChip {
  final String label;
  final String? params;

  const HomeMoodChip(this.label, this.params);
}

class YtMusicService {
  YtMusicService._() : _client = http.Client();
  static final YtMusicService instance = YtMusicService._();

  @visibleForTesting
  YtMusicService.forTesting({http.Client? client})
      : _client = client ?? http.Client();

  @visibleForTesting
  TargetPlatform? debugPlatformOverride;

  bool get _isApplePlatform {
    if (kIsWeb) return false;
    final platform = debugPlatformOverride ?? defaultTargetPlatform;
    return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  }

  static const String _baseUrl = 'https://music.youtube.com/youtubei/v1';
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const List<HomeMoodChip> homeMoodChips = [
    HomeMoodChip('All', null),
    HomeMoodChip('Relax',
        'ggM8SgQIBxADSgQIBRABSgQICRABSgQIChABSgQIDRABSgQICBABSgQIBBABSgQIDhABSgQIAxABSgQIBhAB'),
    HomeMoodChip('Energize',
        'ggM8SgQIBxABSgQIBRABSgQICRADSgQIChABSgQIDRABSgQICBABSgQIBBABSgQIDhABSgQIAxABSgQIBhAB'),
    HomeMoodChip('Workout',
        'ggM8SgQIBxABSgQIBRABSgQICRABSgQIChABSgQIDRABSgQICBABSgQIBBADSgQIDhABSgQIAxABSgQIBhAB'),
    HomeMoodChip('Commute',
        'ggM8SgQIBxABSgQIBRABSgQICRABSgQIChABSgQIDRABSgQICBABSgQIBBABSgQIDhABSgQIAxADSgQIBhAB'),
    HomeMoodChip('Focus',
        'ggM8SgQIBxABSgQIBRABSgQICRABSgQIChABSgQIDRABSgQICBABSgQIBBABSgQIDhABSgQIAxABSgQIBhAD'),
    HomeMoodChip('Sad',
        'ggM8SgQIBxABSgQIBRABSgQICRABSgQIChADSgQIDRABSgQICBABSgQIBBABSgQIDhABSgQIAxABSgQIBhAB'),
    HomeMoodChip('Party',
        'ggM8SgQIBxABSgQIBRABSgQICRABSgQIChABSgQIDRABSgQICBABSgQIBBABSgQIDhADSgQIAxABSgQIBhAB'),
    HomeMoodChip('Romance',
        'ggM8SgQIBxABSgQIBRABSgQICRABSgQIChABSgQIDRADSgQICBABSgQIBBABSgQIDhABSgQIAxABSgQIBhAB'),
    HomeMoodChip('Sleep',
        'ggM8SgQIBxABSgQIBRADSgQICRABSgQIChABSgQIDRABSgQICBABSgQIBBABSgQIDhABSgQIAxABSgQIBhAB'),
    HomeMoodChip('Feel good',
        'ggM8SgQIBxABSgQIBRABSgQICRABSgQIChABSgQIDRABSgQICBADSgQIBBABSgQIDhABSgQIAxABSgQIBhAB'),
  ];

  final http.Client _client;

  @visibleForTesting
  http.Client? debugClient;

  http.Client get _httpClient => debugClient ?? _client;

  final yt.YoutubeExplode _ytExplode = yt.YoutubeExplode();
  final Map<String, _CachedStream> _streamCache = {};
  final Map<String, Future<AudioStreamInfo>> _inflightStreams = {};
  String? _visitorData;
  DateTime? _visitorFetchedAt;
  Future<String?>? _visitorDataFuture;
  String? _authCookie;

  bool get isSignedIn => extractSapisid(_authCookie) != null;

  void setAuthCookie(String? cookie) {
    if (cookie == null || cookie.trim().isEmpty) {
      _authCookie = null;
      return;
    }
    final normalized = normalizeCookieInput(cookie);
    _authCookie = normalized.isNotEmpty ? normalized : null;
  }

  /// Normalizes raw cookie strings, `Cookie:` headers, DevTools `Copy as cURL`
  /// snippets, Cookie-Editor JSON exports, or Netscape `cookies.txt` text into
  /// a single `key=value; ...` Cookie header string.
  static String normalizeCookieInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    // 1. JSON array export (Cookie-Editor / EditThisCookie)
    if (trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List) {
          final pairs = <String>[];
          for (final item in decoded) {
            if (item is Map) {
              final name = (item['name'] ?? '').toString().trim();
              final value = (item['value'] ?? '').toString().trim();
              if (name.isNotEmpty && value.isNotEmpty) {
                pairs.add('$name=$value');
              }
            }
          }
          if (pairs.isNotEmpty) return pairs.join('; ');
        }
      } catch (_) {}
    }

    // 2. Chrome/Edge DevTools "Copy as cURL" (-H 'cookie: ...' or -b '...')
    if (trimmed.toLowerCase().startsWith('curl ') ||
        trimmed.toLowerCase().contains(' -h ') ||
        trimmed.toLowerCase().contains(' --header ')) {
      final headerCookieRegex = RegExp(
        r"""(?:--header|-H)\s+['"]cookie:\s*([^'"]+)['"]""",
        caseSensitive: false,
      );
      final hMatch = headerCookieRegex.firstMatch(trimmed);
      if (hMatch != null && (hMatch.group(1)?.trim().isNotEmpty ?? false)) {
        return hMatch.group(1)!.trim();
      }
      final bFlagRegex = RegExp(
        r"""(?:--cookie|-b)\s+['"]([^'"]+)['"]""",
        caseSensitive: false,
      );
      final bMatch = bFlagRegex.firstMatch(trimmed);
      if (bMatch != null && (bMatch.group(1)?.trim().isNotEmpty ?? false)) {
        return bMatch.group(1)!.trim();
      }
    }

    // 3. Netscape cookies.txt tab-separated lines
    final lines = trimmed.split(RegExp(r'\r?\n'));
    if (lines.length > 1 && lines.any((l) => l.contains('\t'))) {
      final pairs = <String>[];
      for (final line in lines) {
        final t = line.trim();
        if (t.isEmpty || t.startsWith('#')) continue;
        final cols = t.split('\t');
        if (cols.length >= 7) {
          final name = cols[5].trim();
          final value = cols[6].trim();
          if (name.isNotEmpty && value.isNotEmpty) {
            pairs.add('$name=$value');
          }
        }
      }
      if (pairs.isNotEmpty) return pairs.join('; ');
    }

    // 4. Plain Cookie header (strip optional "Cookie:" prefix / quotes)
    var out = trimmed.replaceAll(RegExp(r'[\r\n]+'), '; ');
    if (out.toLowerCase().startsWith('cookie:')) {
      out = out.substring(7).trim();
    }
    if ((out.startsWith('"') && out.endsWith('"')) ||
        (out.startsWith("'") && out.endsWith("'"))) {
      out = out.substring(1, out.length - 1).trim();
    }
    return out;
  }

  static Map<String, String> _parseCookiePairs(String? cookie) {
    final map = <String, String>{};
    if (cookie == null || cookie.trim().isEmpty) return map;
    for (final part in cookie.split(';')) {
      final trimmed = part.trim();
      final idx = trimmed.indexOf('=');
      if (idx <= 0) continue;
      final key = trimmed.substring(0, idx).trim();
      final val = trimmed.substring(idx + 1).trim();
      if (key.isNotEmpty && val.isNotEmpty) {
        map[key] = val;
      }
    }
    return map;
  }

  static String? extractSapisid(String? cookie) {
    final normalized = cookie == null ? null : normalizeCookieInput(cookie);
    final pairs = _parseCookiePairs(normalized);
    if (pairs.isEmpty) return null;
    return pairs['SAPISID'] ??
        pairs['__Secure-3PAPISID'] ??
        pairs['__Secure-1PAPISID'];
  }

  Map<String, String> _authHeaders() {
    final cookie = _authCookie;
    if (cookie == null) return const {};
    final pairs = _parseCookiePairs(cookie);
    final sapisid = pairs['SAPISID'] ??
        pairs['__Secure-3PAPISID'] ??
        pairs['__Secure-1PAPISID'];
    if (sapisid == null) return const {};

    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    String buildHash(String scheme, String secret) {
      final digest = sha1
          .convert(utf8.encode('$ts $secret https://music.youtube.com'))
          .toString();
      return '$scheme ${ts}_$digest';
    }

    final authParts = <String>[buildHash('SAPISIDHASH', sapisid)];
    final p1 = pairs['__Secure-1PAPISID'];
    if (p1 != null) {
      authParts.add(buildHash('SAPISID1PHASH', p1));
    }
    final p3 = pairs['__Secure-3PAPISID'];
    if (p3 != null) {
      authParts.add(buildHash('SAPISID3PHASH', p3));
    }

    return {
      'Cookie': cookie,
      'Authorization': authParts.join(' '),
      'X-Origin': 'https://music.youtube.com',
      'X-Goog-AuthUser': '0',
    };
  }

  Map<String, dynamic> _context(String countryCode) => {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.20241127.01.00',
          'hl': 'en',
          'gl': countryCode == 'ZZ' ? 'US' : countryCode,
        },
      };

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body, {
    String countryCode = 'IN',
  }) async {
    final uri = Uri.parse('$_baseUrl/$endpoint?prettyPrint=false');
    final payload = {
      'context': _context(countryCode),
      ...body,
    };

    final response = await _httpClient
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': _userAgent,
            'Origin': 'https://music.youtube.com',
            'Referer': 'https://music.youtube.com/',
            'X-YouTube-Client-Name': '67',
            'X-YouTube-Client-Version': '1.20241127.01.00',
            ..._authHeaders(),
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('YouTube Music API returned ${response.statusCode}');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  // ==================== AUTHENTICATED ACCOUNT & LIBRARY ====================

  Future<YtmAccountInfo?> fetchAccountInfo() async {
    if (!isSignedIn) return null;
    final json = await _post(
      'account/account_menu',
      {'deviceTheme': 'DEVICE_THEME_SELECTED'},
    );
    final actions = json['actions'] as List<dynamic>? ?? [];
    for (final act in actions) {
      if (act is! Map<String, dynamic>) continue;
      final header = act['openPopupAction']?['popup']?['multiPageMenuRenderer']
          ?['header']?['activeAccountHeaderRenderer'] as Map<String, dynamic>?;
      if (header == null) continue;
      final rawName = _runsText(header['accountName']);
      final email = _runsText(header['email']);
      final channelHandle = _runsText(header['channelHandle']);
      final handle = channelHandle.isNotEmpty ? channelHandle : email;
      final name = rawName.isNotEmpty ? rawName : email;
      final avatarUrl = _bestThumbnail(header['accountPhoto']);
      if (name.isNotEmpty) {
        return YtmAccountInfo(
          name: name,
          handle: handle,
          avatarUrl: avatarUrl,
        );
      }
    }
    return null;
  }

  Future<List<SongItem>> getYtmLikedSongs({
    String countryCode = 'IN',
  }) async {
    if (!isSignedIn) return const [];
    final detail = await getBrowseDetail(
      'FEmusic_liked_videos',
      countryCode: countryCode,
    );
    return detail.tracks;
  }

  Future<List<HomeCardItem>> getYtmLibraryPlaylists({
    String countryCode = 'IN',
  }) async {
    if (!isSignedIn) return const [];
    final json = await _post(
      'browse',
      {'browseId': 'FEmusic_liked_playlists'},
      countryCode: countryCode,
    );
    return _parseLibraryGridCards(json, defaultType: HomeCardType.playlist);
  }

  Future<List<HomeCardItem>> getYtmSubscribedArtists({
    String countryCode = 'IN',
  }) async {
    if (!isSignedIn) return const [];
    final json = await _post(
      'browse',
      {'browseId': 'FEmusic_library_corpus_artists'},
      countryCode: countryCode,
    );
    return _parseLibraryGridCards(json, defaultType: HomeCardType.artist);
  }

  Future<void> syncLikeToYtm(String videoId, bool liked) async {
    if (!isSignedIn) return;
    try {
      await _post(
        liked ? 'like/like' : 'like/removelike',
        {
          'target': {'videoId': videoId},
        },
      );
    } catch (_) {}
  }

  List<HomeCardItem> _parseLibraryGridCards(
    Map<String, dynamic> json, {
    required HomeCardType defaultType,
  }) {
    final cards = <HomeCardItem>[];
    final tabs = _list(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (tabs.isEmpty) return cards;
    final contents = _list(tabs.first, [
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);
    for (final sec in contents) {
      if (sec is! Map<String, dynamic>) continue;
      final gridItems = sec['gridRenderer']?['items'] as List<dynamic>? ?? [];
      for (final g in gridItems) {
        if (g is! Map<String, dynamic>) continue;
        final twoRow = g['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
        if (twoRow != null) {
          final parsed = _parseTwoRowCard(twoRow);
          if (parsed != null) cards.add(parsed);
        }
      }
      final shelfItems =
          sec['musicShelfRenderer']?['contents'] as List<dynamic>? ?? [];
      for (final item in shelfItems) {
        if (item is! Map<String, dynamic>) continue;
        final resp =
            item['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
        if (resp == null) continue;
        final flex = resp['flexColumns'] as List<dynamic>? ?? [];
        final browseId = resp['navigationEndpoint']?['browseEndpoint']
            ?['browseId'] as String?;
        final title = _flexText(flex, 0);
        if (title.isEmpty || browseId == null) continue;
        cards.add(
          HomeCardItem(
            type: browseId.startsWith('UC') ? HomeCardType.artist : defaultType,
            title: title,
            subtitle: _flexText(flex, 1),
            thumbnailUrl: _bestThumbnail(resp['thumbnail']),
            browseId: browseId,
          ),
        );
      }
    }
    return cards;
  }

  // ==================== HOME FEED ====================

  Future<HomeFeedData> getHomeFeed({
    required String countryCode,
    String? moodParams,
    String? moodLabel,
  }) async {
    final futures = await Future.wait([
      _post(
        'browse',
        {
          'browseId': 'FEmusic_home',
          'params': ?moodParams,
        },
        countryCode: countryCode,
      ),
      if (moodParams == null)
        getMoodsAndGenres(countryCode: countryCode).catchError((_) => <MoodGenreItem>[])
      else
        Future.value(<MoodGenreItem>[]),
      if (moodParams == null)
        getCharts(countryCode: countryCode).catchError((_) => null)
      else
        Future.value(null),
      getFeaturedPlaylists(
        countryCode: countryCode,
        moodLabel: moodLabel,
      ).catchError((_) => <HomeCardItem>[]),
    ]);

    final homeJson = futures[0] as Map<String, dynamic>;
    final moods = futures[1] as List<MoodGenreItem>;
    final chart = futures[2] as ChartData?;
    final featuredPlaylists = futures[3] as List<HomeCardItem>;

    final sections = _parseHomeSections(homeJson);

    return HomeFeedData(
      sections: sections,
      moodsAndGenres: moods,
      chart: chart,
      featuredPlaylists: featuredPlaylists,
    );
  }

  Future<List<HomeCardItem>> getFeaturedPlaylists({
    required String countryCode,
    String? moodLabel,
  }) async {
    final query = (moodLabel != null &&
            moodLabel.trim().isNotEmpty &&
            moodLabel.trim().toLowerCase() != 'all')
        ? '${moodLabel.trim()} music playlists'
        : 'Top music playlists';
    final res = await search(
      query,
      filter: SearchFilter.playlists,
      countryCode: countryCode,
    );
    final seen = <String>{};
    final out = <HomeCardItem>[];
    for (final item in res.playlists) {
      final key = item.browseId ?? item.title;
      if (key.isEmpty || !seen.add(key)) continue;
      out.add(item);
    }
    return out;
  }

  List<HomeSection> _parseHomeSections(Map<String, dynamic> json) {
    final sections = <HomeSection>[];
    final tabs = _list(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (tabs.isEmpty) return sections;

    final contents = _list(tabs.first, [
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);

    for (final item in contents) {
      if (item is! Map<String, dynamic>) continue;

      final shelf =
          (item['musicCarouselShelfRenderer'] ??
                  item['musicImmersiveCarouselShelfRenderer'])
              as Map<String, dynamic>?;
      if (shelf != null) {
        final header = (shelf['header']?['musicCarouselShelfBasicHeaderRenderer'] ??
                shelf['header']?['musicImmersiveCarouselShelfRenderer'])
            as Map<String, dynamic>?;
        final title = _runsText(header?['title']);
        final strapline = _runsText(header?['strapline']);
        final shelfContents = shelf['contents'] as List<dynamic>? ?? [];

        final songs = <SongItem>[];
        final cards = <HomeCardItem>[];

        for (final entry in shelfContents) {
          if (entry is! Map<String, dynamic>) continue;
          if (entry.containsKey('musicResponsiveListItemRenderer')) {
            final song = _parseResponsiveSong(
              entry['musicResponsiveListItemRenderer'] as Map<String, dynamic>,
            );
            if (song != null) songs.add(song);
          } else if (entry.containsKey('musicTwoRowItemRenderer')) {
            final card = _parseTwoRowCard(
              entry['musicTwoRowItemRenderer'] as Map<String, dynamic>,
            );
            if (card != null) cards.add(card);
          }
        }

        if (songs.isNotEmpty || cards.isNotEmpty) {
          final isQuick = songs.isNotEmpty &&
              (title.toLowerCase().contains('quick') ||
                  strapline.toLowerCase().contains('radio') ||
                  songs.length >= 4);
          sections.add(
            HomeSection(
              title: title.isEmpty ? 'Recommended' : title,
              subtitle: strapline.isEmpty ? null : strapline,
              isQuickPicks: isQuick && cards.isEmpty,
              songs: songs,
              cards: cards,
            ),
          );
        }
      }
    }
    return sections;
  }

  // ==================== MOODS & GENRES ====================

  Future<List<MoodGenreItem>> getMoodsAndGenres({
    required String countryCode,
  }) async {
    final json = await _post(
      'browse',
      {'browseId': 'FEmusic_moods_and_genres'},
      countryCode: countryCode,
    );

    final tabs = _list(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (tabs.isEmpty) return [];

    final contents = _list(tabs.first, [
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);

    final moods = <MoodGenreItem>[];
    for (final sec in contents) {
      if (sec is! Map<String, dynamic>) continue;
      final gridItems = sec['gridRenderer']?['items'] as List<dynamic>? ?? [];
      for (final g in gridItems) {
        if (g is! Map<String, dynamic>) continue;
        final btn = g['musicNavigationButtonRenderer'] as Map<String, dynamic>?;
        if (btn == null) continue;
        final title = _runsText(btn['buttonText']);
        final browseEndpoint =
            btn['clickCommand']?['browseEndpoint'] as Map<String, dynamic>?;
        final params = browseEndpoint?['params'] as String?;
        final stripeColorInt =
            btn['solid']?['leftStripeColor'] as int? ?? 0xFF8ECAE6;
        if (title.isNotEmpty && params != null) {
          moods.add(
            MoodGenreItem(
              title: title,
              params: params,
              accentColor: Color(stripeColorInt).withAlpha(255),
            ),
          );
        }
      }
    }
    return moods;
  }

  Future<List<HomeSection>> getMoodDetail({
    required String params,
    required String countryCode,
  }) async {
    final json = await _post(
      'browse',
      {
        'browseId': 'FEmusic_moods_and_genres_category',
        'params': params,
      },
      countryCode: countryCode,
    );
    return _parseHomeSections(json);
  }

  // ==================== CHARTS ====================

  Future<ChartData?> getCharts({required String countryCode}) async {
    final json = await _post(
      'browse',
      {
        'browseId': 'FEmusic_charts',
        'formData': {
          'selectedValues': [countryCode],
        },
      },
      countryCode: countryCode,
    );

    final tabs = _list(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (tabs.isEmpty) return null;

    final contents = _list(tabs.first, [
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);

    final topSongs = <SongItem>[];
    final topArtists = <ChartArtistItem>[];

    for (final sec in contents) {
      if (sec is! Map<String, dynamic>) continue;
      final shelf = sec['musicCarouselShelfRenderer'] as Map<String, dynamic>?;
      if (shelf == null) continue;

      final shelfContents = shelf['contents'] as List<dynamic>? ?? [];
      for (int i = 0; i < shelfContents.length; i++) {
        final entry = shelfContents[i];
        if (entry is! Map<String, dynamic>) continue;

        final responsive =
            entry['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
        if (responsive != null) {
          final navEndpoint =
              responsive['navigationEndpoint']?['browseEndpoint']
                  as Map<String, dynamic>?;
          final browseId = navEndpoint?['browseId'] as String?;

          if (browseId != null && browseId.startsWith('UC')) {
            final flex = responsive['flexColumns'] as List<dynamic>? ?? [];
            final name = _flexText(flex, 0);
            final subs = _flexText(flex, 1);
            topArtists.add(
              ChartArtistItem(
                rank: topArtists.length + 1,
                name: name,
                browseId: browseId,
                thumbnailUrl: _bestThumbnail(responsive['thumbnail']),
                subscribers: subs,
              ),
            );
          } else {
            final song = _parseResponsiveSong(responsive);
            if (song != null) topSongs.add(song);
          }
        }
      }
    }

    if (topSongs.isEmpty && topArtists.isEmpty) return null;
    return ChartData(
      countryCode: countryCode,
      topSongs: topSongs,
      topArtists: topArtists,
    );
  }

  // ==================== SEARCH ====================

  Future<List<String>> getSearchSuggestions(String query) async {
    if (query.trim().isEmpty) return [];
    final json = await _post(
      'music/get_search_suggestions',
      {'input': query},
    );

    final suggestions = <String>[];
    final contents = json['contents'] as List<dynamic>? ?? [];
    for (final section in contents) {
      if (section is! Map<String, dynamic>) continue;
      final sectionContents =
          section['searchSuggestionsSectionRenderer']?['contents']
              as List<dynamic>? ??
          [];
      for (final item in sectionContents) {
        if (item is! Map<String, dynamic>) continue;
        final text = _runsText(
          item['searchSuggestionRenderer']?['suggestion'],
        );
        if (text.isNotEmpty) suggestions.add(text);
      }
    }
    return suggestions;
  }

  Future<SearchResults> search(
    String query, {
    SearchFilter filter = SearchFilter.all,
    String countryCode = 'IN',
  }) async {
    final json = await _post(
      'search',
      {
        'query': query,
        if (filter.params != null) 'params': filter.params,
      },
      countryCode: countryCode,
    );

    final tabs = _list(json, [
      'contents',
      'tabbedSearchResultsRenderer',
      'tabs',
    ]);
    if (tabs.isEmpty) return const SearchResults();

    final contents = _list(tabs.first, [
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);

    final songs = <SongItem>[];
    final albums = <HomeCardItem>[];
    final playlists = <HomeCardItem>[];
    final artists = <HomeCardItem>[];

    for (final sec in contents) {
      if (sec is! Map<String, dynamic>) continue;

      // Top card shelf (when filter is All)
      final cardShelf = sec['musicCardShelfRenderer'] as Map<String, dynamic>?;
      if (cardShelf != null) {
        final onTap = cardShelf['onTap'] as Map<String, dynamic>?;
        final watchId = onTap?['watchEndpoint']?['videoId'] as String?;
        final browseId = onTap?['browseEndpoint']?['browseId'] as String?;
        final title = _runsText(cardShelf['title']);
        final subtitle = _runsText(cardShelf['subtitle']);
        final thumb = _bestThumbnail(cardShelf['thumbnail']);

        if (watchId != null && title.isNotEmpty) {
          songs.add(
            SongItem(
              videoId: watchId,
              title: title,
              artists: [ArtistRef(name: subtitle.split('•').last.trim())],
              thumbnailUrl: thumb,
            ),
          );
        } else if (browseId != null && browseId.startsWith('UC')) {
          artists.add(
            HomeCardItem(
              type: HomeCardType.artist,
              title: title,
              subtitle: subtitle,
              thumbnailUrl: thumb,
              browseId: browseId,
            ),
          );
        } else if (browseId != null && browseId.startsWith('MPREb')) {
          albums.add(
            HomeCardItem(
              type: HomeCardType.album,
              title: title,
              subtitle: subtitle,
              thumbnailUrl: thumb,
              browseId: browseId,
            ),
          );
        }
      }

      final shelf = sec['musicShelfRenderer'] as Map<String, dynamic>?;
      if (shelf == null) continue;

      final shelfTitle = _runsText(shelf['title']).toLowerCase();
      final items = shelf['contents'] as List<dynamic>? ?? [];

      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final renderer =
            item['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
        if (renderer == null) continue;

        final browseId =
            renderer['navigationEndpoint']?['browseEndpoint']?['browseId']
                as String?;
        final pageType =
            renderer['navigationEndpoint']?['browseEndpoint']
                ?['browseEndpointContextSupportedConfigs']
                ?['browseEndpointContextMusicConfig']?['pageType'] as String?;

        if (filter == SearchFilter.artists ||
            pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
            (browseId != null && browseId.startsWith('UC'))) {
          final flex = renderer['flexColumns'] as List<dynamic>? ?? [];
          artists.add(
            HomeCardItem(
              type: HomeCardType.artist,
              title: _flexText(flex, 0),
              subtitle: _flexText(flex, 1),
              thumbnailUrl: _bestThumbnail(renderer['thumbnail']),
              browseId: browseId,
            ),
          );
        } else if (filter == SearchFilter.albums ||
            pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
            (browseId != null && browseId.startsWith('MPREb'))) {
          final flex = renderer['flexColumns'] as List<dynamic>? ?? [];
          albums.add(
            HomeCardItem(
              type: HomeCardType.album,
              title: _flexText(flex, 0),
              subtitle: _flexText(flex, 1),
              thumbnailUrl: _bestThumbnail(renderer['thumbnail']),
              browseId: browseId,
            ),
          );
        } else if (filter == SearchFilter.playlists ||
            pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' ||
            shelfTitle.contains('playlist') ||
            (browseId != null &&
                (browseId.startsWith('VL') || browseId.startsWith('PL')))) {
          final flex = renderer['flexColumns'] as List<dynamic>? ?? [];
          playlists.add(
            HomeCardItem(
              type: HomeCardType.playlist,
              title: _flexText(flex, 0),
              subtitle: _flexText(flex, 1),
              thumbnailUrl: _bestThumbnail(renderer['thumbnail']),
              browseId: browseId,
            ),
          );
        } else {
          final song = _parseResponsiveSong(renderer);
          if (song != null) songs.add(song);
        }
      }
    }

    return SearchResults(
      songs: songs,
      albums: albums,
      playlists: playlists,
      artists: artists,
    );
  }

  // ==================== BROWSE ALBUM / PLAYLIST ====================

  Future<BrowseDetail> getBrowseDetail(
    String browseId, {
    String countryCode = 'IN',
  }) async {
    final normalizedId =
        (browseId.startsWith('PL') && !browseId.startsWith('VL'))
            ? 'VL$browseId'
            : browseId;

    final json = await _post(
      'browse',
      {'browseId': normalizedId},
      countryCode: countryCode,
    );

    String title = '';
    String subtitle = '';
    String description = '';
    String thumbnailUrl = '';
    final tracks = <SongItem>[];

    // Two-column layout (modern WEB_REMIX)
    final twoCol = json['contents']?['twoColumnBrowseResultsRenderer']
        as Map<String, dynamic>?;
    if (twoCol != null) {
      final headerTab = _list(twoCol, ['tabs']).firstOrNull;
      final headerSection = _list(headerTab, [
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]).firstOrNull;

      final respHeader =
          headerSection?['musicResponsiveHeaderRenderer']
              as Map<String, dynamic>?;
      if (respHeader != null) {
        title = _runsText(respHeader['title']);
        subtitle = [
          _runsText(respHeader['subtitle']),
          _runsText(respHeader['secondSubtitle']),
        ].where((s) => s.isNotEmpty).join(' • ');
        description = _runsText(
          respHeader['description']?['musicDescriptionShelfRenderer']
              ?['description'],
        );
        thumbnailUrl = _bestThumbnail(respHeader['thumbnail']);
      }

      final secondaryContents = _list(twoCol, [
        'secondaryContents',
        'sectionListRenderer',
        'contents',
      ]);
      for (final sec in secondaryContents) {
        if (sec is! Map<String, dynamic>) continue;
        final shelf = (sec['musicShelfRenderer'] ??
                sec['musicPlaylistShelfRenderer'])
            as Map<String, dynamic>?;
        if (shelf == null) continue;
        final items = shelf['contents'] as List<dynamic>? ?? [];
        for (final item in items) {
          if (item is! Map<String, dynamic>) continue;
          final renderer =
              item['musicResponsiveListItemRenderer'] as Map<String, dynamic>?;
          if (renderer != null) {
            final song = _parseResponsiveSong(
              renderer,
              fallbackThumbnail: thumbnailUrl,
              fallbackAlbum: AlbumRef(name: title, browseId: normalizedId),
            );
            if (song != null) tracks.add(song);
          }
        }
      }
    }

    // Single-column fallback
    if (tracks.isEmpty) {
      final header = (json['header']?['musicDetailHeaderRenderer'] ??
              json['header']?['musicResponsiveHeaderRenderer'])
          as Map<String, dynamic>?;
      if (header != null) {
        if (title.isEmpty) title = _runsText(header['title']);
        if (subtitle.isEmpty) subtitle = _runsText(header['subtitle']);
        if (thumbnailUrl.isEmpty) {
          thumbnailUrl = _bestThumbnail(header['thumbnail']);
        }
      }
      final tabs = _list(json, [
        'contents',
        'singleColumnBrowseResultsRenderer',
        'tabs',
      ]);
      if (tabs.isNotEmpty) {
        final contents = _list(tabs.first, [
          'tabRenderer',
          'content',
          'sectionListRenderer',
          'contents',
        ]);
        for (final sec in contents) {
          if (sec is! Map<String, dynamic>) continue;
          final shelf = (sec['musicShelfRenderer'] ??
                  sec['musicPlaylistShelfRenderer'])
              as Map<String, dynamic>?;
          if (shelf == null) continue;
          final items = shelf['contents'] as List<dynamic>? ?? [];
          for (final item in items) {
            if (item is! Map<String, dynamic>) continue;
            final renderer = item['musicResponsiveListItemRenderer']
                as Map<String, dynamic>?;
            if (renderer != null) {
              final song = _parseResponsiveSong(
                renderer,
                fallbackThumbnail: thumbnailUrl,
                fallbackAlbum: AlbumRef(name: title, browseId: normalizedId),
              );
              if (song != null) tracks.add(song);
            }
          }
        }
      }
    }

    return BrowseDetail(
      browseId: normalizedId,
      title: title.isEmpty ? 'Collection' : title,
      subtitle: subtitle,
      description: description,
      thumbnailUrl: thumbnailUrl,
      isAlbum: normalizedId.startsWith('MPREb'),
      tracks: tracks,
    );
  }

  // ==================== BROWSE ARTIST ====================

  Future<ArtistDetail> getArtistDetail(
    String browseId, {
    String countryCode = 'IN',
  }) async {
    final json = await _post(
      'browse',
      {'browseId': browseId},
      countryCode: countryCode,
    );

    final header = json['header']?['musicImmersiveHeaderRenderer']
            as Map<String, dynamic>? ??
        json['header']?['musicVisualHeaderRenderer'] as Map<String, dynamic>?;

    final name = _runsText(header?['title']);
    final description = _runsText(header?['description']);
    final subscribers = _runsText(
      header?['subscriptionButton']?['subscribeButtonRenderer']
          ?['subscriberCountText'],
    );
    final thumbnailUrl = _bestThumbnail(header?['thumbnail']);

    final topSongs = <SongItem>[];
    final albums = <HomeCardItem>[];
    final singles = <HomeCardItem>[];
    final relatedArtists = <HomeCardItem>[];

    final tabs = _list(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
    ]);
    if (tabs.isNotEmpty) {
      final contents = _list(tabs.first, [
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]);
      for (final sec in contents) {
        if (sec is! Map<String, dynamic>) continue;
        final shelf = sec['musicShelfRenderer'] as Map<String, dynamic>?;
        if (shelf != null) {
          final items = shelf['contents'] as List<dynamic>? ?? [];
          for (final item in items) {
            if (item is! Map<String, dynamic>) continue;
            final renderer = item['musicResponsiveListItemRenderer']
                as Map<String, dynamic>?;
            if (renderer != null) {
              final song = _parseResponsiveSong(renderer);
              if (song != null) topSongs.add(song);
            }
          }
        }

        final carousel =
            sec['musicCarouselShelfRenderer'] as Map<String, dynamic>?;
        if (carousel != null) {
          final headerText = _runsText(
            carousel['header']?['musicCarouselShelfBasicHeaderRenderer']
                ?['title'],
          ).toLowerCase();
          final items = carousel['contents'] as List<dynamic>? ?? [];
          for (final item in items) {
            if (item is! Map<String, dynamic>) continue;
            final twoRow =
                item['musicTwoRowItemRenderer'] as Map<String, dynamic>?;
            if (twoRow == null) continue;
            final card = _parseTwoRowCard(twoRow);
            if (card == null) continue;

            if (headerText.contains('single')) {
              singles.add(card);
            } else if (headerText.contains('album')) {
              albums.add(card);
            } else if (headerText.contains('fans') ||
                card.type == HomeCardType.artist) {
              relatedArtists.add(card);
            } else {
              albums.add(card);
            }
          }
        }
      }
    }

    return ArtistDetail(
      browseId: browseId,
      name: name.isEmpty ? 'Artist' : name,
      description: description,
      subscribers: subscribers,
      thumbnailUrl: thumbnailUrl,
      topSongs: topSongs,
      albums: albums,
      singles: singles,
      relatedArtists: relatedArtists,
    );
  }

  // ==================== RADIO / UP NEXT ====================

  Future<List<SongItem>> getRadioQueue(
    String videoId, {
    String countryCode = 'IN',
  }) async {
    final json = await _post(
      'next',
      {
        'videoId': videoId,
        'playlistId': 'RDAMVM$videoId',
        'isAudioOnly': true,
      },
      countryCode: countryCode,
    );

    final tracks = <SongItem>[];
    final contents = _list(json, [
      'contents',
      'singleColumnMusicWatchNextResultsRenderer',
      'tabbedRenderer',
      'watchNextTabbedResultsRenderer',
      'tabs',
    ]);
    if (contents.isEmpty) return tracks;

    final queueItems = _list(contents.first, [
      'tabRenderer',
      'content',
      'musicQueueRenderer',
      'content',
      'playlistPanelRenderer',
      'contents',
    ]);

    for (final entry in queueItems) {
      if (entry is! Map<String, dynamic>) continue;
      final item =
          entry['playlistPanelVideoRenderer'] as Map<String, dynamic>?;
      if (item == null) continue;
      final vid = item['videoId'] as String?;
      if (vid == null || vid == videoId) continue;

      final title = _runsText(item['title']);
      final longByline = item['longBylineText']?['runs'] as List<dynamic>? ?? [];
      final artists = <ArtistRef>[];
      for (final r in longByline) {
        if (r is! Map<String, dynamic>) continue;
        final text = r['text'] as String? ?? '';
        final bId =
            r['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
        if (bId != null && bId.startsWith('UC')) {
          artists.add(ArtistRef(name: text, browseId: bId));
        }
      }
      if (artists.isEmpty) {
        final shortArtist = _runsText(item['shortBylineText']);
        if (shortArtist.isNotEmpty) {
          artists.add(ArtistRef(name: shortArtist));
        }
      }

      final lengthText = _runsText(item['lengthText']);
      tracks.add(
        SongItem(
          videoId: vid,
          title: title,
          artists: artists,
          durationText: lengthText,
          durationSeconds: _parseDurationSeconds(lengthText),
          thumbnailUrl: _bestThumbnail(item['thumbnail']),
        ),
      );
    }

    return tracks;
  }

  // ==================== AUDIO STREAM RESOLUTION ====================

  void invalidateStreamCache(String videoId) {
    _streamCache.remove(videoId);
    _streamCache.removeWhere((k, _) => k.startsWith('${videoId}_'));
  }

  Future<void> warmUpVisitorData() async {
    await _ensureVisitorData();
  }

  Future<String?> _ensureVisitorData() async {
    if (_visitorData != null &&
        _visitorFetchedAt != null &&
        DateTime.now().difference(_visitorFetchedAt!).inHours < 1) {
      return _visitorData;
    }
    final inflight = _visitorDataFuture;
    if (inflight != null) return inflight;

    final future = () async {
      try {
        try {
          final resp = await _client
              .post(
                Uri.parse(
                    'https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false'),
                headers: const {
                  'Content-Type': 'application/json',
                  'User-Agent': _userAgent,
                },
                body: jsonEncode({
                  'context': {
                    'client': {
                      'clientName': 'WEB',
                      'clientVersion': '2.20250312.04.00',
                      'hl': 'en',
                      'gl': 'IN',
                    },
                  },
                }),
              )
              .timeout(const Duration(seconds: 4));
          if (resp.statusCode == 200) {
            final data = jsonDecode(resp.body) as Map<String, dynamic>;
            final visitor = data['responseContext']?['visitorData'] as String?;
            if (visitor != null && visitor.isNotEmpty) {
              _visitorData = visitor;
              _visitorFetchedAt = DateTime.now();
              return _visitorData;
            }
          }
        } catch (_) {}

        try {
          final resp = await _client
              .get(
                Uri.parse('https://www.youtube.com/sw.js_data'),
                headers: const {'User-Agent': _userAgent},
              )
              .timeout(const Duration(seconds: 4));
          if (resp.statusCode == 200) {
            final match =
                RegExp(r'"(Cg[A-Za-z0-9_%=-]{10,})"').firstMatch(resp.body);
            final visitor = match?.group(1);
            if (visitor != null && visitor.isNotEmpty) {
              _visitorData = visitor;
              _visitorFetchedAt = DateTime.now();
            }
          }
        } catch (_) {}
        return _visitorData;
      } finally {
        _visitorDataFuture = null;
      }
    }();

    _visitorDataFuture = future;
    return future;
  }

  Future<String> getAudioStreamUrl(String videoId) async {
    final info = await getAudioStreamInfo(videoId);
    return info.url;
  }

  Future<AudioStreamInfo> getAudioStreamInfo(
    String videoId, {
    AudioQualityTier quality = AudioQualityTier.lossless,
    AudioFormatPreference format = AudioFormatPreference.auto,
    bool forceRefresh = false,
    Set<String> excludeClients = const {},
  }) async {
    final cacheKey = '${videoId}_${quality.name}_${format.name}';
    if (!forceRefresh && excludeClients.isEmpty) {
      final cached = _streamCache[cacheKey];
      if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
        return cached.info.copyWith(fromCache: true);
      }
      final inflight = _inflightStreams[cacheKey];
      if (inflight != null) {
        return inflight;
      }
    }

    final future = _resolveAudioStreamInfo(
      videoId,
      cacheKey: cacheKey,
      quality: quality,
      format: format,
      excludeClients: excludeClients,
    );
    if (!forceRefresh && excludeClients.isEmpty) {
      _inflightStreams[cacheKey] = future;
      try {
        return await future;
      } finally {
        if (identical(_inflightStreams[cacheKey], future)) {
          _inflightStreams.remove(cacheKey);
        }
      }
    }
    return future;
  }

  Future<AudioStreamInfo> _resolveAudioStreamInfo(
    String videoId, {
    required String cacheKey,
    required AudioQualityTier quality,
    required AudioFormatPreference format,
    required Set<String> excludeClients,
  }) async {

    final visitorData = await _ensureVisitorData();

    final playerClients =
        <({
          String tag,
          Map<String, dynamic> client,
          String userAgent,
          String? clientNameHeader,
          bool sendAuth,
          bool includeVisitor,
        })>[
      (
        tag: 'VISIONOS',
        client: {
          'clientName': 'VISIONOS',
          'clientVersion': '1.02',
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice17,1',
          'osName': 'visionOS',
          'osVersion': '26.5.23O471',
          'hl': 'en',
          'gl': 'IN',
        },
        userAgent:
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
        clientNameHeader: '101',
        sendAuth: false,
        includeVisitor: true,
      ),
      if (isSignedIn)
        (
          tag: 'TVHTML5_AUTH',
          client: {
            'clientName': 'TVHTML5',
            'clientVersion': '7.20251105.10.00',
            'hl': 'en',
            'gl': 'IN',
          },
          userAgent: 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version,gzip(gfe)',
          clientNameHeader: null,
          sendAuth: true,
          includeVisitor: true,
        ),
      (
        tag: 'ANDROID_VR',
        client: {
          'clientName': 'ANDROID_VR',
          'clientVersion': '1.65.10',
          'deviceMake': 'Oculus',
          'deviceModel': 'Quest 3',
          'osName': 'Android',
          'osVersion': '14',
          'androidSdkVersion': 34,
          'hl': 'en',
          'gl': 'IN',
        },
        userAgent:
            'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 14; eureka-user Build/SQ3A.220605.009.A1) gzip',
        clientNameHeader: null,
        sendAuth: false,
        includeVisitor: true,
      ),
      (
        tag: 'ANDROID_SDKLESS',
        client: {
          'clientName': 'ANDROID',
          'clientVersion': '20.10.38',
          'osName': 'Android',
          'osVersion': '11',
          'hl': 'en',
          'gl': 'IN',
        },
        userAgent:
            'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
        clientNameHeader: null,
        sendAuth: false,
        includeVisitor: false,
      ),
      (
        tag: 'IOS',
        client: {
          'clientName': 'IOS',
          'clientVersion': '20.10.4',
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
          'hl': 'en',
          'gl': 'IN',
        },
        userAgent:
            'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
        clientNameHeader: null,
        sendAuth: false,
        includeVisitor: true,
      ),
    ];

    final preferHls = _isApplePlatform;
    final pendingHls = <({String tag, String userAgent, String hlsUrl})>[];

    for (final spec in playerClients) {
      if (excludeClients.contains(spec.tag)) continue;
      try {
        final info = await _resolveFromInnerTubePlayer(
          videoId,
          clientTag: spec.tag,
          clientObj: spec.client,
          userAgent: spec.userAgent,
          clientNameHeader: spec.clientNameHeader,
          visitorData: spec.includeVisitor ? visitorData : null,
          sendAuth: spec.sendAuth,
          quality: quality,
          format: format,
          preferHls: preferHls,
          disallowWebmOpus: preferHls,
          onHlsUrl: preferHls
              ? null
              : (hlsUrl) {
                  pendingHls.add((
                    tag: spec.tag,
                    userAgent: spec.userAgent,
                    hlsUrl: hlsUrl,
                  ));
                },
        );
        if (info != null) {
          _streamCache[cacheKey] = _CachedStream(
            info: info,
            expiresAt: DateTime.now().add(const Duration(minutes: 30)),
          );
          return info;
        }
      } catch (_) {}
    }

    // Fallback to youtube_explode_dart — query one client at a time so slow/403 clients don't stall working ones.
    final explodeClients =
        <({
          String tag,
          yt.YoutubeApiClient client,
          bool requireWatchPage,
          String userAgent,
          Duration timeout,
        })>[
      (
        tag: 'YT_EXPLODE_ANDROID',
        client: yt.YoutubeApiClient.androidSdkless,
        requireWatchPage: false,
        userAgent:
            'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
        timeout: const Duration(seconds: 8),
      ),
      (
        tag: 'YT_EXPLODE_TV',
        client: yt.YoutubeApiClient.tv,
        requireWatchPage: true,
        userAgent: 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version,gzip(gfe)',
        timeout: const Duration(seconds: 12),
      ),
      (
        tag: 'YT_EXPLODE_SAFARI',
        client: yt.YoutubeApiClient.safari,
        requireWatchPage: false,
        userAgent:
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.5 Safari/605.1.15,gzip(gfe)',
        timeout: const Duration(seconds: 8),
      ),
    ];

    final pendingExplodeHls = <AudioStreamInfo>[];
    for (final spec in explodeClients) {
      if (excludeClients.contains(spec.tag)) continue;
      try {
        final manifest = await _ytExplode.videos.streamsClient
            .getManifest(
              videoId,
              ytClients: [spec.client],
              requireWatchPage: spec.requireWatchPage,
            )
            .timeout(spec.timeout);

        if (preferHls && manifest.hls.isNotEmpty) {
          final info = AudioStreamInfo(
            url: manifest.hls.first.url.toString(),
            headers: {'User-Agent': spec.userAgent},
            mimeType: 'application/x-mpegURL',
            clientTag: spec.tag,
          );
          _streamCache[cacheKey] = _CachedStream(
            info: info,
            expiresAt: DateTime.now().add(const Duration(minutes: 30)),
          );
          return info;
        }

        final audioStreams = (preferHls
                ? manifest.audioOnly.where(
                    (s) => !_isOpusMimeOrCodec(
                      s.codec.mimeType,
                      s.codec.subtype,
                    ),
                  )
                : manifest.audioOnly)
            .toList();
        if (audioStreams.isNotEmpty) {
          audioStreams.sort((a, b) {
            final aBps = a.bitrate.bitsPerSecond;
            final bBps = b.bitrate.bitsPerSecond;
            final aIsAac = _isAacMimeOrCodec(a.codec.mimeType, a.codec.subtype);
            final bIsAac = _isAacMimeOrCodec(b.codec.mimeType, b.codec.subtype);
            final aIsOpus = _isOpusMimeOrCodec(a.codec.mimeType, a.codec.subtype);
            final bIsOpus = _isOpusMimeOrCodec(b.codec.mimeType, b.codec.subtype);
            final aIsFlac = _isFlacMimeOrCodec(a.codec.mimeType, a.codec.subtype);
            final bIsFlac = _isFlacMimeOrCodec(b.codec.mimeType, b.codec.subtype);
            final aIsAlac = _isAlacMimeOrCodec(a.codec.mimeType, a.codec.subtype);
            final bIsAlac = _isAlacMimeOrCodec(b.codec.mimeType, b.codec.subtype);
            final aIsWav = _isWavMimeOrCodec(a.codec.mimeType, a.codec.subtype);
            final bIsWav = _isWavMimeOrCodec(b.codec.mimeType, b.codec.subtype);
            if (format == AudioFormatPreference.aac && aIsAac != bIsAac) {
              return aIsAac ? -1 : 1;
            }
            if (format == AudioFormatPreference.opus && aIsOpus != bIsOpus) {
              return aIsOpus ? -1 : 1;
            }
            if (format == AudioFormatPreference.flac && aIsFlac != bIsFlac) {
              return aIsFlac ? -1 : 1;
            }
            if (format == AudioFormatPreference.alac && aIsAlac != bIsAlac) {
              return aIsAlac ? -1 : 1;
            }
            if (format == AudioFormatPreference.wav && aIsWav != bIsWav) {
              return aIsWav ? -1 : 1;
            }
            if (quality == AudioQualityTier.standard) {
              final aDist = (aBps - 128000).abs();
              final bDist = (bBps - 128000).abs();
              return aDist.compareTo(bDist);
            }
            final aPrefMp4 =
                a.container.name.toLowerCase() == 'mp4' && aBps >= 96000 ? 1 : 0;
            final bPrefMp4 =
                b.container.name.toLowerCase() == 'mp4' && bBps >= 96000 ? 1 : 0;
            if (aPrefMp4 != bPrefMp4) return bPrefMp4.compareTo(aPrefMp4);
            return bBps.compareTo(aBps);
          });
          for (final s in audioStreams.take(
            format == AudioFormatPreference.auto ? 2 : 3,
          )) {
            final url = s.url.toString();
            final status = await _probeStreamStatus(
              url,
              userAgent: spec.userAgent,
              contentLength: s.size.totalBytes,
            );
            if (status == 200 || status == 206) {
              final info = AudioStreamInfo(
                url: url,
                headers: {'User-Agent': spec.userAgent},
                mimeType: s.codec.mimeType,
                bitrateBps: s.bitrate.bitsPerSecond,
                sampleRateHz: 48000,
                channels: 2,
                codec: s.codec.subtype,
                clientTag: spec.tag,
              );
              _streamCache[cacheKey] = _CachedStream(
                info: info,
                expiresAt: DateTime.now().add(const Duration(minutes: 30)),
              );
              return info;
            }
            if (status == 403) break;
          }
        }
        if (manifest.hls.isNotEmpty) {
          pendingExplodeHls.add(
            AudioStreamInfo(
              url: manifest.hls.first.url.toString(),
              headers: {'User-Agent': spec.userAgent},
              mimeType: 'application/x-mpegURL',
              clientTag: spec.tag,
            ),
          );
        }
      } catch (_) {}
    }

    // Only fall back to HLS playlists if no client produced a working direct stream.
    for (final hlsEntry in pendingHls) {
      final info = await _resolveHlsStreamInfo(
        hlsUrl: hlsEntry.hlsUrl,
        clientTag: hlsEntry.tag,
        userAgent: hlsEntry.userAgent,
        quality: quality,
      );
      if (info != null) {
        _streamCache[cacheKey] = _CachedStream(
          info: info,
          expiresAt: DateTime.now().add(const Duration(minutes: 30)),
        );
        return info;
      }
    }
    if (pendingExplodeHls.isNotEmpty) {
      final info = pendingExplodeHls.first;
      _streamCache[cacheKey] = _CachedStream(
        info: info,
        expiresAt: DateTime.now().add(const Duration(minutes: 30)),
      );
      return info;
    }

    throw Exception('No playable audio stream found for $videoId');
  }

  Future<AudioStreamInfo?> _resolveFromInnerTubePlayer(
    String videoId, {
    required String clientTag,
    required Map<String, dynamic> clientObj,
    required String userAgent,
    String? clientNameHeader,
    String? visitorData,
    bool sendAuth = false,
    AudioQualityTier quality = AudioQualityTier.lossless,
    AudioFormatPreference format = AudioFormatPreference.auto,
    bool preferHls = false,
    bool disallowWebmOpus = false,
    void Function(String hlsUrl)? onHlsUrl,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': userAgent,
      'X-YouTube-Client-Name': ?clientNameHeader,
      'X-YouTube-Client-Version': clientObj['clientVersion'] as String,
      'X-Goog-Visitor-Id': ?visitorData,
      if (sendAuth) ..._authHeaders(),
    };
    final resp = await _client
        .post(
          Uri.parse('https://www.youtube.com/youtubei/v1/player?prettyPrint=false'),
          headers: headers,
          body: jsonEncode({
            'context': {
              'client': {
                ...clientObj,
                'visitorData': ?visitorData,
              },
            },
            'videoId': videoId,
            'contentCheckOk': true,
            'racyCheckOk': true,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode != 200) return null;
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final streamingData = json['streamingData'] as Map<String, dynamic>?;
    if (streamingData == null) return null;

    // Integrated loudness (dB above YouTube's -14 LUFS-ish reference).
    // Per-format values win when present; otherwise the player-level
    // audioConfig figure applies to the whole track.
    final playerLoudnessDb = LoudnessNormalization.parseLoudnessDb(
      (json['playerConfig'] as Map<String, dynamic>?)?['audioConfig']
          ?['loudnessDb'],
    );

    final hls = streamingData['hlsManifestUrl'] as String?;
    if (preferHls && hls != null && hls.isNotEmpty) {
      final hlsInfo = await _resolveHlsStreamInfo(
        hlsUrl: hls,
        clientTag: clientTag,
        userAgent: userAgent,
        quality: quality,
      );
      if (hlsInfo != null) {
        return hlsInfo.copyWith(loudnessDb: playerLoudnessDb);
      }
    }

    final rawAdaptive =
        (streamingData['adaptiveFormats'] as List<dynamic>?) ?? const [];
    final rawFormats =
        (streamingData['formats'] as List<dynamic>?) ?? const [];

    final audioCandidates = <Map<String, dynamic>>[];
    for (final entry in [...rawAdaptive, ...rawFormats]) {
      if (entry is! Map<String, dynamic>) continue;
      final mime = (entry['mimeType'] as String? ?? '').toLowerCase();
      final url = entry['url'] as String?;
      if (url != null && url.isNotEmpty && mime.startsWith('audio/')) {
        if (disallowWebmOpus && _isOpusMimeOrCodec(mime, null)) {
          continue;
        }
        audioCandidates.add(entry);
      }
    }

    audioCandidates.sort((a, b) {
      int score(Map<String, dynamic> f) {
        final mime = (f['mimeType'] as String? ?? '').toLowerCase();
        final qualityLabel = (f['audioQuality'] as String? ?? '').toUpperCase();
        final isDrc = f['isDrc'] == true;
        final isSurround =
            mime.contains('ac-3') || mime.contains('ec-3') || mime.contains('dtse');
        final isMp4 = mime.startsWith('audio/mp4');
        final isAac = _isAacMimeOrCodec(mime, null);
        final isOpus = _isOpusMimeOrCodec(mime, null);
        final isFlac = _isFlacMimeOrCodec(mime, null);
        final isAlac = _isAlacMimeOrCodec(mime, null);
        final isWav = _isWavMimeOrCodec(mime, null);
        final bitrate = (f['bitrate'] as num?)?.toInt() ?? 0;
        final sampleRate =
            int.tryParse((f['audioSampleRate'] ?? '').toString()) ?? 0;

        var s = 0;
        if (!isSurround) s += 10000000;
        if (!isDrc) s += 2000000;
        if (format == AudioFormatPreference.aac && isAac) s += 5000000;
        if (format == AudioFormatPreference.opus && isOpus) s += 5000000;
        if (format == AudioFormatPreference.flac && isFlac) s += 5000000;
        if (format == AudioFormatPreference.alac && isAlac) s += 5000000;
        if (format == AudioFormatPreference.wav && isWav) s += 5000000;
        if (quality == AudioQualityTier.standard) {
          if (format == AudioFormatPreference.auto &&
              isMp4 &&
              bitrate >= 96000 &&
              bitrate <= 160000) {
            s += 1500000;
          }
          s -= (bitrate - 128000).abs();
          return s;
        }
        if (qualityLabel == 'AUDIO_QUALITY_HIGH') s += 1500000;
        if (format == AudioFormatPreference.auto && isMp4 && bitrate >= 96000) {
          s += 1000000;
        }
        if (sampleRate >= 48000) s += 200000;
        s += bitrate;
        return s;
      }

      return score(b).compareTo(score(a));
    });

    for (final candidate in audioCandidates.take(
      format == AudioFormatPreference.auto ? 3 : 4,
    )) {
      final url = candidate['url'] as String;
      final contentLength =
          int.tryParse((candidate['contentLength'] ?? '').toString());
      final status = await _probeStreamStatus(
        url,
        userAgent: userAgent,
        contentLength: contentLength,
      );
      if (status == 200 || status == 206) {
        final rawMime = candidate['mimeType'] as String? ?? 'audio/mp4';
        final baseMime = rawMime.split(';').first.trim();
        final codecMatch = RegExp(r'codecs="([^"]+)"').firstMatch(rawMime);
        final bitrateBps = (candidate['bitrate'] as num?)?.toInt();
        final sampleRateHz =
            int.tryParse((candidate['audioSampleRate'] ?? '').toString());
        final channels = (candidate['audioChannels'] as num?)?.toInt() ?? 2;
        return AudioStreamInfo(
          url: url,
          headers: {'User-Agent': userAgent},
          mimeType: baseMime,
          bitrateBps: bitrateBps,
          sampleRateHz: sampleRateHz,
          channels: channels,
          codec: codecMatch?.group(1),
          clientTag: clientTag,
          loudnessDb:
              LoudnessNormalization.parseLoudnessDb(candidate['loudnessDb']) ??
                  playerLoudnessDb,
        );
      }
      if (status == 403) break;
    }

    if (!preferHls && hls != null && hls.isNotEmpty) {
      if (onHlsUrl != null) {
        onHlsUrl(hls);
        return null;
      }
      final hlsInfo = await _resolveHlsStreamInfo(
        hlsUrl: hls,
        clientTag: clientTag,
        userAgent: userAgent,
        quality: quality,
      );
      return hlsInfo?.copyWith(loudnessDb: playerLoudnessDb);
    }

    return null;
  }

  static bool _isAacMimeOrCodec(String? mimeType, String? codec) {
    final mime = (mimeType ?? '').toLowerCase();
    final rawCodec = (codec ?? '').toLowerCase();
    if (mime.contains('alac') || rawCodec.contains('alac')) return false;
    return mime.startsWith('audio/mp4') ||
        mime.contains('aac') ||
        mime.contains('mp4a') ||
        rawCodec.contains('mp4a') ||
        rawCodec.contains('aac');
  }

  static bool _isOpusMimeOrCodec(String? mimeType, String? codec) {
    final mime = (mimeType ?? '').toLowerCase();
    final rawCodec = (codec ?? '').toLowerCase();
    return mime.contains('opus') ||
        mime.startsWith('audio/webm') ||
        rawCodec.contains('opus');
  }

  static bool _isFlacMimeOrCodec(String? mimeType, String? codec) {
    final mime = (mimeType ?? '').toLowerCase();
    final rawCodec = (codec ?? '').toLowerCase();
    return mime.contains('flac') || rawCodec.contains('flac');
  }

  static bool _isAlacMimeOrCodec(String? mimeType, String? codec) {
    final mime = (mimeType ?? '').toLowerCase();
    final rawCodec = (codec ?? '').toLowerCase();
    return mime.contains('alac') || rawCodec.contains('alac');
  }

  static bool _isWavMimeOrCodec(String? mimeType, String? codec) {
    final mime = (mimeType ?? '').toLowerCase();
    final rawCodec = (codec ?? '').toLowerCase();
    return mime.contains('wav') ||
        mime.contains('pcm') ||
        rawCodec.contains('pcm');
  }

  Future<AudioStreamInfo?> _resolveHlsStreamInfo({
    required String hlsUrl,
    required String clientTag,
    required String userAgent,
    required AudioQualityTier quality,
  }) async {
    try {
      final hlsResp = await _client
          .get(Uri.parse(hlsUrl), headers: {'User-Agent': userAgent})
          .timeout(const Duration(seconds: 4));
      if (hlsResp.statusCode == 200 &&
          hlsResp.body.trimLeft().startsWith('#EXTM3U')) {
        final rawAudioHlsUrl = _extractBestAudioHlsUri(
          hlsResp.body,
          preferStandard: quality == AudioQualityTier.standard,
        );
        final audioHlsUrl = rawAudioHlsUrl != null
            ? Uri.parse(hlsUrl).resolve(rawAudioHlsUrl).toString()
            : null;
        if (audioHlsUrl != null) {
          final mediaResp = await _client
              .get(Uri.parse(audioHlsUrl), headers: {'User-Agent': userAgent})
              .timeout(const Duration(seconds: 4));
          if (mediaResp.statusCode == 200 &&
              mediaResp.body.trimLeft().startsWith('#EXTM3U')) {
            return AudioStreamInfo(
              url: audioHlsUrl,
              headers: {'User-Agent': userAgent},
              mimeType: 'application/x-mpegURL',
              clientTag: clientTag,
            );
          }
        }
        return AudioStreamInfo(
          url: hlsUrl,
          headers: {'User-Agent': userAgent},
          mimeType: 'application/x-mpegURL',
          clientTag: clientTag,
        );
      }
    } catch (_) {}
    return null;
  }

  static String? _extractBestAudioHlsUri(
    String masterPlaylist, {
    bool preferStandard = false,
  }) {
    final audioUris = <({int groupId, String uri})>[];
    for (final rawLine in masterPlaylist.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('#EXT-X-MEDIA:') || !line.contains('TYPE=AUDIO')) {
        continue;
      }
      final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
      if (uriMatch == null) continue;
      final groupMatch = RegExp(r'GROUP-ID="(\d+)"').firstMatch(line);
      final groupId = int.tryParse(groupMatch?.group(1) ?? '') ?? 0;
      audioUris.add((groupId: groupId, uri: uriMatch.group(1)!));
    }
    if (audioUris.isEmpty) return null;
    audioUris.sort((a, b) => a.groupId.compareTo(b.groupId));
    if (preferStandard) {
      final standard = audioUris.where((e) => e.groupId == 233).firstOrNull;
      if (standard != null) return standard.uri;
    }
    return audioUris.last.uri;
  }

  Future<int?> _probeStreamStatus(
    String url, {
    String? userAgent,
    int? contentLength,
  }) async {
    try {
      Future<int?> check(Map<String, String> extraHeaders) async {
        final req = http.Request('GET', Uri.parse(url));
        if (userAgent != null) {
          req.headers['User-Agent'] = userAgent;
        }
        req.headers.addAll(extraHeaders);
        final streamed =
            await _client.send(req).timeout(const Duration(seconds: 4));
        final code = streamed.statusCode;
        final sub = streamed.stream.listen((_) {});
        await sub.cancel();
        return code;
      }

      // Probe an unranged GET (matches ExoPlayer DefaultHttpDataSource &
      // DownloadService; clients blocked without PO tokens return 403 here) and,
      // for streams > 1 MiB, probe past the 1 MiB wall in parallel to save an RTT.
      if (contentLength != null && contentLength > 1100000) {
        final results = await Future.wait([
          check(const {}),
          check(const {'Range': 'bytes=1100000-1101023'}),
        ]);
        final fullCode = results[0];
        if (fullCode != 200 && fullCode != 206) {
          return fullCode;
        }
        final past1MCode = results[1];
        if (past1MCode != 200 && past1MCode != 206) {
          return past1MCode;
        }
        return fullCode;
      }

      return await check(const {});
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _client.close();
    _ytExplode.close();
  }

  // ==================== JSON PARSING HELPERS ====================

  SongItem? _parseResponsiveSong(
    Map<String, dynamic> renderer, {
    String fallbackThumbnail = '',
    AlbumRef? fallbackAlbum,
  }) {
    String? videoId =
        renderer['playlistItemData']?['videoId'] as String?;
    videoId ??= renderer['overlay']?['musicItemThumbnailOverlayRenderer']
            ?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']
        ?['watchEndpoint']?['videoId'] as String?;

    final flex = renderer['flexColumns'] as List<dynamic>? ?? [];
    if (flex.isEmpty) return null;

    if (videoId == null) {
      final col0Runs = flex[0]?['musicResponsiveListItemFlexColumnRenderer']
              ?['text']?['runs'] as List<dynamic>? ??
          [];
      if (col0Runs.isNotEmpty) {
        videoId = col0Runs.first['navigationEndpoint']?['watchEndpoint']
            ?['videoId'] as String?;
      }
    }
    if (videoId == null || videoId.isEmpty) return null;

    final title = _flexText(flex, 0);
    if (title.isEmpty) return null;

    final artists = <ArtistRef>[];
    AlbumRef? album = fallbackAlbum;
    String? durationText;
    String? views;

    final col1Runs = flex.length > 1
        ? (flex[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']
                ?['runs'] as List<dynamic>? ??
            [])
        : <dynamic>[];

    for (final run in col1Runs) {
      if (run is! Map<String, dynamic>) continue;
      final text = (run['text'] as String? ?? '').trim();
      if (text.isEmpty || text == '•' || text == ',' || text == '&') continue;
      final bEndpoint =
          run['navigationEndpoint']?['browseEndpoint'] as Map<String, dynamic>?;
      final bId = bEndpoint?['browseId'] as String?;
      final pageType = bEndpoint?['browseEndpointContextSupportedConfigs']
          ?['browseEndpointContextMusicConfig']?['pageType'] as String?;

      if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
          (bId != null && bId.startsWith('MPREb'))) {
        album = AlbumRef(name: text, browseId: bId);
      } else if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
          (bId != null && bId.startsWith('UC'))) {
        artists.add(ArtistRef(name: text, browseId: bId));
      } else if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(text)) {
        durationText = text;
      } else if (text.toLowerCase().contains('play') ||
          text.toLowerCase().contains('view')) {
        views = text;
      } else if (artists.isEmpty &&
          text != 'Song' &&
          text != 'Video' &&
          text != 'Single' &&
          text != 'EP') {
        artists.add(ArtistRef(name: text));
      }
    }

    if (flex.length > 2) {
      final col2Text = _flexText(flex, 2);
      if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(col2Text)) {
        durationText = col2Text;
      } else if (col2Text.isNotEmpty && album == null) {
        final col2Runs = flex[2]?['musicResponsiveListItemFlexColumnRenderer']
                ?['text']?['runs'] as List<dynamic>? ??
            [];
        final bId = col2Runs.firstOrNull?['navigationEndpoint']
            ?['browseEndpoint']?['browseId'] as String?;
        album = AlbumRef(name: col2Text, browseId: bId);
      }
    }

    final fixedCols = renderer['fixedColumns'] as List<dynamic>? ?? [];
    if (fixedCols.isNotEmpty) {
      final fixedText = _runsText(
        fixedCols.first['musicResponsiveListItemFixedColumnRenderer']?['text'],
      );
      if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(fixedText)) {
        durationText = fixedText;
      }
    }

    final badges = renderer['badges'] as List<dynamic>? ?? [];
    final isExplicit = badges.any(
      (b) =>
          b?['musicInlineBadgeRenderer']?['icon']?['iconType'] ==
          'MUSIC_EXPLICIT_BADGE',
    );

    final thumb = _bestThumbnail(renderer['thumbnail']);
    return SongItem(
      videoId: videoId,
      title: title,
      artists: artists,
      album: album,
      durationText: durationText,
      durationSeconds: _parseDurationSeconds(durationText),
      thumbnailUrl: thumb.isNotEmpty ? thumb : fallbackThumbnail,
      isExplicit: isExplicit,
      views: views,
    );
  }

  HomeCardItem? _parseTwoRowCard(Map<String, dynamic> renderer) {
    final title = _runsText(renderer['title']);
    if (title.isEmpty) return null;

    final subtitle = _runsText(renderer['subtitle']);
    final thumb = _bestThumbnail(renderer['thumbnailRenderer']);
    final nav = renderer['navigationEndpoint'] as Map<String, dynamic>?;

    final watchId = nav?['watchEndpoint']?['videoId'] as String?;
    final playlistId = nav?['watchEndpoint']?['playlistId'] as String?;
    final browseEndpoint = nav?['browseEndpoint'] as Map<String, dynamic>?;
    final browseId = browseEndpoint?['browseId'] as String?;
    final pageType = browseEndpoint?['browseEndpointContextSupportedConfigs']
        ?['browseEndpointContextMusicConfig']?['pageType'] as String?;

    if (watchId != null) {
      final song = SongItem(
        videoId: watchId,
        title: title,
        artists: [ArtistRef(name: subtitle)],
        thumbnailUrl: thumb,
      );
      return HomeCardItem(
        type: HomeCardType.song,
        title: title,
        subtitle: subtitle,
        thumbnailUrl: thumb,
        videoId: watchId,
        playlistId: playlistId,
        song: song,
      );
    }

    HomeCardType type = HomeCardType.playlist;
    if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
        (browseId != null && browseId.startsWith('UC'))) {
      type = HomeCardType.artist;
    } else if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
        (browseId != null && browseId.startsWith('MPREb'))) {
      type = HomeCardType.album;
    }

    return HomeCardItem(
      type: type,
      title: title,
      subtitle: subtitle,
      thumbnailUrl: thumb,
      browseId: browseId,
      playlistId: playlistId,
    );
  }

  List<dynamic> _list(dynamic root, List<String> path) {
    dynamic curr = root;
    for (final key in path) {
      if (curr is Map<String, dynamic> && curr.containsKey(key)) {
        curr = curr[key];
      } else {
        return const [];
      }
    }
    return curr is List<dynamic> ? curr : const [];
  }

  String _runsText(dynamic obj) {
    if (obj is! Map<String, dynamic>) return '';
    final runs = obj['runs'] as List<dynamic>?;
    if (runs == null) return obj['simpleText'] as String? ?? '';
    return runs.map((r) => (r as Map<String, dynamic>)['text'] ?? '').join();
  }

  String _flexText(List<dynamic> flexCols, int index) {
    if (index >= flexCols.length) return '';
    final col = flexCols[index] as Map<String, dynamic>?;
    return _runsText(col?['musicResponsiveListItemFlexColumnRenderer']?['text']);
  }

  String _bestThumbnail(dynamic thumbObj) {
    if (thumbObj is! Map<String, dynamic>) return '';
    final list = (thumbObj['musicThumbnailRenderer']?['thumbnail']
            ?['thumbnails'] ??
        thumbObj['thumbnails']) as List<dynamic>?;
    if (list == null || list.isEmpty) return '';
    final last = list.last as Map<String, dynamic>;
    return last['url'] as String? ?? '';
  }

  int? _parseDurationSeconds(String? text) {
    if (text == null || text.isEmpty) return null;
    final parts = text.split(':').map((e) => int.tryParse(e)).toList();
    if (parts.any((e) => e == null)) return null;
    if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
    if (parts.length == 3) {
      return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    }
    return null;
  }
}

class AudioStreamInfo {
  final String url;
  final Map<String, String> headers;
  final String? mimeType;
  final int? bitrateBps;
  final int? sampleRateHz;
  final int? bitDepth;
  final int? channels;
  final String? codec;
  final String? clientTag;
  final bool fromCache;

  /// Integrated loudness in dB above YouTube's normalization reference
  /// (about -14 LUFS), when the source reported it. Positive = louder
  /// than reference. Null when unknown — never guessed.
  final double? loudnessDb;

  const AudioStreamInfo({
    required this.url,
    required this.headers,
    this.mimeType,
    this.bitrateBps,
    this.sampleRateHz,
    this.bitDepth,
    this.channels,
    this.codec,
    this.clientTag,
    this.fromCache = false,
    this.loudnessDb,
  });

  AudioStreamInfo copyWith({bool? fromCache, double? loudnessDb}) {
    return AudioStreamInfo(
      url: url,
      headers: headers,
      mimeType: mimeType,
      bitrateBps: bitrateBps,
      sampleRateHz: sampleRateHz,
      bitDepth: bitDepth,
      channels: channels,
      codec: codec,
      clientTag: clientTag,
      fromCache: fromCache ?? this.fromCache,
      loudnessDb: loudnessDb ?? this.loudnessDb,
    );
  }
}

class _CachedStream {
  final AudioStreamInfo info;
  final DateTime expiresAt;
  const _CachedStream({required this.info, required this.expiresAt});
}
