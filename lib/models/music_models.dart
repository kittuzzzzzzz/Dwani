import 'package:material_ui/material_ui.dart';

enum AudioQualityTier {
  standard(
    label: 'Standard',
    description: 'Balanced 128 kbps AAC/Opus to save mobile data',
  ),
  high(
    label: 'High Studio',
    description: 'High-bitrate stereo stream without dynamic range squashing',
  ),
  lossless(
    label: 'Lossless / Hi-Res',
    description: 'Max master bitrate, 48 kHz+ output & Hi-Res module playback',
  );

  final String label;
  final String description;

  const AudioQualityTier({
    required this.label,
    required this.description,
  });
}

enum AudioFormatPreference {
  auto(
    label: 'Auto',
    description: 'Automatically chooses the best available stream',
  ),
  aac(
    label: 'AAC',
    description: 'Prefers AAC (.m4a) streams over Opus/WebM for wide compatibility',
  ),
  opus(
    label: 'Opus',
    description: 'Prefers Opus (.webm) streams when available',
  ),
  flac(
    label: 'FLAC',
    description: 'Prefers lossless FLAC streams when available (falls back to best master)',
  ),
  alac(
    label: 'ALAC',
    description: 'Prefers Apple Lossless (.m4a) streams when available (falls back to best master)',
  ),
  wav(
    label: 'WAV',
    description: 'Prefers uncompressed WAV/PCM streams when available (falls back to best master)',
  );

  final String label;
  final String description;

  const AudioFormatPreference({
    required this.label,
    required this.description,
  });
}

class ArtistRef {
  final String name;
  final String? browseId;

  const ArtistRef({required this.name, this.browseId});

  Map<String, dynamic> toJson() => {
        'name': name,
        'browseId': browseId,
      };

  factory ArtistRef.fromJson(Map<String, dynamic> json) => ArtistRef(
        name: json['name'] as String? ?? 'Unknown Artist',
        browseId: json['browseId'] as String?,
      );
}

class AlbumRef {
  final String name;
  final String? browseId;

  const AlbumRef({required this.name, this.browseId});

  Map<String, dynamic> toJson() => {
        'name': name,
        'browseId': browseId,
      };

  factory AlbumRef.fromJson(Map<String, dynamic> json) => AlbumRef(
        name: json['name'] as String? ?? '',
        browseId: json['browseId'] as String?,
      );
}

class SongItem {
  final String videoId;
  final String title;
  final List<ArtistRef> artists;
  final AlbumRef? album;
  final int? durationSeconds;
  final String? durationText;
  final String thumbnailUrl;
  final String? animatedCoverUrl;
  final bool isExplicit;
  final String? views;

  /// Genre when the source metadata provides one. Most sources
  /// (YouTube Music, JioSaavn, Spotify matches) do not, so this is
  /// usually null; per-genre EQ memory only engages when present.
  final String? genre;

  const SongItem({
    required this.videoId,
    required this.title,
    required this.artists,
    this.album,
    this.durationSeconds,
    this.durationText,
    required this.thumbnailUrl,
    this.animatedCoverUrl,
    this.isExplicit = false,
    this.views,
    this.genre,
  });

  String get artistText => artists.isEmpty
      ? 'Unknown Artist'
      : artists.map((a) => a.name).join(', ');

  String get highResThumbnail {
    if (thumbnailUrl.contains('googleusercontent.com') ||
        thumbnailUrl.contains('yt3.ggpht.com')) {
      if (RegExp(r'=w\d+-h\d+').hasMatch(thumbnailUrl)) {
        return thumbnailUrl.replaceAll(
          RegExp(r'=w\d+-h\d+.*'),
          '=w1200-h1200-l95-rj',
        );
      }
      if (RegExp(r'=s\d+').hasMatch(thumbnailUrl)) {
        return thumbnailUrl.replaceAll(
          RegExp(r'=s\d+.*'),
          '=w1200-h1200-l95-rj',
        );
      }
      return '$thumbnailUrl=w1200-h1200-l95-rj';
    }
    if (thumbnailUrl.contains('i.ytimg.com/vi/') ||
        thumbnailUrl.contains('img.youtube.com/vi/')) {
      return 'https://i.ytimg.com/vi/$videoId/maxresdefault.jpg';
    }
    return thumbnailUrl;
  }

