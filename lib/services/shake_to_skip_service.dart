import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum ShakeSensitivity {
  low('Low', 'Hard shake', 2.65),
  medium('Medium', 'Balanced', 2.15),
  high('High', 'Light flick', 1.75);

  final String label;
  final String description;
  final double thresholdG;

  const ShakeSensitivity(this.label, this.description, this.thresholdG);
}

class ShakeToSkipService {
  ShakeToSkipService._() {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  static final ShakeToSkipService instance = ShakeToSkipService._();

  static const MethodChannel _channel =
      MethodChannel('com.music.dwani.dwani_music/shake_detector');

  static const double _gravityEarth = 9.80665;
  static const Duration _minPeakGap = Duration(milliseconds: 70);
  static const Duration _peakWindow = Duration(milliseconds: 550);
  static const Duration _cooldown = Duration(milliseconds: 1200);

  Future<void> Function()? onShakeTriggered;

  bool _enabled = true;
  ShakeSensitivity _sensitivity = ShakeSensitivity.medium;
  DateTime? _lastPeakAt;
  int _peakCount = 0;
  DateTime? _lastTriggeredAt;

  bool get isPlatformSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get isAndroidSupported => isPlatformSupported;

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onShakeDetected') {
      await _triggerIfReady(DateTime.now());
    }
    return null;
  }

  Future<bool?> queryHardwareSupport() async {
    if (!isPlatformSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isSupported');
    } catch (_) {
      return null;
    }
  }

  Future<bool> isSupported() async => (await queryHardwareSupport()) ?? false;

  Future<void> configure({
    required bool enabled,
    required ShakeSensitivity sensitivity,
  }) async {
    _enabled = enabled;
    _sensitivity = sensitivity;
    _peakCount = 0;
    _lastPeakAt = null;
    if (!isPlatformSupported) return;
    try {
      await _channel.invokeMethod<void>('setConfig', {
        'enabled': enabled,
        'thresholdG': sensitivity.thresholdG,
      });
    } catch (_) {}
  }

  Future<bool> processAccelerationSample(
    double x,
    double y,
    double z, {
    DateTime? now,
  }) async {
    if (!_enabled) return false;
    final ts = now ?? DateTime.now();

    if (_lastTriggeredAt != null &&
        ts.difference(_lastTriggeredAt!) < _cooldown) {
      return false;
    }

    final gForce = math.sqrt(x * x + y * y + z * z) / _gravityEarth;
    if (gForce < _sensitivity.thresholdG) {
      if (_lastPeakAt != null && ts.difference(_lastPeakAt!) > _peakWindow) {
        _peakCount = 0;
      }
      return false;
    }

    if (_lastPeakAt == null || ts.difference(_lastPeakAt!) > _peakWindow) {
      _peakCount = 1;
      _lastPeakAt = ts;
      return false;
    }

    if (ts.difference(_lastPeakAt!) < _minPeakGap) {
      return false;
    }

    _peakCount += 1;
    _lastPeakAt = ts;

    if (_peakCount >= 2) {
      _peakCount = 0;
      _lastPeakAt = null;
      return _triggerIfReady(ts);
    }
    return false;
  }

  Future<bool> _triggerIfReady(DateTime now) async {
    if (!_enabled) return false;
    if (_lastTriggeredAt != null &&
        now.difference(_lastTriggeredAt!) < _cooldown) {
      return false;
    }
    _lastTriggeredAt = now;
    await onShakeTriggered?.call();
    return true;
  }

  @visibleForTesting
  Future<bool> debugSimulateShake({DateTime? now}) {
    return _triggerIfReady(now ?? DateTime.now());
  }

  @visibleForTesting
  void debugResetState() {
    _peakCount = 0;
    _lastPeakAt = null;
    _lastTriggeredAt = null;
  }
}
