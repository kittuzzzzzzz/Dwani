import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;

/// Unified audio pipeline: the ordered signal chain every Spotune track
/// passes through, and the single place that describes which stage is
/// real on which platform.
///
/// Chain: Source -> Loudness Normalization -> Equalizer ->
/// Bass Boost / Virtualizer -> Loudness Enhancer -> Crossfade / Automix
/// -> Sleep Fade -> Output.
///
/// Existing software stages (normalization, crossfade/automix, sleep
/// fade, output volume composition) keep their exact previous semantics
/// and defaults; this file only adds the hardware-effect stages
/// (Android equalizer + loudness enhancer via just_audio) and the model
/// the Audio Pipeline screen renders.

enum AudioPipelineStageId {
  source,
  normalization,
  equalizer,
  bassBoost,
  loudnessEnhancer,
  crossfade,
  sleepFade,
  output,
}

class AudioPipelineStage {
  final AudioPipelineStageId id;
  final String title;
  final String description;

  /// Whether this stage can actually process audio on [platform].
  final bool Function(TargetPlatform platform, {required bool isWeb})
      supportedOn;

  /// Why the stage is unavailable, shown honestly in the UI.
  final String unsupportedNote;

  const AudioPipelineStage({
    required this.id,
    required this.title,
    required this.description,
    required this.supportedOn,
    this.unsupportedNote = '',
  });

  bool isSupported(TargetPlatform platform, {required bool isWeb}) =>
      supportedOn(platform, isWeb: isWeb);
}

bool _everywhere(TargetPlatform platform, {required bool isWeb}) => true;
bool _androidOnly(TargetPlatform platform, {required bool isWeb}) =>
    !isWeb && platform == TargetPlatform.android;
bool _nowhere(TargetPlatform platform, {required bool isWeb}) => false;

/// The chain, in signal order.
const List<AudioPipelineStage> audioPipelineStages = [
  AudioPipelineStage(
    id: AudioPipelineStageId.source,
    title: 'Source',
    description: 'Stream or downloaded file, decoded by the player',
    supportedOn: _everywhere,
  ),
  AudioPipelineStage(
    id: AudioPipelineStageId.normalization,
    title: 'Loudness Normalization',
    description: 'Evens out loud and quiet songs using track loudness',
    supportedOn: _everywhere,
  ),
  AudioPipelineStage(
    id: AudioPipelineStageId.equalizer,
    title: 'Equalizer',
    description: 'Shape bass, mids and treble with presets or bands',
    supportedOn: _androidOnly,
    unsupportedNote:
        'In-app EQ uses Android audio effects. On this platform use the '
        'system equalizer instead.',
  ),
  AudioPipelineStage(
    id: AudioPipelineStageId.bassBoost,
    title: 'Bass Boost / Virtualizer',
    description: 'Extra low-end weight and stereo widening',
    supportedOn: _nowhere,
    unsupportedNote:
        'Not available yet — use the Bass Boost EQ preset for extra '
        'low end.',
  ),
  AudioPipelineStage(
    id: AudioPipelineStageId.loudnessEnhancer,
    title: 'Loudness Enhancer',
    description: 'Hardware gain boost after the equalizer',
    supportedOn: _androidOnly,
    unsupportedNote: 'Android audio effect only.',
  ),
  AudioPipelineStage(
    id: AudioPipelineStageId.crossfade,
    title: 'Crossfade / Automix',
    description: 'Blends the end of one song into the next',
    supportedOn: _everywhere,
  ),
  AudioPipelineStage(
    id: AudioPipelineStageId.sleepFade,
    title: 'Sleep Fade',
    description: 'Gently fades volume out when the sleep timer ends',
    supportedOn: _everywhere,
  ),
  AudioPipelineStage(
    id: AudioPipelineStageId.output,
    title: 'Output',
    description: 'Your volume, with interruption ducking for calls',
    supportedOn: _everywhere,
  ),
];

/// Equalizer presets defined on five canonical bands
/// (60 Hz, 230 Hz, 910 Hz, 3.6 kHz, 14 kHz — the classic Android
/// 5-band layout). Gains are interpolated in log-frequency space onto
/// whatever bands the device actually exposes.
enum EqPreset {
  flat('Flat', [0, 0, 0, 0, 0]),
  bassBoost('Bass Boost', [6, 4, 1, 0, 1]),
  vocal('Vocal', [-2, 1, 4, 3, 1]),
  treble('Treble', [0, 0, 1, 4, 6]),
  electronic('Electronic', [5, 3, 0, 2, 5]),
  classical('Classical', [3, 2, 0, 2, 3]),
  malayalamMelody('Malayalam Melody', [2, 3, 3, 2, 1]),

