import '../models/music_models.dart';
import 'listening_stats.dart';

/// The two auto-updating ("smart") playlists derived from listening
/// stats. They are never stored: every read recomputes them from the
/// recorded [PlayEvent]s, play counts and liked songs, so playing a
/// song immediately reshapes both lists.
enum SmartPlaylistKind {
  onRepeat(
    title: 'On Repeat',
    description: 'Your most played songs of the last 30 days',
    emptyMessage:
        'Nothing on repeat yet.\n\nPlay some songs and the ones you '
        'keep coming back to over the last 30 days will collect here '
        'automatically — no need to add anything by hand.',
  ),
  forgottenFavourites(
    title: 'Forgotten Favourites',
    description: 'Loved songs you have not played in 60+ days',
    emptyMessage:
        'No forgotten favourites yet.\n\nSongs you have liked, or '
        'played at least ${SmartPlaylists.forgottenMinPlays} times, '
        'appear here once you have not played them for '
        '${SmartPlaylists.forgottenAfterDays}+ days — so this list '
        'needs a couple of months of listening history to fill up.',
  );

  const SmartPlaylistKind({
    required this.title,
    required this.description,
    required this.emptyMessage,
  });

  final String title;
  final String description;

  /// Shown when the playlist has no songs yet; explains what data it
  /// needs instead of a bare "no tracks".
  final String emptyMessage;
}

/// One song in a smart playlist, with the stats that put it there.
class SmartPlaylistEntry {
  final SongItem song;

  /// Plays inside the playlist's window (On Repeat) or all-time play
  /// count (Forgotten Favourites).
  final int plays;
  final DateTime? lastPlayedAt;
  final bool isLiked;

  const SmartPlaylistEntry({
    required this.song,
    required this.plays,
    this.lastPlayedAt,
    this.isLiked = false,
  });
}

/// Pure derivation logic for the smart playlists, kept dependency-free
/// (clock injected) so it can be unit-tested without widgets/storage.
class SmartPlaylists {
  static const int onRepeatWindowDays = 30;
  static const int forgottenAfterDays = 60;

  /// A song counts as a "favourite" for Forgotten Favourites when it
  /// is liked, or has at least this many all-time plays.
  static const int forgottenMinPlays = 5;
  static const int defaultLimit = 25;

  static List<SmartPlaylistEntry> entries(
    SmartPlaylistKind kind, {
    required List<PlayEvent> playEvents,
    required Map<String, int> playCounts,
    required List<SongItem> likedSongs,
    required Map<String, SongItem> knownSongs,
    DateTime? now,
    int limit = defaultLimit,
  }) {
    final at = now ?? DateTime.now();
    return switch (kind) {
      SmartPlaylistKind.onRepeat => onRepeat(
        playEvents: playEvents,
        likedSongs: likedSongs,
        knownSongs: knownSongs,
        now: at,
        limit: limit,
      ),
      SmartPlaylistKind.forgottenFavourites => forgottenFavourites(
        playEvents: playEvents,
        playCounts: playCounts,
        likedSongs: likedSongs,
        knownSongs: knownSongs,
        now: at,
        limit: limit,
      ),
    };
  }

  /// Most played songs of the last [onRepeatWindowDays] days, from
  /// play events. Ties break towards the most recently played.
  static List<SmartPlaylistEntry> onRepeat({
    required List<PlayEvent> playEvents,
    required List<SongItem> likedSongs,
    required Map<String, SongItem> knownSongs,
    DateTime? now,
    int limit = defaultLimit,
  }) {
    final at = now ?? DateTime.now();
    final cutoff = at.subtract(const Duration(days: onRepeatWindowDays));
    final likedIds = likedSongs.map((s) => s.videoId).toSet();

    final byId = <String, List<PlayEvent>>{};
    for (final e in playEvents) {
      // Future-dated events (clock skew) count as "just played".
      if (e.at.isBefore(cutoff)) continue;
      byId.putIfAbsent(e.videoId, () => []).add(e);
    }

    final entries =
        byId.values.map((events) {
          final latest = events.reduce(
            (a, b) => a.timestampMs >= b.timestampMs ? a : b,
          );
          return SmartPlaylistEntry(
            song: knownSongs[latest.videoId] ?? _songFromEvent(latest),
            plays: events.length,
            lastPlayedAt: latest.at,
            isLiked: likedIds.contains(latest.videoId),
          );
        }).toList()..sort((a, b) {
          final byPlays = b.plays.compareTo(a.plays);
          if (byPlays != 0) return byPlays;
          final byRecency = b.lastPlayedAt!.compareTo(a.lastPlayedAt!);
          if (byRecency != 0) return byRecency;
          return a.song.title.toLowerCase().compareTo(
            b.song.title.toLowerCase(),
          );
        });
    return entries.take(limit).toList();
  }

  /// Liked songs, and songs with a high all-time play count, whose
  /// most recent recorded play is at least [forgottenAfterDays] days
  /// ago. Songs with no recorded play event are left out: without a
  /// last-played date we cannot honestly say they have been
  /// forgotten (they may predate stats tracking, or never have been
  /// played at all). Most-played first; ties break towards the
  /// longest-forgotten.
  static List<SmartPlaylistEntry> forgottenFavourites({
    required List<PlayEvent> playEvents,
    required Map<String, int> playCounts,
    required List<SongItem> likedSongs,
    required Map<String, SongItem> knownSongs,
    DateTime? now,
    int limit = defaultLimit,
  }) {
    final at = now ?? DateTime.now();
    final cutoff = at.subtract(const Duration(days: forgottenAfterDays));
    final likedById = {for (final s in likedSongs) s.videoId: s};

    final lastEventById = <String, PlayEvent>{};
    for (final e in playEvents) {
      final previous = lastEventById[e.videoId];
      if (previous == null || e.timestampMs > previous.timestampMs) {
        lastEventById[e.videoId] = e;
      }
    }

    final candidateIds = <String>{
      ...likedById.keys,
      for (final entry in playCounts.entries)
        if (entry.value >= forgottenMinPlays) entry.key,
    };

    final entries = <SmartPlaylistEntry>[];
    for (final videoId in candidateIds) {
      final lastEvent = lastEventById[videoId];
      if (lastEvent == null) continue;
      // Played within the window (or future-dated): not forgotten.
      if (lastEvent.at.isAfter(cutoff)) continue;
      entries.add(
        SmartPlaylistEntry(
          song:
              knownSongs[videoId] ??
              likedById[videoId] ??
              _songFromEvent(lastEvent),
          plays: playCounts[videoId] ?? 0,
          lastPlayedAt: lastEvent.at,
          isLiked: likedById.containsKey(videoId),
        ),
      );
    }
    entries.sort((a, b) {
      final byPlays = b.plays.compareTo(a.plays);
      if (byPlays != 0) return byPlays;
      if (a.isLiked != b.isLiked) return a.isLiked ? -1 : 1;
      final byAge = a.lastPlayedAt!.compareTo(b.lastPlayedAt!);
      if (byAge != 0) return byAge;
      return a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase());
    });
    return entries.take(limit).toList();
  }

  /// Rebuilds a playable [SongItem] from event metadata for songs the
  /// library no longer knows (e.g. trimmed out of history).
  static SongItem _songFromEvent(PlayEvent event) => SongItem(
    videoId: event.videoId,
    title: event.title,
    artists: [ArtistRef(name: event.artist)],
    durationSeconds: event.durationSeconds,
    thumbnailUrl: event.thumbnailUrl,
  );
}
