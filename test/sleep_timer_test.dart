import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/sleep_timer.dart';

const _s1 = SongItem(
  videoId: '1',
  title: 'One',
  artists: [],
  thumbnailUrl: '',
  durationSeconds: 200,
);
const _s2 = SongItem(
  videoId: '2',
  title: 'Two',
  artists: [],
  thumbnailUrl: '',
  durationSeconds: 200,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SleepTimerLogic fade curve', () {
    test('gain is 1 outside the fade window and 0 at expiry', () {
      const fade = Duration(seconds: 30);
      expect(
        SleepTimerLogic.fadeGain(
          remaining: const Duration(minutes: 5),
          fadeDuration: fade,
        ),
        1.0,
      );
      expect(
        SleepTimerLogic.fadeGain(remaining: fade, fadeDuration: fade),
        closeTo(1.0, 0.001),
      );
      expect(
        SleepTimerLogic.fadeGain(remaining: Duration.zero, fadeDuration: fade),
        0.0,
      );
    });

    test('gain decreases monotonically through the window', () {
      const fade = Duration(seconds: 30);
      var previous = 1.0;
      for (var left = 30; left >= 0; left -= 3) {
        final gain = SleepTimerLogic.fadeGain(
          remaining: Duration(seconds: left),
          fadeDuration: fade,
        );
        expect(gain, lessThanOrEqualTo(previous + 0.0001));
        expect(gain, inInclusiveRange(0.0, 1.0));
        previous = gain;
      }
      // Raised-cosine midpoint is half gain.
      expect(
        SleepTimerLogic.fadeGain(
          remaining: const Duration(seconds: 15),
          fadeDuration: fade,
        ),
        closeTo(0.5, 0.001),
      );
    });

    test('fade off means abrupt stop', () {
      expect(
        SleepTimerLogic.fadeGain(
          remaining: const Duration(seconds: 5),
          fadeDuration: Duration.zero,
        ),
        1.0,
      );
      expect(
        SleepTimerLogic.shouldFade(
          remaining: const Duration(seconds: 5),
          fadeDuration: Duration.zero,
        ),
        isFalse,
      );
    });

    test('end-of-track fade is capped at 10 seconds', () {
      expect(
        SleepTimerLogic.endOfTrackFadeDuration(const Duration(seconds: 60)),
        const Duration(seconds: 10),
      );
      expect(
        SleepTimerLogic.endOfTrackFadeDuration(const Duration(seconds: 10)),
        const Duration(seconds: 10),
      );
      expect(
        SleepTimerLogic.endOfTrackFadeDuration(Duration.zero),
        Duration.zero,
      );
    });

    test('mode semantics: stop at end, manual skip cancels end-of-track', () {
      expect(
        SleepTimerLogic.shouldStopAtTrackEnd(SleepTimerMode.endOfTrack),
        isTrue,
      );
      expect(
        SleepTimerLogic.shouldStopAtTrackEnd(SleepTimerMode.duration),
        isFalse,
      );
      expect(
        SleepTimerLogic.manualTrackChangeCancels(SleepTimerMode.endOfTrack),
        isTrue,
      );
      expect(
        SleepTimerLogic.manualTrackChangeCancels(SleepTimerMode.duration),
        isFalse,
      );
    });
  });

  group('sleep fade setting', () {
    test('defaults to 30s, persists, and clamps', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.sleepFadeSeconds, 30);

      await settings.setSleepFadeSeconds(10);
      expect(settings.sleepFadeSeconds, 10);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.sleepFadeSeconds, 10);

      await settings.setSleepFadeSeconds(999);
      expect(settings.sleepFadeSeconds, 60);
      await settings.setSleepFadeSeconds(-5);
      expect(settings.sleepFadeSeconds, 0);
    });
  });

  group('sleep timer provider behaviour', () {
    late DwaniSettingsProvider settings;
    late DwaniLibraryProvider library;
    late DwaniPlayerProvider player;
    late DateTime fakeNow;

    Future<void> advance(WidgetTester tester, Duration step) async {
      fakeNow = fakeNow.add(step);
      await tester.pump(step);
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = DwaniSettingsProvider();
      library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      player = DwaniPlayerProvider(library: library, settings: settings);
      fakeNow = DateTime(2026, 12, 29, 22);
      player.debugNowOverride = () => fakeNow;
      player.debugSetQueue([_s1, _s2], currentIndex: 0);
    });

    tearDown(() => player.dispose());

    testWidgets('timer fades volume then expires and restores it', (
      tester,
    ) async {
      await settings.setSleepFadeSeconds(1);
      player.debugSetPlaybackState(isPlaying: true);
      player.setSleepTimer(const Duration(seconds: 2));
      expect(player.sleepTimerMode, SleepTimerMode.duration);
      expect(player.isSleepFading, isFalse);
      expect(player.debugSleepFadeGain, 1.0);

      // Enter the 1s fade window.
      await advance(tester, const Duration(milliseconds: 1200));
      expect(player.isSleepFading, isTrue);
      expect(player.debugSleepFadeGain, lessThan(1.0));
      expect(player.debugSleepFadeGain, greaterThan(0.0));

      // Expire: playback intent cleared, gain restored for next play,
      // and the user's own volume was never mutated.
      await advance(tester, const Duration(seconds: 1));
      expect(player.sleepTimerMode, SleepTimerMode.off);
      expect(player.sleepRemaining, isNull);
      expect(player.isSleepFading, isFalse);
      expect(player.debugSleepFadeGain, 1.0);
      expect(player.debugWantsPlayback, isFalse);
      expect(player.volume, 1.0);
    });

    testWidgets('pausing during the fade cancels timer and restores volume', (
      tester,
    ) async {
      await settings.setSleepFadeSeconds(1);
      player.debugSetPlaybackState(isPlaying: true);
      player.setSleepTimer(const Duration(seconds: 2));
      await advance(tester, const Duration(milliseconds: 1200));
      expect(player.isSleepFading, isTrue);

      await player.pauseIfPlaying();
      expect(player.sleepTimerMode, SleepTimerMode.off);
      expect(player.isSleepFading, isFalse);
      expect(player.debugSleepFadeGain, 1.0);
      expect(player.debugWantsPlayback, isFalse);

      // Nothing fires later.
      await advance(tester, const Duration(seconds: 3));
      expect(player.sleepTimerMode, SleepTimerMode.off);
      expect(player.debugSleepFadeGain, 1.0);
    });

    testWidgets('cancelling the timer during fade restores volume', (
      tester,
    ) async {
      await settings.setSleepFadeSeconds(1);
      player.debugSetPlaybackState(isPlaying: true);
      player.setSleepTimer(const Duration(seconds: 2));
      await advance(tester, const Duration(milliseconds: 1200));
      expect(player.isSleepFading, isTrue);

      player.setSleepTimer(null);
      expect(player.sleepTimerMode, SleepTimerMode.off);
      expect(player.isSleepFading, isFalse);
      expect(player.debugSleepFadeGain, 1.0);
      await advance(tester, const Duration(seconds: 2));
    });

    testWidgets('fade off expires abruptly with no gain change', (
      tester,
    ) async {
      await settings.setSleepFadeSeconds(0);
      player.debugSetPlaybackState(isPlaying: true);
      player.setSleepTimer(const Duration(seconds: 1));
      await advance(tester, const Duration(milliseconds: 500));
      expect(player.isSleepFading, isFalse);
      expect(player.debugSleepFadeGain, 1.0);
      await advance(tester, const Duration(seconds: 1));
      expect(player.sleepTimerMode, SleepTimerMode.off);
      expect(player.debugWantsPlayback, isFalse);
      expect(player.debugSleepFadeGain, 1.0);
    });

    testWidgets('stop after this song stops at completion, no advance', (
      tester,
    ) async {
      player.debugSetPlaybackState(isPlaying: true);
      player.setSleepTimerEndOfTrack();
      expect(player.stopAfterCurrentSong, isTrue);
      expect(player.sleepRemaining, isNull);

      player.debugSimulateFallbackComplete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(player.currentIndex, 0);
      expect(player.isPlaying, isFalse);
      expect(player.debugWantsPlayback, isFalse);
      expect(player.sleepTimerMode, SleepTimerMode.off);
      expect(player.debugSleepFadeGain, 1.0);
    });

    testWidgets('manual pause cancels stop-after-this-song', (tester) async {
      player.debugSetPlaybackState(isPlaying: true);
      player.setSleepTimerEndOfTrack();
      expect(player.stopAfterCurrentSong, isTrue);
      await player.pauseIfPlaying();
      expect(player.stopAfterCurrentSong, isFalse);
      expect(player.sleepTimerMode, SleepTimerMode.off);
    });

    testWidgets('duration timer survives pause before the fade starts', (
      tester,
    ) async {
      await settings.setSleepFadeSeconds(1);
      player.debugSetPlaybackState(isPlaying: true);
      player.setSleepTimer(const Duration(minutes: 10));
      await player.pauseIfPlaying();
      // Pausing early does not cancel a duration timer; it still
      // expires on schedule and keeps playback intent off.
      expect(player.sleepTimerMode, SleepTimerMode.duration);
      player.setSleepTimer(null);
      await advance(tester, const Duration(seconds: 1));
    });
  });
}