  /// Karaoke vocal reduction, EQ-based only: a deep cut through the
  /// vocal mids (910 Hz / 3.6 kHz canonical bands) with the low end
  /// and air kept, so the lead voice drops back behind the track.
  /// This is NOT true vocal removal or source separation — Android
  /// exposes no public vocal-suppressor audio effect, and an EQ
  /// cannot remove a voice mixed into the same bands as instruments.
  /// The label says so wherever it is shown.
  vocalReduce('Vocal Reduce (EQ)', [3, 1, -10, -8, -2]),
  custom('Custom', [0, 0, 0, 0, 0]);

  final String label;

  /// Gains in dB at [EqPreset.canonicalFrequencies].
  final List<double> gainsDb;

  const EqPreset(this.label, this.gainsDb);

  static const List<double> canonicalFrequencies = [
    60,
    230,
    910,
    3600,
    14000,
  ];

  static EqPreset fromName(String? name) => EqPreset.values.firstWhere(
        (p) => p.name == name,
        orElse: () => EqPreset.flat,
      );

  /// Gain (dB) this preset wants at [frequencyHz], log-interpolated
  /// between canonical bands and clamped at the edges.
  double gainAt(double frequencyHz) =>
      interpolateEqGain(canonicalFrequencies, gainsDb, frequencyHz);
}

/// Log-frequency interpolation of [gainsDb] sampled at [frequencies].
double interpolateEqGain(
  List<double> frequencies,
  List<double> gainsDb,
  double frequencyHz,
) {
  if (frequencies.isEmpty || gainsDb.isEmpty) return 0;
  if (frequencyHz <= frequencies.first) return gainsDb.first;
  if (frequencyHz >= frequencies.last) return gainsDb.last;
  for (var i = 1; i < frequencies.length; i++) {
    if (frequencyHz <= frequencies[i]) {
      final lo = log(frequencies[i - 1]);
      final hi = log(frequencies[i]);
      final t = (log(frequencyHz) - lo) / (hi - lo);
      return gainsDb[i - 1] + (gainsDb[i] - gainsDb[i - 1]) * t;
    }
  }
  return gainsDb.last;
}

/// The user-controlled hardware-effect settings. Defaults are inert:
/// EQ off with a flat preset, enhancer off at 0 dB — so existing users
/// hear exactly what they heard before the pipeline existed.
class AudioPipelineConfig {
  final bool equalizerEnabled;
  final EqPreset eqPreset;

  /// Custom gains (dB) at [EqPreset.canonicalFrequencies]; used when
  /// [eqPreset] is [EqPreset.custom].
  final List<double> customEqGainsDb;
  final bool loudnessEnhancerEnabled;

  /// Target gain for the Android loudness enhancer, 0–10 dB.
  final double loudnessEnhancerGainDb;

  const AudioPipelineConfig({
    this.equalizerEnabled = false,
    this.eqPreset = EqPreset.flat,
    this.customEqGainsDb = const [0, 0, 0, 0, 0],
    this.loudnessEnhancerEnabled = false,
    this.loudnessEnhancerGainDb = 0,
  });

  static const AudioPipelineConfig defaults = AudioPipelineConfig();

  /// Effective canonical gains for the active preset/custom curve.
  List<double> get effectiveCanonicalGainsDb =>
      eqPreset == EqPreset.custom ? customEqGainsDb : eqPreset.gainsDb;

  double gainAt(double frequencyHz) => interpolateEqGain(
        EqPreset.canonicalFrequencies,
        effectiveCanonicalGainsDb,
        frequencyHz,
      );

