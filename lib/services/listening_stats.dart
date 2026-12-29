import '../models/music_models.dart';

/// A single recorded play, captured at the same moment the aggregate
/// play count increments (when a track starts), so counts and events
/// stay consistent. [durationSeconds] is the track's duration, used as
/// the listening-time estimate for the play.
class PlayEvent {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final int timestampMs;
  final int? durationSeconds;

  const PlayEvent({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.timestampMs,
    this.durationSeconds,
  });

  factory PlayEvent.fromSong(SongItem song, DateTime at) => PlayEvent(
        videoId: song.videoId,
        title: song.title,
        artist: song.artistText,
        thumbnailUrl: song.thumbnailUrl,
        timestampMs: at.millisecondsSinceEpoch,
        durationSeconds: song.durationSeconds,
      );

  DateTime get at => DateTime.fromMillisecondsSinceEpoch(timestampMs);

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'artist': artist,
        'thumbnailUrl': thumbnailUrl,
        'timestampMs': timestampMs,
        'durationSeconds': durationSeconds,
      };

  /// Guarded decode: returns null for malformed entries instead of
  /// throwing, so one corrupt event can't wipe the whole list.
  static PlayEvent? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final videoId = raw['videoId'];
    final timestampMs = raw['timestampMs'];
    if (videoId is! String || videoId.isEmpty) return null;
    if (timestampMs is! num || timestampMs <= 0) return null;
    final duration = raw['durationSeconds'];
    return PlayEvent(
      videoId: videoId,
      title: raw['title'] is String ? raw['title'] as String : 'Untitled',
      artist:
          raw['artist'] is String ? raw['artist'] as String : 'Unknown Artist',
      thumbnailUrl:
          raw['thumbnailUrl'] is String ? raw['thumbnailUrl'] as String : '',
      timestampMs: timestampMs.toInt(),
      durationSeconds:
          duration is num && duration > 0 ? duration.toInt() : null,
    );
  }
}

class SongStat {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final int plays;
  final SongItem? song;

  const SongStat({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.plays,
    this.song,
  });
}

class ArtistStat {
  final String artist;
  final int plays;
  const ArtistStat({required this.artist, required this.plays});
}

/// Pure aggregation logic for listening stats. Kept dependency-free so
/// it can be unit-tested without widgets or storage.
class ListeningStats {
  static const int maxStoredEvents = 2000;

  /// Keeps only the most recent [max] events (list is chronological).
  static List<PlayEvent> capEvents(List<PlayEvent> events,
      {int max = maxStoredEvents}) {
    if (events.length <= max) return List.of(events);
    return events.sublist(events.length - max);
  }

  static List<PlayEvent> eventsInMonth(
      List<PlayEvent> events, int year, int month) {
    return events.where((e) {
      final d = e.at;
      return d.year == year && d.month == month;
    }).toList();
  }

  static int totalListeningSeconds(List<PlayEvent> events) =>
      events.fold(0, (sum, e) => sum + (e.durationSeconds ?? 0));

  static int uniqueSongs(List<PlayEvent> events) =>
      events.map((e) => e.videoId).toSet().length;

  static int uniqueArtists(List<PlayEvent> events) =>
      events.map((e) => e.artist).toSet().length;

  static List<SongStat> topSongs(List<PlayEvent> events, {int limit = 10}) {
    final byId = <String, List<PlayEvent>>{};
    for (final e in events) {
      byId.putIfAbsent(e.videoId, () => []).add(e);
    }
    final stats = byId.values.map((list) {
      final latest = list.last;
      return SongStat(
        videoId: latest.videoId,
        title: latest.title,
        artist: latest.artist,
        thumbnailUrl: latest.thumbnailUrl,
        plays: list.length,
      );
    }).toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));
    return stats.take(limit).toList();
  }

  static List<ArtistStat> topArtists(List<PlayEvent> events,
      {int limit = 10}) {
    final counts = <String, int>{};
    for (final e in events) {
      counts[e.artist] = (counts[e.artist] ?? 0) + 1;
    }
    final stats = counts.entries
        .map((e) => ArtistStat(artist: e.key, plays: e.value))
        .toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));
    return stats.take(limit).toList();
  }

  /// Plays per day of the given month; index 0 = day 1.
  static List<int> playsByDay(List<PlayEvent> events, int year, int month) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final buckets = List<int>.filled(daysInMonth, 0);
    for (final e in eventsInMonth(events, year, month)) {
      buckets[e.at.day - 1]++;
    }
    return buckets;
  }

  /// Plays per hour of day (0–23).
  static List<int> playsByHour(List<PlayEvent> events) {
    final buckets = List<int>.filled(24, 0);
    for (final e in events) {
      buckets[e.at.hour]++;
    }
    return buckets;
  }

  /// All-time top songs from aggregate play counts, resolved against
  /// songs the library still knows about (history/liked/playlists).
  /// Counts for unknown songs are skipped for display but still count
  /// toward total plays elsewhere.
  static List<SongStat> topSongsAllTime(
    Map<String, int> playCounts,
    Map<String, SongItem> knownSongs, {
    int limit = 10,
  }) {
    final stats = <SongStat>[];
    playCounts.forEach((videoId, plays) {
      final song = knownSongs[videoId];
      if (song == null || plays <= 0) return;
      stats.add(SongStat(
        videoId: videoId,
        title: song.title,
        artist: song.artistText,
        thumbnailUrl: song.thumbnailUrl,
        plays: plays,
        song: song,
      ));
    });
    stats.sort((a, b) => b.plays.compareTo(a.plays));
    return stats.take(limit).toList();
  }

  static List<ArtistStat> topArtistsAllTime(
    Map<String, int> playCounts,
    Map<String, SongItem> knownSongs, {
    int limit = 10,
  }) {
    final counts = <String, int>{};
    playCounts.forEach((videoId, plays) {
      final song = knownSongs[videoId];
      if (song == null || plays <= 0) return;
      counts[song.artistText] = (counts[song.artistText] ?? 0) + plays;
    });
    final stats = counts.entries
        .map((e) => ArtistStat(artist: e.key, plays: e.value))
        .toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));
    return stats.take(limit).toList();
  }

  /// Human listening-time label, e.g. "3h 25m", "45m", "0m".
  static String formatListeningTime(int totalSeconds) {
    if (totalSeconds <= 0) return '0m';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    if (hours == 0) return '${minutes}m';
    return '${hours}h ${minutes}m';
  }
}
