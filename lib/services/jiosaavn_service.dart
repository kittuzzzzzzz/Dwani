import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class JioSaavnAuthExpiredException implements Exception {
  final String message;
  const JioSaavnAuthExpiredException([
    this.message = 'JioSaavn sign-in required or session expired.',
  ]);

  @override
  String toString() => message;
}

class JioSaavnUserProfile {
  final String uid;
  final String displayName;
  final String username;
  final String email;
  final String avatarUrl;
  final bool isPro;

  const JioSaavnUserProfile({
    this.uid = '',
    required this.displayName,
    this.username = '',
    this.email = '',
    this.avatarUrl = '',
    this.isPro = false,
  });

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'displayName': displayName,
        'username': username,
        'email': email,
        'avatarUrl': avatarUrl,
        'isPro': isPro,
      };

  factory JioSaavnUserProfile.fromJson(Map<String, dynamic> json) =>
      JioSaavnUserProfile(
        uid: json['uid'] as String? ?? '',
        displayName: json['displayName'] as String? ?? 'JioSaavn User',
        username: json['username'] as String? ?? '',
        email: json['email'] as String? ?? '',
        avatarUrl: json['avatarUrl'] as String? ?? '',
        isPro: json['isPro'] as bool? ?? false,
      );
}

class JioSaavnPlaylistItem {
  final String id;
  final String name;
  final String subtitle;
  final String imageUrl;
  final int trackCount;
  final String ownerName;
  final List<String> songIds;
  final String permaUrl;

  const JioSaavnPlaylistItem({
    required this.id,
    required this.name,
    this.subtitle = '',
    this.imageUrl = '',
    this.trackCount = 0,
    this.ownerName = '',
    this.songIds = const [],
    this.permaUrl = '',
  });
}

class JioSaavnTrackItem {
  final String id;
  final String title;
  final String artists;
  final String album;
  final String imageUrl;
  final int? durationSeconds;
  final String permaUrl;

  const JioSaavnTrackItem({
    required this.id,
    required this.title,
    required this.artists,
    this.album = '',
    this.imageUrl = '',
    this.durationSeconds,
    this.permaUrl = '',
  });

  String get searchQuery =>
      artists.isNotEmpty ? '$title $artists' : title;

  String get formattedDuration {
    final secs = durationSeconds;
    if (secs == null || secs <= 0) return '';
    final mins = secs ~/ 60;
    final rem = secs % 60;
    return '$mins:${rem.toString().padLeft(2, '0')}';
  }
}

class JioSaavnLibraryIndex {
  final List<String> songIds;
  final List<String> playlistIds;

  const JioSaavnLibraryIndex({
    this.songIds = const [],
    this.playlistIds = const [],
  });
}

class JioSaavnService {
  JioSaavnService._();
  static final JioSaavnService instance = JioSaavnService._();

  static const String webOrigin = 'https://www.jiosaavn.com';
  static const String loginUrl = 'https://www.jiosaavn.com/login';
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  final http.Client _client = http.Client();
  @visibleForTesting
  http.Client? debugClient;

  http.Client get _http => debugClient ?? _client;

  static String decodeHtmlEntities(String input) {
    if (input.isEmpty || !input.contains('&')) return input;
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
  }

  static String upgradeImageUrl(String? rawUrl) {
    final trimmed = (rawUrl ?? '').trim();
    if (trimmed.isEmpty) return '';
    return trimmed
        .replaceAll('-50x50.jpg', '-500x500.jpg')
        .replaceAll('-150x150.jpg', '-500x500.jpg')
        .replaceAll('_50x50.jpg', '_500x500.jpg')
        .replaceAll('_150x150.jpg', '_500x500.jpg');
  }