  List<String> get thumbnailFallbacks {
    final list = <String>[];
    if (thumbnailUrl.contains('i.ytimg.com/vi/') ||
        thumbnailUrl.contains('img.youtube.com/vi/')) {
      list.add('https://i.ytimg.com/vi/$videoId/sddefault.jpg');
      list.add('https://i.ytimg.com/vi/$videoId/hqdefault.jpg');
    }
    if (thumbnailUrl.isNotEmpty &&
        thumbnailUrl != highResThumbnail &&
        !list.contains(thumbnailUrl)) {
      list.add(thumbnailUrl);
    }
    return list;
  }

  String get formattedDuration {
    if (durationText != null && durationText!.isNotEmpty) return durationText!;
    if (durationSeconds == null || durationSeconds! <= 0) return '';
    final m = durationSeconds! ~/ 60;
    final s = durationSeconds! % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'artists': artists.map((a) => a.toJson()).toList(),
        'album': album?.toJson(),
        'durationSeconds': durationSeconds,
        'durationText': durationText,
        'thumbnailUrl': thumbnailUrl,
        if (animatedCoverUrl != null) 'animatedCoverUrl': animatedCoverUrl,
        'isExplicit': isExplicit,
        'views': views,
        if (genre != null) 'genre': genre,
      };

  factory SongItem.fromJson(Map<String, dynamic> json) => SongItem(
        videoId: json['videoId'] as String? ?? '',
        title: json['title'] as String? ?? 'Untitled',
        artists: (json['artists'] as List<dynamic>? ?? [])
            .map((e) => ArtistRef.fromJson(e as Map<String, dynamic>))
            .toList(),
        album: json['album'] != null
            ? AlbumRef.fromJson(json['album'] as Map<String, dynamic>)
            : null,
        durationSeconds: json['durationSeconds'] as int?,
        durationText: json['durationText'] as String?,
        thumbnailUrl: json['thumbnailUrl'] as String? ?? '',
        animatedCoverUrl: json['animatedCoverUrl'] as String?,
        isExplicit: json['isExplicit'] as bool? ?? false,
        views: json['views'] as String?,
        genre: json['genre'] as String?,
      );
}

enum HomeCardType { song, album, playlist, artist }

class HomeCardItem {
  final HomeCardType type;
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final String? videoId;
  final String? browseId;
  final String? playlistId;
  final SongItem? song;

  const HomeCardItem({
    required this.type,
    required this.title,
    required this.subtitle,
    required this.thumbnailUrl,
    this.videoId,
    this.browseId,
    this.playlistId,
    this.song,
  });

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'title': title,
        'subtitle': subtitle,
        'thumbnailUrl': thumbnailUrl,
        'videoId': videoId,
        'browseId': browseId,
        'playlistId': playlistId,
        'song': song?.toJson(),
      };

  factory HomeCardItem.fromJson(Map<String, dynamic> json) => HomeCardItem(
        type: HomeCardType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => HomeCardType.playlist,
        ),
        title: json['title'] as String? ?? '',
        subtitle: json['subtitle'] as String? ?? '',
        thumbnailUrl: json['thumbnailUrl'] as String? ?? '',
        videoId: json['videoId'] as String?,
        browseId: json['browseId'] as String?,
        playlistId: json['playlistId'] as String?,
        song: json['song'] != null
            ? SongItem.fromJson(json['song'] as Map<String, dynamic>)
            : null,
      );
}

class HomeSection {
  final String title;
  final String? subtitle;
  final bool isQuickPicks;
  final List<SongItem> songs;
  final List<HomeCardItem> cards;
  final String? browseId;
  final String? params;

  const HomeSection({
    required this.title,
    this.subtitle,
    this.isQuickPicks = false,
    this.songs = const [],
    this.cards = const [],
    this.browseId,
    this.params,
  });
}

class MoodGenreItem {
  final String title;
  final String params;
  final Color accentColor;

  const MoodGenreItem({
    required this.title,
    required this.params,
    required this.accentColor,
  });
}

class ChartArtistItem {
  final int rank;
  final String name;
  final String browseId;
  final String thumbnailUrl;
  final String subscribers;

  const ChartArtistItem({
    required this.rank,
    required this.name,
    required this.browseId,
    required this.thumbnailUrl,
    this.subscribers = '',
  });
}

class ChartData {
  final String countryCode;
  final List<SongItem> topSongs;
  final List<ChartArtistItem> topArtists;

