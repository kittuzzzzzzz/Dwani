import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolveNextIndex / shuffle semantics', () {
    test('single-song shuffle queue has no next with repeat off', () {
      expect(
        DwaniPlayerProvider.resolveNextIndex(
          queueLength: 1,
          currentIndex: 0,
          shuffle: true,
          repeatMode: DwaniRepeatMode.off,
        ),
        isNull,
      );
    });

    test('single-song shuffle queue replays with repeat all', () {
      expect(
        DwaniPlayerProvider.resolveNextIndex(
          queueLength: 1,
          currentIndex: 0,
          shuffle: true,
          repeatMode: DwaniRepeatMode.all,
        ),
        0,
      );
    });

    test('shuffle never picks the current track', () {
      for (var seed = 0; seed < 50; seed++) {
        final next = DwaniPlayerProvider.resolveNextIndex(
          queueLength: 5,
          currentIndex: 2,
          shuffle: true,
          repeatMode: DwaniRepeatMode.off,
          random: Random(seed),
        );
        expect(next, isNotNull);
        expect(next, isNot(2));
        expect(next, inInclusiveRange(0, 4));
      }
    });

    test('sequential next, end of queue, and repeat all wrap', () {
      expect(
        DwaniPlayerProvider.resolveNextIndex(
          queueLength: 3,
          currentIndex: 0,
          shuffle: false,
          repeatMode: DwaniRepeatMode.off,
        ),
        1,
      );
      expect(
        DwaniPlayerProvider.resolveNextIndex(
          queueLength: 3,
          currentIndex: 2,
          shuffle: false,
          repeatMode: DwaniRepeatMode.off,
        ),
        isNull,
      );
      expect(
        DwaniPlayerProvider.resolveNextIndex(
          queueLength: 3,
          currentIndex: 2,
          shuffle: false,
          repeatMode: DwaniRepeatMode.all,
        ),
        0,
      );
      expect(
        DwaniPlayerProvider.resolveNextIndex(
          queueLength: 0,
          currentIndex: -1,
          shuffle: true,
          repeatMode: DwaniRepeatMode.all,
        ),
        isNull,
      );
    });
  });

  group('hasNext matches next-index resolution', () {
    late DwaniPlayerProvider player;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      player = DwaniPlayerProvider(library: library, settings: settings);
    });

    tearDown(() => player.dispose());

    const s1 = SongItem(
      videoId: '1',
      title: 'One',
      artists: [],
      thumbnailUrl: '',
    );
    const s2 = SongItem(
      videoId: '2',
      title: 'Two',
      artists: [],
      thumbnailUrl: '',
    );

    test('shuffle with one song: hasNext false so autoplay can append', () {
      player.debugSetQueue([s1], currentIndex: 0);
      player.toggleShuffle();
      expect(player.shuffle, isTrue);
      expect(player.hasNext, isFalse);
    });

    test('shuffle with two songs: hasNext true', () {
      player.debugSetQueue([s1, s2], currentIndex: 0);
      player.toggleShuffle();
      expect(player.hasNext, isTrue);
    });

    test('last track repeat off: hasNext false; repeat all: true', () {
      player.debugSetQueue([s1, s2], currentIndex: 1);
      expect(player.hasNext, isFalse);
      player.cycleRepeatMode(); // off -> all
      expect(player.repeatMode, DwaniRepeatMode.all);
      expect(player.hasNext, isTrue);
    });
  });

  group('pause intent during loading', () {
    late DwaniPlayerProvider player;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      player = DwaniPlayerProvider(library: library, settings: settings);
      const s1 = SongItem(
        videoId: '1',
        title: 'One',
        artists: [],
        thumbnailUrl: '',
      );
      player.debugSetQueue([s1], currentIndex: 0);
      // Simulate an in-flight track load.
      player.debugSimulateFallbackComplete(isLoading: true);
    });

    tearDown(() => player.dispose());

    test(
      'toggle during loading flips intent instead of being ignored',
      () async {
        expect(player.debugWantsPlayback, isTrue);
        await player.togglePlayPause();
        expect(player.debugWantsPlayback, isFalse);
        await player.togglePlayPause();
        expect(player.debugWantsPlayback, isTrue);
      },
    );

    test('pauseIfPlaying during loading records pause intent', () async {
      await player.pauseIfPlaying();
      expect(player.debugWantsPlayback, isFalse);
    });

    test('stopPlayback during loading records stop intent', () async {
      await player.stopPlayback();
      expect(player.debugWantsPlayback, isFalse);
      expect(player.isLoading, isFalse);
      expect(player.isPlaying, isFalse);
    });
  });
}