  static String normalizeCookieInput(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    // 1. JSON cookie export (array of {name, value} or map)
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List) {
          final pairs = <String>[];
          for (final item in decoded) {
            if (item is Map) {
              final name = item['name']?.toString().trim() ?? '';
              final value = item['value']?.toString().trim() ?? '';
              if (name.isNotEmpty && value.isNotEmpty) {
                pairs.add('$name=$value');
              }
            }
          }
          if (pairs.isNotEmpty) return pairs.join('; ');
        } else if (decoded is Map) {
          final pairs = <String>[];
          decoded.forEach((k, v) {
            final key = k.toString().trim();
            final val = v?.toString().trim() ?? '';
            if (key.isNotEmpty && val.isNotEmpty) {
              pairs.add('$key=$val');
            }
          });
          if (pairs.isNotEmpty) return pairs.join('; ');
        }
      } catch (_) {}
    }

    // 2. cURL command ("Copy as cURL")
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

    // 4. Plain Cookie header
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

  static Map<String, String> parseCookiePairs(String? cookie) {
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

  static bool hasSessionCookie(String? rawCookie) {
    final normalized = normalizeCookieInput(rawCookie ?? '');
    final pairs = parseCookiePairs(normalized);
    if (pairs.isEmpty) return false;
    return pairs.containsKey('L') ||
        pairs.containsKey('I') ||
        pairs.containsKey('user_id') ||
        pairs.containsKey('uid') ||
        pairs.containsKey('AT') ||
        pairs.containsKey('PHPSESSID');
  }

  static int? _parseInt(dynamic val) {
    if (val is int) return val;
    if (val is num) return val.toInt();
    if (val is String) return int.tryParse(val.trim());
    return null;
  }

  Future<dynamic> _apiGet(
    String call, {
    Map<String, String>? params,
    String? cookie,
  }) async {
    final queryParams = <String, String>{
      '__call': call,
      'api_version': '4',
      '_format': 'json',
      '_marker': '0',
      'ctx': 'web6dot0',
      ...?params,
    };
    final uri = Uri.https('www.jiosaavn.com', '/api.php', queryParams);
    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': _userAgent,
      'Referer': '$webOrigin/',
      'Origin': webOrigin,
    };
    final cleanCookie = normalizeCookieInput(cookie ?? '');
    if (cleanCookie.isNotEmpty) {
      headers['Cookie'] = cleanCookie;
    }

    final resp = await _http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 15));

    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw const JioSaavnAuthExpiredException();
    }
    if (resp.statusCode != 200) {
      throw Exception('JioSaavn request failed (HTTP ${resp.statusCode})');
    }

    final trimmedBody = resp.body.trim();
    if (trimmedBody.isEmpty) {
      throw Exception('Empty response from JioSaavn');
    }
    final decoded = jsonDecode(trimmedBody);
    if (decoded is Map<String, dynamic>) {
      final err = decoded['error'];
      if (err is Map<String, dynamic>) {
        final code = (err['code'] ?? '').toString().toUpperCase();
        final msg = (err['msg'] ?? err['message'] ?? '').toString();
        if (code == 'LOGIN_REQUIRED' ||
            msg.toLowerCase().contains('login required')) {
          throw JioSaavnAuthExpiredException(
            msg.isNotEmpty ? msg : 'Login required to access JioSaavn.',
          );
        }
        throw Exception(msg.isNotEmpty ? msg : 'JioSaavn error ($code)');
      }
      if (decoded['status'] == 'failure') {
        final msg = (decoded['message'] ?? decoded['msg'] ?? '').toString();
        if (msg.toLowerCase().contains('login')) {
          throw JioSaavnAuthExpiredException(msg);
        }
      }
    }
    return decoded;
  }

  // ==================== ACCOUNT & SESSION ====================

  Future<JioSaavnUserProfile> fetchCurrentUser(String cookie) async {
    final pairs = parseCookiePairs(normalizeCookieInput(cookie));
    final cookieUid = pairs['user_id'] ?? pairs['uid'] ?? '';

    try {
      final decoded = await _apiGet(
        'user.getDetails',
        params: {
          if (cookieUid.isNotEmpty) 'uid': cookieUid,
        },
        cookie: cookie,
      );
      if (decoded is Map<String, dynamic>) {
        final payload = decoded['data'] is Map<String, dynamic>
            ? decoded['data'] as Map<String, dynamic>
            : decoded;
        final first = (payload['firstname'] ?? payload['first_name'] ?? '')
            .toString()
            .trim();
        final last = (payload['lastname'] ?? payload['last_name'] ?? '')
            .toString()
            .trim();
        final fullName = [first, last].where((s) => s.isNotEmpty).join(' ');
        final username = (payload['username'] ?? '').toString().trim();
        final rawName =
            (payload['name'] ?? payload['displayName'] ?? '').toString().trim();
        final displayName = fullName.isNotEmpty
            ? fullName
            : (rawName.isNotEmpty
                ? rawName
                : (username.isNotEmpty ? username : 'JioSaavn Listener'));
        final uid = (payload['uid'] ?? cookieUid).toString().trim();
        final email = (payload['email'] ?? '').toString().trim();
        final avatar = upgradeImageUrl(
          (payload['image'] ?? payload['profile_pic'] ?? '').toString(),
        );
        final proVal = payload['is_pro'] ?? payload['pro_status'];
        final isPro = proVal == true ||
            proVal == 'true' ||
            proVal == '1' ||
            proVal == 1 ||
            proVal?.toString().toLowerCase() == 'active';
        return JioSaavnUserProfile(
          uid: uid,
          displayName: decodeHtmlEntities(displayName),
          username: username,
          email: email,
          avatarUrl: avatar,
          isPro: isPro,
        );
      }
    } on JioSaavnAuthExpiredException {
      rethrow;
    } catch (_) {
      // Fallback: confirm session via library.getAll below if user.getDetails schema varies
    }

    await fetchLibraryIndex(cookie);
    return JioSaavnUserProfile(
      uid: cookieUid,
      displayName: 'JioSaavn Listener',
    );
  }

  // ==================== LIBRARY (PLAYLISTS & LIKED SONGS) ====================

  Future<JioSaavnLibraryIndex> fetchLibraryIndex(String cookie) async {
    final decoded = await _apiGet('library.getAll', cookie: cookie);
    if (decoded is! Map<String, dynamic>) {
      throw const JioSaavnAuthExpiredException();
    }

    final songIds = <String>[];
    final seenSongs = <String>{};
    final rawSongs = decoded['song'];
    if (rawSongs is List) {
      for (final item in rawSongs) {
        final id = item is Map
            ? (item['id'] ?? '').toString().trim()
            : item?.toString().trim() ?? '';
        if (id.isNotEmpty && seenSongs.add(id)) {
          songIds.add(id);
        }
      }
    }

    final playlistIds = <String>[];
    final seenPlaylists = <String>{};
    final rawPlaylists = decoded['playlist'];
    if (rawPlaylists is List) {
      for (final item in rawPlaylists) {
        final id = item is Map
            ? (item['id'] ?? item['listid'] ?? '').toString().trim()
            : item?.toString().trim() ?? '';
        if (id.isNotEmpty && seenPlaylists.add(id)) {
          playlistIds.add(id);
        }
      }
    }

    // Also include user-created playlists from playlist.list if available.
    try {
      final listResp = await _apiGet(
        'playlist.list',
        params: const {
          'all_playlists': 'true',
          'contents': '1',
          'onlypids': 'true',
        },
        cookie: cookie,
      );
      if (listResp is List) {
        for (final item in listResp) {
          final id = item is Map
              ? (item['id'] ?? item['listid'] ?? '').toString().trim()
              : item?.toString().trim() ?? '';
          if (id.isNotEmpty && seenPlaylists.add(id)) {
            playlistIds.add(id);
          }
        }
      } else if (listResp is Map<String, dynamic>) {
        final inner = listResp['list'] ?? listResp['playlists'];
        if (inner is List) {
          for (final item in inner) {
            final id = item is Map
                ? (item['id'] ?? item['listid'] ?? '').toString().trim()
                : item?.toString().trim() ?? '';
            if (id.isNotEmpty && seenPlaylists.add(id)) {
              playlistIds.add(id);
            }
          }
        }
      }
    } catch (_) {}

    return JioSaavnLibraryIndex(
      songIds: songIds,
      playlistIds: playlistIds,
    );
  }

  Future<List<JioSaavnPlaylistItem>> fetchUserPlaylists(
    String cookie, {
    JioSaavnLibraryIndex? index,
  }) async {
    final idx = index ?? await fetchLibraryIndex(cookie);
    if (idx.playlistIds.isEmpty) return const [];

    final byId = <String, JioSaavnPlaylistItem>{};
    for (var offset = 0; offset < idx.playlistIds.length; offset += 50) {
      final batch = idx.playlistIds.skip(offset).take(50).toList();
      final decoded = await _apiGet(
        'library.getDetails',
        params: {
          'entity_ids': batch.join(','),
          'entity_type': 'playlist',
          'n': '50',
        },
        cookie: cookie,
      );
      for (final raw in _extractEntityMaps(decoded, listKey: 'playlists')) {
        final item = parsePlaylistJson(raw);
        if (item != null) {
          byId[item.id] = item;
        }
      }
    }

    // Backfill any missing playlist via playlist.getDetails.
    for (final pid in idx.playlistIds) {
      if (byId.containsKey(pid)) continue;
      try {
        final detail = await _apiGet(
          'playlist.getDetails',
          params: {'listid': pid},
          cookie: cookie,
        );
        if (detail is Map<String, dynamic>) {
          final item = parsePlaylistJson(detail);
          if (item != null) {
            byId[item.id] = item;
          }
        }
      } catch (_) {}
    }

    final ordered = <JioSaavnPlaylistItem>[];
    for (final pid in idx.playlistIds) {
      final item = byId[pid];
      if (item != null) ordered.add(item);
    }
    return ordered;
  }

  Future<List<JioSaavnTrackItem>> fetchLikedSongs(
    String cookie, {
    JioSaavnLibraryIndex? index,
  }) async {
    final idx = index ?? await fetchLibraryIndex(cookie);
    if (idx.songIds.isEmpty) return const [];
    return _fetchSongsByIds(idx.songIds, cookie: cookie);
  }

  Future<List<JioSaavnTrackItem>> fetchPlaylistTracks(
    String playlistId, {
    List<String> fallbackSongIds = const [],
    String? cookie,
  }) async {
    final cleanId = playlistId.trim();
    if (cleanId.isEmpty) return const [];

    final decoded = await _apiGet(
      'playlist.getDetails',
      params: {'listid': cleanId},
      cookie: cookie,
    );

    if (decoded is Map<String, dynamic>) {
      final rawList = decoded['list'];
      if (rawList is List && rawList.isNotEmpty) {
        final parsed = rawList
            .whereType<Map<String, dynamic>>()
            .map(parseTrackJson)
            .whereType<JioSaavnTrackItem>()
            .toList();
        if (parsed.isNotEmpty) return parsed;
      }

      final moreInfo = decoded['more_info'] as Map<String, dynamic>?;
      final contentsRaw =
          (moreInfo?['contents'] ?? decoded['contents'] ?? '').toString().trim();
      if (contentsRaw.isNotEmpty) {
        final ids = contentsRaw
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (ids.isNotEmpty) {
          return _fetchSongsByIds(ids, cookie: cookie);
        }
      }
    }

    if (fallbackSongIds.isNotEmpty) {
      return _fetchSongsByIds(fallbackSongIds, cookie: cookie);
    }
    return const [];
  }

  /// Playlist metadata + tracks by id/token (for pasted public links).
  Future<({JioSaavnPlaylistItem? playlist, List<JioSaavnTrackItem> tracks})>
      fetchPlaylistDetail(
    String playlistId, {
    String? cookie,
  }) async {
    final cleanId = playlistId.trim();
    if (cleanId.isEmpty) {
      return (playlist: null, tracks: const <JioSaavnTrackItem>[]);
    }
    final decoded = await _apiGet(
      'playlist.getDetails',
      params: {'listid': cleanId},
      cookie: cookie,
    );
    JioSaavnPlaylistItem? playlist;
    if (decoded is Map<String, dynamic>) {
      playlist = parsePlaylistJson(decoded);
    }
    final tracks = await fetchPlaylistTracks(cleanId, cookie: cookie);
    return (playlist: playlist, tracks: tracks);
  }

  Future<List<JioSaavnTrackItem>> _fetchSongsByIds(
    List<String> ids, {
    String? cookie,
  }) async {
    if (ids.isEmpty) return const [];
    final byId = <String, JioSaavnTrackItem>{};

    for (var offset = 0; offset < ids.length; offset += 50) {
      final batch = ids.skip(offset).take(50).toList();
      final decoded = await _apiGet(
        'library.getDetails',
        params: {
          'entity_ids': batch.join(','),
          'entity_type': 'song',
          'n': '50',
        },
        cookie: cookie,
      );
      for (final raw in _extractEntityMaps(decoded, listKey: 'songs')) {
        final track = parseTrackJson(raw);
        if (track != null) {
          byId[track.id] = track;
        }
      }
    }

    final ordered = <JioSaavnTrackItem>[];
    for (final id in ids) {
      final track = byId[id];
      if (track != null) ordered.add(track);
    }
    // In case API returned tracks whose IDs differ or weren't matched sequentially
    if (ordered.isEmpty && byId.isNotEmpty) {
      return byId.values.toList();
    }
    return ordered;
  }

  static List<Map<String, dynamic>> _extractEntityMaps(
    dynamic decoded, {
    required String listKey,
  }) {
    if (decoded is List) {
      return decoded.whereType<Map<String, dynamic>>().toList();
    }
    if (decoded is Map<String, dynamic>) {
      final nestedList = decoded[listKey];
      if (nestedList is List) {
        return nestedList.whereType<Map<String, dynamic>>().toList();
      }
      final out = <Map<String, dynamic>>[];
      decoded.forEach((key, value) {
        if (key == 'modules') return;
        if (value is Map<String, dynamic>) {
          out.add(value);
        } else if (value is List) {
          out.addAll(value.whereType<Map<String, dynamic>>());
        }
      });
      return out;
    }
    return const [];
  }

  // ==================== JSON PARSERS ====================

  static JioSaavnPlaylistItem? parsePlaylistJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? json['listid'] ?? '').toString().trim();
    final rawName =
        (json['title'] ?? json['listname'] ?? json['name'] ?? '').toString().trim();
    if (id.isEmpty || rawName.isEmpty) return null;

    final moreInfo = json['more_info'] as Map<String, dynamic>?;
    final contentsStr =
        (moreInfo?['contents'] ?? json['contents'] ?? '').toString().trim();
    final songIds = contentsStr.isEmpty
        ? const <String>[]
        : contentsStr
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();

    final rawList = json['list'];
    final listCount = _parseInt(
          moreInfo?['song_count'] ?? json['list_count'] ?? json['song_count'],
        ) ??
        (rawList is List ? rawList.length : songIds.length);

    final owner = decodeHtmlEntities(
      (moreInfo?['username'] ??
              moreInfo?['firstname'] ??
              json['username'] ??
              '')
          .toString()
          .trim(),
    );
    final subtitle = decodeHtmlEntities(
      (json['subtitle'] ?? json['header_desc'] ?? '').toString().trim(),
    );

    return JioSaavnPlaylistItem(
      id: id,
      name: decodeHtmlEntities(rawName),
      subtitle: subtitle,
      imageUrl: upgradeImageUrl((json['image'] ?? '').toString()),
      trackCount: listCount,
      ownerName: owner,
      songIds: songIds,
      permaUrl: (json['perma_url'] ?? '').toString().trim(),
    );
  }

  static JioSaavnTrackItem? parseTrackJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final rawTitle =
        (json['title'] ?? json['song'] ?? json['name'] ?? '').toString().trim();
    if (id.isEmpty || rawTitle.isEmpty) return null;

    final moreInfo = json['more_info'] as Map<String, dynamic>?;
    final artistNames = <String>[];
    final seenArtists = <String>{};

    void addArtistName(String raw) {
      final cleaned = decodeHtmlEntities(raw).trim();
      if (cleaned.isNotEmpty && seenArtists.add(cleaned.toLowerCase())) {
        artistNames.add(cleaned);
      }
    }

    final artistMap = moreInfo?['artistMap'] as Map<String, dynamic>?;
    if (artistMap != null) {
      for (final groupKey in const ['primary_artists', 'artists', 'featured_artists']) {
        final group = artistMap[groupKey];
        if (group is List) {
          for (final a in group) {
            if (a is Map<String, dynamic>) {
              addArtistName((a['name'] ?? '').toString());
            }
          }
        }
        if (artistNames.isNotEmpty) break;
      }
    }

    if (artistNames.isEmpty) {
      final singersRaw =
          (moreInfo?['singers'] ?? json['primary_artists'] ?? json['singers'] ?? '')
              .toString()
              .trim();
      if (singersRaw.isNotEmpty) {
        for (final part in singersRaw.split(',')) {
          addArtistName(part);
        }
      }
    }

    if (artistNames.isEmpty) {
      final musicRaw = (moreInfo?['music'] ?? json['music'] ?? '').toString().trim();
      if (musicRaw.isNotEmpty) {
        for (final part in musicRaw.split(',')) {
          addArtistName(part);
        }
      }
    }

    if (artistNames.isEmpty) {
      final subtitle = (json['subtitle'] ?? '').toString().trim();
      if (subtitle.isNotEmpty) {
        final head = subtitle.split(' - ').first;
        for (final part in head.split(',')) {
          addArtistName(part);
        }
      }
    }

    final albumName = decodeHtmlEntities(
      (moreInfo?['album'] ?? json['album'] ?? '').toString().trim(),
    );
    final duration = _parseInt(moreInfo?['duration'] ?? json['duration']);

    return JioSaavnTrackItem(
      id: id,
      title: decodeHtmlEntities(rawTitle),
      artists: artistNames.join(', '),
      album: albumName,
      imageUrl: upgradeImageUrl((json['image'] ?? '').toString()),
      durationSeconds: duration,
      permaUrl: (json['perma_url'] ?? '').toString().trim(),
    );
  }

  /// Best-effort public song search (no sign-in needed). Used by the
  /// AI DJ as a discovery source; results are matched to playable
  /// YouTube Music tracks before they enter a queue. Returns an empty
  /// list on any failure instead of throwing.
  Future<List<JioSaavnTrackItem>> searchSongs(
    String query, {
    int limit = 10,
    String? cookie,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final decoded = await _apiGet(
        'search.getResults',
        params: {'q': q, 'p': '1', 'n': '$limit'},
        cookie: cookie,
      );
      final rawList = decoded is Map<String, dynamic>
          ? (decoded['results'] ?? decoded['songs'] ?? decoded['data'])
          : decoded;
      if (rawList is! List) return const [];
      return rawList
          .whereType<Map<String, dynamic>>()
          .map(parseTrackJson)
          .whereType<JioSaavnTrackItem>()
          .take(limit)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void dispose() {
    _client.close();
  }
}
