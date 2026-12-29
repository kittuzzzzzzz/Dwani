import 'dart:math';

/// How the sleep timer decides when playback should stop.
enum SleepTimerMode {
  /// No sleep timer is armed.
  off,

  /// Stop after a fixed duration from when the timer was set.
  duration,

  /// Stop when the current track finishes. A manual skip cancels this
  /// mode: skipping means the user wants to keep listening.
  endOfTrack,
}

/// Pure sleep-timer decisions, kept separate from the player provider so
/// the fade curve and mode semantics can be unit-tested without audio.
abstract final class SleepTimerLogic {
  /// Fade durations offered in the sleep timer sheet. Zero means the
  /// timer stops playback abruptly, as it did before fade-out existed.
  static const List<int> fadeChoiceSeconds = [0, 10, 30, 60];

  static const int defaultFadeSeconds = 30;

  /// The end-of-track fade is capped so "stop after this song" never
  /// turns the last minute of a song into a long fade.
  static const Duration maxEndOfTrackFade = Duration(seconds: 10);

  /// Gain multiplier (0..1) for the sleep fade.
  ///
  /// [remaining] is the time left before the timer stops playback and
  /// [fadeDuration] is the configured fade window. Outside the window
  /// the gain is 1; inside it follows a raised-cosine curve, which
  /// starts and ends gently instead of dropping linearly.
  static double fadeGain({
    required Duration remaining,
    required Duration fadeDuration,
  }) {
    if (fadeDuration <= Duration.zero) {
      return remaining <= Duration.zero ? 0.0 : 1.0;
    }
    if (remaining >= fadeDuration) return 1.0;
    if (remaining <= Duration.zero) return 0.0;
    final progress =
        1.0 - remaining.inMilliseconds / fadeDuration.inMilliseconds;
    return 0.5 * (1.0 + cos(pi * progress.clamp(0.0, 1.0)));
  }

  /// Whether the fade should be running for a duration timer.
  static bool shouldFade({
    required Duration remaining,
    required Duration fadeDuration,
  }) {
    return fadeDuration > Duration.zero &&
        remaining > Duration.zero &&
        remaining <= fadeDuration;
  }

  /// Effective fade window for "stop after this song".
  static Duration endOfTrackFadeDuration(Duration configured) {
    if (configured <= Duration.zero) return Duration.zero;
    return configured > maxEndOfTrackFade ? maxEndOfTrackFade : configured;
  }

  /// Whether track completion should stop playback instead of advancing,
  /// repeating, crossfading, or appending autoplay radio tracks.
  static bool shouldStopAtTrackEnd(SleepTimerMode mode) {
    return mode == SleepTimerMode.endOfTrack;
  }

  /// Whether a manual skip / new-track start cancels the armed mode.
  /// Duration timers survive track changes (they only cancel if the
  /// user intervenes while the fade is already running, which the
  /// provider handles separately).
  static bool manualTrackChangeCancels(SleepTimerMode mode) {
    return mode == SleepTimerMode.endOfTrack;
  }
}
