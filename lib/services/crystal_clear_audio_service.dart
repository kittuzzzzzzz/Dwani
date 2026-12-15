import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum CrystalClearPreset {
  pureClarity(
    label: 'Pure Clarity',
    description: 'Removes boxiness and lifts natural vocal & treble detail',
    bandGainsDb: [-0.5, -1.6, 0.0, 1.4, 2.8, 3.2, 2.4],
  ),
  vocalFocus(
    label: 'Vocal Crystal',
    description: 'Forward lead vocals and acoustic articulation',
    bandGainsDb: [-1.0, -2.0, 0.4, 2.6, 3.8, 2.2, 1.4],
  ),
  studioAir(
    label: 'Studio Air & Sparkle',
    description: 'Expansive upper harmonics and crisp high-frequency shimmer',
    bandGainsDb: [1.0, -1.2, -0.4, 1.0, 2.6, 4.0, 3.6],
  ),
  acousticPure(
    label: 'Acoustic Transparent',
    description: 'Gentle clarity polish for acoustic, jazz, and classical tracks',
    bandGainsDb: [0.4, -0.8, 0.4, 1.2, 2.0, 2.8, 2.2],
  );

  final String label;
  final String description;
  final List<double> bandGainsDb;

  const CrystalClearPreset({
    required this.label,
    required this.description,
    required this.bandGainsDb,
  });
}

class CrystalClearStatus {
  final bool enabled;
  final bool active;
  final String engineName;
  final int? audioSessionId;
  final bool limiterActive;

  const CrystalClearStatus({
    this.enabled = false,
    this.active = false,
    this.engineName = 'Standby',
    this.audioSessionId,
    this.limiterActive = false,
  });

  factory CrystalClearStatus.fromMap(Map<Object?, Object?> map) {
    return CrystalClearStatus(
      enabled: (map['enabled'] as bool?) ?? false,
      active: (map['active'] as bool?) ?? false,
      engineName: (map['engineName'] as String?) ?? 'Standby',
      audioSessionId: map['audioSessionId'] as int?,
      limiterActive: (map['limiterActive'] as bool?) ?? false,
    );
  }
}

class CrystalClearAudioService {
  CrystalClearAudioService._();
  static final CrystalClearAudioService instance = CrystalClearAudioService._();

  static const MethodChannel _channel =
      MethodChannel('com.music.dwani.dwani_music/crystal_clear_audio');

  static const List<int> bandFrequenciesHz = [
    60,
    150,
    400,
    1200,
    3500,
    8000,
    14000,
  ];

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static List<double> computeEffectiveBandGains({
    required CrystalClearPreset preset,
    required double clarityLevel,
    required bool deMudEnabled,
  }) {
    final clampedClarity = clarityLevel.clamp(0.0, 1.0);
    final scale = 0.3 + clampedClarity * 0.9;
    return preset.bandGainsDb.map((raw) {
      var gain = raw * scale;
      if (!deMudEnabled && gain < 0) {
        gain = 0.0;
      }
      return double.parse(gain.clamp(-6.0, 6.0).toStringAsFixed(2));
    }).toList(growable: false);
  }

  Future<CrystalClearStatus> applyConfig({
    required bool enabled,
    required CrystalClearPreset preset,
    required double clarityLevel,
    required bool deMudEnabled,
    int? audioSessionId,
  }) async {
    if (!enabled) {
      await release();
      return const CrystalClearStatus(
        enabled: false,
        active: false,
        engineName: 'Bypassed',
        limiterActive: false,
      );
    }

    if (!_isAndroid) {
      return CrystalClearStatus(
        enabled: true,
        active: false,
        engineName: 'Android DSP only',
        audioSessionId: audioSessionId,
        limiterActive: false,
      );
    }

    if (audioSessionId == null || audioSessionId <= 0) {
      return const CrystalClearStatus(
        enabled: true,
        active: false,
        engineName: 'Ready — awaiting active playback session',
        limiterActive: false,
      );
    }

    final gains = computeEffectiveBandGains(
      preset: preset,
      clarityLevel: clarityLevel,
      deMudEnabled: deMudEnabled,
    );

    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'applyCrystalClear',
        {
          'enabled': true,
          'audioSessionId': audioSessionId,
          'bandFrequenciesHz': bandFrequenciesHz,
          'bandGainsDb': gains,
          'limiterEnabled': deMudEnabled,
        },
      );
      if (result != null) {
        return CrystalClearStatus.fromMap(result);
      }
    } catch (_) {}

    return CrystalClearStatus(
      enabled: true,
      active: false,
      engineName: 'Unavailable on current output',
      audioSessionId: audioSessionId,
    );
  }

  Future<CrystalClearStatus> getStatus() async {
    if (!_isAndroid) {
      return const CrystalClearStatus();
    }
    try {
      final result =
          await _channel.invokeMapMethod<Object?, Object?>('getCrystalClearStatus');
      if (result != null) {
        return CrystalClearStatus.fromMap(result);
      }
    } catch (_) {}
    return const CrystalClearStatus();
  }

  Future<void> release() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('releaseCrystalClear');
    } catch (_) {}
  }
}
