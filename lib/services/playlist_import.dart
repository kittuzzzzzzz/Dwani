import 'dart:convert';
import 'dart:math';

import '../models/music_models.dart';

/// Cross-source playlist import: pure matching / parsing / merge logic.
///
/// A source track (Spotify, JioSaavn, ...) is matched against YouTube
/// Music search candidates (the playable source in Dwani) with a scored
/// comparison of normalized title, artist overlap and duration, with
/// penalties for covers / karaoke / live / sped-up variants the source
/// track does not claim to be. Everything here is deterministic and
/// unit-testable; network search lives in the import screen/provider.

enum ImportSource { spotify, youtubeMusic, jioSaavn }

extension ImportSourceLabel on ImportSource {
  String get label => switch (this) {
        ImportSource.spotify => 'Spotify',
        ImportSource.youtubeMusic => 'YouTube Music',
        ImportSource.jioSaavn => 'JioSaavn',
      };
  String get key => name;
  static ImportSource? fromKey(String? key) {
    for (final s in ImportSource.values) {
      if (s.name == key) return s;
    }
    return null;
  }
}

class ImportSourceTrack {
  final String sourceId;
  final String title;
  final String artists;
  final String album;
  final int? durationSeconds;
  final String imageUrl;

  const ImportSourceTrack({
    required this.sourceId,
    required this.title,
    required this.artists,
    this.album = '',
    this.durationSeconds,
    this.imageUrl = '',
  });

  String get searchQuery => '$title $artists'.trim();
}

enum MatchConfidence { high, medium, none }

class ScoredCandidate {
  final SongItem song;
  final double score;
  const ScoredCandidate(this.song, this.score);
}

class TrackMatch {
  final ImportSourceTrack source;
  final List<ScoredCandidate> candidates; // best first, may be empty
  final MatchConfidence confidence;

  const TrackMatch({
    required this.source,
    required this.candidates,
    required this.confidence,
  });

  SongItem? get best => candidates.isEmpty ? null : candidates.first.song;
  double get bestScore => candidates.isEmpty ? 0 : candidates.first.score;
  bool get isMatched => confidence != MatchConfidence.none && best != null;
}

abstract final class PlaylistImportMatcher {
  static const double highThreshold = 0.82;
  static const double mediumThreshold = 0.58;

  static const _noisePhrases = [
    'official audio',
    'official video',
    'official music video',
    'official lyric video',
    'lyric video',
    'lyrics video',
    'full song',
    'full audio',
    'audio song',
    'video song',
    'official',
    'lyrics',
    'lyric',
    'hd',
    '4k',
    'remastered',
    'remaster',
  ];

  /// Variant markers that make a candidate a different recording unless
  /// the source track carries the same marker.
  static const _variantMarkers = [
    'cover',
    'karaoke',
    'tribute',
    'instrumental',
    'sped up',
    'spedup',
    'slowed',
    'reverb',
    'nightcore',
    '8d audio',
    'live',
    'remix',
    'acoustic',
    'demo',
    'unplugged',
    'mashup',
    'lofi',
    'lo fi',
  ];

