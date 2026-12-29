import 'dart:convert';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/loudness_normalization.dart';
import 'package:dwani_music/services/ytmusic_service.dart';

const _loud = SongItem(
  videoId: 'loud1',
  title: 'Loud Song',
  artists: [],
  thumbnailUrl: '',
  durationSeconds: 200,
);
const _quiet = SongItem(
  videoId: 'quiet1',
  title: 'Quiet Song',
  artists: [],
  thumbnailUrl: '',
  durationSeconds: 200,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('gain math', () {
    test('loud track is attenuated to the reference', () {
      // 6 dB above reference -> -6 dB gain -> ~0.5x amplitude.
      expect(LoudnessNormalization.gainDbFor(6.0, enabled: true), -6.0);
      expect(
        LoudnessNormalization.gainFor(6.0, enabled: true),
        closeTo(0.501, 0.001),
      );
      expect(LoudnessNormalization.gainDbFor(0.0, enabled: true), 0.0);
    });

    test('quiet track gets a limited boost', () {
      expect(LoudnessNormalization.gainDbFor(-4.0, enabled: true), 4.0);
      // Boost is capped even for a very quiet track.
      expect(
        LoudnessNormalization.gainDbFor(-20.0, enabled: true),
        LoudnessNormalization.maxBoostDb,
      );
    });

    test('attenuation is clamped for extreme metadata', () {
      expect(
        LoudnessNormalization.gainDbFor(30.0, enabled: true),
        LoudnessNormalization.maxAttenuationDb,
      );
    });

    test('missing or implausible metadata means no change', () {
      for (final value in <double?>[
        null,
        double.nan,
        double.infinity,
        100.0,
        -100.0,
      ]) {
        expect(
          LoudnessNormalization.gainDbFor(value, enabled: true),
          0.0,
          reason: 'loudness $value must not normalize',
        );
        expect(LoudnessNormalization.gainFor(value, enabled: true), 1.0);
      }
    });

    test('toggle off means no change', () {
      expect(LoudnessNormalization.gainDbFor(6.0, enabled: false), 0.0);
      expect(LoudnessNormalization.gainFor(-4.0, enabled: false), 1.0);
    });

    test('target shifts the whole library, balance preserved', () {
      expect(
        LoudnessNormalization.gainDbFor(
          6.0,
          enabled: true,
          target: LoudnessTarget.quiet,
        ),
        -9.0,
      );
      expect(
        LoudnessNormalization.gainDbFor(
          6.0,
          enabled: true,
          target: LoudnessTarget.loud,
        ),
        -3.0,
      );
      // Same 6 dB gap between tracks at every target (inside the
      // clamp bounds, so no target distorts the balance).
      for (final target in LoudnessTarget.values) {
        final gap =
            LoudnessNormalization.gainDbFor(
              4.0,
              enabled: true,
              target: target,
            ) -
            LoudnessNormalization.gainDbFor(
              -2.0,
              enabled: true,
              target: target,
            );
        expect(gap, -6.0);
      }
    });

    test('dB and linear conversions round-trip', () {
      expect(LoudnessNormalization.dbToLinear(0), 1.0);
      expect(LoudnessNormalization.dbToLinear(-6), closeTo(0.501, 0.001));
      expect(
        LoudnessNormalization.linearToDb(LoudnessNormalization.dbToLinear(3.5)),
        closeTo(3.5, 0.0001),
      );
    });

    test('parse accepts numbers and suffixed strings, rejects junk', () {
      expect(LoudnessNormalization.parseLoudnessDb(3.25), 3.25);
      expect(LoudnessNormalization.parseLoudnessDb('-2.5'), -2.5);
      expect(LoudnessNormalization.parseLoudnessDb('-3.2 dB'), -3.2);
      expect(LoudnessNormalization.parseLoudnessDb('loud'), isNull);
      expect(LoudnessNormalization.parseLoudnessDb(null), isNull);
      expect(LoudnessNormalization.parseLoudnessDb(999), isNull);
    });
  });

  group('volume composition', () {
    test('user x sleep fade x normalization multiply together', () {
      final composed = LoudnessNormalization.composeVolume(
        userVolume: 0.8,
        sleepFadeGain: 0.5,
        normalizationGainDb: -6.0,
      );
      expect(composed, closeTo(0.8 * 0.5 * pow(10, -6 / 20), 0.0001));
    });

    test('quiet-track boost fills headroom but never clips past 1.0', () {
      // Full user volume: boost cannot exceed full scale.
      expect(
        LoudnessNormalization.composeVolume(
          userVolume: 1.0,
          sleepFadeGain: 1.0,
          normalizationGainDb: 6.0,
        ),
        1.0,
      );
      // Half user volume: boost applies within the headroom.
      expect(
        LoudnessNormalization.composeVolume(
          userVolume: 0.5,
          sleepFadeGain: 1.0,
          normalizationGainDb: 4.0,
        ),
        closeTo(0.5 * pow(10, 4 / 20), 0.0001),
      );
    });
  });

  group('loudness cache', () {
    test('persists, reloads, and ignores implausible values', () async {
      SharedPreferences.setMockInitialValues({});
      final cache = LoudnessCache();
      await cache.load();
      expect(await cache.remember('a', 5.5), isTrue);
      expect(await cache.remember('a', 5.5), isFalse); // unchanged
      expect(await cache.remember('b', 999), isFalse);
      expect(await cache.remember('', 3.0), isFalse);
      expect(cache['a'], 5.5);
      expect(cache['b'], isNull);

      final reloaded = LoudnessCache();
      await reloaded.load();
      expect(reloaded['a'], 5.5);
    });

    test('corrupt entries are skipped, good ones survive', () async {
      SharedPreferences.setMockInitialValues({
        LoudnessCache.prefsKey: jsonEncode({
          'good': -2.0,
          'bad-type': 'loud',
          'bad-range': 500,
          'also-good': '3.5',
        }),
      });
      final cache = LoudnessCache();
      await cache.load();
      expect(cache['good'], -2.0);
      expect(cache['also-good'], 3.5);
      expect(cache['bad-type'], isNull);
      expect(cache['bad-range'], isNull);
      expect(cache.length, 2);
    });

    test('wholly corrupt cache loads empty instead of crashing', () async {
      SharedPreferences.setMockInitialValues({
        LoudnessCache.prefsKey: 'not json {',
      });
      final cache = LoudnessCache();
      await cache.load();
      expect(cache.length, 0);
      expect(cache.isLoaded, isTrue);
    });

    test('cache is bounded, oldest evicted first', () async {
      SharedPreferences.setMockInitialValues({});
      final cache = LoudnessCache();
      await cache.load();
      for (var i = 0; i < LoudnessCache.maxEntries + 5; i++) {
        await cache.remember('song$i', 1.0);
      }
      expect(cache.length, LoudnessCache.maxEntries);
      expect(cache['song0'], isNull);
      expect(cache['song${LoudnessCache.maxEntries + 4}'], 1.0);
    });
  });

  group('settings', () {
    test('normalize defaults on, balanced; persists choices', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.normalizeVolumeEnabled, isTrue);
      expect(settings.loudnessTarget, LoudnessTarget.balanced);

      await settings.setNormalizeVolumeEnabled(false);
      await settings.setLoudnessTarget(LoudnessTarget.quiet);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.normalizeVolumeEnabled, isFalse);
      expect(reloaded.loudnessTarget, LoudnessTarget.quiet);
    });
  });

  group('player integration', () {
    late DwaniSettingsProvider settings;
    late DwaniLibraryProvider library;
    late DwaniPlayerProvider player;

    // Plain tests (real async) on the Linux fallback engine with mocked
    // audioplayers channels, mirroring the stream-recovery tests.
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues({});
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      AudioPlayer.preparationTimeout = const Duration(milliseconds: 50);
      const apGlobal = MethodChannel('xyz.luan/audioplayers.global');
      const apMain = MethodChannel('xyz.luan/audioplayers');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(apGlobal, (_) async => null);
      messenger.setMockMethodCallHandler(apMain, (call) async {
        final args = call.arguments as Map<Object?, Object?>?;
        final playerId = args?['playerId'] as String?;
        if (call.method == 'setSourceUrl' && playerId != null) {
          Future<void>.microtask(() {
            messenger.handlePlatformMessage(
              'xyz.luan/audioplayers/events/$playerId',
              const StandardMethodCodec().encodeSuccessEnvelope(
                <String, Object?>{'event': 'audio.onPrepared', 'value': true},
              ),
              (_) {},
            );
          });
        } else if (call.method == 'getCurrentPosition' ||
            call.method == 'getDuration') {
          return 0;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(apGlobal, null);
        messenger.setMockMethodCallHandler(apMain, null);
        debugDefaultTargetPlatformOverride = null;
      });

      SharedPreferences.setMockInitialValues({});
      settings = DwaniSettingsProvider();
      library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      player = DwaniPlayerProvider(library: library, settings: settings);
      // Not disposed: fallback-player dispose is async and races the
      // mock-channel teardown (same approach as the recovery tests).
    });

    void resolveWith(double? loudnessDb) {
      player.debugStreamResolver =
          (
            vid, {
            required quality,
            required forceRefresh,
            required excludeClients,
          }) async => AudioStreamInfo(
            url: 'https://example.com/track.m4a',
            headers: const {},
            mimeType: 'audio/mp4',
            loudnessDb: loudnessDb,
          );
    }

    Future<void> settleRamp() =>
        Future<void>.delayed(const Duration(milliseconds: 550));

    test('stream loudness attenuates a loud track and is learned', () async {
      resolveWith(6.0);
      await player.playSong(_loud, autoFetchRadio: false);
      await settleRamp();

      expect(player.currentLoudnessDb, 6.0);
      expect(player.normalizationGainDb, -6.0);
      expect(player.debugAppliedNormGainDb, closeTo(-6.0, 0.01));
      // User volume 1.0 x no sleep fade x -6 dB.
      expect(player.debugEffectiveVolume, closeTo(0.501, 0.001));
      expect(player.volume, 1.0); // user volume never mutated

      // Learned for offline/repeat plays.
      final prefs = await SharedPreferences.getInstance();
      final cached = jsonDecode(prefs.getString(LoudnessCache.prefsKey)!);
      expect((cached as Map)['loud1'], 6.0);
    });

    test('quiet track boosts within headroom; toggle off restores', () async {
      await player.setVolume(0.5);
      resolveWith(-4.0);
      await player.playSong(_quiet, autoFetchRadio: false);
      await settleRamp();
      expect(player.normalizationGainDb, 4.0);
      expect(
        player.debugEffectiveVolume,
        closeTo(0.5 * pow(10, 4 / 20), 0.001),
      );

      // Toggling off mid-track ramps back to the plain user volume
      // without a restart.
      await settings.setNormalizeVolumeEnabled(false);
      await settleRamp();
      expect(player.normalizationGainDb, 0.0);
      expect(player.debugAppliedNormGainDb, closeTo(0.0, 0.01));
      expect(player.debugEffectiveVolume, closeTo(0.5, 0.001));
    });

    test('no metadata means no normalization', () async {
      resolveWith(null);
      await player.playSong(_loud, autoFetchRadio: false);
      await settleRamp();
      expect(player.currentLoudnessDb, isNull);
      expect(player.normalizationGainDb, 0.0);
      expect(player.debugEffectiveVolume, 1.0);
    });

    test('cached loudness applies from track start (offline path)', () async {
      SharedPreferences.setMockInitialValues({
        LoudnessCache.prefsKey: jsonEncode({'loud1': 6.0}),
      });
      // Fresh providers so the player cache loads the seeded value.
      final s2 = DwaniSettingsProvider();
      final l2 = DwaniLibraryProvider();
      await s2.load();
      await l2.load();
      final p2 = DwaniPlayerProvider(library: l2, settings: s2);
      // Let the constructor cache load finish.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      p2.debugStreamResolver =
          (
            vid, {
            required quality,
            required forceRefresh,
            required excludeClients,
          }) async => const AudioStreamInfo(
            url: 'https://example.com/loud.m4a',
            headers: {},
            mimeType: 'audio/mp4',
            // No loudness in this resolve: cache alone must drive the gain.
          );
      await p2.playSong(_loud, autoFetchRadio: false);
      expect(p2.currentLoudnessDb, 6.0);
      expect(p2.debugAppliedNormGainDb, -6.0);
      expect(p2.debugEffectiveVolume, closeTo(0.501, 0.001));
    });
  });
}
