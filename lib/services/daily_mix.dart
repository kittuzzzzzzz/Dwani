import 'dart:math';

import '../models/music_models.dart';
import 'ai_dj.dart';
import 'listening_stats.dart';

/// Daily Mix: one personalised playlist per calendar day.
///
/// Pure logic only (clock/seed injected) so date rollover, dedupe,
/// artist caps and freshness can be unit-tested without storage or
/// network. The provider fetches discovery candidates and persists
/// the result; this file decides what makes the cut.
///
/// Determinism: the same calendar day + same taste + same refresh
/// nonce always produces the same list in the same order, so
/// reopening the app during the day never reshuffles the mix. A new
/// day (or a manual refresh, which bumps the nonce) re-seeds the
/// jitter and yesterday's songs are penalised, so consecutive mixes
/// feel fresh without being random.
enum DailyMixSource {
  personalised('Made for you'),
  offline('Offline • from your downloads'),
  popular('Popular Malayalam & charts');

  const DailyMixSource(this.label);
  final String label;

  static DailyMixSource fromKey(String? key) => values.firstWhere(
    (s) => s.name == key,
    orElse: () => DailyMixSource.personalised,
  );
}

/// One day's mix, as persisted by the provider.
class DailyMixSnapshot {
  final String dateKey;
  final List<SongItem> songs;
  final DjMood mood;
  final DailyMixSource source;
  final int refreshNonce;
  final int generatedAtMs;

  const DailyMixSnapshot({
    required this.dateKey,
    required this.songs,
    required this.mood,
    required this.source,
    this.refreshNonce = 0,
    this.generatedAtMs = 0,
  });

  List<String> get songIds => songs.map((s) => s.videoId).toList();
  bool get isOffline => source == DailyMixSource.offline;
  bool get isPopularFallback => source == DailyMixSource.popular;

  Map<String, dynamic> toMetaJson() => {
    'mood': mood.name,
    'source': source.name,
    'refreshNonce': refreshNonce,
    'generatedAtMs': generatedAtMs,
  };