  const ChartData({
    required this.countryCode,
    this.topSongs = const [],
    this.topArtists = const [],
  });
}

class HomeFeedData {
  final List<HomeSection> sections;
  final List<MoodGenreItem> moodsAndGenres;
  final ChartData? chart;
  final List<HomeCardItem> featuredPlaylists;

  const HomeFeedData({
    this.sections = const [],
    this.moodsAndGenres = const [],
    this.chart,
    this.featuredPlaylists = const [],
  });
}

enum SearchFilter {
  all('All', null),
  songs('Songs', 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D'),
  videos('Videos', 'EgWKAQIQAWoKEAMQBBAJEAoQBQ%3D%3D'),
  albums('Albums', 'EgWKAQIYAWoKEAMQBBAJEAoQBQ%3D%3D'),
  playlists('Playlists', 'EgeKAQQoAEABagwQDhAKEAMQBBAJEAU%3D'),
  artists('Artists', 'EgWKAQIgAWoKEAMQBBAJEAoQBQ%3D%3D');

  final String label;
  final String? params;
  const SearchFilter(this.label, this.params);
}

class SearchResults {
  final List<SongItem> songs;
  final List<HomeCardItem> albums;
  final List<HomeCardItem> playlists;
  final List<HomeCardItem> artists;

  const SearchResults({
    this.songs = const [],
    this.albums = const [],
    this.playlists = const [],
    this.artists = const [],
  });

  bool get isEmpty =>
      songs.isEmpty && albums.isEmpty && playlists.isEmpty && artists.isEmpty;
}

class BrowseDetail {
  final String browseId;
  final String title;
  final String subtitle;
  final String description;
  final String thumbnailUrl;
  final bool isAlbum;
  final List<SongItem> tracks;

  const BrowseDetail({
    required this.browseId,
    required this.title,
    this.subtitle = '',
    this.description = '',
    this.thumbnailUrl = '',
    this.isAlbum = false,
    this.tracks = const [],
  });
}

class ArtistDetail {
  final String browseId;
  final String name;
  final String description;
  final String subscribers;
  final String thumbnailUrl;
  final List<SongItem> topSongs;
  final List<HomeCardItem> albums;
  final List<HomeCardItem> singles;
  final List<HomeCardItem> relatedArtists;

  const ArtistDetail({
    required this.browseId,
    required this.name,
    this.description = '',
    this.subscribers = '',
    this.thumbnailUrl = '',
    this.topSongs = const [],
    this.albums = const [],
    this.singles = const [],
    this.relatedArtists = const [],
  });
}

/// One timed word (or syllable segment) inside a [LyricLine], when the
/// provider supplied word-level timing (TTML spans, enhanced LRC word
/// tags, LyricsPlus syllables). [spaceAfter] preserves syllable joins:
/// segments of one word have it false, so joining the segments with
/// their spacing reproduces the line text.
class LyricWord {
  final int timeMs;
  final int? endTimeMs;
  final String text;
  final bool spaceAfter;

  const LyricWord({
    required this.timeMs,
    required this.text,
    this.endTimeMs,
    this.spaceAfter = true,
  });
}

class LyricLine {
  final int timeMs;
  final int? endTimeMs;
  final String text;
  final bool isInstrumental;

  /// Word/syllable timing for karaoke highlighting; empty when the
  /// provider only gave line timing.
  final List<LyricWord> words;

  const LyricLine({
    required this.timeMs,
    required this.text,
    this.endTimeMs,
    this.isInstrumental = false,
    this.words = const [],
  });

  bool get hasWordTiming => words.length > 1;

  LyricLine copyWith({int? endTimeMs}) => LyricLine(
        timeMs: timeMs,
        endTimeMs: endTimeMs ?? this.endTimeMs,
        text: text,
        isInstrumental: isInstrumental,
        words: words,
      );
}

class SyncedLyricCue {
  final int activeIndex;
  final int displayIndex;
  final bool isInstrumental;
  final bool isWaitingForWords;
  final int segmentStartMs;
  final int segmentEndMs;
  final double progress;

  const SyncedLyricCue({
    required this.activeIndex,
    required this.displayIndex,
    required this.isInstrumental,
    this.isWaitingForWords = false,
    required this.segmentStartMs,
    required this.segmentEndMs,
    required this.progress,
  });
}

class LyricsResult {
  final List<LyricLine> syncedLines;
  final String? plainLyrics;
  final String source;
  final String? attribution;
  final String? attributionUrl;

