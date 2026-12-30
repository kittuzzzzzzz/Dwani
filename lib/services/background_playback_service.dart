import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/music_models.dart';
import 'lock_screen_artwork.dart';

class BackgroundPlaybackService {
  BackgroundPlaybackService._() {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  static final BackgroundPlaybackService instance =
      BackgroundPlaybackService._();

  static const MethodChannel _channel =
      MethodChannel('com.music.dwani.dwani_music/background_audio');

  Future<void> Function()? onPlayRequested;
  Future<void> Function()? onPauseRequested;
  Future<void> Function()? onTogglePlayPauseRequested;
  Future<void> Function()? onSkipNextRequested;
  Future<void> Function()? onSkipPreviousRequested;
  Future<void> Function()? onStopRequested;

  bool _notificationPermissionChecked = false;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method != 'onMediaCommand') return null;
    final args = call.arguments as Map<Object?, Object?>?;
    final command = args?['command'] as String?;
    switch (command) {
      case 'play':
        await onPlayRequested?.call();
      case 'pause':
        await onPauseRequested?.call();
      case 'togglePlayPause':
        await onTogglePlayPauseRequested?.call();
      case 'next':
        await onSkipNextRequested?.call();
      case 'previous':
        await onSkipPreviousRequested?.call();
      case 'stop':
        await onStopRequested?.call();
    }
    return null;
  }

  Future<void> setBackgroundPlayEnabled(bool enabled) async {
    if (!_isWindows && !_isAndroid) return;
    try {
      await _channel.invokeMethod<void>(
        'setBackgroundPlayEnabled',
        {'enabled': enabled},
      );
    } catch (_) {}
  }

  Future<void> syncNowPlaying({
    required SongItem? song,
    required bool isPlaying,
    required bool hasNext,
    required bool hasPrevious,
  }) async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('updateNowPlaying', {
        'hasTrack': song != null,
        'title': song?.title ?? '',
        'artist': song?.artistText ?? '',
        'album': song?.album?.name ?? 'Spotune',
        'artworkUrl': LockScreenArtwork.upgradeArtworkUrl(
            song?.highResThumbnail ?? ''),
        'isPlaying': isPlaying,
        'hasNext': hasNext,
        'hasPrevious': hasPrevious,
      });
    } catch (_) {}
  }

  Future<bool> hasNotificationPermission() async {
    if (!_isAndroid) return true;
    try {
      final granted =
          await _channel.invokeMethod<bool>('hasNotificationPermission');
      return granted ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> requestNotificationPermission({bool force = false}) async {
    if (!_isAndroid) return true;
    if (!force && _notificationPermissionChecked) return true;
    _notificationPermissionChecked = true;
    try {
      final granted =
          await _channel.invokeMethod<bool>('requestNotificationPermission');
      return granted ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> showWindow() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('showWindow');
    } catch (_) {}
  }

  Future<void> hideToTray() async {
    if (!_isWindows) return;
    try {
      await _channel.invokeMethod<void>('hideToTray');
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> debugHandleMediaCommand(String command) async {
    await _handleMethodCall(
      MethodCall('onMediaCommand', {'command': command}),
    );
  }
}
