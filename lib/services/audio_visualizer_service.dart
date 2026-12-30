import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class VisualizerFrame {
  static const int bandCount = 31;

  final List<double> bands;
  final double beat;
  final double level;
  final bool isLiveAudio;

  const VisualizerFrame({
    required this.bands,
    required this.beat,
    required this.level,
    required this.isLiveAudio,
  });

  static final VisualizerFrame idle = VisualizerFrame(
    bands: List<double>.filled(bandCount, 0.08, growable: false),
    beat: 0.0,
    level: 0.0,
    isLiveAudio: false,
  );
}

class AudioVisualizerService {
  AudioVisualizerService._() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static final AudioVisualizerService instance = AudioVisualizerService._();

  static const MethodChannel _channel =
      MethodChannel('com.music.dwani.dwani_music/visualizer');

  final ValueNotifier<VisualizerFrame> frame =
      ValueNotifier<VisualizerFrame>(VisualizerFrame.idle);
  final ValueNotifier<bool> needsPermission = ValueNotifier<bool>(false);

  bool _isStarted = false;
  bool _nativeActive = false;
  bool _promptedThisSession = false;
  int? _lastSessionId;
  DateTime? _lastNativeFrameAt;

  bool get isNativeActive => _nativeActive;
  bool get isSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.windows);

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onVisualizerFrame') {
      final map = call.arguments as Map<Object?, Object?>?;
      if (map == null || !_isStarted) return null;
      final rawBands = map['bands'] as List<Object?>?;
      if (rawBands == null || rawBands.isEmpty) return null;

      final bands = List<double>.generate(VisualizerFrame.bandCount, (i) {
        if (i >= rawBands.length) return 0.0;
        final val = (rawBands[i] as num?)?.toDouble() ?? 0.0;
        return val.clamp(0.0, 1.0);
      }, growable: false);

      final beat = ((map['beat'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0);
      final level =
          ((map['level'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0);

      _nativeActive = true;
      _lastNativeFrameAt = DateTime.now();
      frame.value = VisualizerFrame(
        bands: bands,
        beat: beat,
        level: level,
        isLiveAudio: true,
      );
    }
    return null;
  }

  Future<void> start({
    int? audioSessionId,
    bool requestPermissionIfNeeded = false,
  }) async {
    _lastSessionId = audioSessionId;
    _isStarted = true;
    if (!isSupportedPlatform) return;

    try {
      var permitted =
          await _channel.invokeMethod<bool>('hasPermission') ?? false;
      if (!permitted && requestPermissionIfNeeded && !_promptedThisSession) {
        _promptedThisSession = true;
        permitted =
            await _channel.invokeMethod<bool>('requestPermission') ?? false;
      }

      if (!permitted) {
        _nativeActive = false;
        needsPermission.value = true;
        return;
      }

      needsPermission.value = false;
      final res = await _channel.invokeMapMethod<String, Object?>(
        'start',
        <String, Object?>{'audioSessionId': audioSessionId ?? 0},
      );
      _nativeActive = res?['active'] == true;
      if (res?['needsPermission'] == true) {
        needsPermission.value = true;
      }
    } catch (_) {
      _nativeActive = false;
    }
  }

  Future<bool> requestPermissionAndStart({int? audioSessionId}) async {
    final targetSession = audioSessionId ?? _lastSessionId;
    _lastSessionId = targetSession;
    _isStarted = true;
    if (!isSupportedPlatform) return false;

    try {
      final permitted =
          await _channel.invokeMethod<bool>('requestPermission') ?? false;
      needsPermission.value = !permitted;
      if (!permitted) return false;

      final res = await _channel.invokeMapMethod<String, Object?>(
        'start',
        <String, Object?>{'audioSessionId': targetSession ?? 0},
      );
      _nativeActive = res?['active'] == true;
      return _nativeActive;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateSessionId(int? audioSessionId) async {
    if (audioSessionId == null || audioSessionId == _lastSessionId) return;
    _lastSessionId = audioSessionId;
    if (_isStarted) {
      await start(audioSessionId: audioSessionId);
    }
  }

  Future<void> stop() async {
    _isStarted = false;
    _nativeActive = false;
    needsPermission.value = false;
    _lastNativeFrameAt = null;
    frame.value = VisualizerFrame.idle;
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<bool>('stop');
    } catch (_) {}
  }

  /// Provides a position-locked musical beat envelope whenever native FFT
  /// audio frames are unavailable (e.g. permission denied or unsupported OS).
  void updateFallbackIfNeeded({
    required bool isPlaying,
    required Duration position,
    required String? trackId,
  }) {
    if (!isPlaying) {
      if (frame.value.level > 0.0 || frame.value.beat > 0.0) {
        frame.value = VisualizerFrame.idle;
      }
      return;
    }

    final lastNative = _lastNativeFrameAt;
    if (_nativeActive &&
        lastNative != null &&
        DateTime.now().difference(lastNative).inMilliseconds < 450) {
      return;
    }

    final seed = (trackId ?? 'dwani').hashCode;
    final bpm = 96.0 + (seed.abs() % 38); // 96..133 BPM deterministic per song
    final beatSec = 60.0 / bpm;
    final tSec = position.inMilliseconds / 1000.0;
    final beatPhase = (tSec / beatSec) % 1.0;
    final halfBeatPhase = ((tSec / (beatSec * 0.5)) % 1.0);

    // Sharp attack, exponential decay kick impulse synced to beat phase
    final kick = math.exp(-beatPhase * 5.2);
    final offBeat = math.exp(-halfBeatPhase * 6.5) * 0.48;
    final beatImpulse = (kick * 0.85 + offBeat * 0.35).clamp(0.0, 1.0);

    final bands = List<double>.generate(VisualizerFrame.bandCount, (i) {
      final center = (VisualizerFrame.bandCount - 1) / 2.0;
      final dist = (i - center).abs() / center; // 0 at center, 1 at edges
      final freqFactor = 1.0 - dist * 0.55;
      final harmonic =
          0.5 + 0.5 * math.sin(tSec * (4.2 + i * 0.45) + (seed % 17));
      final groove = (kick * (1.0 - dist * 0.72) + offBeat * (0.3 + dist * 0.5))
          .clamp(0.0, 1.0);
      return (0.12 + freqFactor * (groove * 0.68 + harmonic * 0.22))
          .clamp(0.08, 1.0);
    }, growable: false);

    frame.value = VisualizerFrame(
      bands: bands,
      beat: beatImpulse,
      level: (0.28 + beatImpulse * 0.62).clamp(0.0, 1.0),
      isLiveAudio: false,
    );
  }

  @visibleForTesting
  void debugEmitFrame(VisualizerFrame testFrame) {
    _isStarted = true;
    _nativeActive = testFrame.isLiveAudio;
    _lastNativeFrameAt = testFrame.isLiveAudio ? DateTime.now() : null;
    frame.value = testFrame;
  }
}