  static DailyMixSnapshot? tryRestore({
    required String? dateKey,
    required List<SongItem> songs,
    required Map<String, dynamic>? meta,
  }) {
    if (dateKey == null || dateKey.isEmpty || songs.isEmpty) return null;
    return DailyMixSnapshot(
      dateKey: dateKey,
      songs: songs,
      mood: DjMood.fromKey(meta?['mood'] as String?) ?? DjMood.chill,
      source: DailyMixSource.fromKey(meta?['source'] as String?),
      refreshNonce: (meta?['refreshNonce'] as num?)?.toInt() ?? 0,
      generatedAtMs: (meta?['generatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class DailyMixLogic {
  static const int defaultLimit = 25;

  /// No single primary artist may take more than this many slots
  /// (relaxed only when the pool is too small to fill the mix).
  static const int artistCap = 3;

  static final RegExp _malayalamScript = RegExp(r'[\u0D00-\u0D7F]');

  /// Local calendar-day key, e.g. `2026-12-31`.
  static String dateKey(DateTime at) {
    final local = at.toLocal();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '${local.year}-$m-$d';
  }

  static bool isStale(DailyMixSnapshot? snapshot, DateTime now) =>
      snapshot == null || snapshot.dateKey != dateKey(now);

  /// Mood of the day: the AI DJ time-of-day suggestion, rotated by
  /// weekday so the flavour changes across the week even when the
  /// app is always opened at the same hour.
  static DjMood moodOfDay(DateTime at) {
    final base = AiDjLogic.suggestedMoodForHour(at.hour);
    // Weekends lean party/romantic in the evening, old classics on
    // Sunday mornings; weekdays keep the time-of-day mood.
    if (at.weekday == DateTime.saturday && at.hour >= 17) {
      return DjMood.party;
    }
    if (at.weekday == DateTime.sunday && at.hour < 12) {
      return DjMood.oldClassics;
    }
    return base;
  }

  /// Share of known songs that look Malayalam (script in title or
  /// artist). Drives how hard discovery leans Malayalam.
  static double malayalamShare(Iterable<SongItem> songs) {
    var total = 0;
    var malayalam = 0;
    for (final s in songs) {
      total++;
      if (_malayalamScript.hasMatch(s.title) ||
          _malayalamScript.hasMatch(s.artistText)) {
        malayalam++;
      }
    }
    return total == 0 ? 0 : malayalam / total;
  }

  static bool looksMalayalam(SongItem song) =>
      _malayalamScript.hasMatch(song.title) ||
      _malayalamScript.hasMatch(song.artistText) ||
      (song.album != null && _malayalamScript.hasMatch(song.album!.name));

  /// Search queries for discovery. Personalised mixes search the
  /// mood of the day in the user's language; new users get popular
  /// Malayalam instead of a mood they never asked for.
  static List<String> discoveryQueries({
    required DjMood mood,
    required bool isNewUser,
    required double malayalamWeight,
    List<String> topArtists = const [],
  }) {
    if (isNewUser) {
      return const [
        'popular malayalam songs',
        'malayalam hits',
        'top malayalam songs',
      ];
    }
    final plan = AiDjLogic.parsePrompt(
      '',
      mood: mood,
      tasteLanguage: malayalamWeight >= 0.2 ? DjLanguage.malayalam : null,
    );
    final queries = [...plan.queries];
    // One query anchored on a top artist finds their other songs and
    // close neighbours; rotate which artist by day via query order
    // upstream (provider seeds radio from a familiar song too).
    if (topArtists.isNotEmpty) {
      queries.add('${topArtists.first} songs');
    }
    return queries.take(4).toList();
  }

  /// Stable 0..1 jitter from seed + id (FNV-1a). Same inputs, same
  /// value on every platform/run — unlike [Object.hashCode].
  static double jitter(String seed, String videoId) {
    var hash = 0x811c9dc5;
    final text = '$seed|$videoId';
    for (var i = 0; i < text.length; i++) {
      hash ^= text.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash / 0xFFFFFFFF;
  }

  static String tasteFingerprint({
    required List<SongItem> likedSongs,
    required Map<String, int> playCounts,
  }) {
    final liked = likedSongs.map((s) => s.videoId).toList()..sort();
    final played = playCounts.keys.toList()..sort();
    return '${liked.join(',')}#${played.join(',')}';
  }

  /// Build today's mix from familiar songs + discovery candidates.
  ///
  /// Offline, [discovery] must be empty and [downloads] is the whole
  /// pool. For a new user (no likes/history/plays) the result is
  /// labelled [DailyMixSource.popular] so the UI can say so honestly.
  static DailyMixSnapshot build({
    required DateTime now,
    required List<SongItem> likedSongs,
    required List<SongItem> history,
    required Map<String, int> playCounts,
    List<PlayEvent> playEvents = const [],
    Map<String, SongItem> knownSongs = const {},
    List<SongItem> discovery = const [],
    List<SongItem> downloads = const [],
    bool offline = false,
    Set<String> yesterdayIds = const {},
    int refreshNonce = 0,
    int limit = defaultLimit,
  }) {
    final key = dateKey(now);
    final mood = moodOfDay(now);
    final isNewUser =
        likedSongs.isEmpty && history.isEmpty && playCounts.isEmpty;
    final taste = DjTasteProfile.fromLibrary(
      likedSongs: likedSongs,
      history: history,
      playCounts: playCounts,
      playEvents: playEvents,
      knownSongs: knownSongs,
    );
    final malayalamWeight = malayalamShare([...likedSongs, ...history]);
    final seed =
        '$key|$refreshNonce|${tasteFingerprint(likedSongs: likedSongs, playCounts: playCounts)}';

    // Candidate pool, deduped by videoId. Familiar metadata wins
    // over a discovery copy of the same song.
    final pool = <String, SongItem>{};
    final discoveryIds = <String>{};
    void add(SongItem song, {bool isDiscovery = false}) {
      if (song.videoId.isEmpty) return;
      if (isDiscovery) discoveryIds.add(song.videoId);
      pool.putIfAbsent(song.videoId, () => song);
    }

    if (offline) {
      for (final s in downloads) {
        add(s);
      }
    } else {
      for (final s in likedSongs) {
        add(s);
      }
      for (final s in history) {
        add(s);
      }
      for (final s in knownSongs.values) {
        add(s);
      }
      for (final s in discovery) {
        add(s, isDiscovery: true);
      }
    }

    final historyRank = <String, int>{
      for (var i = 0; i < history.length; i++) history[i].videoId: i,
    };
    final nowMs = now.millisecondsSinceEpoch;

    double score(SongItem song) {
      var value = 0.0;
      final plays = playCounts[song.videoId] ?? 0;
      if (taste.likedIds.contains(song.videoId)) value += 3.0;
      if (plays > 0) value += log(1 + plays) * 1.6;
      value += min(taste.artistWeight(song.artistText), 12) * 0.35;
      final rank = historyRank[song.videoId];
      if (rank != null) value += max(0, 1.6 - rank * 0.04);
      // Discovery keeps the mix from being only old favourites, but
      // a familiar anchor should usually win a tie.
      if (discoveryIds.contains(song.videoId) && plays == 0) value += 1.1;
      if (looksMalayalam(song)) value += 0.4 + malayalamWeight * 1.6;
      // Freshness: played in the last two days is a mild penalty
      // (recent history still belongs in the mix, just not all of
      // it), yesterday's mix is a strong one.
      final lastPlayed = taste.lastPlayedMs[song.videoId];
      if (lastPlayed != null) {
        final ageDays = (nowMs - lastPlayed) / Duration.millisecondsPerDay;
        if (ageDays < 2) value -= 0.8;
      }
      if (yesterdayIds.contains(song.videoId)) value -= 6.0;
      // Duration sanity: skip very short/long outliers when known.
      final duration = song.durationSeconds;
      if (duration != null &&
          duration > 0 &&
          (duration < 60 || duration > 900)) {
        value -= 2.0;
      }
      value += jitter(seed, song.videoId) * 1.8;
      return value;
    }

    final scored = pool.values.map((s) => (song: s, score: score(s))).toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return a.song.videoId.compareTo(b.song.videoId);
      });

    // Greedy pick with a per-artist cap; second pass relaxes the cap
    // so a small library still fills the mix.
    final picked = <SongItem>[];
    final pickedIds = <String>{};
    final artistCounts = <String, int>{};
    String primaryArtist(SongItem s) => s.artists.isEmpty
        ? 'unknown artist'
        : DjTasteProfile.normalizeArtist(s.artists.first.name);
    for (final cap in [artistCap, 1 << 30]) {
      for (final entry in scored) {
        if (picked.length >= limit) break;
        if (pickedIds.contains(entry.song.videoId)) continue;
        final artist = primaryArtist(entry.song);
        if ((artistCounts[artist] ?? 0) >= cap) continue;
        artistCounts[artist] = (artistCounts[artist] ?? 0) + 1;
        pickedIds.add(entry.song.videoId);
        picked.add(entry.song);
      }
      if (picked.length >= limit) break;
    }

    // Order: seeded shuffle so the mix does not read as a ranked
    // chart, with the strongest pick first as the opener.
    if (picked.length > 2) {
      final opener = picked.first;
      final rest = picked.skip(1).toList()
        ..sort(
          (a, b) => jitter(
            '$seed|order',
            a.videoId,
          ).compareTo(jitter('$seed|order', b.videoId)),
        );
      picked
        ..clear()
        ..add(opener)
        ..addAll(rest);
    }

    return DailyMixSnapshot(
      dateKey: key,
      songs: picked,
      mood: mood,
      source: offline
          ? DailyMixSource.offline
          : (isNewUser ? DailyMixSource.popular : DailyMixSource.personalised),
      refreshNonce: refreshNonce,
      generatedAtMs: nowMs,
    );
  }
}
