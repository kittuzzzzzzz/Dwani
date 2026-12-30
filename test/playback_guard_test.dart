import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/playback_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlaybackGuardPolicy.shouldResumeAfterInterruption', () {
    test('resumes when interruption paused a wanted track', () {
      expect(
        PlaybackGuardPolicy.shouldResumeAfterInterruption(
          pausedByInterruption: true,
          wantsPlayback: true,
          userPausedDuringInterruption: false,
          hasTrack: true,
        ),
        isTrue,
      );
    });

    test('never resumes over a deliberate pause during the call', () {
      expect(
        PlaybackGuardPolicy.shouldResumeAfterInterruption(
          pausedByInterruption: true,
          wantsPlayback: true,
          userPausedDuringInterruption: true,
          hasTrack: true,
        ),
        isFalse,
      );
      expect(
        PlaybackGuardPolicy.shouldResumeAfterInterruption(
          pausedByInterruption: true,
          wantsPlayback: false,
          userPausedDuringInterruption: false,
          hasTrack: true,
        ),
        isFalse,
      );
      expect(
        PlaybackGuardPolicy.shouldResumeAfterInterruption(
          pausedByInterruption: false,
          wantsPlayback: true,
          userPausedDuringInterruption: false,
          hasTrack: true,
        ),
        isFalse,
      );
    });
  });

  group('PlaybackGuardPolicy watchdog', () {
    bool resume({
      int attempts = 0,
      bool wants = true,
      bool playing = false,
      bool loading = false,
      bool crossfading = false,
      bool interruption = false,
      bool error = false,
      bool track = true,
      bool nearEnd = false,
    }) {
      return PlaybackGuardPolicy.shouldWatchdogResume(
        attemptsSoFar: attempts,
        wantsPlayback: wants,
        isPlaying: playing,
        isLoading: loading,
        isCrossfading: crossfading,
        pausedByInterruption: interruption,
        hasError: error,
        hasTrack: track,
        nearTrackEnd: nearEnd,
      );
    }

    test('resumes an unexpected mid-track pause', () {
      expect(resume(), isTrue);
    });

    test('respects manual pause, loading, crossfade, error, track end', () {
      expect(resume(wants: false), isFalse);
      expect(resume(playing: true), isFalse);
      expect(resume(loading: true), isFalse);
      expect(resume(crossfading: true), isFalse);
      expect(resume(interruption: true), isFalse);
      expect(resume(error: true), isFalse);
      expect(resume(track: false), isFalse);
      expect(resume(nearEnd: true), isFalse);
    });

    test('attempts are bounded with backoff', () {
      expect(resume(attempts: PlaybackGuardPolicy.maxWatchdogAttempts - 1),
          isTrue);
      expect(resume(attempts: PlaybackGuardPolicy.maxWatchdogAttempts),
          isFalse);
      expect(
        PlaybackGuardPolicy.watchdogDelayForAttempt(1),
        lessThan(PlaybackGuardPolicy.watchdogDelayForAttempt(2)),
      );
      expect(
        PlaybackGuardPolicy.watchdogDelayForAttempt(2),
        lessThan(PlaybackGuardPolicy.watchdogDelayForAttempt(3)),
      );
    });

    test('crossfade failure restores outgoing only when wanted', () {
      expect(
        PlaybackGuardPolicy.shouldRestoreOutgoingOnCrossfadeFailure(
          outgoingExists: true,
          wantsPlayback: true,
          hasOutgoingIndex: true,
        ),
        isTrue,
      );
      expect(
        PlaybackGuardPolicy.shouldRestoreOutgoingOnCrossfadeFailure(
          outgoingExists: true,
          wantsPlayback: false,
          hasOutgoingIndex: true,
        ),
        isFalse,
      );
      expect(
        PlaybackGuardPolicy.shouldRestoreOutgoingOnCrossfadeFailure(
          outgoingExists: false,
          wantsPlayback: true,
          hasOutgoingIndex: true,
        ),
        isFalse,
      );
    });
  });

  group('DwaniPlayerProvider auto-pause defence', () {
    late DwaniPlayerProvider player;

    const song = SongItem(
      videoId: '1',
      title: 'One',
      artists: [],
      thumbnailUrl: '',
      durationSeconds: 300,
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      player = DwaniPlayerProvider(library: library, settings: settings);
      player.debugSetQueue([song], currentIndex: 0);
      player.debugSetPlaybackState(
        isPlaying: true,
        isLoading: false,
        position: const Duration(minutes: 1),
        duration: const Duration(minutes: 5),
      );
    });

    tearDown(() => player.dispose());

    test('interruption pause keeps intent and unknown-end resumes',
        () async {
      player.debugSimulateInterruption(begin: true, unknown: true);
      await Future<void>.delayed(Duration.zero);
      expect(player.debugPausedByAudioFocus, isTrue);
      // Intent must survive: clearing it was the stuck-paused bug.
      expect(player.debugWantsPlayback, isTrue);
      expect(player.lastPauseReason, PlaybackPauseReason.interruption);

      player.debugSimulateInterruption(begin: false, unknown: true);
      await Future<void>.delayed(Duration.zero);
      expect(player.debugPausedByAudioFocus, isFalse);
      expect(player.debugWantsPlayback, isTrue);
      expect(player.lastPauseReason, PlaybackPauseReason.watchdogResume);
    });

    test('manual pause during interruption blocks auto-resume', () async {
      player.debugSimulateInterruption(begin: true);
      await Future<void>.delayed(Duration.zero);
      await player.pauseIfPlaying();
      expect(player.debugWantsPlayback, isFalse);

      player.debugSimulateInterruption(begin: false);
      await Future<void>.delayed(Duration.zero);
      expect(player.debugWantsPlayback, isFalse);
      expect(player.lastPauseReason, PlaybackPauseReason.user);
    });

    test('unexpected external pause is watchdog-resumed, bounded',
        () async {
      player.debugWatchdogDelayOverride = const Duration(milliseconds: 10);
      // Engine stays paused: watchdog must retry, then stop at cap.
      player.debugResumeOverride = () async {};
      player.debugSimulateExternalPause();
      expect(player.lastPauseReason, PlaybackPauseReason.external);
      // Engine never actually starts in the test env, so attempts
      // accumulate — but only up to the policy cap.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(
        player.debugWatchdogResumeAttempts,
        PlaybackGuardPolicy.maxWatchdogAttempts,
      );
      expect(player.debugWantsPlayback, isTrue);
    });

    test('watchdog never fights a manual pause', () async {
      player.debugWatchdogDelayOverride = const Duration(milliseconds: 10);
      await player.pauseIfPlaying();
      player.debugSimulateExternalPause();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(player.debugWatchdogResumeAttempts, 0);
      expect(player.lastPauseReason, PlaybackPauseReason.user);
    });
  });
}
