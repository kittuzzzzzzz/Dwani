import '../models/music_models.dart';
import 'playlist_import.dart';

/// Why a stream failed, in user-meaningful buckets. The raw engine /
/// resolver errors are too varied (HTTP codes, ExoPlayer strings,
/// InnerTube playability reasons) to show directly, but they classify
/// well enough to pick the right recovery and message.
enum StreamFailureKind {
  /// No connection / Offline Mode — retrying other clients won't help.
  offline,

  /// Socket/timeout/DNS style failures — a re-resolve may succeed.
  network,

  /// The track itself cannot be played from this source (region or
  /// age restriction, private/removed, no formats). An alternate
  /// upload of the same song is the useful fallback.
  unplayable,

  /// Signed stream URL expired or was rejected (403/410). A fresh
  /// resolve (cache invalidated) is the fix.
  expired,

  unknown,
}

abstract final class StreamRecoveryPolicy {
  /// Whole resolver chain budget. Individual InnerTube/explode clients
  /// have their own shorter timeouts; this caps the sequential chain
  /// so a song cannot spin forever.
  static const Duration resolverTimeout = Duration(seconds: 45);

  /// Alternate-upload search budget.
  static const Duration alternateSearchTimeout = Duration(seconds: 12);

  /// Loading/buffering with no position or buffer progress for this
  /// long triggers one silent re-resolve.
  static const Duration stallThreshold = Duration(seconds: 20);

  static const int maxRecoveryAttempts = 4;

  /// Stop auto-skipping after this many consecutive unplayable tracks
  /// so a broken queue/network cannot burn through the whole list.
  static const int maxConsecutiveAutoSkips = 5;

  static const Duration autoSkipDelay = Duration(milliseconds: 2500);

  static StreamFailureKind classify(Object? error, {bool offline = false}) {
    if (offline) return StreamFailureKind.offline;
    final text = (error?.toString() ?? '').toLowerCase();
    if (text.isEmpty) return StreamFailureKind.unknown;
    if (text.contains('403') ||
        text.contains('410') ||
        text.contains('expired') ||
        text.contains('signature') ||
        text.contains('invalid_grant')) {
      return StreamFailureKind.expired;
    }
    if (text.contains('socket') ||
        text.contains('timeout') ||
        text.contains('timed out') ||
        text.contains('network') ||
        text.contains('connection') ||
        text.contains('dns') ||
        text.contains('host lookup') ||
        text.contains('unreachable')) {
      return StreamFailureKind.network;
    }
    if (text.contains('no playable') ||
        text.contains('unplayable') ||
        text.contains('not available') ||
        text.contains('private') ||
        text.contains('removed') ||
        text.contains('region') ||
        text.contains('age') ||
        text.contains('login required') ||
        text.contains('sign in to confirm') ||
        text.contains('copyright') ||
        text.contains('blocked')) {
      return StreamFailureKind.unplayable;
    }
    return StreamFailureKind.unknown;
  }

  static String failureMessage(
    String title,
    StreamFailureKind kind, {
    bool autoSkipping = false,
  }) {
    final base = switch (kind) {
      StreamFailureKind.offline =>
        '"$title" is not downloaded. Connect to the internet or turn '
            'off Offline Mode to stream it.',
      StreamFailureKind.network =>
        'Network problem streaming "$title". Tap retry or skip.',
      StreamFailureKind.unplayable =>
        '"$title" is not available to stream. Tap retry or skip.',
      StreamFailureKind.expired ||
      StreamFailureKind.unknown =>
        'Unable to stream "$title". Tap retry or skip.',
    };
    if (!autoSkipping) return base;
    return 'Unable to stream "$title". Skipping to the next song…';
  }

  static bool shouldAutoSkip({
    required bool hasNext,
    required int consecutiveFailures,
    required bool wantsPlayback,
    required bool sleepEndOfSong,
    required StreamFailureKind kind,
  }) {
    if (!hasNext || !wantsPlayback || sleepEndOfSong) return false;
    if (kind == StreamFailureKind.offline) return false;
    return consecutiveFailures < maxConsecutiveAutoSkips;
  }

  /// Position to resume at after a mid-track recovery. Restarting
  /// from 0:00 on every hiccup was the old behaviour; only resume
  /// when meaningfully into the track and not at its tail.
  static Duration resumePosition(Duration saved, Duration duration) {
    if (saved < const Duration(seconds: 3)) return Duration.zero;
    if (duration > Duration.zero &&
        duration - saved < const Duration(seconds: 5)) {
      return Duration.zero;
    }
    return saved;
  }

  /// Pick an alternate upload of the same song from search results,
  /// using the playlist-import matcher. Only medium-or-better matches
  /// with a different videoId qualify — playing a wrong song is worse
  /// than failing honestly.
  static SongItem? pickAlternateCandidate(
    SongItem song,
    List<SongItem> candidates, {
    required Set<String> triedVideoIds,
  }) {
    final fresh = candidates
        .where((c) =>
            c.videoId.isNotEmpty &&
            c.videoId != song.videoId &&
            !triedVideoIds.contains(c.videoId))
        .toList();
    if (fresh.isEmpty) return null;
    final match = PlaylistImportMatcher.match(
      ImportSourceTrack(
        sourceId: song.videoId,
        title: song.title,
        artists: song.artistText,
        album: song.album?.name ?? '',
        durationSeconds: song.durationSeconds,
      ),
      fresh,
    );
    if (match.confidence == MatchConfidence.none) return null;
    return match.best;
  }

  /// Strip URLs (signed stream URLs carry tokens) from anything that
  /// might reach a log.
  static String redactForLog(Object? error) {
    var text = error?.toString() ?? '';
    text = text.replaceAll(RegExp(r'https?://\S+'), '<url>');
    if (text.length > 200) text = '${text.substring(0, 200)}…';
    return text;
  }
}