  const LyricsResult({
    this.syncedLines = const [],
    this.plainLyrics,
    this.source = 'LRCLIB',
    this.attribution,
    this.attributionUrl,
  });

  bool get hasSynced => syncedLines.isNotEmpty;

  /// True when at least one line carries word-level timing.
  bool get hasWordSynced => syncedLines.any((l) => l.hasWordTiming);
  bool get hasAny =>
      syncedLines.isNotEmpty || (plainLyrics != null && plainLyrics!.trim().isNotEmpty);

  SyncedLyricCue? resolveCueAt(
    int posMs, {
    int totalMs = 0,
    int leadMs = 180,
  }) {
    if (syncedLines.isEmpty) return null;

    int activeIdx = -1;
    for (int i = 0; i < syncedLines.length; i++) {
      if (syncedLines[i].timeMs <= posMs + leadMs) {
        activeIdx = i;
      } else {
        break;
      }
    }

    // 1. Intro BGM before first vocal line
    if (activeIdx < 0) {
      final firstLine = syncedLines.first;
      final firstStartMs = firstLine.timeMs;
      if (firstStartMs >= 2500) {
        final dur = firstStartMs.clamp(1, 600000);
        return SyncedLyricCue(
          activeIndex: -1,
          displayIndex: 0,
          isInstrumental: true,
          isWaitingForWords: true,
          segmentStartMs: 0,
          segmentEndMs: firstStartMs,
          progress: (posMs / dur).clamp(0.0, 1.0),
        );
      }
      final nextMs = syncedLines.length > 1
          ? syncedLines[1].timeMs
          : (totalMs > firstStartMs ? totalMs : firstStartMs + 4000);
      return SyncedLyricCue(
        activeIndex: -1,
        displayIndex: 0,
        isInstrumental: firstLine.isInstrumental,
        isWaitingForWords: firstLine.isInstrumental,
        segmentStartMs: firstStartMs,
        segmentEndMs: nextMs,
        progress: 0.0,
      );
    }

    final line = syncedLines[activeIdx];

    // 2. Explicit instrumental / BGM marker line
    if (line.isInstrumental) {
      final hasSungBefore =
          syncedLines.take(activeIdx).any((l) => !l.isInstrumental);
      final endMs = line.endTimeMs ??
          (activeIdx + 1 < syncedLines.length
              ? syncedLines[activeIdx + 1].timeMs
              : (totalMs > line.timeMs ? totalMs : line.timeMs + 6000));
      final segDur = (endMs - line.timeMs).clamp(600, 180000);
      return SyncedLyricCue(
        activeIndex: activeIdx,
        displayIndex: activeIdx,
        isInstrumental: true,
        isWaitingForWords: !hasSungBefore,
        segmentStartMs: line.timeMs,
        segmentEndMs: endMs,
        progress: ((posMs - line.timeMs) / segDur).clamp(0.0, 1.0),
      );
    }

    // 3. Interlude BGM break between this line and the next line
    if (activeIdx + 1 < syncedLines.length) {
      final nextLine = syncedLines[activeIdx + 1];
      if (line.endTimeMs != null) {
        final lineEnd = line.endTimeMs!;
        final gapAfterEnd = nextLine.timeMs - lineEnd;
        if (gapAfterEnd >= 4000 &&
            posMs >= lineEnd + 350 &&
            nextLine.timeMs - posMs >= 1200) {
          final segDur = (nextLine.timeMs - lineEnd).clamp(600, 180000);
          return SyncedLyricCue(
            activeIndex: activeIdx,
            displayIndex: activeIdx,
            isInstrumental: true,
            segmentStartMs: lineEnd,
            segmentEndMs: nextLine.timeMs,
            progress: ((posMs - lineEnd) / segDur).clamp(0.0, 1.0),
          );
        }
      } else {
        final gapMs = nextLine.timeMs - line.timeMs;
        final estimatedSungMs =
            (line.text.length * 95 + 2200).clamp(3500, 8000);
        if (gapMs >= 10000 &&
            posMs >= line.timeMs + estimatedSungMs &&
            nextLine.timeMs - posMs >= 1800) {
          final segStart = line.timeMs + estimatedSungMs;
          final segDur = (nextLine.timeMs - segStart).clamp(600, 180000);
          return SyncedLyricCue(
            activeIndex: activeIdx,
            displayIndex: activeIdx,
            isInstrumental: true,
            segmentStartMs: segStart,
            segmentEndMs: nextLine.timeMs,
            progress: ((posMs - segStart) / segDur).clamp(0.0, 1.0),
          );
        }
      }
    } else if (totalMs > 0) {
      // 4. Outro BGM after final vocal line
      final outroStartMs = line.endTimeMs ??
          (line.timeMs + (line.text.length * 95 + 2200).clamp(3500, 8000));
      if (totalMs - outroStartMs >= 5000 &&
          posMs >= outroStartMs + 350 &&
          posMs < totalMs - 400) {
        final segDur = (totalMs - outroStartMs).clamp(600, 180000);
        return SyncedLyricCue(
          activeIndex: activeIdx,
          displayIndex: activeIdx,
          isInstrumental: true,
          segmentStartMs: outroStartMs,
          segmentEndMs: totalMs,
          progress: ((posMs - outroStartMs) / segDur).clamp(0.0, 1.0),
        );
      }
    }

    // 5. Active vocal lyric line
    final startMs = line.timeMs;
    final endMs = line.endTimeMs ??
        (activeIdx + 1 < syncedLines.length
            ? syncedLines[activeIdx + 1].timeMs
            : (totalMs > startMs ? totalMs : startMs + 4000));
    final lineDur = (endMs - startMs).clamp(600, 9000);
    return SyncedLyricCue(
      activeIndex: activeIdx,
      displayIndex: activeIdx,
      isInstrumental: false,
      segmentStartMs: startMs,
      segmentEndMs: endMs,
      progress: ((posMs - startMs) / lineDur).clamp(0.0, 1.0),
    );
  }
}

class LocalPlaylist {
  final String id;
  final String name;
  final List<SongItem> songs;
  final int createdAtMs;

