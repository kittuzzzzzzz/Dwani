import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/music_models.dart';
import '../theme/dwani_theme.dart';

enum DwaniAppWidgetKind {
  player(
    wireId: 'player',
    title: 'Spotune Now Playing',
    subtitle: '4×2 • Large artwork, like, queue & controls',
  ),
  mini(
    wireId: 'mini',
    title: 'Spotune Mini Bar',
    subtitle: '4×1 • Compact bar with artwork, like & controls',
  );

  final String wireId;
  final String title;
  final String subtitle;

  const DwaniAppWidgetKind({
    required this.wireId,
    required this.title,
    required this.subtitle,
  });
}

class HomeWidgetService {
  HomeWidgetService._() {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  static final HomeWidgetService instance = HomeWidgetService._();

  static const MethodChannel _channel =
      MethodChannel('com.music.dwani.dwani_music/app_widget');

  static const int _progressThrottleMs = 5000;

  Future<void> Function()? onPlayPauseRequested;
  Future<void> Function()? onSkipNextRequested;
  Future<void> Function()? onSkipPreviousRequested;
  Future<void> Function()? onToggleLikeRequested;

  /// Widget queue button: bring the app forward and open the queue.
  Future<void> Function()? onOpenQueueRequested;

  String? _lastVideoId;
  bool? _lastIsPlaying;
  bool? _lastIsLiked;
  DwaniThemeMode? _lastThemeMode;
  int? _lastDurationMs;
  int _lastSyncMs = 0;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method != 'onWidgetAction') return null;
    final args = call.arguments as Map<Object?, Object?>?;
    final action = args?['action'] as String?;
    switch (action) {
      case 'playPause':
        await onPlayPauseRequested?.call();
      case 'next':
        await onSkipNextRequested?.call();
      case 'previous':
        await onSkipPreviousRequested?.call();
      case 'toggleLike':
        await onToggleLikeRequested?.call();
      case 'openQueue':
        await onOpenQueueRequested?.call();
    }
    return null;
  }

  Future<void> syncNowPlaying({
    required SongItem? song,
    required bool isPlaying,
    required bool isLiked,
    required Duration position,
    required Duration duration,
    required DwaniThemeMode themeMode,
    bool force = false,
  }) async {
    if (!isSupported) return;

    final videoId = song?.videoId ?? '';
    final durationMs = duration.inMilliseconds.clamp(0, 1 << 30);
    final positionMs = position.inMilliseconds.clamp(0, durationMs > 0 ? durationMs : 1 << 30);
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    final stateChanged = force ||
        videoId != _lastVideoId ||
        isPlaying != _lastIsPlaying ||
        isLiked != _lastIsLiked ||
        themeMode != _lastThemeMode ||
        durationMs != _lastDurationMs;

    if (!stateChanged && nowMs - _lastSyncMs < _progressThrottleMs) {
      return;
    }

    _lastVideoId = videoId;
    _lastIsPlaying = isPlaying;
    _lastIsLiked = isLiked;
    _lastThemeMode = themeMode;
    _lastDurationMs = durationMs;
    _lastSyncMs = nowMs;

    final glass = DwaniGlassTheme.forMode(themeMode);

    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'hasTrack': song != null,
        'videoId': videoId,
        'title': song?.title ?? 'Spotune Music',
        'artist': song != null
            ? (song.artistText.isNotEmpty ? song.artistText : 'Spotune')
            : 'Tap to play your music',
        'thumbnailUrl': song?.highResThumbnail ?? '',
        'isPlaying': isPlaying,
        'isLiked': isLiked,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'themeMode': themeMode.name,
        'isDark': glass.isDark,
        'bgStartColor': glass.backgroundGradient.first.toARGB32(),
        'bgEndColor': glass.backgroundGradient.last.toARGB32(),
        'topRightGlowColor': glass.topRightGlow.toARGB32(),
        'topLeftGlowColor': glass.topLeftGlow.toARGB32(),
        'accentPrimaryColor': glass.accentPrimary.toARGB32(),
        'accentSecondaryColor': glass.accentSecondary.toARGB32(),
        'accentTertiaryColor': glass.accentTertiary.toARGB32(),
      });
    } catch (_) {}
  }

  /// True once when the app was cold-started from the widget queue
  /// button; the shell opens the queue sheet and clears the flag.
  Future<bool> consumePendingOpenQueue() async {
    if (!isSupported) return false;
    try {
      final pending =
          await _channel.invokeMethod<bool>('consumePendingOpenQueue');
      return pending ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isPinSupported() async {
    if (!isSupported) return false;
    try {
      final supported = await _channel.invokeMethod<bool>('isPinSupported');
      return supported ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPinWidget(DwaniAppWidgetKind kind) async {
    if (!isSupported) return false;
    try {
      final requested = await _channel.invokeMethod<bool>(
        'requestPinWidget',
        {'widgetType': kind.wireId},
      );
      return requested ?? false;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  Future<void> debugHandleWidgetAction(String action) async {
    await _handleMethodCall(
      MethodCall('onWidgetAction', {'action': action}),
    );
  }

  @visibleForTesting
  void debugResetSyncState() {
    _lastVideoId = null;
    _lastIsPlaying = null;
    _lastIsLiked = null;
    _lastThemeMode = null;
    _lastDurationMs = null;
    _lastSyncMs = 0;
  }
}
