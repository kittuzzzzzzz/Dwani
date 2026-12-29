import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/audio_pipeline.dart';
import 'package:dwani_music/services/loudness_normalization.dart';
import 'package:dwani_music/services/sleep_timer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('pipeline chain', () {
    test('stages are in signal order', () {
      expect(
        audioPipelineStages.map((s) => s.id).toList(),
        [
          AudioPipelineStageId.source,
          AudioPipelineStageId.normalization,
          AudioPipelineStageId.equalizer,
          AudioPipelineStageId.spatial,
          AudioPipelineStageId.loudnessEnhancer,
          AudioPipelineStageId.crossfade,
          AudioPipelineStageId.sleepFade,
          AudioPipelineStageId.output,
        ],
      );
    });

    test('platform gating is honest', () {
      AudioPipelineStage stage(AudioPipelineStageId id) =>
          audioPipelineStages.firstWhere((s) => s.id == id);
      // EQ + spatial + enhancer: Android only, never faked elsewhere.
      for (final id in [
        AudioPipelineStageId.equalizer,
        AudioPipelineStageId.spatial,
        AudioPipelineStageId.loudnessEnhancer,
      ]) {
        expect(stage(id).isSupported(TargetPlatform.android, isWeb: false),
            isTrue);
        expect(stage(id).isSupported(TargetPlatform.iOS, isWeb: false),
            isFalse);
        expect(stage(id).isSupported(TargetPlatform.windows, isWeb: false),
            isFalse);
        expect(stage(id).isSupported(TargetPlatform.android, isWeb: true),
            isFalse);
      }
      // Software stages everywhere.
      for (final id in [
        AudioPipelineStageId.normalization,
        AudioPipelineStageId.crossfade,
        AudioPipelineStageId.sleepFade,
        AudioPipelineStageId.output,
      ]) {
        for (final platform in TargetPlatform.values) {
          expect(stage(id).isSupported(platform, isWeb: false), isTrue);
        }
      }
    });
  });

  group('EQ presets', () {
    test('all named presets exist with 5 canonical gains', () {
      for (final preset in EqPreset.values) {
        expect(preset.gainsDb.length, 5, reason: preset.label);
      }
      expect(EqPreset.flat.gainsDb, everyElement(0));
      expect(EqPreset.bassBoost.gainsDb.first, greaterThan(0));
      expect(EqPreset.treble.gainsDb.last, greaterThan(0));
      // Wide: lifted edges, dipped mids (EQ approximation only).
      expect(EqPreset.wide.gainsDb.first, greaterThan(0));
      expect(EqPreset.wide.gainsDb[2], lessThan(0));
      expect(EqPreset.wide.gainsDb.last, greaterThan(0));
      expect(EqPreset.fromName('malayalamMelody'), EqPreset.malayalamMelody);
      expect(EqPreset.fromName('nope'), EqPreset.flat);
      expect(EqPreset.fromName(null), EqPreset.flat);
    });

    test('gain interpolation is log-frequency and clamped at edges', () {
      const freqs = EqPreset.canonicalFrequencies;
      const gains = [6.0, 0.0, 0.0, 0.0, -6.0];
      expect(interpolateEqGain(freqs, gains, 20), 6);
      expect(interpolateEqGain(freqs, gains, 60), 6);
      expect(interpolateEqGain(freqs, gains, 20000), -6);
      // Geometric mean of 60 and 230 -> halfway in log space.
      final mid = interpolateEqGain(freqs, gains, 117.5);
      expect(mid, closeTo(3, 0.2));
      expect(EqPreset.bassBoost.gainAt(60), 6);
      expect(EqPreset.flat.gainAt(1000), 0);
    });
  });

  group('config defaults', () {
    test('defaults are inert', () {
      const config = AudioPipelineConfig.defaults;
      expect(config.equalizerEnabled, isFalse);
      expect(config.eqPreset, EqPreset.flat);
      expect(config.loudnessEnhancerEnabled, isFalse);
      expect(config.loudnessEnhancerGainDb, 0);
      expect(config.spatialEnabled, isFalse);
      expect(config.spatialStrengthPercent, 50);
      expect(config.effectiveCanonicalGainsDb, everyElement(0));
    });

    test('custom gains drive the curve only in custom preset', () {
      const config = AudioPipelineConfig(
        eqPreset: EqPreset.custom,
        customEqGainsDb: [5, 0, 0, 0, 0],
      );
      expect(config.gainAt(60), 5);
      final preset = config.copyWith(eqPreset: EqPreset.flat);
      expect(preset.gainAt(60), 0);
    });
  });

  group('settings persistence', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('fresh install keeps previous defaults', () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.normalizeVolumeEnabled, isTrue);
      expect(settings.loudnessTarget, LoudnessTarget.balanced);
      expect(settings.crossfadeDurationSeconds, 0);
      expect(settings.automixEnabled, isFalse);
      expect(settings.sleepFadeSeconds, SleepTimerLogic.defaultFadeSeconds);
      expect(settings.equalizerEnabled, isFalse);
      expect(settings.eqPreset, EqPreset.flat);
      expect(settings.loudnessEnhancerEnabled, isFalse);
      expect(settings.loudnessEnhancerGainDb, 0);
      expect(settings.spatialEnabled, isFalse);
      expect(settings.spatialStrengthPercent, 50);
    });

    test('EQ preset, custom bands and enhancer persist', () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setEqPreset(EqPreset.malayalamMelody);
      expect(settings.equalizerEnabled, isTrue);
      await settings.setCustomEqGain(0, 7);
      expect(settings.eqPreset, EqPreset.custom);
      // Custom curve started from the audible preset curve.
      expect(settings.audioPipeline.customEqGainsDb[0], 7);
      expect(settings.audioPipeline.customEqGainsDb[1],
          EqPreset.malayalamMelody.gainsDb[1]);
      await settings.setLoudnessEnhancerGainDb(4.5);
      expect(settings.loudnessEnhancerEnabled, isTrue);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.equalizerEnabled, isTrue);
      expect(reloaded.eqPreset, EqPreset.custom);
      expect(reloaded.audioPipeline.customEqGainsDb[0], 7);
      expect(reloaded.loudnessEnhancerEnabled, isTrue);
      expect(reloaded.loudnessEnhancerGainDb, 4.5);
    });

    test('spatial toggle and strength persist; slider turns it on', () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setSpatialStrengthPercent(75);
      expect(settings.spatialEnabled, isTrue);
      expect(settings.spatialStrengthPercent, 75);
      await settings.setSpatialStrengthPercent(250);
      expect(settings.spatialStrengthPercent, 100);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.spatialEnabled, isTrue);
      expect(reloaded.spatialStrengthPercent, 100);

      await reloaded.setSpatialEnabled(false);
      final again = DwaniSettingsProvider();
      await again.load();
      expect(again.spatialEnabled, isFalse);
      expect(again.spatialStrengthPercent, 100);
    });

    test('corrupt stored gains fall back to flat', () async {
      SharedPreferences.setMockInitialValues({
        'dwani_eq_custom_gains': 'not json',
        'dwani_eq_preset': 'bogus',
      });
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.eqPreset, EqPreset.flat);
      expect(settings.audioPipeline.customEqGainsDb, everyElement(0));
    });

    test('reset restores shipped defaults', () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setEqPreset(EqPreset.electronic);
      await settings.setLoudnessEnhancerGainDb(8);
      await settings.setSpatialStrengthPercent(80);
      await settings.setNormalizeVolumeEnabled(false);
      await settings.setCrossfadeDurationSeconds(6);
      await settings.setAutomixEnabled(true);
      await settings.setSleepFadeSeconds(10);

      await settings.resetAudioPipeline();
      expect(settings.equalizerEnabled, isFalse);
      expect(settings.eqPreset, EqPreset.flat);
      expect(settings.loudnessEnhancerEnabled, isFalse);
      expect(settings.loudnessEnhancerGainDb, 0);
      expect(settings.spatialEnabled, isFalse);
      expect(settings.spatialStrengthPercent, 50);
      expect(settings.normalizeVolumeEnabled, isTrue);
      expect(settings.loudnessTarget, LoudnessTarget.balanced);
      expect(settings.crossfadeDurationSeconds, 0);
      expect(settings.automixEnabled, isFalse);
      expect(settings.sleepFadeSeconds, SleepTimerLogic.defaultFadeSeconds);
    });
  });

  group('spatial audio bridge', () {
    final calls = <MethodCall>[];
    var nativeActive = true;

    setUp(() {
      calls.clear();
      nativeActive = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SpatialAudioClient.channel, (call) async {
        calls.add(call);
        if (call.method == 'setVirtualizer') {
          final args = call.arguments as Map;
          return {'active': nativeActive && args['enabled'] == true};
        }
        return true;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SpatialAudioClient.channel, null);
    });

    test('strength maps percent onto native 0-1000 range', () {
      expect(SpatialAudioClient.nativeStrength(0), 0);
      expect(SpatialAudioClient.nativeStrength(50), 500);
      expect(SpatialAudioClient.nativeStrength(100), 1000);
      expect(SpatialAudioClient.nativeStrength(250), 1000);
      expect(SpatialAudioClient.nativeStrength(-5), 0);
    });

    test('client applies to the given session and reports active', () async {
      const client = SpatialAudioClient();
      final active = await client.apply(
        audioSessionId: 42,
        enabled: true,
        strengthPercent: 60,
      );
      expect(active, isTrue);
      expect(calls.single.method, 'setVirtualizer');
      final args = calls.single.arguments as Map;
      expect(args['audioSessionId'], 42);
      expect(args['enabled'], isTrue);
      expect(args['strength'], 600);
      // No session: never calls native, never claims active.
      expect(
        await client.apply(
          audioSessionId: 0,
          enabled: true,
          strengthPercent: 60,
        ),
        isFalse,
      );
      expect(calls.length, 1);
    });

    test('bundle attaches on session arrival, releases on change', () async {
      final bundle = AudioPipelineEffectBundle();
      const config = AudioPipelineConfig(
        spatialEnabled: true,
        spatialStrengthPercent: 40,
      );
      // Enabled but no session yet: pending, no native call.
      expect(await bundle.applySpatial(config), SpatialAudioStatus.pending);
      expect(calls, isEmpty);
      // Session arrives (source set): attaches to that session.
      expect(await bundle.updateSessionId(7), SpatialAudioStatus.active);
      expect((calls.last.arguments as Map)['audioSessionId'], 7);
      expect((calls.last.arguments as Map)['strength'], 400);
      // New session (e.g. crossfade player): old released, new attached.
      expect(await bundle.updateSessionId(9), SpatialAudioStatus.active);
      final release = calls.firstWhere((c) => c.method == 'releaseVirtualizer');
      expect((release.arguments as Map)['audioSessionId'], 7);
      expect((calls.last.arguments as Map)['audioSessionId'], 9);
      // Turning off releases via a disabled apply.
      expect(
        await bundle.applySpatial(config.copyWith(spatialEnabled: false)),
        SpatialAudioStatus.off,
      );
      expect((calls.last.arguments as Map)['enabled'], isFalse);
    });

    test('native rejection is reported unavailable, not faked', () async {
      nativeActive = false;
      final bundle = AudioPipelineEffectBundle();
      await bundle.updateSessionId(3);
      expect(
        await bundle.applySpatial(
          const AudioPipelineConfig(
            spatialEnabled: true,
            spatialStrengthPercent: 50,
          ),
        ),
        SpatialAudioStatus.unavailable,
      );
    });
  });
}
