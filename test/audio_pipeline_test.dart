import 'package:flutter/foundation.dart';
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
          AudioPipelineStageId.bassBoost,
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
      // EQ + enhancer: Android only.
      for (final id in [
        AudioPipelineStageId.equalizer,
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
      // Bass boost: nowhere yet, never faked.
      for (final platform in TargetPlatform.values) {
        expect(
            stage(AudioPipelineStageId.bassBoost)
                .isSupported(platform, isWeb: false),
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
      await settings.setNormalizeVolumeEnabled(false);
      await settings.setCrossfadeDurationSeconds(6);
      await settings.setAutomixEnabled(true);
      await settings.setSleepFadeSeconds(10);

      await settings.resetAudioPipeline();
      expect(settings.equalizerEnabled, isFalse);
      expect(settings.eqPreset, EqPreset.flat);
      expect(settings.loudnessEnhancerEnabled, isFalse);
      expect(settings.loudnessEnhancerGainDb, 0);
      expect(settings.normalizeVolumeEnabled, isTrue);
      expect(settings.loudnessTarget, LoudnessTarget.balanced);
      expect(settings.crossfadeDurationSeconds, 0);
      expect(settings.automixEnabled, isFalse);
      expect(settings.sleepFadeSeconds, SleepTimerLogic.defaultFadeSeconds);
    });
  });
}