  static String normalize(String input) {
    var s = input.toLowerCase();
    // Strip featuring credits: "song (feat. x)", "song feat. x".
    s = s.replaceAll(RegExp(r'[\(\[][^\)\]]*\b(feat|ft|featuring)\b[^\)\]]*[\)\]]'), ' ');
    s = s.replaceAll(RegExp(r'\b(feat|ft|featuring)\b.*$'), ' ');
    // Strip "(from \"Movie\")" style suffixes common on YTM.
    s = s.replaceAll(RegExp(r'[\(\[]\s*from\b[^\)\]]*[\)\]]'), ' ');
    s = _stripDiacritics(s);
    // Keep letters (incl. Malayalam etc.), digits and spaces.
    s = s.replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ');
    for (final phrase in _noisePhrases) {
      s = s.replaceAll(RegExp('\\b${RegExp.escape(phrase)}\\b'), ' ');
    }
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _stripDiacritics(String s) {
    const map = {
      'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
      'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
      'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
      'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
      'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
      'ý': 'y', 'ÿ': 'y', 'ñ': 'n', 'ç': 'c',
    };
    final buf = StringBuffer();
    for (final ch in s.split('')) {
      buf.write(map[ch] ?? ch);
    }
    return buf.toString();
  }

  static Set<String> _tokens(String normalized) =>
      normalized.split(' ').where((t) => t.isNotEmpty).toSet();

  /// Dice coefficient over token sets, with a containment bonus so
  /// "song" vs "song movie name" still scores well.
  static double tokenSimilarity(String a, String b) {
    final ta = _tokens(normalize(a));
    final tb = _tokens(normalize(b));
    if (ta.isEmpty || tb.isEmpty) return 0;
    if (ta.length == tb.length && ta.containsAll(tb)) return 1;
    final inter = ta.intersection(tb).length;
    if (inter == 0) return 0;
    final dice = 2 * inter / (ta.length + tb.length);
    final containment = inter / min(ta.length, tb.length);
    return max(dice, containment * 0.92);
  }

  static double artistSimilarity(String sourceArtists, String candidateArtists) {
    // Any single shared artist counts strongly; featured artists differ
    // between catalogs often.
    List<String> splitArtists(String s) => s
        .split(RegExp(r',|&|\band\b|\bfeat\.?\b|\bft\.?\b', caseSensitive: false))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final src = splitArtists(sourceArtists);
    final cand = splitArtists(candidateArtists);
    if (src.isEmpty || cand.isEmpty) return 0;
    var best = 0.0;
    for (final a in src) {
      for (final b in cand) {
        best = max(best, tokenSimilarity(a, b));
      }
    }
    return best;
  }

  static double durationScore(int? sourceSecs, int? candidateSecs) {
    if (sourceSecs == null || candidateSecs == null ||
        sourceSecs <= 0 || candidateSecs <= 0) {
      return 0.5; // unknown: neutral, neither reward nor punish much
    }
    final diff = (sourceSecs - candidateSecs).abs();
    if (diff <= 3) return 1;
    if (diff <= 8) return 0.7;
    if (diff <= 15) return 0.35;
    if (diff <= 30) return 0.1;
    return 0;
  }

  static Set<String> _markersIn(String rawTitle) {
    final norm = ' ${normalize(rawTitle)} ';
    final found = <String>{};
    for (final m in _variantMarkers) {
      if (norm.contains(' $m ') || norm.contains(' $m')) found.add(m);
    }
    return found;
  }

  static double scoreCandidate(ImportSourceTrack source, SongItem candidate) {
    final titleSim = tokenSimilarity(source.title, candidate.title);
    final artistSim = artistSimilarity(source.artists, candidate.artistText);
    final dur = durationScore(source.durationSeconds, candidate.durationSeconds);
    final albumSim = (source.album.isNotEmpty && candidate.album != null)
        ? tokenSimilarity(source.album, candidate.album!.name)
        : 0.0;

    var score = titleSim * 0.55 + artistSim * 0.25 + dur * 0.15 + albumSim * 0.05;

    // Exact title + artist is as good as it gets even without duration.
    if (titleSim >= 0.99 && artistSim >= 0.99) {
      score = max(score, 0.94);
    }

    final sourceMarkers = _markersIn(source.title);
    final candidateMarkers = _markersIn(candidate.title);
    var penalty = 0.0;
    penalty += candidateMarkers.difference(sourceMarkers).length * 0.18;
    // Source is e.g. a live recording but candidate is the studio cut.
    if (sourceMarkers.isNotEmpty && candidateMarkers.isEmpty) {
      penalty += 0.08;
    }
    score -= min(penalty, 0.36);
    return score.clamp(0.0, 1.0);
  }

  static TrackMatch match(
    ImportSourceTrack source,
    List<SongItem> candidates,
  ) {
    final scored = candidates
        .where((c) => c.videoId.isNotEmpty)
        .map((c) => ScoredCandidate(c, scoreCandidate(source, c)))
        .toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    // Dedupe same videoId keeping best score.
    final seen = <String>{};
    scored.retainWhere((c) => seen.add(c.song.videoId));
    final top = scored.take(5).toList();

    var confidence = MatchConfidence.none;
    if (top.isNotEmpty) {
      final best = top.first.score;
      if (best >= highThreshold) {
        confidence = MatchConfidence.high;
        // Ambiguous near-tie: ask the user instead of guessing.
        if (top.length > 1 && best - top[1].score < 0.04 && best < 0.95) {
          confidence = MatchConfidence.medium;
        }
      } else if (best >= mediumThreshold) {
        confidence = MatchConfidence.medium;
      }
    }
    return TrackMatch(source: source, candidates: top, confidence: confidence);
  }
}

/// ---- Playlist URL / ID parsing ----

abstract final class PlaylistImportLinks {
  static String? spotifyPlaylistId(String input) {
    final s = input.trim();
    if (s.isEmpty) return null;
    final uriMatch = RegExp(r'spotify:playlist:([A-Za-z0-9]+)').firstMatch(s);
    if (uriMatch != null) return uriMatch.group(1);
    final urlMatch =
        RegExp(r'open\.spotify\.com/(?:intl-[a-z-]+/)?playlist/([A-Za-z0-9]+)')
            .firstMatch(s);
    if (urlMatch != null) return urlMatch.group(1);
    if (RegExp(r'^[A-Za-z0-9]{16,}$').hasMatch(s)) return s;
    return null;
  }