  /// Cross-source import metadata (null for hand-made playlists).
  final String? importSource; // spotify | youtubeMusic | jioSaavn
  final String? importSourcePlaylistId;
  final int? importedAtMs;

  /// videoId -> source track id, for re-import dedupe.
  final Map<String, String> importTrackSourceIds;

  /// Weekly auto-sync for imported playlists. Defaults on for
  /// imported playlists; the user can turn it off per playlist.
  final bool autoSyncEnabled;

  /// Last successful auto/manual re-sync (epoch ms). Falls back to
  /// [importedAtMs] for playlists imported before this existed.
  final int? lastSyncedAtMs;

  const LocalPlaylist({
    required this.id,
    required this.name,
    this.songs = const [],
    required this.createdAtMs,
    this.importSource,
    this.importSourcePlaylistId,
    this.importedAtMs,
    this.importTrackSourceIds = const {},
    this.autoSyncEnabled = true,
    this.lastSyncedAtMs,
  });

  bool get isImported =>
      importSource != null && importSourcePlaylistId != null;

  /// Auto-sync only ever applies to imported playlists.
  bool get effectiveAutoSync => isImported && autoSyncEnabled;

  /// When this playlist last synced (or was imported), if known.
  int? get lastSyncMs => lastSyncedAtMs ?? importedAtMs;

  LocalPlaylist copyWith({
    String? name,
    List<SongItem>? songs,
    String? importSource,
    String? importSourcePlaylistId,
    int? importedAtMs,
    Map<String, String>? importTrackSourceIds,
    bool? autoSyncEnabled,
    int? lastSyncedAtMs,
  }) =>
      LocalPlaylist(
        id: id,
        name: name ?? this.name,
        songs: songs ?? this.songs,
        createdAtMs: createdAtMs,
        importSource: importSource ?? this.importSource,
        importSourcePlaylistId:
            importSourcePlaylistId ?? this.importSourcePlaylistId,
        importedAtMs: importedAtMs ?? this.importedAtMs,
        importTrackSourceIds:
            importTrackSourceIds ?? this.importTrackSourceIds,
        autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
        lastSyncedAtMs: lastSyncedAtMs ?? this.lastSyncedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'songs': songs.map((s) => s.toJson()).toList(),
        'createdAtMs': createdAtMs,
        if (importSource != null) 'importSource': importSource,
        if (importSourcePlaylistId != null)
          'importSourcePlaylistId': importSourcePlaylistId,
        if (importedAtMs != null) 'importedAtMs': importedAtMs,
        if (importTrackSourceIds.isNotEmpty)
          'importTrackSourceIds': importTrackSourceIds,
        if (isImported) 'autoSyncEnabled': autoSyncEnabled,
        if (lastSyncedAtMs != null) 'lastSyncedAtMs': lastSyncedAtMs,
      };

