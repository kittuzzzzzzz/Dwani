/// Pure policy for "songs auto-paused in the middle" defence.
///
/// The player provider owns the timers and platform players; this file
/// owns the decisions so they can be unit-tested without a device:
///
/// * an audio-focus interruption (call, another app) pauses playback
///   but must NOT clear the user's play intent, and playback resumes
///   when the interruption ends — for every interruption type,
///   including `unknown`, which previously never resumed;
/// * a pause nobody asked for (system audio-focus loss that bypasses
///   the interruption stream, OEM battery management, a stray media
///   button) is detected while intent is still "playing" and resumed
///   a bounded number of times;
/// * a crossfade whose incoming track fails restores the outgoing
///   track instead of stopping the song that was still playing.
enum PlaybackPauseReason {
  user,
  interruption,
  becomingNoisy,
  sleepTimer,
  streamError,
  external,
  stop,
  backgroundDisabled,
  trackComplete,
  watchdogResume,
}

extension PlaybackPauseReasonLabel on PlaybackPauseReason {
  String get label => switch (this) {
        PlaybackPauseReason.user => 'Paused by you',
        PlaybackPauseReason.interruption =>
          'Paused by a call or another app',
        PlaybackPauseReason.becomingNoisy =>
          'Paused when headphones disconnected',
        PlaybackPauseReason.sleepTimer => 'Paused by sleep timer',
        PlaybackPauseReason.streamError => 'Stopped by a stream error',
        PlaybackPauseReason.external =>
          'Paused by the system (auto-resume attempted)',
        PlaybackPauseReason.stop => 'Stopped',
        PlaybackPauseReason.backgroundDisabled =>
          'Paused in background (background play off)',
        PlaybackPauseReason.trackComplete => 'Queue finished',
        PlaybackPauseReason.watchdogResume => 'Auto-resumed after a pause',
      };
}

abstract final class PlaybackGuardPolicy {
  /// Bounded auto-resume attempts per unexpected-pause episode. The
  /// counter resets as soon as playback is actually running again,
  /// so a later, separate episode gets a fresh budget.
  static const int maxWatchdogAttempts = 3;

  /// Backoff before each watchdog attempt (attempt is 1-based). The
  /// first delay also gives stream-recovery/error handling time to
  /// claim the pause (setting an error message) before we resume
  /// into a dead stream.
  static Duration watchdogDelayForAttempt(int attempt) {
    return switch (attempt) {
      <= 1 => const Duration(seconds: 2),
      2 => const Duration(seconds: 5),
      _ => const Duration(seconds: 10),
    };
  }

  /// Resume after an interruption ends only when the interruption is
  /// what paused us, the user still wants playback, and they did not
  /// deliberately pause during the interruption.
  static bool shouldResumeAfterInterruption({
    required bool pausedByInterruption,
    required bool wantsPlayback,
    required bool userPausedDuringInterruption,
    required bool hasTrack,
  }) {
    return pausedByInterruption &&
        wantsPlayback &&
        !userPausedDuringInterruption &&
        hasTrack;
  }

  /// A pause is "unexpected" when intent is playing, nothing in the
  /// app asked for a pause, and the track is not simply over.
  static bool isUnexpectedPause({
    required bool wantsPlayback,
    required bool isPlaying,
    required bool isLoading,
    required bool isCrossfading,
    required bool pausedByInterruption,
    required bool hasError,
    required bool hasTrack,
    required bool nearTrackEnd,
  }) {
    return wantsPlayback &&
        !isPlaying &&
        !isLoading &&
        !isCrossfading &&
        !pausedByInterruption &&
        !hasError &&
        hasTrack &&
        !nearTrackEnd;
  }

  static bool shouldWatchdogResume({
    required int attemptsSoFar,
    required bool wantsPlayback,
    required bool isPlaying,
    required bool isLoading,
    required bool isCrossfading,
    required bool pausedByInterruption,
    required bool hasError,
    required bool hasTrack,
    required bool nearTrackEnd,
  }) {
    return attemptsSoFar < maxWatchdogAttempts &&
        isUnexpectedPause(
          wantsPlayback: wantsPlayback,
          isPlaying: isPlaying,
          isLoading: isLoading,
          isCrossfading: isCrossfading,
          pausedByInterruption: pausedByInterruption,
          hasError: hasError,
          hasTrack: hasTrack,
          nearTrackEnd: nearTrackEnd,
        );
  }

  /// When a crossfade's incoming track fails terminally, the
  /// outgoing track is still loaded and (usually) still playing:
  /// restore it instead of leaving silence. Only when the user
  /// still wants playback — a pause during the crossfade wins.
  static bool shouldRestoreOutgoingOnCrossfadeFailure({
    required bool outgoingExists,
    required bool wantsPlayback,
    required bool hasOutgoingIndex,
  }) {
    return outgoingExists && wantsPlayback && hasOutgoingIndex;
  }
}