  static String? youTubeMusicPlaylistId(String input) {
    final s = input.trim();
    if (s.isEmpty) return null;
    final uri = Uri.tryParse(s);
    if (uri != null && uri.queryParameters['list'] != null) {
      final list = uri.queryParameters['list']!.trim();
      if (list.isNotEmpty) return list;
    }
    if (RegExp(r'^(PL|OLAK5uy_|RD|UU|LL|VL)[A-Za-z0-9_-]{8,}$').hasMatch(s)) {
      return s;
    }
    return null;
  }

  /// JioSaavn playlist links end in an opaque token; the API's
  /// playlist.getDetails accepts that token as listid for public
  /// playlists. A bare numeric/token id is also accepted.
  static String? jioSaavnPlaylistId(String input) {
    final s = input.trim();
    if (s.isEmpty) return null;
    if (s.contains('jiosaavn.com')) {
      final uri = Uri.tryParse(s.startsWith('http') ? s : 'https://$s');
      if (uri != null && uri.pathSegments.isNotEmpty) {
        final last = uri.pathSegments.last.trim();
        if (last.isNotEmpty) return last;
      }
      return null;
    }
    if (RegExp(r'^[A-Za-z0-9_-]{4,}$').hasMatch(s)) return s;
    return null;
  }
}

/// ---- Match cache (per source track) ----

class ImportMatchCache {
  static const int maxEntries = 1000;
  final Map<String, ({SongItem song, double score})> _entries;

  ImportMatchCache([Map<String, ({SongItem song, double score})>? entries])
      : _entries = entries ?? {};

  static String keyFor(ImportSource source, String sourceTrackId) =>
      '${source.key}:$sourceTrackId';

  ({SongItem song, double score})? get(ImportSource source, String id) =>
      _entries[keyFor(source, id)];

  void put(ImportSource source, String id, SongItem song, double score) {
    if (id.isEmpty || song.videoId.isEmpty) return;
    _entries[keyFor(source, id)] = (song: song, score: score);
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  String encode() => jsonEncode({
        for (final e in _entries.entries)
          e.key: {'song': e.value.song.toJson(), 'score': e.value.score},
      });

  static ImportMatchCache decode(String? raw) {
    final cache = ImportMatchCache();
    if (raw == null || raw.isEmpty) return cache;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return cache;
      decoded.forEach((k, v) {
        try {
          if (k is! String || v is! Map) return;
          final songRaw = v['song'];
          if (songRaw is! Map) return;
          final song =
              SongItem.fromJson(Map<String, dynamic>.from(songRaw));
          if (song.videoId.isEmpty) return;
          final score = (v['score'] as num?)?.toDouble() ?? 0;
          cache._entries[k] = (song: song, score: score.clamp(0.0, 1.0));
        } catch (_) {
          // Skip corrupt entry, keep the rest.
        }
      });
    } catch (_) {
      return ImportMatchCache();
    }
    return cache;
  }
}

/// ---- Merge / dedupe for (re-)import ----

class ImportedSongEntry {
  final SongItem song;
  final String sourceTrackId;
  const ImportedSongEntry(this.song, this.sourceTrackId);
}

abstract final class PlaylistImportMerge {
  /// Merge [incoming] into [existing] songs. Existing order is kept,
  /// duplicates (same source track id or same videoId) are skipped, new
  /// songs append in incoming order. Returns merged songs and the
  /// videoId -> sourceTrackId map for the result.
  static ({List<SongItem> songs, Map<String, String> sourceIds, int added})
      merge({
    required List<SongItem> existing,
    required Map<String, String> existingSourceIds,
    required List<ImportedSongEntry> incoming,
  }) {
    final songs = [...existing];
    final sourceIds = {...existingSourceIds};
    final knownVideoIds = songs.map((s) => s.videoId).toSet();
    final knownSourceIds = sourceIds.values.toSet();
    var added = 0;
    for (final entry in incoming) {
      final vid = entry.song.videoId;
      if (vid.isEmpty) continue;
      if (knownVideoIds.contains(vid)) {
        if (entry.sourceTrackId.isNotEmpty) {
          sourceIds.putIfAbsent(vid, () => entry.sourceTrackId);
          knownSourceIds.add(entry.sourceTrackId);
        }
        continue;
      }
      if (entry.sourceTrackId.isNotEmpty &&
          knownSourceIds.contains(entry.sourceTrackId)) {
        continue;
      }
      songs.add(entry.song);
      knownVideoIds.add(vid);
      if (entry.sourceTrackId.isNotEmpty) {
        sourceIds[vid] = entry.sourceTrackId;
        knownSourceIds.add(entry.sourceTrackId);
      }
      added++;
    }
    return (songs: songs, sourceIds: sourceIds, added: added);
  }
}