  factory LocalPlaylist.fromJson(Map<String, dynamic> json) {
    final songs = <SongItem>[];
    final rawSongs = json['songs'];
    if (rawSongs is List) {
      for (final e in rawSongs) {
        try {
          if (e is Map) {
            final song = SongItem.fromJson(Map<String, dynamic>.from(e));
            if (song.videoId.isNotEmpty) songs.add(song);
          }
        } catch (_) {
          // Skip one corrupt song instead of losing the playlist.
        }
      }
    }
    final sourceIds = <String, String>{};
    final rawIds = json['importTrackSourceIds'];
    if (rawIds is Map) {
      rawIds.forEach((k, v) {
        if (k is String && v is String && k.isNotEmpty && v.isNotEmpty) {
          sourceIds[k] = v;
        }
      });
    }
    return LocalPlaylist(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Playlist',
      songs: songs,
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      importSource: json['importSource'] as String?,
      importSourcePlaylistId: json['importSourcePlaylistId'] as String?,
      importedAtMs: (json['importedAtMs'] as num?)?.toInt(),
      importTrackSourceIds: sourceIds,
      // Missing key (older saves) = default on for imported playlists.
      autoSyncEnabled: json['autoSyncEnabled'] as bool? ?? true,
      lastSyncedAtMs: (json['lastSyncedAtMs'] as num?)?.toInt(),
    );
  }
}

class DwaniRegion {
  final String code;
  final String label;

  const DwaniRegion(this.code, this.label);

  static const List<DwaniRegion> supported = [
    DwaniRegion('IN', 'India'),
    DwaniRegion('US', 'United States'),
    DwaniRegion('GB', 'United Kingdom'),
    DwaniRegion('ZZ', 'Global'),
    DwaniRegion('JP', 'Japan'),
    DwaniRegion('KR', 'South Korea'),
    DwaniRegion('DE', 'Germany'),
    DwaniRegion('FR', 'France'),
    DwaniRegion('BR', 'Brazil'),
    DwaniRegion('CA', 'Canada'),
    DwaniRegion('AU', 'Australia'),
  ];
}

class YtmAccountInfo {
  final String name;
  final String handle;
  final String avatarUrl;

  const YtmAccountInfo({
    required this.name,
    this.handle = '',
    this.avatarUrl = '',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'handle': handle,
        'avatarUrl': avatarUrl,
      };

  factory YtmAccountInfo.fromJson(Map<String, dynamic> json) => YtmAccountInfo(
        name: json['name'] as String? ?? 'YouTube Music User',
        handle: json['handle'] as String? ?? '',
        avatarUrl: json['avatarUrl'] as String? ?? '',
      );
}

class SystemEqResult {
  final bool opened;
  final bool isSystemEq;

  const SystemEqResult({
    required this.opened,
    required this.isSystemEq,
  });
}

enum AnimatedCoverSource {
  appleMusic,
  betterLyrics,
  itunesMusicVideo,
  custom,
}

enum AnimatedCoverProviderPreference {
  auto(
    'Auto (Best Match)',
    'Combines Apple Music, BetterLyrics & iTunes Video',
  ),
  appleMusic(
    'Apple Music Motion',
    'Official looping 1:1 & 3:4 album motion artwork',
  ),
  betterLyrics(
    'BetterLyrics Artwork',
    'Fast pre-indexed Apple Motion sleeves via artwork.boidu.dev',
  ),
  itunesMusicVideo(
    'iTunes Music Video',
    'Official music video preview loops (zero auth fallback)',
  );

  final String label;
  final String description;

  const AnimatedCoverProviderPreference(this.label, this.description);
}

class AnimatedCoverArt {
  final String videoUrl;
  final String sourceLabel;
  final AnimatedCoverSource source;
  final bool isHls;
  final bool isVertical;

  const AnimatedCoverArt({
    required this.videoUrl,
    required this.sourceLabel,
    required this.source,
    this.isHls = false,
    this.isVertical = false,
  });
}