  AudioPipelineConfig copyWith({
    bool? equalizerEnabled,
    EqPreset? eqPreset,
    List<double>? customEqGainsDb,
    bool? loudnessEnhancerEnabled,
    double? loudnessEnhancerGainDb,
  }) {
    return AudioPipelineConfig(
      equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
      eqPreset: eqPreset ?? this.eqPreset,
      customEqGainsDb: customEqGainsDb ?? this.customEqGainsDb,
      loudnessEnhancerEnabled:
          loudnessEnhancerEnabled ?? this.loudnessEnhancerEnabled,
      loudnessEnhancerGainDb:
          loudnessEnhancerGainDb ?? this.loudnessEnhancerGainDb,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioPipelineConfig &&
      other.equalizerEnabled == equalizerEnabled &&
      other.eqPreset == eqPreset &&
      listEquals(other.customEqGainsDb, customEqGainsDb) &&
      other.loudnessEnhancerEnabled == loudnessEnhancerEnabled &&
      other.loudnessEnhancerGainDb == loudnessEnhancerGainDb;

  @override
  int get hashCode => Object.hash(
        equalizerEnabled,
        eqPreset,
        Object.hashAll(customEqGainsDb),
        loudnessEnhancerEnabled,
        loudnessEnhancerGainDb,
      );
}

/// One player's hardware effects. just_audio effect instances belong to
/// exactly one player, so every player Spotune creates (handler,
/// provider, crossfade incoming) gets its own bundle.
class AudioPipelineEffectBundle {
  final ja.AndroidEqualizer equalizer = ja.AndroidEqualizer();
  final ja.AndroidLoudnessEnhancer loudnessEnhancer =
      ja.AndroidLoudnessEnhancer();

  ja.AudioPipeline get pipeline => ja.AudioPipeline(
        androidAudioEffects: [equalizer, loudnessEnhancer],
      );

  Future<void> apply(AudioPipelineConfig config) async {
    try {
      await equalizer.setEnabled(config.equalizerEnabled);
      await loudnessEnhancer.setEnabled(config.loudnessEnhancerEnabled);
      await loudnessEnhancer
          .setTargetGain(config.loudnessEnhancerGainDb.clamp(0, 10));
      if (config.equalizerEnabled) {
        // Parameters resolve once the platform player activates; on
        // non-Android this future never completes, so only await it
        // where the effect is real.
        final params = await equalizer.parameters;
        for (final band in params.bands) {
          final gain = config
              .gainAt(band.centerFrequency)
              .clamp(params.minDecibels, params.maxDecibels);
          await band.setGain(gain);
        }
      }
    } catch (_) {
      // Effects are best-effort: a device without them must never
      // break playback.
    }
  }
}

/// Registry of live effect bundles + the current config. Settings push
/// config changes here; every registered player (including a crossfade
/// incoming player created later) is updated live.
class AudioPipelineEffects {
  AudioPipelineEffects._();
  static final AudioPipelineEffects instance = AudioPipelineEffects._();

  AudioPipelineConfig _config = AudioPipelineConfig.defaults;
  AudioPipelineConfig get config => _config;

  final Set<AudioPipelineEffectBundle> _bundles = {};
  final Expando<AudioPipelineEffectBundle> _byPlayer =
      Expando<AudioPipelineEffectBundle>('audioPipelineBundle');

  bool get isAndroidEffectsSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Creates a just_audio player with its own effect bundle attached
  /// and registered for live config updates.
  ja.AudioPlayer createPlayer({
    ja.AudioLoadConfiguration? audioLoadConfiguration,
  }) {
    final bundle = AudioPipelineEffectBundle();
    // Only attach the effects pipeline where the effects are real:
    // just_audio activates attached effects on every platform, and
    // AndroidEqualizer activation would fail on iOS/macOS/Windows.
    final player = ja.AudioPlayer(
      audioLoadConfiguration: audioLoadConfiguration,
      audioPipeline: isAndroidEffectsSupported ? bundle.pipeline : null,
    );
    _bundles.add(bundle);
    _byPlayer[player] = bundle;
    if (isAndroidEffectsSupported) {
      unawaited(bundle.apply(_config));
    }
    return player;
  }

  /// Drops [player]'s bundle from the registry (call when the player
  /// is disposed so live updates stop targeting it).
  void unregister(ja.AudioPlayer player) {
    final bundle = _byPlayer[player];
    if (bundle != null) {
      _bundles.remove(bundle);
      _byPlayer[player] = null;
    }
  }

  /// Pushes a new config to every live player.
  void updateConfig(AudioPipelineConfig config) {
    if (config == _config) return;
    _config = config;
    if (!isAndroidEffectsSupported) return;
    for (final bundle in List.of(_bundles)) {
      unawaited(bundle.apply(config));
    }
  }

  @visibleForTesting
  int get debugBundleCount => _bundles.length;
}
