import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:audio_session/audio_session.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../services/ai_dj.dart';
import '../services/animated_cover_service.dart';
import '../services/artist_eq_memory.dart';
import '../services/audio_pipeline.dart';
import '../services/audio_visualizer_service.dart';
import '../services/background_playback_service.dart';
import '../services/download_service.dart';
import '../services/dwani_audio_handler.dart';
import '../services/home_layout.dart';
import '../services/home_widget_service.dart';
import '../services/jiosaavn_service.dart';
import '../services/lossless_module_service.dart';
import '../services/listening_stats.dart';
import '../services/live_radio.dart';
import '../services/loudness_normalization.dart';
import '../services/playback_guard.dart';
import '../services/playlist_import.dart';
import '../services/lyrics_romanizer.dart';
import '../services/lyrics_service.dart';
import '../services/secure_secret_store.dart';
import '../services/smart_downloads.dart';
import '../services/stream_recovery.dart';
import '../services/shake_to_skip_service.dart';
import '../services/sleep_timer.dart';
import '../services/smart_playlists.dart';
import '../services/spotify_service.dart';
import '../services/wake_alarm.dart';
import '../services/windows_audio_proxy.dart';
import '../services/ytmusic_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/background_album_art.dart';

enum DwaniRepeatMode { off, all, one }

class DwaniSettingsProvider extends ChangeNotifier {
  static const _keyTheme = 'dwani_theme_mode';
  static const _keyHomeStyle = 'dwani_home_style';
  static const _keyPlayerTheme = 'dwani_player_theme';
  static const _keyCountry = 'dwani_country_code';
  static const _keyAudioQuality = 'dwani_audio_quality';
  static const _keyAudioFormat = 'dwani_audio_format';
  static const _keyLiquidGlassEnabled = 'dwani_liquid_glass_enabled';
  static const _keyBackgroundPlayEnabled = 'dwani_background_play_enabled';
  static const _keyAutoplayEnabled = 'dwani_autoplay_enabled';
  static const _keyAutomixEnabled = 'dwani_automix_enabled';
  static const _keyCrossfadeDurationSeconds = 'dwani_crossfade_duration_seconds';
  static const _keyShakeToSkipEnabled = 'dwani_shake_to_skip_enabled';
  static const _keyShakeSensitivity = 'dwani_shake_sensitivity';
  static const _keyLyricsProvider = 'dwani_lyrics_provider';
  static const _keyLyricsScriptMode = 'dwani_lyrics_script_mode';
  static const _keyAnimatedCoverArt = 'dwani_animated_cover_art_enabled';
  static const _keyAnimatedCoverProvider = 'dwani_animated_cover_provider';
  static const _keyFullCoverArt = 'dwani_full_cover_art_enabled';
  static const _keyCanvasFullCover = 'dwani_canvas_full_cover_enabled';
  static const _keyBackgroundAlbumArt =
      'dwani_background_album_art_enabled';
  static const _keyBackgroundAlbumArtBlur =
      'dwani_background_album_art_blur';
  static const _keyVisualizerEnabled = 'dwani_visualizer_enabled';
  static const _keyFullLockScreenArtwork =
      'dwani_full_lock_screen_artwork';
  static const _keySmartDownloadsEnabled = 'dwani_smart_downloads_enabled';
  static const _keySmartDownloadLiked = 'dwani_smart_download_liked';
  static const _keySmartWifiOnly = 'dwani_smart_download_wifi_only';
  static const _keySmartStorageLimit = 'dwani_smart_storage_limit';
  static const _keySleepFadeSeconds = 'dwani_sleep_fade_seconds';
  static const _keyNormalizeVolume = 'dwani_normalize_volume_enabled';
  static const _keyEmbedAlbumArt = DownloadService.embedAlbumArtPrefKey;
  static const _keyLoudnessTarget = 'dwani_loudness_target';
  static const _keyEqEnabled = 'dwani_eq_enabled';
  static const _keyEqPreset = 'dwani_eq_preset';
  static const _keyEqCustomGains = 'dwani_eq_custom_gains';
  static const _keyLoudnessEnhancerEnabled =
      'dwani_loudness_enhancer_enabled';
  static const _keyLoudnessEnhancerGain = 'dwani_loudness_enhancer_gain_db';
  static const _keySpatialEnabled = 'dwani_spatial_enabled';
  static const _keySpatialStrength = 'dwani_spatial_strength_percent';
  static const _keyArtistEqMemoryEnabled =
      'dwani_artist_eq_memory_enabled';
  static const _keyArtistEqMemoryEntries =
      'dwani_artist_eq_memory_entries';
  static const MethodChannel _liquidGlassChannel =
      MethodChannel('com.music.dwani.dwani_music/liquid_glass');

  DwaniThemeMode _themeMode = DwaniThemeMode.arcticBlue;
  HomeStyle _homeStyle = HomeStyle.youtubeMusic;
  DwaniPlayerThemeMode _playerTheme = DwaniPlayerThemeMode.auroraGlass;
  String _countryCode = 'IN';

  AudioQualityTier _audioQuality = AudioQualityTier.lossless;
  AudioFormatPreference _audioFormat = AudioFormatPreference.auto;

  bool _liquidGlassEnabled = true;
  bool _liquidGlassSupported =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  int? _androidSdkInt;
  bool _backgroundPlayEnabled = true;
  bool _autoplayEnabled = true;
  bool _automixEnabled = false;
  int _crossfadeDurationSeconds = 0;
  bool _shakeToSkipEnabled = true;
  ShakeSensitivity _shakeSensitivity = ShakeSensitivity.medium;
  bool _shakeSupported = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  LyricsProviderType _lyricsProvider = LyricsProviderType.auto;
  LyricsScriptMode _lyricsScriptMode = LyricsScriptMode.original;
  bool _animatedCoverArtEnabled = true;
  AnimatedCoverProviderPreference _animatedCoverProvider =
      AnimatedCoverProviderPreference.auto;
  bool _fullCoverArtEnabled = false;
  bool _canvasFullCoverEnabled = true;
  // Blurred album-art backdrop in Now Playing / karaoke / mini
  // player. On by default; blur is user-adjustable.
  bool _backgroundAlbumArtEnabled = true;
  double _backgroundAlbumArtBlur = BackgroundAlbumArt.defaultBlurSigma;
  // Beat-synced waveform/spectrum in Now Playing. On by default
  // (existing behaviour); turning it off stops native audio capture
  // entirely, which also saves battery and avoids the mic permission.
  bool _visualizerEnabled = true;
  // Full-size square artwork on the iOS/Android lock screen and
  // media notification. On by default; "Standard" hands the OS the
  // remote thumbnail unchanged.
  bool _fullLockScreenArtwork = true;
  bool _smartDownloadsEnabled = false;
  bool _smartDownloadLiked = true;
  bool _smartWifiOnly = true;
  SmartStorageLimit _smartStorageLimit = SmartStorageLimit.gb2;
  int _sleepFadeSeconds = SleepTimerLogic.defaultFadeSeconds;
  // On by default: normalization only attenuates/boosts within safe
  // bounds and only when the source reported loudness, so enabling it
  // can only even out track-to-track jumps.
  bool _normalizeVolumeEnabled = true;
  bool _embedAlbumArtEnabled = true;
  LoudnessTarget _loudnessTarget = LoudnessTarget.balanced;
  // Audio pipeline hardware effects. Defaults are inert (EQ off/flat,
  // enhancer off at 0 dB) so existing users hear no change.
  AudioPipelineConfig _audioPipeline = AudioPipelineConfig.defaults;

  // Per-artist EQ memory. Off by default so EQ never changes by
  // surprise; entries only auto-apply once the user opts in (or
  // explicitly remembers an artist). [_eqMemoryBaseline] is the
  // manual EQ to restore when a track has no memory, and it is
  // what gets persisted while a memory is applied — so killing the
  // app mid-track never makes an artist preset the new default.
  bool _artistEqMemoryEnabled = false;
  List<EqMemoryEntry> _eqMemoryEntries = const [];
  String? _appliedEqMemoryKey;
  AudioPipelineConfig? _eqMemoryBaseline;

  DwaniThemeMode get themeMode => _themeMode;
  HomeStyle get homeStyle => _homeStyle;
  DwaniPlayerThemeMode get playerTheme => _playerTheme;
  String get countryCode => _countryCode;

  AudioQualityTier get audioQuality => _audioQuality;
  AudioFormatPreference get audioFormat => _audioFormat;

  bool get liquidGlassEnabled => _liquidGlassEnabled;
  bool get liquidGlassSupported => _liquidGlassSupported;
  bool get isLiquidGlassActive =>
      _liquidGlassSupported && _liquidGlassEnabled;
  int? get androidSdkInt => _androidSdkInt;
  bool get backgroundPlayEnabled => _backgroundPlayEnabled;
  bool get autoplayEnabled => _autoplayEnabled;
  bool get automixEnabled => _automixEnabled;
  int get crossfadeDurationSeconds => _crossfadeDurationSeconds;
  bool get shakeToSkipEnabled => _shakeToSkipEnabled;
  ShakeSensitivity get shakeSensitivity => _shakeSensitivity;
  bool get shakeSupported => _shakeSupported;
  bool get isShakeToSkipActive => _shakeSupported && _shakeToSkipEnabled;
  LyricsProviderType get lyricsProvider => _lyricsProvider;
  LyricsScriptMode get lyricsScriptMode => _lyricsScriptMode;
  bool get animatedCoverArtEnabled => _animatedCoverArtEnabled;
  AnimatedCoverProviderPreference get animatedCoverProvider =>
      _animatedCoverProvider;
  bool get fullCoverArtEnabled => _fullCoverArtEnabled;
  bool get canvasFullCoverEnabled => _canvasFullCoverEnabled;
  bool get backgroundAlbumArtEnabled => _backgroundAlbumArtEnabled;
  bool get visualizerEnabled => _visualizerEnabled;
  bool get fullLockScreenArtwork => _fullLockScreenArtwork;
  double get backgroundAlbumArtBlur => _backgroundAlbumArtBlur;
  bool get smartDownloadsEnabled => _smartDownloadsEnabled;
  bool get smartDownloadLiked => _smartDownloadLiked;
  bool get smartWifiOnly => _smartWifiOnly;
  SmartStorageLimit get smartStorageLimit => _smartStorageLimit;
  int get sleepFadeSeconds => _sleepFadeSeconds;
  Duration get sleepFadeDuration => Duration(seconds: _sleepFadeSeconds);
  bool get normalizeVolumeEnabled => _normalizeVolumeEnabled;
  bool get embedAlbumArtEnabled => _embedAlbumArtEnabled;
  LoudnessTarget get loudnessTarget => _loudnessTarget;
  AudioPipelineConfig get audioPipeline => _audioPipeline;
  bool get equalizerEnabled => _audioPipeline.equalizerEnabled;
  EqPreset get eqPreset => _audioPipeline.eqPreset;
  bool get loudnessEnhancerEnabled =>
      _audioPipeline.loudnessEnhancerEnabled;
  double get loudnessEnhancerGainDb =>
      _audioPipeline.loudnessEnhancerGainDb;
  bool get spatialEnabled => _audioPipeline.spatialEnabled;
  double get spatialStrengthPercent =>
      _audioPipeline.spatialStrengthPercent;
  bool get artistEqMemoryEnabled => _artistEqMemoryEnabled;
  List<EqMemoryEntry> get eqMemoryEntries =>
      List.unmodifiable(_eqMemoryEntries);

  /// The memory entry currently auto-applied, if any.
  EqMemoryEntry? get appliedEqMemoryEntry {
    final key = _appliedEqMemoryKey;
    if (key == null) return null;
    for (final entry in _eqMemoryEntries) {
      if (entry.key == key) return entry;
    }
    return null;
  }

  bool get losslessModuleEnabled => LosslessModuleService.instance.enabled;
  bool get losslessModuleConfigured => LosslessModuleService.instance.isConfigured;
  String get losslessModuleName => LosslessModuleService.instance.moduleName;
  String get losslessModuleUrl => LosslessModuleService.instance.endpointUrl;
  String get losslessModuleAuthHeader => LosslessModuleService.instance.authHeader;

  @visibleForTesting
  void debugSetLiquidGlassSupported(bool supported, {int? sdkInt}) {
    _liquidGlassSupported = supported;
    _androidSdkInt = sdkInt;
    notifyListeners();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeStr = prefs.getString(_keyTheme);
    if (themeStr != null) {
      _themeMode = DwaniThemeMode.values.firstWhere(
        (e) => e.name == themeStr,
        orElse: () => DwaniThemeMode.arcticBlue,
      );
    }
    final playerThemeStr = prefs.getString(_keyPlayerTheme);
    if (playerThemeStr != null) {
      _playerTheme = DwaniPlayerThemeMode.values.firstWhere(
        (e) => e.name == playerThemeStr,
        orElse: () => DwaniPlayerThemeMode.auroraGlass,
      );
    }
    _homeStyle = HomeStyle.fromName(prefs.getString(_keyHomeStyle));
    _countryCode = prefs.getString(_keyCountry) ?? 'IN';

    final qualityStr = prefs.getString(_keyAudioQuality);
    if (qualityStr != null) {
      _audioQuality = AudioQualityTier.values.firstWhere(
        (e) => e.name == qualityStr,
        orElse: () => AudioQualityTier.lossless,
      );
    }
    final formatStr = prefs.getString(_keyAudioFormat);
    if (formatStr != null) {
      _audioFormat = AudioFormatPreference.values.firstWhere(
        (e) => e.name == formatStr,
        orElse: () => AudioFormatPreference.auto,
      );
    }

    _liquidGlassEnabled = prefs.getBool(_keyLiquidGlassEnabled) ?? true;
    _liquidGlassSupported =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    _backgroundPlayEnabled =
        prefs.getBool(_keyBackgroundPlayEnabled) ?? true;
    _autoplayEnabled = prefs.getBool(_keyAutoplayEnabled) ?? true;
    _automixEnabled = prefs.getBool(_keyAutomixEnabled) ?? false;
    _crossfadeDurationSeconds =
        (prefs.getInt(_keyCrossfadeDurationSeconds) ?? 0).clamp(0, 12);
    _shakeToSkipEnabled = prefs.getBool(_keyShakeToSkipEnabled) ?? true;
    final shakeSensStr = prefs.getString(_keyShakeSensitivity);
    if (shakeSensStr != null) {
      _shakeSensitivity = ShakeSensitivity.values.firstWhere(
        (e) => e.name == shakeSensStr,
        orElse: () => ShakeSensitivity.medium,
      );
    }
    _shakeSupported = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final lyricsProvStr = prefs.getString(_keyLyricsProvider);
    if (lyricsProvStr != null) {
      _lyricsProvider = LyricsProviderType.values.firstWhere(
        (e) => e.name == lyricsProvStr,
        orElse: () => LyricsProviderType.auto,
      );
    }
    _lyricsScriptMode =
        LyricsScriptMode.fromName(prefs.getString(_keyLyricsScriptMode));
    _animatedCoverArtEnabled = prefs.getBool(_keyAnimatedCoverArt) ?? true;
    final animProvStr = prefs.getString(_keyAnimatedCoverProvider);
    if (animProvStr != null) {
      _animatedCoverProvider = AnimatedCoverProviderPreference.values.firstWhere(
        (e) => e.name == animProvStr,
        orElse: () => AnimatedCoverProviderPreference.auto,
      );
    }
    _fullCoverArtEnabled = prefs.getBool(_keyFullCoverArt) ?? false;
    _canvasFullCoverEnabled = prefs.getBool(_keyCanvasFullCover) ?? true;
    _backgroundAlbumArtEnabled =
        prefs.getBool(_keyBackgroundAlbumArt) ?? true;
    _backgroundAlbumArtBlur = BackgroundAlbumArt.clampBlur(
      prefs.getDouble(_keyBackgroundAlbumArtBlur) ??
          BackgroundAlbumArt.defaultBlurSigma,
    );
    _visualizerEnabled = prefs.getBool(_keyVisualizerEnabled) ?? true;
    _fullLockScreenArtwork =
        prefs.getBool(_keyFullLockScreenArtwork) ?? true;
    DwaniAudioHandler.instance?.fullLockScreenArtwork =
        _fullLockScreenArtwork;
    if (!_visualizerEnabled) {
      unawaited(AudioVisualizerService.instance.stop());
    }
    _smartDownloadsEnabled =
        prefs.getBool(_keySmartDownloadsEnabled) ?? false;
    _smartDownloadLiked = prefs.getBool(_keySmartDownloadLiked) ?? true;
    _smartWifiOnly = prefs.getBool(_keySmartWifiOnly) ?? true;
    _smartStorageLimit =
        SmartStorageLimit.fromName(prefs.getString(_keySmartStorageLimit));
    _sleepFadeSeconds =
        (prefs.getInt(_keySleepFadeSeconds) ??
                SleepTimerLogic.defaultFadeSeconds)
            .clamp(0, 60);
    _normalizeVolumeEnabled = prefs.getBool(_keyNormalizeVolume) ?? true;
    _embedAlbumArtEnabled = prefs.getBool(_keyEmbedAlbumArt) ?? true;
    _loudnessTarget =
        LoudnessTarget.fromName(prefs.getString(_keyLoudnessTarget));
    _audioPipeline = AudioPipelineConfig(
      equalizerEnabled: prefs.getBool(_keyEqEnabled) ?? false,
      eqPreset: EqPreset.fromName(prefs.getString(_keyEqPreset)),
      customEqGainsDb: _decodeEqGains(prefs.getString(_keyEqCustomGains)),
      loudnessEnhancerEnabled:
          prefs.getBool(_keyLoudnessEnhancerEnabled) ?? false,
      loudnessEnhancerGainDb:
          (prefs.getDouble(_keyLoudnessEnhancerGain) ?? 0).clamp(0, 10),
      spatialEnabled: prefs.getBool(_keySpatialEnabled) ?? false,
      spatialStrengthPercent:
          (prefs.getDouble(_keySpatialStrength) ?? 50).clamp(0, 100),
    );
    _artistEqMemoryEnabled =
        prefs.getBool(_keyArtistEqMemoryEnabled) ?? false;
    _eqMemoryEntries =
        EqMemoryStore.decode(prefs.getString(_keyArtistEqMemoryEntries));
    AudioPipelineEffects.instance.updateConfig(_audioPipeline);

    await LosslessModuleService.instance.loadConfig();

    notifyListeners();
    unawaited(_refreshLiquidGlassSupport());
    unawaited(_refreshShakeSupport());
    unawaited(
      BackgroundPlaybackService.instance
          .setBackgroundPlayEnabled(_backgroundPlayEnabled),
    );
    unawaited(
      ShakeToSkipService.instance.configure(
        enabled: isShakeToSkipActive,
        sensitivity: _shakeSensitivity,
      ),
    );
  }

  Future<void> _refreshShakeSupport() async {
    final supported = await ShakeToSkipService.instance.queryHardwareSupport();
    if (supported != null && _shakeSupported != supported) {
      _shakeSupported = supported;
      notifyListeners();
      unawaited(
        ShakeToSkipService.instance.configure(
          enabled: isShakeToSkipActive,
          sensitivity: _shakeSensitivity,
        ),
      );
    }
  }

  Future<void> _refreshLiquidGlassSupport() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      if (_liquidGlassSupported) {
        _liquidGlassSupported = false;
        notifyListeners();
      }
      return;
    }
    try {
      final info = await _liquidGlassChannel
          .invokeMapMethod<String, dynamic>('getSupportInfo');
      if (info != null) {
        final supported = info['supported'] as bool? ?? true;
        final sdkInt = info['sdkInt'] as int?;
        if (_liquidGlassSupported != supported || _androidSdkInt != sdkInt) {
          _liquidGlassSupported = supported;
          _androidSdkInt = sdkInt;
          notifyListeners();
        }
      }
    } catch (_) {
      // Keep platform default when native channel is unavailable (e.g. unit tests).
    }
  }

  Future<void> setLiquidGlassEnabled(bool enabled) async {
    _liquidGlassEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyLiquidGlassEnabled, enabled);
  }

  Future<void> setBackgroundPlayEnabled(bool enabled) async {
    _backgroundPlayEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyBackgroundPlayEnabled, enabled);
    await BackgroundPlaybackService.instance.setBackgroundPlayEnabled(enabled);
    if (enabled) {
      unawaited(
        BackgroundPlaybackService.instance
            .requestNotificationPermission(force: true),
      );
    }
  }

  Future<void> setAutoplayEnabled(bool enabled) async {
    _autoplayEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoplayEnabled, enabled);
  }

  Future<void> setAutomixEnabled(bool enabled) async {
    _automixEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutomixEnabled, enabled);
  }

  Future<void> setCrossfadeDurationSeconds(int seconds) async {
    final clamped = seconds.clamp(0, 12);
    if (_crossfadeDurationSeconds == clamped) return;
    _crossfadeDurationSeconds = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyCrossfadeDurationSeconds, clamped);
  }

  Future<void> setShakeToSkipEnabled(bool enabled) async {
    _shakeToSkipEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShakeToSkipEnabled, enabled);
    await ShakeToSkipService.instance.configure(
      enabled: isShakeToSkipActive,
      sensitivity: _shakeSensitivity,
    );
  }

  Future<void> setShakeSensitivity(ShakeSensitivity sensitivity) async {
    _shakeSensitivity = sensitivity;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyShakeSensitivity, sensitivity.name);
    await ShakeToSkipService.instance.configure(
      enabled: isShakeToSkipActive,
      sensitivity: _shakeSensitivity,
    );
  }

  Future<void> setThemeMode(DwaniThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyTheme, mode.name);
  }

  Future<void> setHomeStyle(HomeStyle style) async {
    _homeStyle = style;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyHomeStyle, style.name);
  }

  Future<void> setPlayerTheme(DwaniPlayerThemeMode mode) async {
    _playerTheme = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPlayerTheme, mode.name);
  }

  Future<void> setCountryCode(String code) async {
    _countryCode = code;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCountry, code);
  }

  Future<void> setLyricsProvider(LyricsProviderType provider) async {
    _lyricsProvider = provider;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLyricsProvider, provider.name);
  }

  Future<void> setLyricsScriptMode(LyricsScriptMode mode) async {
    _lyricsScriptMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLyricsScriptMode, mode.name);
  }

  Future<void> setAnimatedCoverArtEnabled(bool enabled) async {
    _animatedCoverArtEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAnimatedCoverArt, enabled);
  }

  Future<void> setAnimatedCoverProvider(
    AnimatedCoverProviderPreference provider,
  ) async {
    _animatedCoverProvider = provider;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAnimatedCoverProvider, provider.name);
  }

  Future<void> setFullCoverArtEnabled(bool enabled) async {
    _fullCoverArtEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyFullCoverArt, enabled);
  }

  Future<void> setCanvasFullCoverEnabled(bool enabled) async {
    _canvasFullCoverEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCanvasFullCover, enabled);
  }

  Future<void> setBackgroundAlbumArtEnabled(bool enabled) async {
    if (_backgroundAlbumArtEnabled == enabled) return;
    _backgroundAlbumArtEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyBackgroundAlbumArt, enabled);
  }

  Future<void> setVisualizerEnabled(bool enabled) async {
    if (_visualizerEnabled == enabled) return;
    _visualizerEnabled = enabled;
    notifyListeners();
    if (!enabled) {
      // Release native capture immediately, even if a visualizer
      // widget is still mounted somewhere behind this screen.
      unawaited(AudioVisualizerService.instance.stop());
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyVisualizerEnabled, enabled);
  }

  Future<void> setFullLockScreenArtwork(bool full) async {
    if (_fullLockScreenArtwork == full) return;
    _fullLockScreenArtwork = full;
    notifyListeners();
    DwaniAudioHandler.instance?.setFullLockScreenArtwork(full);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyFullLockScreenArtwork, full);
  }

  Future<void> setBackgroundAlbumArtBlur(double blur) async {
    final clamped = BackgroundAlbumArt.clampBlur(blur);
    if (_backgroundAlbumArtBlur == clamped) return;
    _backgroundAlbumArtBlur = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyBackgroundAlbumArtBlur, clamped);
  }

  Future<void> setAudioQuality(AudioQualityTier tier) async {
    _audioQuality = tier;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAudioQuality, tier.name);
  }

  Future<void> setAudioFormat(AudioFormatPreference format) async {
    _audioFormat = format;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAudioFormat, format.name);
  }

  Future<void> setSmartDownloadsEnabled(bool enabled) async {
    _smartDownloadsEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySmartDownloadsEnabled, enabled);
  }

  Future<void> setSmartDownloadLiked(bool enabled) async {
    _smartDownloadLiked = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySmartDownloadLiked, enabled);
  }

  Future<void> setSmartWifiOnly(bool enabled) async {
    _smartWifiOnly = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySmartWifiOnly, enabled);
  }

  Future<void> setSmartStorageLimit(SmartStorageLimit limit) async {
    _smartStorageLimit = limit;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySmartStorageLimit, limit.name);
  }

  Future<void> setSleepFadeSeconds(int seconds) async {
    final clamped = seconds.clamp(0, 60);
    if (_sleepFadeSeconds == clamped) return;
    _sleepFadeSeconds = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keySleepFadeSeconds, clamped);
  }

  Future<void> setNormalizeVolumeEnabled(bool enabled) async {
    if (_normalizeVolumeEnabled == enabled) return;
    _normalizeVolumeEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyNormalizeVolume, enabled);
  }

  Future<void> setEmbedAlbumArtEnabled(bool enabled) async {
    if (_embedAlbumArtEnabled == enabled) return;
    _embedAlbumArtEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyEmbedAlbumArt, enabled);
  }

  Future<void> setLoudnessTarget(LoudnessTarget target) async {
    if (_loudnessTarget == target) return;
    _loudnessTarget = target;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLoudnessTarget, target.name);
  }

  static List<double> _decodeEqGains(String? raw) {
    if (raw == null || raw.isEmpty) return const [0, 0, 0, 0, 0];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List && decoded.length == 5) {
        return decoded
            .map<double>((e) => (e as num).toDouble().clamp(-15, 15).toDouble())
            .toList();
      }
    } catch (_) {}
    return const [0, 0, 0, 0, 0];
  }

  Future<void> _saveAudioPipeline() async {
    AudioPipelineEffects.instance.updateConfig(_audioPipeline);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    // While an artist memory is auto-applied, persist the manual
    // baseline EQ, not the applied one.
    final persistEq =
        (_appliedEqMemoryKey != null && _eqMemoryBaseline != null)
            ? _eqMemoryBaseline!
            : _audioPipeline;
    await prefs.setBool(_keyEqEnabled, persistEq.equalizerEnabled);
    await prefs.setString(_keyEqPreset, persistEq.eqPreset.name);
    await prefs.setString(
        _keyEqCustomGains, jsonEncode(persistEq.customEqGainsDb));
    await prefs.setBool(_keyLoudnessEnhancerEnabled,
        _audioPipeline.loudnessEnhancerEnabled);
    await prefs.setDouble(
        _keyLoudnessEnhancerGain, _audioPipeline.loudnessEnhancerGainDb);
    await prefs.setBool(_keySpatialEnabled, _audioPipeline.spatialEnabled);
    await prefs.setDouble(
        _keySpatialStrength, _audioPipeline.spatialStrengthPercent);
  }

  /// A manual EQ change supersedes any auto-applied artist memory:
  /// the manual setup becomes the new baseline for later tracks.
  void _clearEqMemoryApplied() {
    _appliedEqMemoryKey = null;
    _eqMemoryBaseline = null;
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    if (_audioPipeline.equalizerEnabled == enabled) return;
    _clearEqMemoryApplied();
    _audioPipeline = _audioPipeline.copyWith(equalizerEnabled: enabled);
    await _saveAudioPipeline();
  }

  Future<void> setEqPreset(EqPreset preset) async {
    _clearEqMemoryApplied();
    if (preset != EqPreset.vocalReduce) {
      // A manual preset choice supersedes any karaoke restore point.
      _preVocalReducePreset = null;
      _preVocalReduceEqEnabled = null;
    }
    _audioPipeline = _audioPipeline.copyWith(
      eqPreset: preset,
      // Choosing a preset implies wanting to hear it.
      equalizerEnabled: true,
    );
    await _saveAudioPipeline();
  }

  // EQ state to restore when karaoke vocal reduction is switched
  // off. Session-only: after a restart with the preset persisted,
  // switching off falls back to flat/EQ-off.
  EqPreset? _preVocalReducePreset;
  bool? _preVocalReduceEqEnabled;

  /// Karaoke vocal reduction is the EQ-based [EqPreset.vocalReduce]
  /// curve (deep vocal-mid cut), not true vocal removal — Android
  /// has no public vocal-suppressor audio effect to call.
  bool get vocalReduceEnabled =>
      _audioPipeline.equalizerEnabled &&
      _audioPipeline.eqPreset == EqPreset.vocalReduce;

  Future<void> setVocalReduceEnabled(bool enabled) async {
    if (enabled == vocalReduceEnabled) return;
    _clearEqMemoryApplied();
    if (enabled) {
      _preVocalReducePreset = _audioPipeline.eqPreset;
      _preVocalReduceEqEnabled = _audioPipeline.equalizerEnabled;
      _audioPipeline = _audioPipeline.copyWith(
        eqPreset: EqPreset.vocalReduce,
        equalizerEnabled: true,
      );
    } else {
      _audioPipeline = _audioPipeline.copyWith(
        eqPreset: _preVocalReducePreset ?? EqPreset.flat,
        equalizerEnabled: _preVocalReduceEqEnabled ?? false,
      );
      _preVocalReducePreset = null;
      _preVocalReduceEqEnabled = null;
    }
    await _saveAudioPipeline();
  }

  Future<void> setCustomEqGain(int bandIndex, double gainDb) async {
    if (bandIndex < 0 || bandIndex >= 5) return;
    final gains = List<double>.of(_audioPipeline.customEqGainsDb);
    _clearEqMemoryApplied();
    _preVocalReducePreset = null;
    _preVocalReduceEqEnabled = null;
    // Start custom curve from what is currently audible.
    if (_audioPipeline.eqPreset != EqPreset.custom) {
      gains.setAll(0, _audioPipeline.effectiveCanonicalGainsDb);
    }
    gains[bandIndex] = gainDb.clamp(-15, 15);
    _audioPipeline = _audioPipeline.copyWith(
      eqPreset: EqPreset.custom,
      customEqGainsDb: gains,
      equalizerEnabled: true,
    );
    await _saveAudioPipeline();
  }

  Future<void> setLoudnessEnhancerEnabled(bool enabled) async {
    if (_audioPipeline.loudnessEnhancerEnabled == enabled) return;
    _audioPipeline =
        _audioPipeline.copyWith(loudnessEnhancerEnabled: enabled);
    await _saveAudioPipeline();
  }

  Future<void> setLoudnessEnhancerGainDb(double gainDb) async {
    _audioPipeline = _audioPipeline.copyWith(
      loudnessEnhancerGainDb: gainDb.clamp(0, 10),
      loudnessEnhancerEnabled: gainDb > 0
          ? true
          : _audioPipeline.loudnessEnhancerEnabled,
    );
    await _saveAudioPipeline();
  }

  Future<void> setSpatialEnabled(bool enabled) async {
    if (_audioPipeline.spatialEnabled == enabled) return;
    _audioPipeline = _audioPipeline.copyWith(spatialEnabled: enabled);
    await _saveAudioPipeline();
  }

  Future<void> setSpatialStrengthPercent(double percent) async {
    final clamped = percent.clamp(0, 100).toDouble();
    _audioPipeline = _audioPipeline.copyWith(
      spatialStrengthPercent: clamped,
      // Dragging the strength slider implies wanting to hear it,
      // same as the loudness enhancer gain slider.
      spatialEnabled: clamped > 0 ? true : _audioPipeline.spatialEnabled,
    );
    await _saveAudioPipeline();
  }

  Future<void> _saveEqMemory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(
        _keyArtistEqMemoryEnabled, _artistEqMemoryEnabled);
    await prefs.setString(
        _keyArtistEqMemoryEntries, EqMemoryStore.encode(_eqMemoryEntries));
  }

  /// Restores the manual baseline EQ if a memory is applied.
  void _restoreEqMemoryBaseline() {
    final baseline = _eqMemoryBaseline;
    if (_appliedEqMemoryKey != null && baseline != null) {
      _audioPipeline = _audioPipeline.copyWith(
        equalizerEnabled: baseline.equalizerEnabled,
        eqPreset: baseline.eqPreset,
        customEqGainsDb: baseline.customEqGainsDb,
      );
    }
    _clearEqMemoryApplied();
  }

  Future<void> setArtistEqMemoryEnabled(bool enabled) async {
    if (_artistEqMemoryEnabled == enabled) return;
    _artistEqMemoryEnabled = enabled;
    if (!enabled) {
      // Turning memory off hands EQ back to the manual baseline.
      _restoreEqMemoryBaseline();
    }
    await _saveEqMemory();
    await _saveAudioPipeline();
  }

  /// Remembers the current EQ setup for [song]'s primary artist
  /// (or its genre, when [kind] is [EqMemoryKind.genre] and the
  /// track carries genre metadata). Remembering is an explicit
  /// opt-in, so it also turns auto-apply on. Returns false when
  /// the song has no usable artist/genre name.
  Future<bool> rememberEqForSong(
    SongItem song, {
    EqMemoryKind kind = EqMemoryKind.artist,
  }) async {
    final name = kind == EqMemoryKind.artist
        ? primaryArtistName(song)
        : (song.genre?.trim().isNotEmpty == true
            ? song.genre!.trim()
            : null);
    if (name == null) return false;
    final entry = EqMemoryEntry(
      kind: kind,
      displayName: name,
      preset: _audioPipeline.eqPreset,
      customEqGainsDb: List.of(_audioPipeline.customEqGainsDb),
      equalizerEnabled: _audioPipeline.equalizerEnabled,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _eqMemoryEntries = EqMemoryStore.upsert(_eqMemoryEntries, entry);
    _artistEqMemoryEnabled = true;
    if (_appliedEqMemoryKey == null) {
      // Current EQ is the manual baseline other artists return to.
      _eqMemoryBaseline = _audioPipeline;
    }
    _appliedEqMemoryKey = entry.key;
    await _saveEqMemory();
    await _saveAudioPipeline();
    return true;
  }

  Future<void> removeEqMemoryEntry(String key) async {
    _eqMemoryEntries =
        _eqMemoryEntries.where((e) => e.key != key).toList();
    if (_appliedEqMemoryKey == key) {
      _restoreEqMemoryBaseline();
    }
    await _saveEqMemory();
    await _saveAudioPipeline();
  }

  Future<void> clearEqMemoryEntries() async {
    if (_eqMemoryEntries.isEmpty) return;
    _eqMemoryEntries = const [];
    _restoreEqMemoryBaseline();
    await _saveEqMemory();
    await _saveAudioPipeline();
  }

  /// Auto-applies EQ memory for a track that just started: the
  /// artist's (or genre's) remembered setup when one exists, the
  /// manual baseline otherwise. No-op when memory is off, during
  /// karaoke vocal reduction (which owns the EQ), and for live
  /// radio pseudo-tracks.
  Future<void> applyEqMemoryForSong(SongItem song) async {
    if (!_artistEqMemoryEnabled) return;
    if (vocalReduceEnabled) return;
    if (song.videoId.startsWith('live-radio:')) return;
    final entry = EqMemoryStore.lookup(_eqMemoryEntries, song);
    if (entry == null) {
      if (_appliedEqMemoryKey != null) {
        _restoreEqMemoryBaseline();
        await _saveAudioPipeline();
      }
      return;
    }
    if (_appliedEqMemoryKey == entry.key) return;
    if (_appliedEqMemoryKey == null) {
      _eqMemoryBaseline = _audioPipeline;
    }
    _appliedEqMemoryKey = entry.key;
    _audioPipeline = _audioPipeline.copyWith(
      equalizerEnabled: entry.equalizerEnabled,
      eqPreset: entry.preset,
      customEqGainsDb: List.of(entry.customEqGainsDb),
    );
    await _saveAudioPipeline();
  }

  /// Resets the whole pipeline to shipped defaults: normalization on
  /// (Balanced), EQ off/flat, spatial off, enhancer off, crossfade 0,
  /// automix off,
  /// sleep fade 30s.
  Future<void> resetAudioPipeline() async {
    _preVocalReducePreset = null;
    _preVocalReduceEqEnabled = null;
    // Memory auto-apply turns off with the reset; the remembered
    // entries themselves are user data and are kept.
    _clearEqMemoryApplied();
    _artistEqMemoryEnabled = false;
    _audioPipeline = AudioPipelineConfig.defaults;
    _normalizeVolumeEnabled = true;
    _loudnessTarget = LoudnessTarget.balanced;
    _crossfadeDurationSeconds = 0;
    _automixEnabled = false;
    _sleepFadeSeconds = SleepTimerLogic.defaultFadeSeconds;
    AudioPipelineEffects.instance.updateConfig(_audioPipeline);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyNormalizeVolume, true);
    await prefs.setString(_keyLoudnessTarget, LoudnessTarget.balanced.name);
    await prefs.setInt(_keyCrossfadeDurationSeconds, 0);
    await prefs.setBool(_keyAutomixEnabled, false);
    await prefs.setInt(_keySleepFadeSeconds, _sleepFadeSeconds);
    await prefs.setBool(_keyArtistEqMemoryEnabled, false);
    await _saveAudioPipeline();
  }

  Future<void> setLosslessModuleConfig({
    bool? enabled,
    String? moduleName,
    String? endpointUrl,
    String? authHeader,
  }) async {
    await LosslessModuleService.instance.saveConfig(
      enabled: enabled,
      moduleName: moduleName,
      endpointUrl: endpointUrl,
      authHeader: authHeader,
    );
    notifyListeners();
  }

  Future<void> clearLosslessModuleConfig() async {
    await LosslessModuleService.instance.clearConfig();
    notifyListeners();
  }
}

class DwaniAuthProvider extends ChangeNotifier {
  static const _keyCookie = 'dwani_ytm_cookie';
  static const _keyAccount = 'dwani_ytm_account';
  static const MethodChannel _cookieChannel =
      MethodChannel('com.music.dwani.dwani_music/ytm_cookies');

  String? _cookie;
  YtmAccountInfo? _account;
  bool _isLoading = false;
  String? _error;

  List<SongItem> _ytmLikedSongs = [];
  List<HomeCardItem> _ytmPlaylists = [];
  List<HomeCardItem> _ytmArtists = [];

  bool get isSignedIn =>
      _cookie != null && YtMusicService.extractSapisid(_cookie) != null;
  YtmAccountInfo? get account => _account;
  bool get isLoading => _isLoading;
  String? get error => _error;
  List<SongItem> get ytmLikedSongs => List.unmodifiable(_ytmLikedSongs);
  List<HomeCardItem> get ytmPlaylists => List.unmodifiable(_ytmPlaylists);
  List<HomeCardItem> get ytmArtists => List.unmodifiable(_ytmArtists);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _cookie =
        await SecureSecretStore.instance.readMigrating(_keyCookie, prefs);
    YtMusicService.instance.setAuthCookie(_cookie);

    final rawAcc = prefs.getString(_keyAccount);
    if (rawAcc != null && rawAcc.isNotEmpty) {
      try {
        _account = YtmAccountInfo.fromJson(
          jsonDecode(rawAcc) as Map<String, dynamic>,
        );
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<bool> signInWithCookie(
    String rawCookie, {
    String countryCode = 'IN',
  }) async {
    final cookie = YtMusicService.normalizeCookieInput(rawCookie);
    if (YtMusicService.extractSapisid(cookie) == null) {
      _error = 'Sign-in cookie missing SAPISID. Please complete Google login.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    YtMusicService.instance.setAuthCookie(cookie);
    try {
      final info = await YtMusicService.instance.fetchAccountInfo();
      if (info == null) {
        YtMusicService.instance.setAuthCookie(_cookie);
        _isLoading = false;
        _error = 'Could not verify Google account for YouTube Music.';
        notifyListeners();
        return false;
      }

      _cookie = cookie;
      _account = info;
      final prefs = await SharedPreferences.getInstance();
      await SecureSecretStore.instance
          .write(_keyCookie, cookie, prefs: prefs);
      await prefs.setString(_keyAccount, jsonEncode(info.toJson()));

      await refreshYtmLibrary(countryCode: countryCode);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (_) {
      YtMusicService.instance.setAuthCookie(_cookie);
      _isLoading = false;
      _error = 'Failed to connect to your Google account.';
      notifyListeners();
      return false;
    }
  }

  Future<void> refreshYtmLibrary({String countryCode = 'IN'}) async {
    if (!isSignedIn) return;
    _isLoading = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        YtMusicService.instance
            .getYtmLikedSongs(countryCode: countryCode)
            .catchError((_) => <SongItem>[]),
        YtMusicService.instance
            .getYtmLibraryPlaylists(countryCode: countryCode)
            .catchError((_) => <HomeCardItem>[]),
        YtMusicService.instance
            .getYtmSubscribedArtists(countryCode: countryCode)
            .catchError((_) => <HomeCardItem>[]),
      ]);
      _ytmLikedSongs = results[0] as List<SongItem>;
      _ytmPlaylists = results[1] as List<HomeCardItem>;
      _ytmArtists = results[2] as List<HomeCardItem>;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _cookie = null;
    _account = null;
    _error = null;
    _ytmLikedSongs = [];
    _ytmPlaylists = [];
    _ytmArtists = [];
    YtMusicService.instance.setAuthCookie(null);
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await SecureSecretStore.instance.delete(_keyCookie, prefs: prefs);
    await prefs.remove(_keyAccount);

    try {
      await _cookieChannel.invokeMethod<bool>('clearCookies');
    } catch (_) {}
  }
}

class DwaniLibraryProvider extends ChangeNotifier {
  static const _keyLiked = 'dwani_liked_songs';
  static const _keyHistory = 'dwani_history';
  static const _keyPlayCounts = 'dwani_play_counts';
  static const _keyPlayEvents = 'dwani_play_events';
  static const _keyPlaylists = 'dwani_local_playlists';
  static const _keySavedCollections = 'dwani_saved_collections';
  static const _keyFollowedArtists = 'dwani_followed_artists';
  static const _keySearchHistory = 'dwani_search_history';

  List<SongItem> _likedSongs = [];
  List<SongItem> _history = [];
  Map<String, int> _playCounts = {};
  List<PlayEvent> _playEvents = [];
  List<LocalPlaylist> _playlists = [];
  List<HomeCardItem> _savedCollections = [];
  List<HomeCardItem> _followedArtists = [];
  List<String> _searchHistory = [];

  List<SongItem> get likedSongs => List.unmodifiable(_likedSongs);
  List<SongItem> get history => List.unmodifiable(_history);
  Map<String, int> get playCounts => Map.unmodifiable(_playCounts);
  List<PlayEvent> get playEvents => List.unmodifiable(_playEvents);

  /// Songs the library can still resolve metadata for, by videoId.
  Map<String, SongItem> get knownSongs {
    final map = <String, SongItem>{};
    for (final s in _history) {
      map[s.videoId] = s;
    }
    for (final s in _likedSongs) {
      map[s.videoId] = s;
    }
    for (final pl in _playlists) {
      for (final s in pl.songs) {
        map[s.videoId] = s;
      }
    }
    return map;
  }
  List<LocalPlaylist> get playlists => List.unmodifiable(_playlists);
  List<HomeCardItem> get savedCollections => List.unmodifiable(_savedCollections);
  List<HomeCardItem> get followedArtists => List.unmodifiable(_followedArtists);
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  List<SongItem> get replayMix {
    final map = <String, SongItem>{};
    for (final s in [..._history, ..._likedSongs]) {
      map[s.videoId] = s;
    }
    final list = map.values.toList();
    list.sort((a, b) => (_playCounts[b.videoId] ?? 0).compareTo(_playCounts[a.videoId] ?? 0));
    return list.take(25).toList();
  }

  int get totalPlays => _playCounts.values.fold(0, (sum, v) => sum + v);

  /// Smart playlists, recomputed from listening stats on every read
  /// so they auto-update as songs are played/liked. Never stored.
  List<SmartPlaylistEntry> smartPlaylist(SmartPlaylistKind kind) =>
      SmartPlaylists.entries(
        kind,
        playEvents: _playEvents,
        playCounts: _playCounts,
        likedSongs: _likedSongs,
        knownSongs: knownSongs,
      );

  List<SongItem> get onRepeatSongs =>
      smartPlaylist(SmartPlaylistKind.onRepeat).map((e) => e.song).toList();

  List<SongItem> get forgottenFavouriteSongs =>
      smartPlaylist(SmartPlaylistKind.forgottenFavourites)
          .map((e) => e.song)
          .toList();

  bool isLiked(String videoId) => _likedSongs.any((s) => s.videoId == videoId);

  bool isCollectionSaved(String browseId) =>
      _savedCollections.any((c) => c.browseId == browseId);

  bool isArtistFollowed(String browseId) =>
      _followedArtists.any((a) => a.browseId == browseId);

  List<DownloadedSong> get downloadedEntries => DownloadService.instance.entries;
  List<SongItem> get downloadedSongs => DownloadService.instance.songs;
  int get totalDownloadBytes => DownloadService.instance.totalBytes;
  bool isDownloaded(String videoId) =>
      DownloadService.instance.isDownloaded(videoId);
  bool isDownloading(String videoId) =>
      DownloadService.instance.isDownloading(videoId);
  double? downloadProgress(String videoId) =>
      DownloadService.instance.progressOf(videoId);
  DownloadedSong? downloadedEntry(String videoId) =>
      DownloadService.instance.getEntry(videoId);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();

    _likedSongs = _decodeList(prefs.getString(_keyLiked), SongItem.fromJson);
    _history = _decodeList(prefs.getString(_keyHistory), SongItem.fromJson);
    _playlists = _decodeList(prefs.getString(_keyPlaylists), LocalPlaylist.fromJson);
    _savedCollections =
        _decodeList(prefs.getString(_keySavedCollections), HomeCardItem.fromJson);
    _followedArtists =
        _decodeList(prefs.getString(_keyFollowedArtists), HomeCardItem.fromJson);
    _searchHistory = prefs.getStringList(_keySearchHistory) ?? [];

    _playCounts = {};
    final countsRaw = prefs.getString(_keyPlayCounts);
    if (countsRaw != null) {
      try {
        final decoded = jsonDecode(countsRaw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (k is String && v is num && v > 0) {
              _playCounts[k] = v.toInt();
            }
          });
        }
      } catch (_) {
        _playCounts = {};
      }
    }

    _playEvents = [];
    final eventsRaw = prefs.getString(_keyPlayEvents);
    if (eventsRaw != null && eventsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(eventsRaw);
        if (decoded is List) {
          _playEvents = ListeningStats.capEvents(
            decoded
                .map(PlayEvent.tryFromJson)
                .whereType<PlayEvent>()
                .toList(),
          );
        }
      } catch (_) {
        _playEvents = [];
      }
    }
    await DownloadService.instance.load();
    notifyListeners();
  }

  List<T> _decodeList<T>(String? raw, T Function(Map<String, dynamic>) fromJson) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final out = <T>[];
      for (final e in decoded) {
        try {
          if (e is Map) out.add(fromJson(Map<String, dynamic>.from(e)));
        } catch (_) {
          // One corrupt entry must not wipe the whole list.
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveList<T>(String key, List<T> items, Map<String, dynamic> Function(T) toJson) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(items.map(toJson).toList()));
  }

  Future<void> toggleLike(SongItem song) async {
    final idx = _likedSongs.indexWhere((s) => s.videoId == song.videoId);
    final nowLiked = idx < 0;
    if (idx >= 0) {
      _likedSongs.removeAt(idx);
    } else {
      _likedSongs.insert(0, song);
    }
    notifyListeners();
    await _saveList(_keyLiked, _likedSongs, (s) => s.toJson());
    if (YtMusicService.instance.isSignedIn) {
      unawaited(YtMusicService.instance.syncLikeToYtm(song.videoId, nowLiked));
    }
  }

  Future<void> recordPlay(SongItem song) async {
    _history.removeWhere((s) => s.videoId == song.videoId);
    _history.insert(0, song);
    if (_history.length > 100) {
      _history = _history.take(100).toList();
    }
    _playCounts[song.videoId] = (_playCounts[song.videoId] ?? 0) + 1;
    _playEvents = ListeningStats.capEvents([
      ..._playEvents,
      PlayEvent.fromSong(song, DateTime.now()),
    ]);
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyHistory, jsonEncode(_history.map((s) => s.toJson()).toList()));
    await prefs.setString(_keyPlayCounts, jsonEncode(_playCounts));
    await prefs.setString(
      _keyPlayEvents,
      jsonEncode(_playEvents.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> clearHistory() async {
    _history.clear();
    _playCounts.clear();
    _playEvents = [];
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyHistory);
    await prefs.remove(_keyPlayCounts);
    await prefs.remove(_keyPlayEvents);
  }

  Future<LocalPlaylist> createPlaylist(String name, {SongItem? initialSong}) async {
    final playlist = LocalPlaylist(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim(),
      songs: initialSong != null ? [initialSong] : [],
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _playlists.insert(0, playlist);
    notifyListeners();
    await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
    return playlist;
  }

  LocalPlaylist? findImportedPlaylist(
    ImportSource source,
    String sourcePlaylistId,
  ) {
    for (final pl in _playlists) {
      if (pl.importSource == source.key &&
          pl.importSourcePlaylistId == sourcePlaylistId) {
        return pl;
      }
    }
    return null;
  }

  /// Save a cross-source import as a local playlist. If this source
  /// playlist was imported before, merge into it (dedupe by source
  /// track id / videoId) instead of creating a duplicate.
  Future<({LocalPlaylist playlist, int added, bool updated})>
      saveImportedPlaylist({
    required String name,
    required ImportSource source,
    required String sourcePlaylistId,
    required List<ImportedSongEntry> entries,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = findImportedPlaylist(source, sourcePlaylistId);
    if (existing != null) {
      final merged = PlaylistImportMerge.merge(
        existing: existing.songs,
        existingSourceIds: existing.importTrackSourceIds,
        incoming: entries,
      );
      final updated = existing.copyWith(
        name: name.trim().isEmpty ? existing.name : name.trim(),
        songs: merged.songs,
        importedAtMs: now,
        importTrackSourceIds: merged.sourceIds,
        lastSyncedAtMs: now,
      );
      final idx = _playlists.indexWhere((p) => p.id == existing.id);
      _playlists[idx] = updated;
      notifyListeners();
      await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
      return (playlist: updated, added: merged.added, updated: true);
    }
    final merged = PlaylistImportMerge.merge(
      existing: const [],
      existingSourceIds: const {},
      incoming: entries,
    );
    final playlist = LocalPlaylist(
      id: 'pl_import_${now}_${source.key}',
      name: name.trim().isEmpty ? 'Imported Playlist' : name.trim(),
      songs: merged.songs,
      createdAtMs: now,
      importSource: source.key,
      importSourcePlaylistId: sourcePlaylistId,
      importedAtMs: now,
      importTrackSourceIds: merged.sourceIds,
      lastSyncedAtMs: now,
    );
    _playlists.insert(0, playlist);
    notifyListeners();
    await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
    return (playlist: playlist, added: merged.added, updated: false);
  }

  Future<void> deletePlaylist(String playlistId) async {
    _playlists.removeWhere((p) => p.id == playlistId);
    notifyListeners();
    await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
  }

  /// Per-playlist weekly auto-sync toggle (imported playlists only;
  /// default on). Turning it off never deletes songs.
  Future<void> setPlaylistAutoSync(String playlistId, bool enabled) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0 || !_playlists[idx].isImported) return;
    if (_playlists[idx].autoSyncEnabled == enabled) return;
    _playlists[idx] = _playlists[idx].copyWith(autoSyncEnabled: enabled);
    notifyListeners();
    await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
  }

  /// Store the result of a successful playlist re-sync. Only called
  /// on success, so a failed sync leaves the playlist untouched.
  Future<void> applySyncedPlaylist(LocalPlaylist updated) async {
    final idx = _playlists.indexWhere((p) => p.id == updated.id);
    if (idx < 0) return;
    _playlists[idx] = updated;
    notifyListeners();
    await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
  }

  Future<void> addSongToPlaylist(String playlistId, SongItem song) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final pl = _playlists[idx];
    if (pl.songs.any((s) => s.videoId == song.videoId)) return;
    _playlists[idx] = pl.copyWith(songs: [...pl.songs, song]);
    notifyListeners();
    await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
  }

  /// Add several songs at once (queue multi-select), deduped by
  /// videoId against the playlist and within [songs]. Returns how
  /// many were actually added.
  Future<int> addSongsToPlaylist(
    String playlistId,
    List<SongItem> songs,
  ) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0 || songs.isEmpty) return 0;
    final pl = _playlists[idx];
    final existing = pl.songs.map((s) => s.videoId).toSet();
    final fresh = <SongItem>[];
    for (final song in songs) {
      if (existing.add(song.videoId)) fresh.add(song);
    }
    if (fresh.isEmpty) return 0;
    _playlists[idx] = pl.copyWith(songs: [...pl.songs, ...fresh]);
    notifyListeners();
    await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
    return fresh.length;
  }

  Future<void> removeSongFromPlaylist(String playlistId, String videoId) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final pl = _playlists[idx];
    _playlists[idx] = pl.copyWith(
      songs: pl.songs.where((s) => s.videoId != videoId).toList(),
    );
    notifyListeners();
    await _saveList(_keyPlaylists, _playlists, (p) => p.toJson());
  }

  Future<void> toggleSaveCollection(HomeCardItem card) async {
    if (card.browseId == null) return;
    final idx = _savedCollections.indexWhere((c) => c.browseId == card.browseId);
    if (idx >= 0) {
      _savedCollections.removeAt(idx);
    } else {
      _savedCollections.insert(0, card);
    }
    notifyListeners();
    await _saveList(_keySavedCollections, _savedCollections, (c) => c.toJson());
  }

  Future<void> toggleFollowArtist(HomeCardItem artist) async {
    if (artist.browseId == null) return;
    final idx = _followedArtists.indexWhere((a) => a.browseId == artist.browseId);
    if (idx >= 0) {
      _followedArtists.removeAt(idx);
    } else {
      _followedArtists.insert(0, artist);
    }
    notifyListeners();
    await _saveList(_keyFollowedArtists, _followedArtists, (a) => a.toJson());
  }

  Future<void> addSearchQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _searchHistory.remove(trimmed);
    _searchHistory.insert(0, trimmed);
    if (_searchHistory.length > 20) {
      _searchHistory = _searchHistory.take(20).toList();
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_keySearchHistory, _searchHistory);
  }

  Future<void> removeSearchQuery(String query) async {
    _searchHistory.remove(query);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_keySearchHistory, _searchHistory);
  }

  Future<void> clearSearchHistory() async {
    _searchHistory.clear();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keySearchHistory);
  }

  Future<DownloadedSong> downloadSong(
    SongItem song, {
    AudioQualityTier quality = AudioQualityTier.lossless,
    AudioFormatPreference format = AudioFormatPreference.auto,
    DownloadOrigin origin = DownloadOrigin.manual,
  }) async {
    var lastNotifiedProgress = -1.0;
    var lastNotifiedMs = 0;
    try {
      final result = await DownloadService.instance.downloadSong(
        song,
        quality: quality,
        format: format,
        origin: origin,
        onProgress: (p) {
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (lastNotifiedProgress < 0 ||
              (p - lastNotifiedProgress).abs() >= 0.03 ||
              nowMs - lastNotifiedMs >= 160 ||
              p >= 1.0) {
            lastNotifiedProgress = p;
            lastNotifiedMs = nowMs;
            notifyListeners();
          }
        },
      );
      notifyListeners();
      return result;
    } catch (_) {
      notifyListeners();
      rethrow;
    }
  }

  Future<void> removeDownload(String videoId) async {
    await DownloadService.instance.removeDownload(videoId);
    notifyListeners();
  }

  /// Embeds album art/metadata into already-downloaded files.
  Future<RetagDownloadsResult> retagExistingDownloads({
    void Function(int done, int total)? onProgress,
  }) async {
    final result = await DownloadService.instance.retagExistingDownloads(
      onProgress: onProgress,
    );
    notifyListeners();
    return result;
  }
}

/// Connectivity + Offline Mode + Smart Downloads coordinator.
///
/// Watches connectivity (connectivity_plus), the manual offline toggle, and
/// the smart-download settings; auto-downloads liked songs when allowed and
/// evicts least-recently-played smart downloads over the storage cap.
/// Manual downloads are never auto-deleted.
class DwaniSmartDownloadsProvider extends ChangeNotifier {
  DwaniSmartDownloadsProvider({
    required this.settings,
    required this.library,
  });

  final DwaniSettingsProvider settings;
  final DwaniLibraryProvider library;

  static const _keyManualOffline = 'dwani_manual_offline_mode';

  List<ConnectivityResult> _connectivity = const [ConnectivityResult.wifi];
  bool _manualOffline = false;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _loaded = false;
  bool _disposed = false;

  final List<SongItem> _queue = [];
  bool _processing = false;
  String? _downloadingTitle;
  String? _lastError;
  String _lastSyncSignature = '';

  @visibleForTesting
  Future<List<ConnectivityResult>> Function()? debugConnectivityCheck;
  @visibleForTesting
  Stream<List<ConnectivityResult>> Function()? debugConnectivityStream;

  List<ConnectivityResult> get connectivity => _connectivity;
  bool get manualOffline => _manualOffline;

  /// Effective offline state (manual toggle or no internet connection).
  bool get isOffline => SmartDownloadsLogic.isOffline(
        manualOffline: _manualOffline,
        results: _connectivity,
      );

  bool get isUnmetered => SmartDownloadsLogic.isUnmetered(_connectivity);

  bool get canSmartDownloadNow => SmartDownloadsLogic.canSmartDownload(
        smartEnabled: settings.smartDownloadsEnabled,
        downloadLiked: settings.smartDownloadLiked,
        wifiOnly: settings.smartWifiOnly,
        manualOffline: _manualOffline,
        results: _connectivity,
      );

  int get queuedCount => _queue.length;
  bool get isSmartDownloading => _processing;
  String? get downloadingTitle => _downloadingTitle;
  String? get lastError => _lastError;

  /// Short human status for Settings/Library, or null when idle/off.
  String? get statusText {
    if (!settings.smartDownloadsEnabled) return null;
    if (_processing && _downloadingTitle != null) {
      final extra = _queue.isEmpty ? '' : ' • ${_queue.length} queued';
      return 'Downloading "$_downloadingTitle"$extra';
    }
    if (_queue.isNotEmpty) {
      if (isOffline) return '${_queue.length} waiting • offline';
      if (settings.smartWifiOnly && !isUnmetered) {
        return '${_queue.length} waiting for Wi-Fi';
      }
      return '${_queue.length} queued';
    }
    if (_lastError != null) return _lastError;
    return 'Liked songs download automatically';
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _manualOffline = prefs.getBool(_keyManualOffline) ?? false;
    } catch (_) {}
    settings.addListener(_onInputsChanged);
    library.addListener(_onInputsChanged);
    try {
      final check = debugConnectivityCheck ??
          () => Connectivity().checkConnectivity();
      _connectivity = await check();
    } catch (_) {
      // No platform channel (tests/desktop without plugin): assume online
      // rather than trapping the app in offline mode.
      _connectivity = const [ConnectivityResult.wifi];
    }
    try {
      final stream = debugConnectivityStream?.call() ??
          Connectivity().onConnectivityChanged;
      _connectivitySub = stream.listen(
        (results) {
          if (_disposed) return;
          final wasOffline = isOffline;
          _connectivity = results;
          notifyListeners();
          if (wasOffline != isOffline || canSmartDownloadNow) {
            unawaited(syncSmartDownloads());
          }
        },
        onError: (Object _) {},
      );
    } catch (_) {}
    notifyListeners();
    unawaited(syncSmartDownloads());
  }

  Future<void> setManualOffline(bool enabled) async {
    if (_manualOffline == enabled) return;
    _manualOffline = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyManualOffline, enabled);
    } catch (_) {}
    if (!enabled) unawaited(syncSmartDownloads());
  }

  void _onInputsChanged() {
    if (_disposed) return;
    // Library notifies on every download-progress tick; only re-sync when
    // the inputs that matter actually changed.
    final signature = [
      settings.smartDownloadsEnabled,
      settings.smartDownloadLiked,
      settings.smartWifiOnly,
      settings.smartStorageLimit.name,
      library.likedSongs.map((s) => s.videoId).join(','),
    ].join('|');
    if (signature == _lastSyncSignature) return;
    _lastSyncSignature = signature;
    unawaited(syncSmartDownloads());
  }

  int _lastPlayedMs(String videoId) {
    var latest = 0;
    for (final e in library.playEvents) {
      if (e.videoId == videoId && e.timestampMs > latest) {
        latest = e.timestampMs;
      }
    }
    return latest;
  }

  /// Deletes least-recently-played smart downloads until within the cap.
  /// Manual downloads are never touched.
  Future<void> enforceStorageCap() async {
    final cap = settings.smartStorageLimit.bytes;
    if (cap == null) return;
    final evictions = SmartDownloadsLogic.selectEvictions<DownloadedSong>(
      entries: library.downloadedEntries,
      totalBytes: library.totalDownloadBytes,
      capBytes: cap,
      originOf: (e) => e.origin,
      sizeOf: (e) => e.fileSizeBytes,
      lastPlayedMsOf: (e) => _lastPlayedMs(e.song.videoId),
      downloadedAtMsOf: (e) => e.downloadedAtMs,
    );
    for (final entry in evictions) {
      await library.removeDownload(entry.song.videoId);
    }
    if (evictions.isNotEmpty) notifyListeners();
  }

  /// Rebuilds the smart queue from liked songs and processes it while
  /// conditions allow. Pauses (keeping the queue) when connectivity drops
  /// or switches to mobile data with Wi-Fi-only on; resumes on the next
  /// connectivity/settings/liked change.
  Future<void> syncSmartDownloads() async {
    if (_disposed) return;
    if (!settings.smartDownloadsEnabled || !settings.smartDownloadLiked) {
      if (_queue.isNotEmpty) {
        _queue.clear();
        notifyListeners();
      }
      return;
    }
    await enforceStorageCap();
    if (_disposed) return;

    final downloadedIds =
        library.downloadedEntries.map((e) => e.song.videoId).toSet();
    final activeIds = <String>{
      ..._queue.map((s) => s.videoId),
      for (final s in library.likedSongs)
        if (library.isDownloading(s.videoId)) s.videoId,
    };
    final entries = library.downloadedEntries;
    final estimated = entries.isEmpty
        ? SmartDownloadsLogic.defaultEstimatedSongBytes
        : (library.totalDownloadBytes / entries.length).ceil();
    final selected = SmartDownloadsLogic.selectQueue(
      likedSongs: library.likedSongs,
      downloadedIds: downloadedIds,
      activeIds: activeIds,
      currentBytes: library.totalDownloadBytes,
      capBytes: settings.smartStorageLimit.bytes,
      estimatedSongBytes: estimated,
    );
    if (selected.isNotEmpty) {
      _queue.addAll(selected);
      notifyListeners();
    }
    await _processQueue();
  }

  Future<void> _processQueue() async {
    if (_processing || _disposed) return;
    _processing = true;
    try {
      while (_queue.isNotEmpty && !_disposed) {
        if (!canSmartDownloadNow) break; // paused; queue kept for resume
        final song = _queue.first;
        if (library.isDownloaded(song.videoId)) {
          _queue.removeAt(0);
          continue;
        }
        _downloadingTitle = song.title;
        notifyListeners();
        try {
          await library.downloadSong(
            song,
            quality: settings.audioQuality,
            format: settings.audioFormat,
            origin: DownloadOrigin.smart,
          );
          _lastError = null;
        } on DownloadCancelledException {
          // User removed it mid-download; don't retry automatically.
        } catch (_) {
          _lastError = 'Smart download failed for "${song.title}"';
        } finally {
          _queue.removeWhere((s) => s.videoId == song.videoId);
          _downloadingTitle = null;
          notifyListeners();
        }
        await enforceStorageCap();
      }
    } finally {
      _processing = false;
      _downloadingTitle = null;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _connectivitySub?.cancel();
    settings.removeListener(_onInputsChanged);
    library.removeListener(_onInputsChanged);
    super.dispose();
  }
}

class DwaniPlayerProvider extends ChangeNotifier {
  final DwaniLibraryProvider library;
  final DwaniSettingsProvider settings;

  /// Offline/smart-downloads coordinator; null in tests that don't wire it
  /// (treated as online).
  final DwaniSmartDownloadsProvider? smartDownloads;

  bool get _isOffline => smartDownloads?.isOffline ?? false;

  ja.AudioPlayer? _justPlayer;
  ja.AudioPlayer? _outgoingJustPlayer;
  AudioPlayer? _fallbackPlayer;
  AudioPlayer? _outgoingFallbackPlayer;
  AudioSession? _audioSession;
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  // Audio-session (interruption / becoming-noisy) subscriptions live for the
  // provider's whole lifetime. They must NOT be in _playerSubs: that list is
  // cleared every time player listeners are rebound (init, crossfade), which
  // previously cancelled call/headphone handling immediately after setup.
  final List<StreamSubscription<dynamic>> _sessionSubs = [];

  // Memoized player-initialization future. Concurrent first-play callers all
  // await the same future instead of racing past a boolean flag and hitting
  // a still-null player. Cleared on failure so a later call can retry.
  Future<void>? _playerInitFuture;

  // Whether the user currently wants playback. Pause/stop/sleep-timer clear
  // this even while a track is still loading, and _startCurrentTrack checks
  // it before calling play() so a track never auto-plays against intent.
  bool _wantsPlayback = true;
  int _completedGen = -1;
  bool _handlingCompletion = false;
  bool _pausedByAudioFocus = false;

  // ---- Auto-pause defence (see services/playback_guard.dart) ----
  // An interruption pause must not clear _wantsPlayback, and an
  // unexpected system pause while intent is "playing" is resumed a
  // bounded number of times. _lastPauseReason makes the next
  // "it paused by itself" report diagnosable from Settings > About.
  bool _userPausedDuringInterruption = false;
  bool _interruptionDuckActive = false;
  PlaybackPauseReason? _lastPauseReason;
  DateTime? _lastPauseAt;
  final List<String> _pauseReasonLog = [];
  Timer? _unexpectedPauseTimer;
  int _watchdogResumeAttempts = 0;
  int _crossfadeFromIndex = -1;

  PlaybackPauseReason? get lastPauseReason => _lastPauseReason;
  DateTime? get lastPauseAt => _lastPauseAt;
  String? get lastPauseReasonLabel => _lastPauseReason?.label;
  List<String> get pauseReasonLog => List.unmodifiable(_pauseReasonLog);

  @visibleForTesting
  bool get debugPausedByAudioFocus => _pausedByAudioFocus;

  @visibleForTesting
  int get debugWatchdogResumeAttempts => _watchdogResumeAttempts;

  /// Test hook: shrink watchdog backoff so tests don't wait seconds.
  @visibleForTesting
  Duration? debugWatchdogDelayOverride;

  /// Test hook replacing the platform resume (no real player in
  /// unit tests; without it resume falls into stream recovery).
  @visibleForTesting
  Future<void> Function()? debugResumeOverride;

  void _recordPauseReason(PlaybackPauseReason reason) {
    _lastPauseReason = reason;
    _lastPauseAt = DateTime.now();
    _pauseReasonLog.add('${reason.name} @ ${_lastPauseAt!.toIso8601String()}');
    if (_pauseReasonLog.length > 20) _pauseReasonLog.removeAt(0);
    if (kDebugMode) {
      debugPrint('[spotune-pause] ${reason.name}');
    }
  }
  Timer? _crossfadeTimer;
  bool _isCrossfading = false;
  bool _crossfadeStarted = false;
  double _crossfadeProgress = 0.0;
  Duration _crossfadeFadeDuration = Duration.zero;
  int _crossfadeTriggeredGen = -1;
  int _autoplayFetchGen = -1;

  final List<SongItem> _queue = [];
  int _currentIndex = -1;

  /// videoIds in [_queue] that AutoPlay (similar-music radio)
  /// appended, as opposed to tracks the user queued themselves.
  /// Lets the queue UI badge them with ∞. Session-only: the queue
  /// itself is not persisted, so neither is this.
  final Set<String> _autoplayQueueIds = {};

  // ---- Live radio ----
  // A station plays as a one-item pseudo-track queue so the mini
  // player, now-playing screen and background notification work
  // unchanged. The queue the user had before tuning in is saved and
  // restored (paused) by stopLiveRadio(), and every queue-advance /
  // seek / stream-recovery path checks isLiveRadio first so a live
  // stream can never be treated as a seekable song.
  RadioStation? _liveStation;
  String? _liveNowPlaying;
  List<SongItem>? _savedQueueBeforeRadio;
  int _savedIndexBeforeRadio = -1;
  Set<String> _savedAutoplayIdsBeforeRadio = {};
  List<String> _liveStreamUrls = [];
  int _liveStreamUrlIndex = 0;

  bool get isLiveRadio => _liveStation != null;
  RadioStation? get liveStation => _liveStation;

  // ---- Wake-up alarm playback ----
  // The alarm borrows the player like live radio does: the queue the
  // user had is saved before the alarm source starts and restored
  // (paused) on snooze/dismiss, so an alarm never destroys a queue.
  // Fade-in is a gain multiplier composed with user volume, sleep
  // fade and normalization — the user's volume is never mutated.
  bool _alarmPlaybackActive = false;
  bool _alarmInternalStart = false;
  Timer? _alarmFadeTimer;
  double _alarmFadeGain = 1.0;
  List<SongItem>? _savedQueueBeforeAlarm;
  int _savedIndexBeforeAlarm = -1;
  Set<String> _savedAutoplayIdsBeforeAlarm = {};
  bool _savedShuffleBeforeAlarm = false;
  DwaniRepeatMode _savedRepeatBeforeAlarm = DwaniRepeatMode.off;
  DjSession? _savedDjSessionBeforeAlarm;

  bool get isWakeAlarmPlaybackActive => _alarmPlaybackActive;

  @visibleForTesting
  double get debugAlarmFadeGain => _alarmFadeGain;

  /// ICY stream title ("Artist - Song") when the station sends one.
  String? get liveNowPlaying => _liveNowPlaying;

  /// Test hook replacing the Radio Browser click-count call.
  @visibleForTesting
  Future<String?> Function(RadioStation station)? debugLiveClickRegistrar;

  @visibleForTesting
  void debugSetLiveRadio(RadioStation station, {String? nowPlaying}) {
    if (_liveStation == null) {
      _savedQueueBeforeRadio = List.of(_queue);
      _savedIndexBeforeRadio = _currentIndex;
      _savedAutoplayIdsBeforeRadio = Set.of(_autoplayQueueIds);
    }
    _liveStation = station;
    _liveNowPlaying = nowPlaying;
    _liveStreamUrls = station.streamUrls;
    _liveStreamUrlIndex = 0;
    _queue
      ..clear()
      ..add(station.toSongItem(nowPlaying: nowPlaying));
    _currentIndex = 0;
    _duration = Duration.zero;
    notifyListeners();
  }

  bool _isPlaying = false;
  bool _isLoading = false;
  bool _shuffle = false;
  DwaniRepeatMode _repeatMode = DwaniRepeatMode.off;

  Duration _position = Duration.zero;
  Duration _bufferedPosition = Duration.zero;
  Duration _duration = Duration.zero;
  double _volume = 1.0;
  String? _errorMessage;

  LyricsResult? _lyrics;
  bool _isLoadingLyrics = false;
  LyricsProviderType? _trackLyricsProviderOverride;
  AnimatedCoverArt? _animatedCoverArt;
  bool _isLoadingAnimatedCover = false;
  bool _debugCoverPinned = false;
  bool _prevAnimatedCoverEnabled = true;
  AnimatedCoverProviderPreference _prevAnimatedCoverProvider =
      AnimatedCoverProviderPreference.auto;
  bool _prevFullCoverArtEnabled = false;
  bool _prevCanvasFullCoverEnabled = true;

  Color _dominantColor = DwaniColors.seed;
  Timer? _sleepTimer;
  Duration? _sleepRemaining;
  Timer? _sleepTicker;
  SleepTimerMode _sleepTimerMode = SleepTimerMode.off;
  DateTime? _sleepDeadline;
  Duration? _sleepTimerDuration;
  int _sleepGeneration = 0;
  Timer? _sleepFadeTimer;
  bool _isSleepFading = false;

  // Multiplier applied on top of the user's volume while the sleep
  // timer fades out. The user's volume itself is never mutated or
  // persisted at a faded level, so killing the app mid-fade still
  // starts at normal volume next launch.
  double _sleepFadeGain = 1.0;

  // Loudness normalization. [_currentLoudnessDb] is the current track's
  // integrated loudness (dB above the -14 LUFS-ish reference) when known;
  // [_appliedNormGainDb] is the gain actually being applied right now
  // (ramped toward the desired gain when the toggle/target changes or
  // metadata arrives mid-track). The outgoing crossfade player keeps its
  // own gain so each side of the blend is normalized independently.
  // All of it composes multiplicatively in _effectiveVolume alongside
  // user volume and sleep fade gain — never by mutating _volume.
  final LoudnessCache _loudnessCache = LoudnessCache();
  double? _currentLoudnessDb;
  double? _outgoingLoudnessDb;
  double _appliedNormGainDb = 0.0;
  double _outgoingNormGainDb = 0.0;
  Timer? _normRampTimer;
  bool _prevNormalizeEnabled = true;
  LoudnessTarget _prevLoudnessTarget = LoudnessTarget.balanced;

  int _loadGeneration = 0;
  int _trackMetadataGen = 0;
  bool _inStreamSetup = false;
  int _recoveryAttempts = 0;
  final Set<String> _failedClientsForTrack = {};
  static const int _maxRecoveryAttempts =
      StreamRecoveryPolicy.maxRecoveryAttempts;
  // Stream-recovery state: alternate upload being streamed in place
  // of the queue item, ids already tried, consecutive final failures
  // (auto-skip cap), and the stall watchdog / auto-skip timers.
  String? _streamVideoIdOverride;
  final Set<String> _triedAlternateVideoIds = {};
  bool _alternateSearchDone = false;
  int _consecutiveStreamFailures = 0;
  int _recoveryInFlightGen = -1;
  Timer? _autoSkipTimer;
  Timer? _stallWatchdogTimer;
  int _watchdogGen = -1;
  DateTime? _lastPlaybackProgressAt;
  Duration _lastProgressPosition = Duration.zero;
  Duration _lastProgressBuffered = Duration.zero;
  AudioStreamInfo? _activeStreamInfo;
  final Set<String> _prewarmingVideoIds = {};
  bool _disposed = false;
  final StreamController<SongItem?> _shakeSkipController =
      StreamController<SongItem?>.broadcast();

  @visibleForTesting
  Future<AudioStreamInfo> Function(
    String videoId, {
    required AudioQualityTier quality,
    required bool forceRefresh,
    required Set<String> excludeClients,
  })? debugStreamResolver;

  @visibleForTesting
  Future<List<SongItem>> Function(String videoId)? debugRadioFetcher;

  /// Test hook for the alternate-upload search stage.
  @visibleForTesting
  Future<SongItem?> Function(SongItem song, Set<String> triedVideoIds)?
      debugAlternateFinder;

  @visibleForTesting
  Duration debugAutoSkipDelay = StreamRecoveryPolicy.autoSkipDelay;

  // ---- AI DJ mood radio ----
  // On-device DJ: prompt/mood understanding + YTM/JioSaavn search +
  // taste ranking (see services/ai_dj.dart). No cloud AI involved.
  static const _keyDjRecent = 'dwani_ai_dj_recent';
  static const _keyDjFavourites = 'dwani_ai_dj_favourite_moods';
  DjSession? _djSession;
  bool _djBuilding = false;
  bool _djFetchingMore = false;
  String? _djError;
  bool _djOfflineMoodMatched = true;
  int _djFetchCount = 0;
  List<DjSessionRecord> _djRecentSessions = [];
  Set<String> _djFavouriteMoods = {};

  DjSession? get djSession => _djSession;
  bool get isDjActive => _djSession?.active ?? false;
  bool get djBuilding => _djBuilding;
  bool get djFetchingMore => _djFetchingMore;
  String? get djError => _djError;
  bool get djOfflineMoodMatched => _djOfflineMoodMatched;
  List<DjSessionRecord> get djRecentSessions =>
      List.unmodifiable(_djRecentSessions);
  Set<String> get djFavouriteMoods => Set.unmodifiable(_djFavouriteMoods);

  @visibleForTesting
  Future<List<DjCandidate>> Function(DjPromptPlan plan)?
      debugDjCandidateFetcher;

  @visibleForTesting
  static Duration computeEffectiveCrossfadeDuration({
    required Duration trackDuration,
    required bool automixEnabled,
    required int crossfadeDurationSeconds,
  }) {
    if (!automixEnabled && crossfadeDurationSeconds <= 0) {
      return Duration.zero;
    }
    final totalMs = trackDuration.inMilliseconds;
    // Skip transitions on unknown or very short clips (< 15s).
    if (totalMs < 15000) {
      return Duration.zero;
    }
    if (automixEnabled) {
      // Automix guarantees a smooth adaptive DJ-style blend even if manual crossfade is 0.
      final adaptiveSec = (trackDuration.inSeconds / 30).round().clamp(4, 8);
      final desiredSec = max(crossfadeDurationSeconds, adaptiveSec);
      final maxMs = (totalMs / 4).floor();
      final effectiveMs = min(desiredSec * 1000, maxMs);
      return Duration(milliseconds: max(0, effectiveMs));
    }
    final maxMs = (totalMs / 3).floor();
    final effectiveMs = min(crossfadeDurationSeconds * 1000, maxMs);
    return Duration(milliseconds: max(0, effectiveMs));
  }

  Stream<SongItem?> get onShakeSkipped => _shakeSkipController.stream;

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @visibleForTesting
  void debugSetQueue(
    List<SongItem> songs, {
    int currentIndex = 0,
    Set<String> autoplayIds = const {},
  }) {
    _queue
      ..clear()
      ..addAll(songs);
    _autoplayQueueIds
      ..clear()
      ..addAll(autoplayIds);
    _currentIndex = songs.isEmpty ? -1 : currentIndex.clamp(0, songs.length - 1);
    notifyListeners();
  }

  @visibleForTesting
  void debugSetPlaybackState({
    bool? isPlaying,
    bool? isLoading,
    Duration? position,
    Duration? duration,
  }) {
    if (isPlaying != null) _isPlaying = isPlaying;
    if (isLoading != null) _isLoading = isLoading;
    if (position != null) _position = position;
    if (duration != null) _duration = duration;
    notifyListeners();
  }

  @visibleForTesting
  void debugSetLyrics(LyricsResult? lyrics, {Duration? position}) {
    _lyrics = lyrics;
    _isLoadingLyrics = false;
    if (position != null) {
      _position = position;
    }
    notifyListeners();
  }

  @visibleForTesting
  void debugSetAnimatedCoverArt(AnimatedCoverArt? art) {
    _animatedCoverArt = art;
    _isLoadingAnimatedCover = false;
    _debugCoverPinned = art != null;
    notifyListeners();
  }

  @visibleForTesting
  void debugSimulateFallbackComplete({bool? isLoading}) {
    if (isLoading != null) {
      _isLoading = isLoading;
    }
    _onFallbackCompleteEvent();
  }

  static bool get _useJustAudio =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  DwaniPlayerProvider({
    required this.library,
    required this.settings,
    this.smartDownloads,
  }) {
    _prevNormalizeEnabled = settings.normalizeVolumeEnabled;
    _prevLoudnessTarget = settings.loudnessTarget;
    unawaited(
      _loudnessCache.load().then((_) {
        if (_disposed) return;
        // First track may have started before the cache was ready
        // (e.g. an offline play): pick its loudness up now.
        final song = currentSong;
        if (song != null && _currentLoudnessDb == null) {
          final cached = _loudnessCache[song.videoId];
          if (cached != null) {
            _currentLoudnessDb = cached;
            _rampNormalizationGain(_desiredNormGainDb(cached));
            notifyListeners();
          }
        }
      }),
    );
    _prevAnimatedCoverEnabled = settings.animatedCoverArtEnabled;
    _prevAnimatedCoverProvider = settings.animatedCoverProvider;
    _prevFullCoverArtEnabled = settings.fullCoverArtEnabled;
    _prevCanvasFullCoverEnabled = settings.canvasFullCoverEnabled;
    ShakeToSkipService.instance.onShakeTriggered = _handleShakeTriggered;
    settings.addListener(_onExternalDepsChanged);
    library.addListener(_onExternalDepsChanged);
    final hw = HomeWidgetService.instance;
    hw.onPlayPauseRequested = togglePlayPause;
    hw.onSkipNextRequested = skipNext;
    hw.onSkipPreviousRequested = skipPrevious;
    hw.onToggleLikeRequested = _handleWidgetToggleLike;
    unawaited(_syncHomeWidget(force: true));
    unawaited(_loadDjPersistence());
  }

  Future<void> _loadDjPersistence() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawRecent = prefs.getString(_keyDjRecent);
      if (rawRecent != null && rawRecent.isNotEmpty) {
        _djRecentSessions = DjSessionRecord.decodeList(jsonDecode(rawRecent));
      }
      _djFavouriteMoods =
          (prefs.getStringList(_keyDjFavourites) ?? const []).toSet();
      if (!_disposed) notifyListeners();
    } catch (_) {
      // Corrupt DJ history must never break startup.
    }
  }

  Future<void> toggleDjFavouriteMood(DjMood mood) async {
    if (!_djFavouriteMoods.remove(mood.name)) {
      _djFavouriteMoods.add(mood.name);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_keyDjFavourites, _djFavouriteMoods.toList());
  }

  DjTasteProfile get _djTaste => DjTasteProfile.fromLibrary(
        likedSongs: library.likedSongs,
        history: library.history,
        playCounts: library.playCounts,
        playEvents: library.playEvents,
        knownSongs: library.knownSongs,
      );

  /// Start an AI DJ session from a mood chip and/or free-text prompt.
  /// Returns true when playback started. On failure [djError] explains
  /// why (offline with no downloads, no results, network error).
  Future<bool> startAiDj({String prompt = '', DjMood? mood}) async {
    if (_djBuilding) return false;
    _supersedeWakeAlarmPlayback();
    _djBuilding = true;
    _djError = null;
    notifyListeners();
    try {
      final taste = _djTaste;
      final plan = AiDjLogic.parsePrompt(
        prompt,
        mood: mood,
        tasteLanguage: taste.languageHint,
      );
      final nowMs = _now().millisecondsSinceEpoch;
      final feedback = DjFeedback();
      List<SongItem> selected;
      if (_isOffline) {
        final result = DjRanker.rankDownloads(
          library.downloadedSongs,
          plan: plan,
          taste: taste,
          feedback: feedback,
          nowMs: nowMs,
        );
        selected = result.songs;
        _djOfflineMoodMatched = result.moodMatched;
        if (selected.isEmpty) {
          _djError =
              'You are offline and have no downloads for the DJ to play. '
              'Download some songs or turn off Offline Mode.';
          return false;
        }
      } else {
        _djOfflineMoodMatched = true;
        final candidates = await _fetchDjCandidates(plan, taste);
        if (_disposed) return false;
        selected = DjRanker.select(
          candidates,
          plan: plan,
          taste: taste,
          feedback: feedback,
          nowMs: nowMs,
          limit: 25,
        );
        if (selected.isEmpty) {
          _djError =
              'The DJ could not find songs for that mood. '
              'Try a different prompt.';
          return false;
        }
      }

      _cancelSleepTimerForManualAction();
      _djFetchCount = 0;
      _djSession = DjSession(
        id: 'dj_$nowMs',
        plan: plan,
        startedAtMs: nowMs,
        seedArtists: taste.topArtists.take(5).toList(),
        feedback: feedback,
        playedIds: [selected.first.videoId],
      );
      _shuffle = false;
      _exitLiveRadioForQueuePlayback();
      _autoplayQueueIds.clear();
      _queue
        ..clear()
        ..addAll(selected);
      _currentIndex = 0;
      _syncQueueToHandler();
      unawaited(_saveDjRecent(plan, nowMs));
      await _startCurrentTrack();
      return true;
    } catch (_) {
      _djError = 'The DJ hit a network problem. Check your connection '
          'and try again.';
      return false;
    } finally {
      _djBuilding = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _saveDjRecent(DjPromptPlan plan, int nowMs) async {
    final record = DjSessionRecord(
      prompt: plan.prompt,
      moodKey: plan.mood?.name,
      startedAtMs: nowMs,
    );
    _djRecentSessions = [
      record,
      ..._djRecentSessions.where(
        (r) => r.label.toLowerCase() != record.label.toLowerCase(),
      ),
    ].take(10).toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _keyDjRecent,
        jsonEncode(_djRecentSessions.map((r) => r.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<List<DjCandidate>> _fetchDjCandidates(
    DjPromptPlan plan,
    DjTasteProfile taste,
  ) async {
    final debugFetcher = debugDjCandidateFetcher;
    if (debugFetcher != null) return debugFetcher(plan);

    final candidates = <DjCandidate>[];

    Future<void> ytmSearch(int queryIndex) async {
      try {
        final results = await YtMusicService.instance.search(
          plan.queries[queryIndex],
          filter: SearchFilter.songs,
          countryCode: settings.countryCode,
        );
        for (var i = 0; i < results.songs.length; i++) {
          candidates.add(DjCandidate(
            song: results.songs[i],
            source: 'ytm-search',
            queryIndex: queryIndex,
            rankInQuery: i,
          ));
        }
      } catch (_) {}
    }

    Future<void> jioSaavnDiscovery() async {
      try {
        final query =
            plan.queries.length > 1 ? plan.queries[1] : plan.queries.first;
        final tracks =
            await JioSaavnService.instance.searchSongs(query, limit: 8);
        // Match the top few to playable YTM tracks with the same
        // scorer playlist import uses; unmatched ones are dropped.
        for (final track in tracks.take(6)) {
          try {
            final results = await YtMusicService.instance.search(
              track.searchQuery,
              filter: SearchFilter.songs,
              countryCode: settings.countryCode,
            );
            final match = PlaylistImportMatcher.match(
              ImportSourceTrack(
                sourceId: track.id,
                title: track.title,
                artists: track.artists,
                album: track.album,
                durationSeconds: track.durationSeconds,
              ),
              results.songs,
            );
            if (match.isMatched && match.best != null) {
              candidates.add(DjCandidate(
                song: match.best!,
                source: 'jiosaavn',
                queryIndex: 1,
                rankInQuery: candidates.length,
              ));
            }
          } catch (_) {}
        }
      } catch (_) {}
    }

    Future<void> radioSeed() async {
      // Seed YTM radio from a familiar song by a top artist so the
      // session has a personal anchor alongside search discovery.
      SongItem? seed;
      for (final s in [...library.likedSongs, ...library.history]) {
        if (taste.artistWeight(s.artistText) >= 3) {
          seed = s;
          break;
        }
      }
      seed ??= library.likedSongs.firstOrNull ?? library.history.firstOrNull;
      if (seed == null) return;
      try {
        final tracks = await YtMusicService.instance.getRadioQueue(
          seed.videoId,
          countryCode: settings.countryCode,
        );
        for (var i = 0; i < tracks.length; i++) {
          candidates.add(DjCandidate(
            song: tracks[i],
            source: 'ytm-radio',
            queryIndex: 2,
            rankInQuery: i,
          ));
        }
      } catch (_) {}
    }

    await Future.wait([
      for (var i = 0; i < plan.queries.length && i < 3; i++) ytmSearch(i),
      jioSaavnDiscovery(),
      radioSeed(),
    ]);
    return candidates;
  }

  /// Fetch and append the next batch for the active DJ session.
  /// Called as the queue nears its end; respects offline mode and
  /// never runs during stop-after-this-song (callers gate that).
  Future<void> _appendDjTracks() async {
    final session = _djSession;
    if (session == null || !session.active || _djFetchingMore) return;
    _djFetchingMore = true;
    notifyListeners();
    try {
      final taste = _djTaste;
      final nowMs = _now().millisecondsSinceEpoch;
      final exclude = <String>{
        ..._queue.map((s) => s.videoId),
        ...session.playedIds,
        ...session.feedback.skippedIds,
      };
      List<SongItem> fresh;
      if (_isOffline) {
        fresh = DjRanker.rankDownloads(
          library.downloadedSongs,
          plan: session.plan,
          taste: taste,
          feedback: session.feedback,
          nowMs: nowMs,
          limit: 15,
        ).songs.where((s) => !exclude.contains(s.videoId)).toList();
      } else {
        _djFetchCount++;
        final candidates = await _fetchDjCandidates(session.plan, taste);
        if (_disposed || _djSession != session || !session.active) return;
        fresh = DjRanker.select(
          candidates,
          plan: session.plan,
          taste: taste,
          feedback: session.feedback,
          nowMs: nowMs,
          excludeIds: exclude,
          limit: 15,
          jitterSeed: session.startedAtMs + _djFetchCount * 7919,
        );
      }
      if (fresh.isNotEmpty && _djSession == session && session.active) {
        _queue.addAll(fresh);
        _syncQueueToHandler();
        _syncBackgroundNotification();
        unawaited(_prewarmNextTrack(_trackMetadataGen));
      }
    } catch (_) {
      // A failed refill just lets the queue end normally.
    } finally {
      _djFetchingMore = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Rebuild the upcoming queue with fresh picks (current song keeps
  /// playing). Feedback and played history are kept.
  Future<bool> regenerateAiDj() async {
    final session = _djSession;
    if (session == null || !session.active || _djBuilding) return false;
    _djBuilding = true;
    notifyListeners();
    try {
      final taste = _djTaste;
      final nowMs = _now().millisecondsSinceEpoch;
      final exclude = <String>{
        ...session.playedIds,
        ...session.feedback.skippedIds,
        if (currentSong != null) currentSong!.videoId,
      };
      List<SongItem> fresh;
      if (_isOffline) {
        fresh = DjRanker.rankDownloads(
          library.downloadedSongs,
          plan: session.plan,
          taste: taste,
          feedback: session.feedback,
          nowMs: nowMs,
          limit: 25,
        ).songs.where((s) => !exclude.contains(s.videoId)).toList();
      } else {
        _djFetchCount++;
        final candidates = await _fetchDjCandidates(session.plan, taste);
        if (_disposed || _djSession != session) return false;
        fresh = DjRanker.select(
          candidates,
          plan: session.plan,
          taste: taste,
          feedback: session.feedback,
          nowMs: nowMs,
          excludeIds: exclude,
          limit: 25,
          jitterSeed: nowMs,
        );
      }
      if (fresh.isEmpty) {
        _djError = 'No fresh picks found for this mood right now.';
        return false;
      }
      _djError = null;
      final keepUpTo = _currentIndex + 1;
      _queue.removeRange(keepUpTo.clamp(0, _queue.length), _queue.length);
      _queue.addAll(fresh);
      _syncQueueToHandler();
      _syncBackgroundNotification();
      return true;
    } catch (_) {
      _djError = 'Could not refresh the DJ queue. Check your connection.';
      return false;
    } finally {
      _djBuilding = false;
      if (!_disposed) notifyListeners();
    }
  }

  void djMoreLikeThis() {
    final session = _djSession;
    final song = currentSong;
    if (session == null || song == null) return;
    session.feedback.moreLikeThis(song.artistText);
    notifyListeners();
    // Pull the next batch in early so the boost shows up soon.
    if (_queue.length - _currentIndex <= 6) {
      unawaited(_appendDjTracks());
    }
  }

  void djLessLikeThis() {
    final session = _djSession;
    final song = currentSong;
    if (session == null || song == null) return;
    session.feedback.lessLikeThis(song.artistText);
    // Drop upcoming tracks by this artist; current song keeps playing
    // until the user skips.
    final artist =
        DjTasteProfile.normalizeArtist(song.artistText.split(',').first);
    for (var i = _queue.length - 1; i > _currentIndex; i--) {
      final a = DjTasteProfile.normalizeArtist(
        _queue[i].artistText.split(',').first,
      );
      if (a == artist) _queue.removeAt(i);
    }
    _syncQueueToHandler();
    notifyListeners();
  }

  void endAiDj() {
    if (_djSession == null) return;
    _djSession!.active = false;
    _djSession = null;
    notifyListeners();
  }

  void _onExternalDepsChanged() {
    if (_disposed) return;
    if (settings.normalizeVolumeEnabled != _prevNormalizeEnabled ||
        settings.loudnessTarget != _prevLoudnessTarget) {
      _prevNormalizeEnabled = settings.normalizeVolumeEnabled;
      _prevLoudnessTarget = settings.loudnessTarget;
      // Apply mid-track without a restart: ramp the current track's
      // gain to the new desired value; the outgoing crossfade player
      // (if any) snaps to its own new desired gain.
      _outgoingNormGainDb = _desiredNormGainDb(_outgoingLoudnessDb);
      _rampNormalizationGain(_desiredNormGainDb(_currentLoudnessDb));
      notifyListeners();
    }
    final animEnabled = settings.animatedCoverArtEnabled;
    final animProvider = settings.animatedCoverProvider;
    final fullCover = settings.fullCoverArtEnabled;
    final canvasFullCover = settings.canvasFullCoverEnabled;
    final animChanged = animEnabled != _prevAnimatedCoverEnabled;
    final providerChanged = animProvider != _prevAnimatedCoverProvider;
    final orientationChanged = fullCover != _prevFullCoverArtEnabled;
    final canvasFullChanged = canvasFullCover != _prevCanvasFullCoverEnabled;

    if (animChanged ||
        providerChanged ||
        orientationChanged ||
        canvasFullChanged) {
      _prevAnimatedCoverEnabled = animEnabled;
      _prevAnimatedCoverProvider = animProvider;
      _prevFullCoverArtEnabled = fullCover;
      _prevCanvasFullCoverEnabled = canvasFullCover;
      final song = currentSong;
      if (!animEnabled) {
        _isLoadingAnimatedCover = false;
        notifyListeners();
      } else if (song != null && providerChanged) {
        _debugCoverPinned = false;
        unawaited(reloadAnimatedCoverArt(forceRefresh: true));
      } else if (song != null &&
          (orientationChanged || canvasFullChanged) &&
          !_debugCoverPinned) {
        unawaited(
          reloadAnimatedCoverArt(
            forceRefresh: false,
            clearExisting: false,
            preserveIfNull: true,
          ),
        );
      } else if (song != null &&
          _animatedCoverArt == null &&
          !_isLoadingAnimatedCover) {
        unawaited(_loadAnimatedCoverArt(song, _trackMetadataGen));
      } else {
        notifyListeners();
      }
    }
    unawaited(_syncHomeWidget());
  }

  Future<void> _handleWidgetToggleLike() async {
    if (_disposed) return;
    final song = currentSong;
    if (song == null) return;
    await library.toggleLike(song);
    unawaited(_syncHomeWidget(force: true));
  }

  Future<void> _syncHomeWidget({bool force = false}) async {
    if (_disposed) return;
    final song = currentSong;
    await HomeWidgetService.instance.syncNowPlaying(
      song: song,
      isPlaying: _isPlaying,
      isLiked: song != null && library.isLiked(song.videoId),
      position: _position,
      duration: _duration,
      themeMode: settings.themeMode,
      force: force,
    );
  }

  Future<void> _handleShakeTriggered() async {
    if (_disposed || !settings.shakeToSkipEnabled) return;
    if (currentSong == null || _isLoading || !hasNext) return;
    try {
      unawaited(HapticFeedback.mediumImpact());
    } catch (_) {}
    unawaited(skipNext());
    if (!_disposed) {
      _shakeSkipController.add(currentSong);
    }
  }

  List<SongItem> get queue => List.unmodifiable(_queue);
  int get currentIndex => _currentIndex;

  /// Whether [song] was appended to the queue by AutoPlay.
  bool isAutoplayQueueItem(SongItem song) =>
      _autoplayQueueIds.contains(song.videoId);

  /// How many upcoming tracks AutoPlay has queued.
  int get autoplayQueuedCount => _queue
      .asMap()
      .entries
      .where(
        (e) => e.key > _currentIndex && _autoplayQueueIds.contains(e.value.videoId),
      )
      .length;
  SongItem? get currentSong =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;

  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;
  bool get shuffle => _shuffle;
  DwaniRepeatMode get repeatMode => _repeatMode;
  Duration get position => _position;
  Duration get duration => _duration;
  double get volume => _volume;
  String? get errorMessage => _errorMessage;
  LyricsResult? get lyrics => _lyrics;
  bool get isLoadingLyrics => _isLoadingLyrics;
  AnimatedCoverArt? get animatedCoverArt => _animatedCoverArt;
  bool get isLoadingAnimatedCover => _isLoadingAnimatedCover;
  LyricsProviderType get activeLyricsProvider =>
      _trackLyricsProviderOverride ?? settings.lyricsProvider;
  Color get dominantColor => _dominantColor;
  Duration? get sleepRemaining => _sleepRemaining;
  SleepTimerMode get sleepTimerMode => _sleepTimerMode;
  bool get stopAfterCurrentSong =>
      _sleepTimerMode == SleepTimerMode.endOfTrack;
  bool get isSleepFading => _isSleepFading;
  Duration? get sleepTimerDuration => _sleepTimerDuration;

  @visibleForTesting
  double get debugSleepFadeGain => _sleepFadeGain;

  /// Current track's known integrated loudness (dB above reference),
  /// or null when no source has reported it yet.
  double? get currentLoudnessDb => _currentLoudnessDb;

  /// Normalization gain (dB) desired for the current track right now:
  /// negative attenuates a loud track, positive boosts a quiet one,
  /// 0 when normalization is off or loudness is unknown.
  double get normalizationGainDb => _desiredNormGainDb(_currentLoudnessDb);

  @visibleForTesting
  double get debugAppliedNormGainDb => _appliedNormGainDb;

  @visibleForTesting
  double get debugEffectiveVolume => _effectiveVolume;

  // Test clock override: fake-async test zones advance timers but not
  // DateTime.now(), so tests drive the sleep deadline explicitly.
  @visibleForTesting
  DateTime Function()? debugNowOverride;

  DateTime _now() => debugNowOverride?.call() ?? DateTime.now();

  double _desiredNormGainDb(double? loudnessDb) =>
      LoudnessNormalization.gainDbFor(
        loudnessDb,
        enabled: settings.normalizeVolumeEnabled,
        target: settings.loudnessTarget,
      );

  // User volume x sleep fade gain x normalization gain, capped at 1.0
  // so a quiet-track boost fills headroom but never clips.
  double get _effectiveVolume => LoudnessNormalization.composeVolume(
        userVolume: _interruptionDuckActive ? min(_volume, 0.3) : _volume,
        sleepFadeGain: _sleepFadeGain,
        normalizationGainDb: _appliedNormGainDb,
        alarmFadeGain: _alarmFadeGain,
      );

  double get _outgoingEffectiveVolume => LoudnessNormalization.composeVolume(
        userVolume: _interruptionDuckActive ? min(_volume, 0.3) : _volume,
        sleepFadeGain: _sleepFadeGain,
        normalizationGainDb: _outgoingNormGainDb,
        alarmFadeGain: _alarmFadeGain,
      );
  AudioStreamInfo? get activeStreamInfo => _activeStreamInfo;
  bool get isCrossfading => _isCrossfading;
  Duration get effectiveCrossfadeDuration => computeEffectiveCrossfadeDuration(
        trackDuration: _duration,
        automixEnabled: settings.automixEnabled,
        crossfadeDurationSeconds: settings.crossfadeDurationSeconds,
      );
  int? get androidAudioSessionId =>
      _justPlayer?.androidAudioSessionId ??
      DwaniAudioHandler.instance?.player.androidAudioSessionId;
  // Derived from actual next-index resolution so it can never promise a next
  // track that skipNext()/autoplay cannot produce (e.g. shuffle with a
  // single-song queue and repeat off: there is no next track, so autoplay
  // is free to append radio tracks instead of being blocked forever).
  bool get hasNext => !isLiveRadio && _resolveNextIndex() != null;
  bool get hasPrevious =>
      !isLiveRadio && _queue.isNotEmpty && _currentIndex > 0;

  void _syncQueueToHandler() {
    DwaniAudioHandler.instance?.updateQueueItems(_queue);
  }

  void _syncBackgroundNotification() {
    unawaited(
      BackgroundPlaybackService.instance.syncNowPlaying(
        song: currentSong,
        isPlaying: _isPlaying,
        hasNext: hasNext,
        hasPrevious: _queue.isNotEmpty && !isLiveRadio,
      ),
    );
    unawaited(_syncHomeWidget());

    final handler = DwaniAudioHandler.instance;
    if (handler == null) return;

    final procState = _isLoading
        ? AudioProcessingState.loading
        : switch (_justPlayer?.processingState) {
            ja.ProcessingState.idle => AudioProcessingState.idle,
            ja.ProcessingState.loading => AudioProcessingState.loading,
            ja.ProcessingState.buffering => AudioProcessingState.buffering,
            ja.ProcessingState.ready => AudioProcessingState.ready,
            ja.ProcessingState.completed => AudioProcessingState.completed,
            null => AudioProcessingState.idle,
          };

    handler.broadcastPlaybackState(
      playing: _isPlaying,
      processingState: procState,
      position: _position,
      bufferedPosition: _bufferedPosition,
      queueIndex: _currentIndex >= 0 ? _currentIndex : null,
      hasNext: hasNext,
      hasPrevious: _queue.isNotEmpty && !isLiveRadio,
      isLive: isLiveRadio,
    );
  }

  Future<void> _initAudioSession() async {
    if (!_useJustAudio || kIsWeb) return;
    try {
      final session = await AudioSession.instance;
      _audioSession = session;
      await session.configure(const AudioSessionConfiguration.music());
      // Clear first so an init retry cannot double-subscribe.
      for (final sub in _sessionSubs) {
        sub.cancel();
      }
      _sessionSubs.clear();
      _sessionSubs.add(
        session.becomingNoisyEventStream.listen((_) {
          if (_disposed) return;
          // Headphones unplugged / Bluetooth dropped: pause and stay
          // paused (standard behaviour), including while a track is
          // still loading so it cannot start on the loudspeaker.
          if (_isPlaying || (_wantsPlayback && _isLoading)) {
            _pausedByAudioFocus = false;
            unawaited(
              _pauseInternal(reason: PlaybackPauseReason.becomingNoisy),
            );
          }
        }),
      );
      _sessionSubs.add(
        session.interruptionEventStream.listen((event) {
          if (_disposed) return;
          if (event.begin) {
            switch (event.type) {
              case AudioInterruptionType.duck:
                _interruptionDuckActive = true;
                _applyEffectiveVolume();
              case AudioInterruptionType.pause:
              case AudioInterruptionType.unknown:
                // Pause WITHOUT clearing play intent or cancelling
                // the sleep timer: this is not the user taking
                // control. Mark it even while loading/buffering
                // (_isPlaying false) so the end event can resume.
                if (_wantsPlayback && currentSong != null) {
                  _pausedByAudioFocus = true;
                  _userPausedDuringInterruption = false;
                  _recordPauseReason(PlaybackPauseReason.interruption);
                  unawaited(_pauseForInterruption());
                }
            }
          } else {
            // Any interruption ending restores ducked volume; pause
            // AND unknown endings resume (unknown previously fell
            // through and left the song paused mid-track forever).
            _interruptionDuckActive = false;
            _applyEffectiveVolume();
            if (event.type == AudioInterruptionType.duck) return;
            final shouldResume =
                PlaybackGuardPolicy.shouldResumeAfterInterruption(
              pausedByInterruption: _pausedByAudioFocus,
              wantsPlayback: _wantsPlayback,
              userPausedDuringInterruption: _userPausedDuringInterruption,
              hasTrack: currentSong != null,
            );
            _pausedByAudioFocus = false;
            if (shouldResume) {
              _recordPauseReason(PlaybackPauseReason.watchdogResume);
              unawaited(_resumeInternal());
            }
          }
        }),
      );
    } catch (_) {
      // Ignore in widget/unit test environments without platform AudioSession.
    }
  }

  /// Pause for an audio-focus interruption. Unlike [_pauseInternal]
  /// this keeps [_wantsPlayback] and any armed sleep timer: playback
  /// is expected to resume when the interruption ends.
  Future<void> _pauseForInterruption() async {
    _unexpectedPauseTimer?.cancel();
    _cancelCrossfade(stopOutgoing: true);
    if (_useJustAudio) {
      await _justPlayer?.pause();
      await _outgoingJustPlayer?.pause();
    } else {
      await _fallbackPlayer?.pause();
      await _outgoingFallbackPlayer?.pause();
    }
    _syncBackgroundNotification();
  }

  bool get _nearTrackEnd =>
      !isLiveRadio &&
      _duration > Duration.zero &&
      (_duration - _position) <= const Duration(seconds: 3);

  bool get _isUnexpectedPause => PlaybackGuardPolicy.isUnexpectedPause(
        wantsPlayback: _wantsPlayback,
        isPlaying: _isPlaying,
        isLoading: _isLoading || _inStreamSetup,
        isCrossfading: _isCrossfading,
        pausedByInterruption: _pausedByAudioFocus,
        hasError: _errorMessage != null,
        hasTrack: currentSong != null,
        nearTrackEnd: _nearTrackEnd,
      );

  /// The engine reported paused while intent is still "playing" and
  /// nothing in the app asked for it (OEM battery management, a
  /// focus loss that bypassed the interruption stream, a stray
  /// media button). Resume a bounded number of times; manual pause,
  /// sleep expiry, errors and end-of-queue all clear the guards
  /// this checks, so they are never fought.
  void _maybeScheduleUnexpectedPauseResume() {
    if (_disposed || !_isUnexpectedPause) return;
    if (_unexpectedPauseTimer?.isActive == true) return;
    _recordPauseReason(PlaybackPauseReason.external);
    _scheduleWatchdogCheck(
      debugWatchdogDelayOverride ??
          PlaybackGuardPolicy.watchdogDelayForAttempt(
            _watchdogResumeAttempts + 1,
          ),
    );
  }

  void _scheduleWatchdogCheck(Duration delay) {
    _unexpectedPauseTimer?.cancel();
    _unexpectedPauseTimer = Timer(delay, () {
      if (_disposed) return;
      if (_isPlaying) {
        _watchdogResumeAttempts = 0;
        return;
      }
      final shouldResume = PlaybackGuardPolicy.shouldWatchdogResume(
        attemptsSoFar: _watchdogResumeAttempts,
        wantsPlayback: _wantsPlayback,
        isPlaying: _isPlaying,
        isLoading: _isLoading || _inStreamSetup,
        isCrossfading: _isCrossfading,
        pausedByInterruption: _pausedByAudioFocus,
        hasError: _errorMessage != null,
        hasTrack: currentSong != null,
        nearTrackEnd: _nearTrackEnd,
      );
      if (!shouldResume) return;
      _watchdogResumeAttempts++;
      _recordPauseReason(PlaybackPauseReason.watchdogResume);
      unawaited(_resumeInternal());
      // Verify the resume actually took; if the engine is still
      // paused (focus still held elsewhere), retry within budget.
      _scheduleWatchdogCheck(
        debugWatchdogDelayOverride ??
            PlaybackGuardPolicy.watchdogDelayForAttempt(
              _watchdogResumeAttempts + 1,
            ),
      );
    });
  }

  void _onPlaybackRunning() {
    _watchdogResumeAttempts = 0;
    _unexpectedPauseTimer?.cancel();
    _unexpectedPauseTimer = null;
  }

  @visibleForTesting
  void debugSimulateInterruption({required bool begin, bool unknown = false}) {
    if (begin) {
      if (_wantsPlayback && currentSong != null) {
        _pausedByAudioFocus = true;
        _userPausedDuringInterruption = false;
        _recordPauseReason(PlaybackPauseReason.interruption);
        unawaited(_pauseForInterruption());
      }
    } else {
      _interruptionDuckActive = false;
      final shouldResume = PlaybackGuardPolicy.shouldResumeAfterInterruption(
        pausedByInterruption: _pausedByAudioFocus,
        wantsPlayback: _wantsPlayback,
        userPausedDuringInterruption: _userPausedDuringInterruption,
        hasTrack: currentSong != null,
      );
      _pausedByAudioFocus = false;
      if (shouldResume) {
        _recordPauseReason(PlaybackPauseReason.watchdogResume);
        unawaited(_resumeInternal());
      }
    }
  }

  @visibleForTesting
  void debugSimulateExternalPause() {
    _isPlaying = false;
    _maybeScheduleUnexpectedPauseResume();
    notifyListeners();
  }

  Future<void> _pauseInternal({
    PlaybackPauseReason reason = PlaybackPauseReason.user,
  }) async {
    _recordPauseReason(reason);
    if (_pausedByAudioFocus) {
      // Deliberate pause during a call/interruption: the
      // interruption ending must not auto-resume over it.
      _userPausedDuringInterruption = true;
    }
    _unexpectedPauseTimer?.cancel();
    // Pausing while the sleep fade is running (or with stop-after-song
    // armed) means the user is taking control: cancel the timer and
    // restore full volume instead of fading under them.
    _cancelSleepTimerForManualAction();
    // Record intent even while loading (not yet playing) so the in-flight
    // load does not auto-play when it finishes.
    _wantsPlayback = false;
    _cancelCrossfade(stopOutgoing: true);
    if (!_isPlaying) {
      if (_isLoading) {
        notifyListeners();
        _syncBackgroundNotification();
      }
      return;
    }
    if (_useJustAudio) {
      await _justPlayer?.pause();
    } else {
      await _fallbackPlayer?.pause();
    }
    _syncBackgroundNotification();
  }

  Future<void> _resumeInternal() async {
    _wantsPlayback = true;
    if (_isPlaying || currentSong == null) return;
    final resumeOverride = debugResumeOverride;
    if (resumeOverride != null) {
      await resumeOverride();
      if (!_isLoading && currentSong != null) {
        _scheduleWatchdogCheck(
          debugWatchdogDelayOverride ??
              PlaybackGuardPolicy.watchdogDelayForAttempt(
                _watchdogResumeAttempts + 1,
              ),
        );
      }
      return;
    }
    if (_useJustAudio) {
      unawaited(_audioSession?.setActive(true));
      final player = _justPlayer;
      if (player == null) {
        await _startCurrentTrack();
        return;
      }
      if (player.processingState == ja.ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      unawaited(player.play());
    } else {
      await _fallbackPlayer?.resume();
    }
    _syncBackgroundNotification();
    // If the engine silently stays paused (audio focus still held
    // by another app), the watchdog retries within its budget.
    if (!_isLoading && currentSong != null) {
      _scheduleWatchdogCheck(
        debugWatchdogDelayOverride ??
            PlaybackGuardPolicy.watchdogDelayForAttempt(
              _watchdogResumeAttempts + 1,
            ),
      );
    }
  }

  Future<void> pauseIfPlaying({
    PlaybackPauseReason reason = PlaybackPauseReason.user,
  }) async {
    _pausedByAudioFocus = false;
    await _pauseInternal(reason: reason);
  }

  Future<void> stopPlayback() async {
    _recordPauseReason(PlaybackPauseReason.stop);
    _unexpectedPauseTimer?.cancel();
    _pausedByAudioFocus = false;
    endAiDj();
    _liveStation = null;
    _liveNowPlaying = null;
    _liveStreamUrls = [];
    _savedQueueBeforeRadio = null;
    _savedIndexBeforeRadio = -1;
    _savedAutoplayIdsBeforeRadio = {};
    _clearSleepTimer();
    _wantsPlayback = false;
    // Invalidate any in-flight track load so it cannot start playing after
    // the stop (its generation checks will bail out).
    _loadGeneration++;
    _inStreamSetup = false;
    _cancelCrossfade(stopOutgoing: true);
    _isLoading = false;
    _isPlaying = false;
    _position = Duration.zero;
    if (_useJustAudio) {
      await _justPlayer?.stop();
    } else {
      await _fallbackPlayer?.stop();
    }
    notifyListeners();
    _syncBackgroundNotification();
  }

  Future<void> _ensurePlayerInitialized() async {
    final inFlight = _playerInitFuture;
    if (inFlight != null) return inFlight;
    final future = _initializePlayer();
    _playerInitFuture = future;
    try {
      await future;
    } catch (_) {
      // Allow a later call to retry initialization from scratch.
      if (identical(_playerInitFuture, future)) {
        _playerInitFuture = null;
      }
      rethrow;
    }
  }

  Future<void> _initializePlayer() async {

    final bg = BackgroundPlaybackService.instance;
    bg.onPlayRequested = () async {
      if (!_isPlaying) await togglePlayPause();
    };
    bg.onPauseRequested = () async {
      if (_isPlaying) await togglePlayPause();
    };
    bg.onTogglePlayPauseRequested = togglePlayPause;
    bg.onSkipNextRequested = skipNext;
    bg.onSkipPreviousRequested = skipPrevious;
    bg.onStopRequested = stopPlayback;

    if (_useJustAudio) {
      await _initAudioSession();
      final handler = DwaniAudioHandler.instance;
      if (handler != null) {
        handler.isBackgroundPlayEnabled = () => settings.backgroundPlayEnabled;
        handler.onPlayRequested = () async {
          if (!_isPlaying) await togglePlayPause();
        };
        handler.onPauseRequested = () async {
          if (_isPlaying) await togglePlayPause();
        };
        handler.onSkipNextRequested = skipNext;
        handler.onSkipPreviousRequested = skipPrevious;
        handler.onSkipToQueueItemRequested = (index) async {
          if (index >= 0 && index < _queue.length) {
            _cancelSleepTimerForManualAction();
            _currentIndex = index;
            await _startCurrentTrack();
          }
        };
        handler.onSeekRequested = seekTo;
        handler.onStopRequested = stopPlayback;
      }

      final player = handler?.player ?? _createJustAudioPlayer();
      _justPlayer = player;
      unawaited(player.setSkipSilenceEnabled(false));
      if (_effectiveVolume != 1.0) {
        unawaited(player.setVolume(_effectiveVolume));
      }
      _bindJustPlayerListeners(player);
    } else {
      final player = AudioPlayer();
      _fallbackPlayer = player;
      if (_effectiveVolume != 1.0) {
        unawaited(player.setVolume(_effectiveVolume));
      }
      _bindFallbackPlayerListeners(player);
    }
  }

  ja.AudioPlayer _createJustAudioPlayer() {
    return AudioPipelineEffects.instance.createPlayer(
      audioLoadConfiguration: const ja.AudioLoadConfiguration(
        androidLoadControl: ja.AndroidLoadControl(
          minBufferDuration: Duration(seconds: 45),
          maxBufferDuration: Duration(seconds: 90),
          bufferForPlaybackDuration: Duration(milliseconds: 250),
          bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 750),
          prioritizeTimeOverSizeThresholds: true,
          backBufferDuration: Duration(seconds: 15),
        ),
        darwinLoadControl: ja.DarwinLoadControl(
          automaticallyWaitsToMinimizeStalling: false,
          preferredForwardBufferDuration: Duration(seconds: 20),
        ),
      ),
    );
  }

  void _clearPlayerSubs() {
    for (final sub in _playerSubs) {
      sub.cancel();
    }
    _playerSubs.clear();
  }

  void _bindJustPlayerListeners(ja.AudioPlayer player) {
    _clearPlayerSubs();
    final initialSession = player.androidAudioSessionId;
    if (initialSession != null && initialSession > 0) {
      unawaited(AudioVisualizerService.instance.updateSessionId(initialSession));
    }
    _playerSubs.add(
      player.androidAudioSessionIdStream.listen((sessionId) {
        if (sessionId != null && sessionId > 0) {
          unawaited(AudioVisualizerService.instance.updateSessionId(sessionId));
        }
      }),
    );

    _playerSubs.add(
      player.playerStateStream.listen((state) {
        _isPlaying = state.playing;
        if (state.playing) {
          _onPlaybackRunning();
        } else if (state.processingState == ja.ProcessingState.ready) {
          // Paused with a ready source while intent is playing:
          // nobody in the app asked for this pause.
          _maybeScheduleUnexpectedPauseResume();
        }
        if (state.processingState == ja.ProcessingState.buffering ||
            state.processingState == ja.ProcessingState.loading) {
          _armStallWatchdog(_loadGeneration);
        } else if (state.processingState == ja.ProcessingState.ready &&
            state.playing) {
          _cancelStallWatchdog();
          _consecutiveStreamFailures = 0;
        }
        if (state.processingState == ja.ProcessingState.completed &&
            isLiveRadio &&
            _wantsPlayback &&
            !_isLoading) {
          // A live stream should never "complete"; the station
          // dropped us. Try the alternate URL / report clearly.
          unawaited(
            _handleLiveStreamFailure(_loadGeneration, error: 'stream ended'),
          );
        } else if (state.processingState == ja.ProcessingState.completed &&
            _completedGen != _loadGeneration &&
            !_isLoading) {
          _completedGen = _loadGeneration;
          unawaited(_handleTrackComplete());
        }
        notifyListeners();
        _syncBackgroundNotification();
      }),
    );

    _playerSubs.add(
      player.positionStream.listen((pos) {
        _position = pos;
        _evaluatePlaybackTransitions(pos);
        notifyListeners();
        unawaited(_syncHomeWidget());
      }),
    );

    _playerSubs.add(
      player.bufferedPositionStream.listen((buf) {
        _bufferedPosition = buf;
      }),
    );

    _playerSubs.add(
      player.durationStream.listen((dur) {
        if (isLiveRadio) return;
        if (dur != null && dur > Duration.zero) {
          _duration = dur;
          final song = currentSong;
          if (song != null) {
            DwaniAudioHandler.instance?.updateNowPlaying(song, duration: dur);
          }
          notifyListeners();
          unawaited(_syncHomeWidget());
        }
      }),
    );

    _playerSubs.add(
      player.playbackEventStream.listen(
        (_) {},
        onError: (Object e, StackTrace st) {
          _onStreamPlaybackFailure(currentSong, _loadGeneration, error: e);
        },
      ),
    );

    // ICY metadata: many MP3/AAC stations broadcast the current
    // song as the stream title. Surface it as the artist line and
    // in the background notification; HLS stations usually send
    // none, in which case the station subtitle stays.
    _playerSubs.add(
      player.icyMetadataStream.listen((metadata) {
        if (_disposed || !isLiveRadio) return;
        final title = metadata?.info?.title?.trim();
        if (title == null || title.isEmpty || title == _liveNowPlaying) {
          return;
        }
        _liveNowPlaying = title;
        final station = _liveStation!;
        if (_queue.isNotEmpty) {
          _queue[0] = station.toSongItem(nowPlaying: title);
        }
        DwaniAudioHandler.instance?.updateNowPlaying(
          station.toSongItem(nowPlaying: title),
        );
        notifyListeners();
        _syncBackgroundNotification();
      }),
    );
  }

  void _bindFallbackPlayerListeners(AudioPlayer player) {
    _clearPlayerSubs();
    _playerSubs.add(
      player.onPlayerStateChanged.listen(
        (state) {
          if (_disposed) return;
          _isPlaying = state == PlayerState.playing;
          if (_isPlaying) {
            _onPlaybackRunning();
          } else if (state == PlayerState.paused) {
            _maybeScheduleUnexpectedPauseResume();
          }
          if (_isPlaying && !_isLoading) {
            _cancelStallWatchdog();
            _consecutiveStreamFailures = 0;
          }
          notifyListeners();
          _syncBackgroundNotification();
        },
        onError: (Object _, StackTrace _) {},
      ),
    );

    _playerSubs.add(
      player.onPositionChanged.listen(
        (pos) {
          if (_disposed) return;
          _position = pos;
          _evaluatePlaybackTransitions(pos);
          notifyListeners();
        },
        onError: (Object _, StackTrace _) {},
      ),
    );

    _playerSubs.add(
      player.onDurationChanged.listen(
        (dur) {
          if (_disposed) return;
          if (dur > Duration.zero) {
            _duration = dur;
            notifyListeners();
          }
        },
        onError: (Object _, StackTrace _) {},
      ),
    );

    _playerSubs.add(
      player.onPlayerComplete.listen(
        (_) => _onFallbackCompleteEvent(),
        onError: (Object _, StackTrace _) {
          _onStreamPlaybackFailure(currentSong, _loadGeneration);
        },
      ),
    );
  }

  void _evaluatePlaybackTransitions(Duration pos) {
    if (_disposed || !_isPlaying || _isLoading || isLiveRadio) {
      return;
    }
    final remaining = _duration - pos;
    if (remaining <= Duration.zero) return;

    // Stop-after-this-song: fade over the last seconds, and never
    // prefetch autoplay radio or crossfade into the next track.
    if (SleepTimerLogic.shouldStopAtTrackEnd(_sleepTimerMode)) {
      final fadeDur = SleepTimerLogic.endOfTrackFadeDuration(
        settings.sleepFadeDuration,
      );
      if (SleepTimerLogic.shouldFade(
        remaining: remaining,
        fadeDuration: fadeDur,
      )) {
        _isSleepFading = true;
        _sleepFadeGain = SleepTimerLogic.fadeGain(
          remaining: remaining,
          fadeDuration: fadeDur,
        );
        _applyEffectiveVolume();
      } else if (_isSleepFading) {
        // Seeked back out of the fade window: restore volume, keep the
        // stop-after-song armed for the real end of the track.
        _cancelSleepFade();
      }
      return;
    }

    if (_isCrossfading || _duration < const Duration(seconds: 15)) {
      return;
    }

    // AI DJ: keep the session fed as the queue nears its end,
    // regardless of the autoplay setting (the session is the user's
    // explicit request for continuous mood playback). The sleep
    // end-of-song gate above already returned, so this never fights it.
    if (isDjActive &&
        _repeatMode != DwaniRepeatMode.one &&
        _queue.length - _currentIndex <= 3 &&
        remaining <= const Duration(seconds: 45)) {
      unawaited(_appendDjTracks());
    }

    // Prefetch similar tracks near the end of the queue when Autoplay is on
    // so playback continues (and can crossfade) without a gap.
    if (!isDjActive &&
        !hasNext &&
        _repeatMode == DwaniRepeatMode.off &&
        settings.autoplayEnabled &&
        _autoplayFetchGen != _loadGeneration &&
        currentSong != null &&
        remaining <= const Duration(seconds: 20) &&
        (debugStreamResolver == null || debugRadioFetcher != null)) {
      _autoplayFetchGen = _loadGeneration;
      unawaited(_appendRadioTracks(currentSong!.videoId));
    }

    if (_repeatMode == DwaniRepeatMode.one ||
        _crossfadeTriggeredGen == _loadGeneration ||
        !hasNext) {
      return;
    }
    final fadeDur = effectiveCrossfadeDuration;
    if (fadeDur > Duration.zero && remaining <= fadeDur) {
      unawaited(_startCrossfadeToNext(fadeDur));
    }
  }

  int? _resolveNextIndex() => resolveNextIndex(
        queueLength: _queue.length,
        currentIndex: _currentIndex,
        shuffle: _shuffle,
        repeatMode: _repeatMode,
      );

  /// Shuffle semantics: pick a random track different from the current one.
  /// A single-song queue therefore has no shuffle-next (unless repeat-all,
  /// which replays it); with repeat off, hasNext is false so autoplay radio
  /// can append tracks and the queue can actually end.
  @visibleForTesting
  static int? resolveNextIndex({
    required int queueLength,
    required int currentIndex,
    required bool shuffle,
    required DwaniRepeatMode repeatMode,
    Random? random,
  }) {
    if (queueLength <= 0) return null;
    if (shuffle && queueLength > 1) {
      final rng = random ?? Random();
      int nextIdx;
      do {
        nextIdx = rng.nextInt(queueLength);
      } while (nextIdx == currentIndex);
      return nextIdx;
    }
    if (currentIndex < queueLength - 1) {
      return currentIndex + 1;
    }
    if (repeatMode == DwaniRepeatMode.all) {
      return 0;
    }
    return null;
  }

  @visibleForTesting
  bool get debugWantsPlayback => _wantsPlayback;

  ja.AudioPlayer _acquireIncomingJustPlayer({required ja.AudioPlayer exclude}) {
    final handlerPlayer = DwaniAudioHandler.instance?.player;
    if (handlerPlayer != null && handlerPlayer != exclude) {
      return handlerPlayer;
    }
    return _createJustAudioPlayer();
  }

  void _disposeOutgoingPlayer({bool stopFirst = true}) {
    final outJust = _outgoingJustPlayer;
    _outgoingJustPlayer = null;
    if (outJust != null) {
      if (stopFirst) {
        unawaited(outJust.stop().catchError((Object _) {}));
      }
      if (outJust != DwaniAudioHandler.instance?.player) {
        AudioPipelineEffects.instance.unregister(outJust);
        unawaited(outJust.dispose().catchError((Object _) {}));
      }
    }
    final outFallback = _outgoingFallbackPlayer;
    _outgoingFallbackPlayer = null;
    if (outFallback != null) {
      if (stopFirst) {
        unawaited(outFallback.stop().catchError((Object _) {}));
      }
      unawaited(outFallback.dispose().catchError((Object _) {}));
    }
  }

  Future<void> _startCrossfadeToNext(Duration fadeDuration) async {
    if (_disposed ||
        _isCrossfading ||
        _isLoading ||
        !_isPlaying ||
        _repeatMode == DwaniRepeatMode.one ||
        _crossfadeTriggeredGen == _loadGeneration) {
      return;
    }
    final nextIdx = _resolveNextIndex();
    if (nextIdx == null) return;

    final gen = _loadGeneration;
    _crossfadeTriggeredGen = gen;
    _crossfadeFromIndex = _currentIndex;
    _isCrossfading = true;
    _crossfadeFadeDuration = fadeDuration;
    _crossfadeStarted = false;

    _disposeOutgoingPlayer(stopFirst: true);

    // The setVolume(0) await below is a race window: the user may skip,
    // pause, or stop meanwhile (bumping _loadGeneration / cancelling the
    // crossfade), or setVolume may throw. In both cases we must not steal
    // the player/index from the newer action, and must not leave
    // _isCrossfading stuck true with no listeners bound.
    bool setupSuperseded() =>
        _disposed || gen != _loadGeneration || !_isCrossfading;

    if (_useJustAudio) {
      final outgoing = _justPlayer;
      if (outgoing == null) {
        _isCrossfading = false;
        return;
      }
      _clearPlayerSubs();
      _outgoingJustPlayer = outgoing;
      final incoming = _acquireIncomingJustPlayer(exclude: outgoing);
      try {
        await incoming.setVolume(0.0);
      } catch (_) {
        if (setupSuperseded()) return;
        // Restore the outgoing player as the live one and keep playing it;
        // _crossfadeTriggeredGen stays set so we don't retry every tick —
        // normal completion handling will advance the queue.
        _outgoingJustPlayer = null;
        _isCrossfading = false;
        _bindJustPlayerListeners(outgoing);
        unawaited(outgoing.setVolume(_effectiveVolume).catchError((Object _) {}));
        if (incoming != DwaniAudioHandler.instance?.player) {
          AudioPipelineEffects.instance.unregister(incoming);
          unawaited(incoming.dispose().catchError((Object _) {}));
        }
        notifyListeners();
        return;
      }
      if (setupSuperseded()) {
        // A newer action owns playback now; just drop the unused incoming.
        if (incoming != DwaniAudioHandler.instance?.player) {
          AudioPipelineEffects.instance.unregister(incoming);
          unawaited(incoming.dispose().catchError((Object _) {}));
        }
        return;
      }
      _justPlayer = incoming;
      _bindJustPlayerListeners(incoming);
    } else {
      final outgoing = _fallbackPlayer;
      if (outgoing == null) {
        _isCrossfading = false;
        return;
      }
      _clearPlayerSubs();
      _outgoingFallbackPlayer = outgoing;
      final incoming = AudioPlayer();
      try {
        await incoming.setVolume(0.0);
      } catch (_) {
        if (setupSuperseded()) return;
        _outgoingFallbackPlayer = null;
        _isCrossfading = false;
        _bindFallbackPlayerListeners(outgoing);
        unawaited(outgoing.setVolume(_effectiveVolume).catchError((Object _) {}));
        unawaited(incoming.dispose().catchError((Object _) {}));
        notifyListeners();
        return;
      }
      if (setupSuperseded()) {
        unawaited(incoming.dispose().catchError((Object _) {}));
        return;
      }
      _fallbackPlayer = incoming;
      _bindFallbackPlayerListeners(incoming);
    }

    // The outgoing player keeps normalizing its own track through the
    // blend; _startCurrentTrack sets the incoming track's gain.
    _outgoingLoudnessDb = _currentLoudnessDb;
    _outgoingNormGainDb = _desiredNormGainDb(_outgoingLoudnessDb);
    _currentIndex = nextIdx;
    await _startCurrentTrack(isCrossfade: true);
    if (_disposed) return;
    if (_errorMessage != null && _isCrossfading) {
      _cancelCrossfade(stopOutgoing: true);
    }
  }

  void _beginCrossfadeRamp(int gen, Duration fadeDuration) {
    if (_disposed ||
        !_isCrossfading ||
        _crossfadeStarted ||
        gen != _loadGeneration) {
      return;
    }
    _crossfadeStarted = true;
    _crossfadeProgress = 0.0;
    _crossfadeTimer?.cancel();

    final totalMs = fadeDuration.inMilliseconds;
    if (totalMs <= 0) {
      _finishCrossfade();
      return;
    }

    const tickMs = 50;
    final startedAt = DateTime.now();
    _applyCrossfadeVolumes(0.0);

    _crossfadeTimer = Timer.periodic(
      const Duration(milliseconds: tickMs),
      (timer) {
        if (_disposed || !_isCrossfading || gen != _loadGeneration) {
          timer.cancel();
          return;
        }
        final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
        final t = (elapsedMs / totalMs).clamp(0.0, 1.0);
        _crossfadeProgress = t;
        if (t >= 1.0) {
          timer.cancel();
          _finishCrossfade();
        } else {
          _applyCrossfadeVolumes(t);
        }
      },
    );
  }

  void _applyCrossfadeVolumes(double t) {
    // Equal-power curve keeps perceived loudness steady across the overlap.
    // Scaled by the sleep fade gain so a sleep fade running during a
    // crossfade fades both players together instead of fighting the
    // crossfade automation.
    // Each side carries its own track's normalization gain, composed
    // with user volume and sleep fade exactly like steady playback.
    final inGain = sin(t * pi * 0.5) * _effectiveVolume;
    final outGain = cos(t * pi * 0.5) * _outgoingEffectiveVolume;
    if (_useJustAudio) {
      unawaited(_justPlayer?.setVolume(inGain).catchError((Object _) {}));
      unawaited(
        _outgoingJustPlayer?.setVolume(outGain).catchError((Object _) {}),
      );
    } else {
      unawaited(_fallbackPlayer?.setVolume(inGain).catchError((Object _) {}));
      unawaited(
        _outgoingFallbackPlayer?.setVolume(outGain).catchError((Object _) {}),
      );
    }
  }

  void _finishCrossfade() {
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _autoSkipTimer?.cancel();
    _stallWatchdogTimer?.cancel();
    _normRampTimer?.cancel();
    _normRampTimer = null;
    _isCrossfading = false;
    _crossfadeStarted = false;
    _crossfadeProgress = 0.0;
    _disposeOutgoingPlayer(stopFirst: true);
    _applyEffectiveVolume();
    notifyListeners();
  }

  void _cancelCrossfade({bool stopOutgoing = true}) {
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    final wasCrossfading = _isCrossfading;
    _isCrossfading = false;
    _crossfadeStarted = false;
    _crossfadeProgress = 0.0;
    _disposeOutgoingPlayer(stopFirst: stopOutgoing);
    _applyEffectiveVolume();
    if (wasCrossfading) {
      notifyListeners();
    }
  }

  /// A crossfade's incoming track failed terminally while the
  /// outgoing track is still loaded: put the outgoing track back
  /// instead of stopping the song that was still playing. Returns
  /// false when there is nothing to restore (caller falls back to
  /// normal failure handling). The failed track stays next in the
  /// queue and is retried by normal completion advance.
  bool _restoreOutgoingAfterCrossfadeFailure() {
    final fromIndex = _crossfadeFromIndex;
    final hasOutgoing =
        _outgoingJustPlayer != null || _outgoingFallbackPlayer != null;
    if (!_isCrossfading ||
        !PlaybackGuardPolicy.shouldRestoreOutgoingOnCrossfadeFailure(
          outgoingExists: hasOutgoing,
          wantsPlayback: _wantsPlayback,
          hasOutgoingIndex: fromIndex >= 0 && fromIndex < _queue.length,
        )) {
      return false;
    }
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _autoSkipTimer?.cancel();
    _cancelStallWatchdog();
    _normRampTimer?.cancel();
    _normRampTimer = null;
    // Invalidate timers/futures tied to the failed incoming load.
    _loadGeneration++;
    _crossfadeTriggeredGen = _loadGeneration;
    _completedGen = -1;
    _isCrossfading = false;
    _crossfadeStarted = false;
    _crossfadeProgress = 0.0;
    _crossfadeFromIndex = -1;
    _currentIndex = fromIndex;
    _currentLoudnessDb = _outgoingLoudnessDb;
    _appliedNormGainDb = _outgoingNormGainDb;
    _errorMessage = null;
    _isLoading = false;
    _inStreamSetup = false;
    _recordPauseReason(PlaybackPauseReason.streamError);
    if (_useJustAudio) {
      final incoming = _justPlayer;
      final outgoing = _outgoingJustPlayer!;
      _outgoingJustPlayer = null;
      _justPlayer = outgoing;
      _bindJustPlayerListeners(outgoing);
      _position = outgoing.position;
      _duration = outgoing.duration ?? _duration;
      _isPlaying = outgoing.playing;
      if (incoming != null && incoming != outgoing) {
        unawaited(incoming.stop().catchError((Object _) {}));
        if (incoming != DwaniAudioHandler.instance?.player) {
          AudioPipelineEffects.instance.unregister(incoming);
          unawaited(incoming.dispose().catchError((Object _) {}));
        }
      }
      _applyEffectiveVolume();
      if (!_isPlaying &&
          outgoing.processingState != ja.ProcessingState.completed) {
        unawaited(_audioSession?.setActive(true));
        unawaited(outgoing.play().catchError((Object _) {}));
      }
    } else {
      final incoming = _fallbackPlayer;
      final outgoing = _outgoingFallbackPlayer!;
      _outgoingFallbackPlayer = null;
      _fallbackPlayer = outgoing;
      _bindFallbackPlayerListeners(outgoing);
      _isPlaying = outgoing.state == PlayerState.playing;
      if (incoming != null && incoming != outgoing) {
        unawaited(incoming.stop().catchError((Object _) {}));
        unawaited(incoming.dispose().catchError((Object _) {}));
      }
      _applyEffectiveVolume();
      if (!_isPlaying) {
        unawaited(outgoing.resume().catchError((Object _) {}));
      }
    }
    final song = currentSong;
    if (song != null) {
      DwaniAudioHandler.instance?.updateNowPlaying(
        song,
        duration: _duration > Duration.zero ? _duration : null,
      );
    }
    notifyListeners();
    _syncBackgroundNotification();
    return true;
  }

  void _onFallbackCompleteEvent() {
    if (isLiveRadio) {
      if (!_disposed && !_isLoading && _wantsPlayback) {
        unawaited(
          _handleLiveStreamFailure(_loadGeneration, error: 'stream ended'),
        );
      }
      return;
    }
    if (_disposed || _isLoading || _completedGen == _loadGeneration) {
      return;
    }
    _completedGen = _loadGeneration;
    unawaited(_handleTrackComplete());
  }

  Future<void> _handleTrackComplete() async {
    if (_disposed || _handlingCompletion) return;
    _handlingCompletion = true;
    try {
      if (SleepTimerLogic.shouldStopAtTrackEnd(_sleepTimerMode)) {
        // Stop after this song wins over repeat-one, queue advance, and
        // autoplay radio append.
        _clearSleepTimer(restoreVolume: false);
        _recordPauseReason(PlaybackPauseReason.sleepTimer);
        _unexpectedPauseTimer?.cancel();
        _wantsPlayback = false;
        _cancelCrossfade(stopOutgoing: true);
        _isPlaying = false;
        _position = Duration.zero;
        // Restore full volume for the next play now that playback has
        // stopped at the end of the fade.
        _cancelSleepFade();
        notifyListeners();
        _syncBackgroundNotification();
        return;
      }
      if (_repeatMode == DwaniRepeatMode.one) {
        if (_useJustAudio) {
          await _justPlayer?.seek(Duration.zero);
          if (!_disposed) {
            _completedGen = -1;
          }
          if (_justPlayer != null) {
            unawaited(_justPlayer!.play());
          }
        } else {
          await _startCurrentTrack();
        }
        return;
      }
      if (hasNext) {
        await skipNext(manual: false);
        return;
      }
      if (isDjActive && currentSong != null) {
        final genBefore = _loadGeneration;
        await _appendDjTracks();
        if (_disposed || _loadGeneration != genBefore) return;
        if (hasNext) {
          await skipNext(manual: false);
          return;
        }
      }
      if (settings.autoplayEnabled && currentSong != null) {
        final genBefore = _loadGeneration;
        await _appendRadioTracks(currentSong!.videoId);
        if (_disposed || _loadGeneration != genBefore) return;
        if (hasNext) {
          await skipNext(manual: false);
          return;
        }
      }
      _recordPauseReason(PlaybackPauseReason.trackComplete);
      _unexpectedPauseTimer?.cancel();
      _wantsPlayback = false;
      _isPlaying = false;
      _position = Duration.zero;
      notifyListeners();
      _syncBackgroundNotification();
    } finally {
      _handlingCompletion = false;
    }
  }

  Future<void> playSong(
    SongItem song, {
    List<SongItem>? newQueue,
    int? index,
    bool autoFetchRadio = true,
  }) async {
    _supersedeWakeAlarmPlayback();
    // Playing something manually ends any AI DJ session.
    endAiDj();
    _exitLiveRadioForQueuePlayback();
    _cancelSleepTimerForManualAction();
    if (newQueue != null && newQueue.isNotEmpty) {
      _autoplayQueueIds.clear();
      _queue
        ..clear()
        ..addAll(newQueue);
      _currentIndex = index ??
          _queue.indexWhere((s) => s.videoId == song.videoId).clamp(0, _queue.length - 1);
    } else {
      final existingIdx = _queue.indexWhere((s) => s.videoId == song.videoId);
      if (existingIdx >= 0) {
        _currentIndex = existingIdx;
      } else {
        _autoplayQueueIds.clear();
        _queue
          ..clear()
          ..add(song);
        _currentIndex = 0;
        if (autoFetchRadio && settings.autoplayEnabled) {
          _appendRadioTracks(song.videoId);
        }
      }
    }

    _syncQueueToHandler();
    await _startCurrentTrack();
  }

  Future<void> playCollection(
    List<SongItem> songs, {
    int startIndex = 0,
    bool shuffled = false,

    /// Start the first track at this offset (Listen Together guests
    /// joining at the host's position).
    Duration startPosition = Duration.zero,

    /// False loads the queue paused at [startPosition] (joining a
    /// host who is paused).
    bool autoPlay = true,
  }) async {
    if (songs.isEmpty) return;
    _supersedeWakeAlarmPlayback();
    endAiDj();
    _exitLiveRadioForQueuePlayback();
    _cancelSleepTimerForManualAction();
    final list = List<SongItem>.from(songs);
    if (shuffled) {
      _shuffle = true;
      list.shuffle(Random());
      _currentIndex = 0;
    } else {
      _currentIndex = startIndex.clamp(0, list.length - 1);
    }
    _autoplayQueueIds.clear();
    _queue
      ..clear()
      ..addAll(list);
    _syncQueueToHandler();
    await _startCurrentTrack(
      resumePosition: shuffled ? Duration.zero : startPosition,
      autoPlay: autoPlay,
    );
  }

  Future<void> startRadio(SongItem song) async {
    _supersedeWakeAlarmPlayback();
    endAiDj();
    _exitLiveRadioForQueuePlayback();
    _cancelSleepTimerForManualAction();
    _autoplayQueueIds.clear();
    _queue
      ..clear()
      ..add(song);
    _currentIndex = 0;
    _syncQueueToHandler();
    await _startCurrentTrack();
    await _appendRadioTracks(song.videoId);
  }

  // ==================== LIVE RADIO ====================

  /// Tunes in to [station] on the existing player. The current
  /// queue is saved and restored by [stopLiveRadio]; tuning to
  /// another station keeps the originally saved queue.
  /// [clickRegistrar] counts the play with Radio Browser (its
  /// requested etiquette) and may return an extra resolved stream
  /// URL, kept as a further alternate. It runs in parallel and can
  /// never block or break playback.
  Future<void> playLiveStation(
    RadioStation station, {
    Future<String?> Function(RadioStation station)? clickRegistrar,
  }) async {
    _supersedeWakeAlarmPlayback();
    endAiDj();
    _cancelSleepTimerForManualAction();
    if (!isLiveRadio) {
      _savedQueueBeforeRadio = List.of(_queue);
      _savedIndexBeforeRadio = _currentIndex;
      _savedAutoplayIdsBeforeRadio = Set.of(_autoplayQueueIds);
    }
    _liveStation = station;
    _liveNowPlaying = null;
    _liveStreamUrls = station.streamUrls;
    _liveStreamUrlIndex = 0;
    _autoplayQueueIds.clear();
    _queue
      ..clear()
      ..add(station.toSongItem());
    _currentIndex = 0;
    _syncQueueToHandler();

    final registrar = clickRegistrar ?? debugLiveClickRegistrar;
    if (registrar != null) {
      unawaited(
        registrar(station).then((resolved) {
          if (_disposed || _liveStation?.id != station.id) return;
          if (resolved != null &&
              resolved.isNotEmpty &&
              !_liveStreamUrls.contains(resolved)) {
            _liveStreamUrls = [..._liveStreamUrls, resolved];
          }
        }).catchError((Object _) {}),
      );
    }
    await _startLiveStream();
  }

  /// Stops the live stream and restores the queue that was playing
  /// before tuning in (paused, at its previous position in the
  /// queue). With no saved queue the player simply goes idle.
  Future<void> stopLiveRadio() async {
    if (!isLiveRadio) return;
    _cancelSleepTimerForManualAction();
    _wantsPlayback = false;
    _loadGeneration++;
    _inStreamSetup = false;
    _cancelCrossfade(stopOutgoing: true);
    _cancelStallWatchdog();
    _liveStation = null;
    _liveNowPlaying = null;
    _liveStreamUrls = [];
    _liveStreamUrlIndex = 0;
    _isLoading = false;
    _isPlaying = false;
    _errorMessage = null;
    _position = Duration.zero;
    _duration = Duration.zero;
    _lyrics = null;
    _isLoadingLyrics = false;
    _animatedCoverArt = null;
    final saved = _savedQueueBeforeRadio ?? const <SongItem>[];
    _queue
      ..clear()
      ..addAll(saved);
    _currentIndex = saved.isEmpty
        ? -1
        : _savedIndexBeforeRadio.clamp(0, saved.length - 1);
    _autoplayQueueIds
      ..clear()
      ..addAll(_savedAutoplayIdsBeforeRadio);
    _savedQueueBeforeRadio = null;
    _savedIndexBeforeRadio = -1;
    _savedAutoplayIdsBeforeRadio = {};
    if (_useJustAudio) {
      await _justPlayer?.stop();
    } else {
      await _fallbackPlayer?.stop();
    }
    final restored = currentSong;
    if (restored != null) {
      DwaniAudioHandler.instance?.updateNowPlaying(restored);
    }
    _syncQueueToHandler();
    notifyListeners();
    _syncBackgroundNotification();
  }

  /// The user explicitly queued songs again: live mode ends and the
  /// saved queue is discarded (the new queue replaces it anyway).
  void _exitLiveRadioForQueuePlayback() {
    if (!isLiveRadio) return;
    _liveStation = null;
    _liveNowPlaying = null;
    _liveStreamUrls = [];
    _liveStreamUrlIndex = 0;
    _savedQueueBeforeRadio = null;
    _savedIndexBeforeRadio = -1;
    _savedAutoplayIdsBeforeRadio = {};
    _duration = Duration.zero;
  }

  // ==================== WAKE-UP ALARM PLAYBACK ====================

  /// Manual playback while the alarm is ringing supersedes the alarm:
  /// the saved pre-alarm queue is dropped so a later dismiss cannot
  /// restore over what the user deliberately started. Internal alarm
  /// source starts set [_alarmInternalStart] and are exempt.
  void _supersedeWakeAlarmPlayback() {
    if (!_alarmPlaybackActive || _alarmInternalStart) return;
    _alarmPlaybackActive = false;
    _alarmFadeTimer?.cancel();
    _alarmFadeTimer = null;
    _alarmFadeGain = 1.0;
    _savedQueueBeforeAlarm = null;
    _savedIndexBeforeAlarm = -1;
    _savedAutoplayIdsBeforeAlarm = {};
    _savedDjSessionBeforeAlarm = null;
    _applyEffectiveVolume();
  }

  /// Sleep-timer state snapshot so alarm start/stop can preserve an
  /// armed timer exactly: the source-start paths cancel a fading or
  /// end-of-track timer as a "manual action", but the alarm is not
  /// the user taking control — a sleep timer they set must still stop
  /// playback (including alarm playback) when it expires.
  ({SleepTimerMode mode, DateTime? deadline, Duration? duration})
  _captureSleepTimer() => (
    mode: _sleepTimerMode,
    deadline: _sleepDeadline,
    duration: _sleepTimerDuration,
  );

  void _restoreSleepTimer(
    ({SleepTimerMode mode, DateTime? deadline, Duration? duration}) saved,
  ) {
    switch (saved.mode) {
      case SleepTimerMode.off:
        break;
      case SleepTimerMode.endOfTrack:
        if (_sleepTimerMode != SleepTimerMode.endOfTrack) {
          setSleepTimerEndOfTrack();
        }
      case SleepTimerMode.duration:
        final deadline = saved.deadline;
        if (deadline == null) break;
        final remaining = deadline.difference(_now());
        if (remaining <= Duration.zero) {
          // Expired while the alarm was starting: honour it now.
          setSleepTimer(const Duration(milliseconds: 1));
        } else if (_sleepDeadline != deadline) {
          setSleepTimer(remaining);
        }
    }
  }

  /// Starts the alarm source with fade-in, saving the current queue
  /// for [stopWakeAlarmPlayback] to restore. Returns null when
  /// playback started, or a user-facing reason when nothing could
  /// play (the ringing UI still shows — an alarm must never fail
  /// silently). Falls back downloads → liked → history when the
  /// chosen source is empty or unreachable, because waking up to
  /// *something* beats waking up to an error.
  Future<String?> startWakeAlarmPlayback(WakeAlarmConfig config) async {
    if (_alarmPlaybackActive) return null;
    final sleep = _captureSleepTimer();
    // If live radio was playing, the queue worth restoring is the one
    // saved before tuning in, not the station pseudo-track.
    _savedQueueBeforeAlarm = List.of(
      isLiveRadio ? (_savedQueueBeforeRadio ?? const <SongItem>[]) : _queue,
    );
    _savedIndexBeforeAlarm = isLiveRadio
        ? _savedIndexBeforeRadio
        : _currentIndex;
    _savedAutoplayIdsBeforeAlarm = Set.of(
      isLiveRadio ? _savedAutoplayIdsBeforeRadio : _autoplayQueueIds,
    );
    _savedShuffleBeforeAlarm = _shuffle;
    _savedRepeatBeforeAlarm = _repeatMode;
    _savedDjSessionBeforeAlarm = _djSession;
    _alarmPlaybackActive = true;
    _alarmInternalStart = true;
    _alarmFadeGain = config.fadeInMinutes > 0 ? 0.0 : 1.0;
    _applyEffectiveVolume();
    String? error;
    try {
      error = await _startAlarmSource(config);
      if (error != null) {
        error = await _startAlarmFallback(config) ?? error;
      }
    } catch (_) {
      error =
          await _startAlarmFallback(config) ??
          'The alarm could not start playback.';
    } finally {
      _alarmInternalStart = false;
    }
    _restoreSleepTimer(sleep);
    if (error == null) {
      _startAlarmFadeIn(config.fadeInMinutes);
    } else {
      _alarmFadeGain = 1.0;
      _applyEffectiveVolume();
    }
    notifyListeners();
    return error;
  }

  Future<String?> _startAlarmSource(WakeAlarmConfig config) async {
    switch (config.sourceType) {
      case WakeAlarmSourceType.playlist:
        LocalPlaylist? playlist;
        for (final pl in library.playlists) {
          if (pl.id == config.playlistId) playlist = pl;
        }
        final songs = playlist?.songs ?? const <SongItem>[];
        if (songs.isEmpty) {
          return 'The alarm playlist is empty or was deleted.';
        }
        await playCollection(songs, shuffled: true);
        return null;
      case WakeAlarmSourceType.liked:
        if (library.likedSongs.isEmpty) {
          return 'You have no Liked Songs for the alarm to play.';
        }
        await playCollection(library.likedSongs, shuffled: true);
        return null;
      case WakeAlarmSourceType.downloads:
        if (library.downloadedSongs.isEmpty) {
          return 'You have no downloads for the alarm to play.';
        }
        await playCollection(library.downloadedSongs, shuffled: true);
        return null;
      case WakeAlarmSourceType.aiDjMood:
        final ok = await startAiDj(mood: config.mood ?? DjMood.happy);
        return ok ? null : (_djError ?? 'AI DJ could not start.');
      case WakeAlarmSourceType.radioStation:
        final station = config.station;
        if (station == null) return 'The alarm radio station is missing.';
        await playLiveStation(station);
        return _errorMessage;
    }
  }

  /// Last-resort alarm audio from whatever is on the device. Returns
  /// null when a fallback started.
  Future<String?> _startAlarmFallback(WakeAlarmConfig config) async {
    final candidates = <List<SongItem>>[
      if (config.sourceType != WakeAlarmSourceType.downloads)
        library.downloadedSongs,
      if (config.sourceType != WakeAlarmSourceType.liked) library.likedSongs,
      library.history,
    ];
    for (final songs in candidates) {
      if (songs.isEmpty) continue;
      try {
        await playCollection(songs, shuffled: true);
        return null;
      } catch (_) {
        continue;
      }
    }
    return 'Nothing to play: add Liked Songs or downloads, or pick '
        'another alarm source.';
  }

  void _startAlarmFadeIn(int fadeInMinutes) {
    _alarmFadeTimer?.cancel();
    _alarmFadeTimer = null;
    if (fadeInMinutes <= 0) {
      _alarmFadeGain = 1.0;
      _applyEffectiveVolume();
      return;
    }
    final total = Duration(minutes: fadeInMinutes);
    final startedAt = _now();
    _alarmFadeGain = 0.0;
    _applyEffectiveVolume();
    _alarmFadeTimer = Timer.periodic(const Duration(milliseconds: 250), (
      timer,
    ) {
      if (_disposed || !_alarmPlaybackActive) {
        timer.cancel();
        return;
      }
      final elapsed = _now().difference(startedAt);
      _alarmFadeGain = WakeAlarmLogic.fadeInGain(
        elapsed: elapsed,
        fadeDuration: total,
      );
      _applyEffectiveVolume();
      if (elapsed >= total) {
        timer.cancel();
        if (identical(_alarmFadeTimer, timer)) _alarmFadeTimer = null;
        _alarmFadeGain = 1.0;
        _applyEffectiveVolume();
        notifyListeners();
      }
    });
  }

  /// Stops alarm playback (snooze or dismiss) and restores the queue
  /// that was there before the alarm, paused — the same contract as
  /// [stopLiveRadio]. An armed sleep timer is preserved.
  Future<void> stopWakeAlarmPlayback() async {
    if (!_alarmPlaybackActive) return;
    final sleep = _captureSleepTimer();
    _alarmPlaybackActive = false;
    _alarmFadeTimer?.cancel();
    _alarmFadeTimer = null;
    _alarmFadeGain = 1.0;
    endAiDj();
    if (isLiveRadio) {
      await stopLiveRadio();
    }
    _wantsPlayback = false;
    _loadGeneration++;
    _inStreamSetup = false;
    _cancelCrossfade(stopOutgoing: true);
    _cancelStallWatchdog();
    _isLoading = false;
    _isPlaying = false;
    _errorMessage = null;
    _position = Duration.zero;
    _duration = Duration.zero;
    _lyrics = null;
    _animatedCoverArt = null;
    final saved = _savedQueueBeforeAlarm ?? const <SongItem>[];
    _queue
      ..clear()
      ..addAll(saved);
    _currentIndex = saved.isEmpty
        ? -1
        : _savedIndexBeforeAlarm.clamp(0, saved.length - 1);
    _autoplayQueueIds
      ..clear()
      ..addAll(_savedAutoplayIdsBeforeAlarm);
    _shuffle = _savedShuffleBeforeAlarm;
    _repeatMode = _savedRepeatBeforeAlarm;
    _djSession = _savedDjSessionBeforeAlarm;
    _savedQueueBeforeAlarm = null;
    _savedIndexBeforeAlarm = -1;
    _savedAutoplayIdsBeforeAlarm = {};
    _savedDjSessionBeforeAlarm = null;
    if (_useJustAudio) {
      await _justPlayer?.stop();
    } else {
      await _fallbackPlayer?.stop();
    }
    _applyEffectiveVolume();
    final restored = currentSong;
    if (restored != null) {
      DwaniAudioHandler.instance?.updateNowPlaying(restored);
    }
    _syncQueueToHandler();
    _restoreSleepTimer(sleep);
    notifyListeners();
    _syncBackgroundNotification();
  }

  Future<void> _startLiveStream() async {
    final station = _liveStation;
    if (station == null) return;
    if (_liveStreamUrls.isEmpty) {
      _isLoading = false;
      _isPlaying = false;
      _errorMessage =
          '"${station.name}" has no playable stream URL in the directory.';
      notifyListeners();
      _syncBackgroundNotification();
      return;
    }
    _wantsPlayback = true;
    _cancelCrossfade(stopOutgoing: true);
    _normRampTimer?.cancel();
    _currentLoudnessDb = null;
    _appliedNormGainDb = 0.0;
    final gen = ++_loadGeneration;
    final metaGen = ++_trackMetadataGen;
    _inStreamSetup = true;
    _completedGen = -1;
    _pausedByAudioFocus = false;
    _isLoading = true;
    _errorMessage = null;
    _position = Duration.zero;
    _bufferedPosition = Duration.zero;
    _duration = Duration.zero;
    _lyrics = null;
    _isLoadingLyrics = false;
    _animatedCoverArt = null;
    _isLoadingAnimatedCover = false;
    _activeStreamInfo = null;
    notifyListeners();

    final song = station.toSongItem(nowPlaying: _liveNowPlaying);
    DwaniAudioHandler.instance?.updateNowPlaying(song);
    _syncBackgroundNotification();
    unawaited(_extractDominantColor(song, metaGen));
    if (settings.backgroundPlayEnabled) {
      unawaited(
        BackgroundPlaybackService.instance.requestNotificationPermission(),
      );
    }

    try {
      await _ensurePlayerInitialized();
      if (_disposed || gen != _loadGeneration || !isLiveRadio) return;
      if (_isOffline) {
        throw const RadioBrowserException(
          'Live radio needs an internet connection. '
          'Turn off Offline Mode to tune in.',
        );
      }
      final url = _liveStreamUrls[_liveStreamUrlIndex];
      if (_useJustAudio) {
        unawaited(_audioSession?.setActive(true));
        await _justPlayer?.stop();
        if (_disposed || gen != _loadGeneration) return;
        final uri = Uri.parse(url);
        final isHls = station.isHlsStream ||
            uri.path.toLowerCase().endsWith('.m3u8');
        const headers = {
          'User-Agent': RadioBrowserClient.userAgent,
          'Icy-MetaData': '1',
        };
        final source = isHls
            ? ja.HlsAudioSource(uri, headers: headers)
            : ja.AudioSource.uri(uri, headers: headers);
        _armStallWatchdog(gen);
        await _justPlayer!.setAudioSource(source);
        if (_disposed || gen != _loadGeneration) return;
        _inStreamSetup = false;
        _isLoading = false;
        notifyListeners();
        _syncBackgroundNotification();
        if (_honourPauseIntent()) return;
        unawaited(
          _justPlayer!.play().catchError((Object e) {
            unawaited(_handleLiveStreamFailure(gen, error: e));
          }),
        );
      } else {
        // Windows/Linux fallback engine (audioplayers): MP3/AAC
        // streams play directly; HLS depends on the platform codec.
        await _fallbackPlayer?.stop();
        if (_disposed || gen != _loadGeneration) return;
        _armStallWatchdog(gen);
        await _fallbackPlayer!.setSource(
          UrlSource(url, mimeType: _liveMimeType(station, url)),
        );
        if (_disposed || gen != _loadGeneration) return;
        _inStreamSetup = false;
        if (_honourPauseIntent()) return;
        await _fallbackPlayer!.resume();
        if (_disposed || gen != _loadGeneration) return;
        _isLoading = false;
        notifyListeners();
        _syncBackgroundNotification();
      }
    } catch (e) {
      if (_disposed || gen != _loadGeneration) return;
      _inStreamSetup = false;
      if (!_wantsPlayback) {
        _isLoading = false;
        _isPlaying = false;
        notifyListeners();
        _syncBackgroundNotification();
        return;
      }
      await _handleLiveStreamFailure(gen, error: e);
    } finally {
      if (gen == _loadGeneration) _inStreamSetup = false;
    }
  }

  static String? _liveMimeType(RadioStation station, String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    final codec = station.codec.toUpperCase();
    if (path.endsWith('.m3u8') || codec.contains('HLS')) {
      return 'application/x-mpegURL';
    }
    if (path.endsWith('.aac') || codec.contains('AAC')) return 'audio/aac';
    if (path.endsWith('.ogg') || codec.contains('OGG')) return 'audio/ogg';
    if (codec.contains('MP3')) return 'audio/mpeg';
    return null;
  }

  /// A live stream failed: try the next alternate URL (raw
  /// submitted URL, then the click-endpoint resolved URL) before
  /// giving up with a clear message. The station stays selected so
  /// Retry / play works, and the saved queue is untouched.
  Future<void> _handleLiveStreamFailure(int gen, {Object? error}) async {
    if (_disposed || gen != _loadGeneration || !isLiveRadio) return;
    if (!_wantsPlayback) return;
    _cancelStallWatchdog();
    if (_liveStreamUrlIndex + 1 < _liveStreamUrls.length) {
      _liveStreamUrlIndex++;
      if (kDebugMode) {
        debugPrint(
          '[live-radio] stream failed, trying alternate '
          '${_liveStreamUrlIndex + 1}/${_liveStreamUrls.length}',
        );
      }
      await _startLiveStream();
      return;
    }
    _inStreamSetup = false;
    _isLoading = false;
    _isPlaying = false;
    final station = _liveStation!;
    _errorMessage = error is RadioBrowserException
        ? error.message
        : 'Could not play "${station.name}". The station may be '
            'offline or blocking playback — try again or pick '
            'another station.';
    notifyListeners();
    _syncBackgroundNotification();
  }

  Future<void> _appendRadioTracks(String videoId) async {
    try {
      final fetcher = debugRadioFetcher;
      // Offline: autoplay/radio draws from downloaded songs instead of
      // hitting the network and failing silently.
      final tracks = fetcher != null
          ? await fetcher(videoId)
          : _isOffline
              ? _offlineRadioTracks()
              : await YtMusicService.instance.getRadioQueue(
                  videoId,
                  countryCode: settings.countryCode,
                );
      if (_disposed) return;
      final existingIds = _queue.map((s) => s.videoId).toSet();
      final fresh = tracks.where((t) => !existingIds.contains(t.videoId)).toList();
      if (fresh.isNotEmpty) {
        _queue.addAll(fresh);
        _autoplayQueueIds.addAll(fresh.map((t) => t.videoId));
        notifyListeners();
        _syncQueueToHandler();
        _syncBackgroundNotification();
        unawaited(_prewarmNextTrack(_trackMetadataGen));
      }
    } catch (_) {}
  }

  /// Downloaded songs ordered by play count, for offline autoplay.
  List<SongItem> _offlineRadioTracks() {
    final songs = [...library.downloadedSongs];
    songs.sort(
      (a, b) => (library.playCounts[b.videoId] ?? 0)
          .compareTo(library.playCounts[a.videoId] ?? 0),
    );
    return songs.take(25).toList();
  }

  void _logStreamFailure(String stage, Object? error) {
    if (kDebugMode) {
      debugPrint(
        '[dwani-stream] $stage kind='
        '${StreamRecoveryPolicy.classify(error, offline: _isOffline).name} '
        'client=${_activeStreamInfo?.clientTag} '
        'attempt=$_recoveryAttempts '
        'error=${StreamRecoveryPolicy.redactForLog(error)}',
      );
    }
  }

  bool _canRecoverTrack(SongItem? song) {
    if (song == null || _isOffline) return false;
    if (_recoveryAttempts >= _maxRecoveryAttempts) return false;
    // A resolver failure leaves _activeStreamInfo null; that used to
    // block recovery entirely, so one failed resolve (e.g. every
    // InnerTube client refusing a track) went straight to the
    // "Unable to stream" banner with no retry or alternate upload.
    final failedInfo = _activeStreamInfo;
    if (failedInfo == null &&
        _alternateSearchDone &&
        _streamVideoIdOverride == null &&
        _recoveryAttempts >= 2) {
      // Resolver keeps failing and no alternate upload exists.
      return false;
    }
    if (failedInfo != null &&
        !failedInfo.fromCache &&
        failedInfo.clientTag != null &&
        _failedClientsForTrack.contains(failedInfo.clientTag) &&
        _alternateSearchDone) {
      // This client already failed and there is no alternate upload
      // left to try: further hops would repeat the same failure.
      return false;
    }
    return true;
  }

  /// Search for another upload of the same song (YTM title+artist and
  /// title-only, plus a JioSaavn metadata pass whose canonical
  /// title/artist feeds a second YTM search). JioSaavn has no direct
  /// stream URL in this app, so its role is better metadata, not a
  /// separate playable source.
  Future<SongItem?> _findAlternateUpload(SongItem song) async {
    final finder = debugAlternateFinder;
    if (finder != null) {
      return finder(song, Set<String>.unmodifiable(_triedAlternateVideoIds));
    }
    // In tests with a fake resolver there is no network search.
    if (debugStreamResolver != null) return null;
    final candidates = <SongItem>[];
    Future<void> searchYtm(String query) async {
      if (query.trim().isEmpty) return;
      try {
        final res = await YtMusicService.instance
            .search(query, countryCode: settings.countryCode)
            .timeout(const Duration(seconds: 8));
        candidates.addAll(res.songs);
      } catch (_) {}
    }

    await searchYtm('${song.title} ${song.artistText}');
    var pick = StreamRecoveryPolicy.pickAlternateCandidate(
      song,
      candidates,
      triedVideoIds: _triedAlternateVideoIds,
    );
    if (pick != null) return pick;
    await searchYtm(song.title);
    pick = StreamRecoveryPolicy.pickAlternateCandidate(
      song,
      candidates,
      triedVideoIds: _triedAlternateVideoIds,
    );
    if (pick != null) return pick;
    try {
      final jio = await JioSaavnService.instance
          .searchSongs('${song.title} ${song.artistText}', limit: 5)
          .timeout(const Duration(seconds: 8));
      if (jio.isNotEmpty) {
        await searchYtm('${jio.first.title} ${jio.first.artists}');
        pick = StreamRecoveryPolicy.pickAlternateCandidate(
          song,
          candidates,
          triedVideoIds: _triedAlternateVideoIds,
        );
      }
    } catch (_) {}
    return pick;
  }

  Future<void> _triggerStreamRecovery(
    SongItem song,
    int gen, {
    Object? error,
  }) async {
    if (_disposed || gen != _loadGeneration || !_canRecoverTrack(song)) return;
    if (_recoveryInFlightGen == gen) return;
    _recoveryInFlightGen = gen;
    _logStreamFailure('recovery', error);
    _recoveryAttempts++;
    final resume = StreamRecoveryPolicy.resumePosition(_position, _duration);
    final failedInfo = _activeStreamInfo;
    LosslessModuleService.instance.invalidateStreamCache(song.videoId);
    YtMusicService.instance.invalidateStreamCache(song.videoId);
    if (_streamVideoIdOverride != null) {
      YtMusicService.instance
          .invalidateStreamCache(_streamVideoIdOverride!);
    }
    if (failedInfo != null &&
        !failedInfo.fromCache &&
        failedInfo.clientTag != null) {
      _failedClientsForTrack.add(failedInfo.clientTag!);
    }
    // Stage 2+: if re-resolving the same videoId keeps failing (or
    // the resolver itself failed), try an alternate upload.
    final resolverFailed = failedInfo == null;
    if (!_alternateSearchDone &&
        (resolverFailed || _recoveryAttempts >= 2)) {
      _alternateSearchDone = true;
      try {
        final alternate = await _findAlternateUpload(song)
            .timeout(StreamRecoveryPolicy.alternateSearchTimeout);
        if (_disposed || gen != _loadGeneration) return;
        if (alternate != null) {
          _triedAlternateVideoIds.add(alternate.videoId);
          _streamVideoIdOverride = alternate.videoId;
          _failedClientsForTrack.clear();
          if (kDebugMode) {
            debugPrint(
              '[dwani-stream] alternate upload for "${song.title}"',
            );
          }
        }
      } catch (_) {}
    }
    if (_disposed || gen != _loadGeneration || !_wantsPlayback) return;
    await _startCurrentTrack(
      isRecovery: true,
      // Keep the outgoing crossfade track alive while recovering the
      // incoming one; if recovery ultimately fails, final-failure
      // handling restores it instead of leaving silence.
      isCrossfade: _isCrossfading,
      excludeClients: Set<String>.unmodifiable(_failedClientsForTrack),
      resumePosition: resume,
    );
  }

  /// Final failure after every fallback: honest message, then
  /// auto-skip if there is a next track (capped, so a broken queue
  /// cannot burn through itself).
  void _handleFinalStreamFailure(
    SongItem? song,
    int gen, {
    Object? error,
  }) {
    if (_disposed || gen != _loadGeneration) return;
    _logStreamFailure('final', error);
    if (_isCrossfading && _restoreOutgoingAfterCrossfadeFailure()) {
      // The song that was playing keeps playing; the failed track
      // is retried when this one completes.
      return;
    }
    _recordPauseReason(PlaybackPauseReason.streamError);
    _unexpectedPauseTimer?.cancel();
    if (_isCrossfading) {
      _cancelCrossfade(stopOutgoing: true);
    }
    _cancelStallWatchdog();
    _isLoading = false;
    _isPlaying = false;
    _consecutiveStreamFailures++;
    final kind =
        StreamRecoveryPolicy.classify(error, offline: _isOffline);
    final autoSkip = song != null &&
        StreamRecoveryPolicy.shouldAutoSkip(
          hasNext: hasNext,
          consecutiveFailures: _consecutiveStreamFailures - 1,
          wantsPlayback: _wantsPlayback,
          sleepEndOfSong:
              SleepTimerLogic.shouldStopAtTrackEnd(_sleepTimerMode),
          kind: kind,
        );
    _errorMessage = StreamRecoveryPolicy.failureMessage(
      song?.title ?? 'track',
      kind,
      autoSkipping: autoSkip,
    );
    notifyListeners();
    _syncBackgroundNotification();
    if (!autoSkip) return;
    _autoSkipTimer?.cancel();
    final failedId = song.videoId;
    _autoSkipTimer = Timer(debugAutoSkipDelay, () {
      if (_disposed || gen != _loadGeneration) return;
      if (currentSong?.videoId != failedId) return;
      if (!_wantsPlayback ||
          SleepTimerLogic.shouldStopAtTrackEnd(_sleepTimerMode)) {
        return;
      }
      unawaited(skipNext(manual: false));
    });
  }

  void _onStreamPlaybackFailure(
    SongItem? song,
    int gen, {
    Object? error,
  }) {
    if (_disposed || gen != _loadGeneration) return;
    if (!_wantsPlayback) return;
    if (isLiveRadio) {
      unawaited(_handleLiveStreamFailure(gen, error: error));
      return;
    }
    if (song != null && _canRecoverTrack(song)) {
      unawaited(_triggerStreamRecovery(song, gen, error: error));
      return;
    }
    _handleFinalStreamFailure(song, gen, error: error);
  }

  /// Stall watchdog: loading/buffering with no position or buffer
  /// progress for the threshold means the stream is wedged (expired
  /// URL mid-buffer, dead proxy, silent network drop). Re-resolve
  /// once per attempt budget instead of spinning forever.
  void _cancelStallWatchdog() {
    _stallWatchdogTimer?.cancel();
    _stallWatchdogTimer = null;
    _watchdogGen = -1;
  }

  void _armStallWatchdog(int gen) {
    if (_watchdogGen == gen && _stallWatchdogTimer?.isActive == true) {
      return;
    }
    _stallWatchdogTimer?.cancel();
    _watchdogGen = gen;
    _lastPlaybackProgressAt = DateTime.now();
    _lastProgressPosition = _position;
    _lastProgressBuffered = _bufferedPosition;
    _stallWatchdogTimer =
        Timer.periodic(const Duration(seconds: 5), (timer) {
      if (_disposed || gen != _loadGeneration) {
        timer.cancel();
        return;
      }
      final healthy = _isPlaying &&
          !_isLoading &&
          (!_useJustAudio ||
              _justPlayer?.processingState == ja.ProcessingState.ready);
      if (healthy) {
        // Playback is fine; a later buffering state re-arms the
        // watchdog from the player-state listener.
        _cancelStallWatchdog();
        return;
      }
      final progressed = _position > _lastProgressPosition ||
          _bufferedPosition > _lastProgressBuffered;
      if (progressed) {
        _lastProgressPosition = _position;
        _lastProgressBuffered = _bufferedPosition;
        _lastPlaybackProgressAt = DateTime.now();
        // Real playback progress: the failure streak is over.
        if (_isPlaying && _position > const Duration(seconds: 2)) {
          _consecutiveStreamFailures = 0;
        }
        return;
      }
      final stalledFor =
          DateTime.now().difference(_lastPlaybackProgressAt ?? DateTime.now());
      final buffering = _inStreamSetup ||
          _isLoading ||
          (_useJustAudio &&
              _justPlayer?.processingState ==
                  ja.ProcessingState.buffering) ||
          (_wantsPlayback && !_isPlaying && _errorMessage == null);
      if (stalledFor >= StreamRecoveryPolicy.stallThreshold &&
          buffering &&
          _wantsPlayback &&
          !_pausedByAudioFocus &&
          !SleepTimerLogic.shouldStopAtTrackEnd(_sleepTimerMode)) {
        timer.cancel();
        if (isLiveRadio) {
          unawaited(
            _handleLiveStreamFailure(gen, error: 'stall watchdog: no progress'),
          );
          return;
        }
        final song = currentSong;
        if (song != null && _canRecoverTrack(song)) {
          unawaited(
            _triggerStreamRecovery(
              song,
              gen,
              error: 'stall watchdog: no progress',
            ),
          );
        } else if (song != null) {
          _handleFinalStreamFailure(
            song,
            gen,
            error: 'stall watchdog: no progress',
          );
        }
      }
    });
  }

  /// If the user paused/stopped while this track was loading, finish the
  /// load quietly (source stays ready for a later resume) instead of
  /// auto-playing. Returns true when the caller should stop here.
  bool _honourPauseIntent() {
    if (_wantsPlayback) return false;
    _inStreamSetup = false;
    _isLoading = false;
    _isPlaying = false;
    if (_isCrossfading) {
      _cancelCrossfade(stopOutgoing: true);
    }
    notifyListeners();
    _syncBackgroundNotification();
    return true;
  }

  Future<void> _startCurrentTrack({
    bool isRecovery = false,
    bool isCrossfade = false,
    Set<String> excludeClients = const {},
    Duration resumePosition = Duration.zero,
    bool autoPlay = true,
  }) async {
    final song = currentSong;
    if (song == null) return;

    // Per-artist EQ memory follows the track (also into a crossfade
    // blend, where the incoming track's setup takes over). Recovery
    // restarts of the same track keep the current EQ.
    if (!isRecovery && !isLiveRadio) {
      unawaited(settings.applyEqMemoryForSong(song));
    }

    // Starting a track is an explicit play intent; pause/stop during the
    // load clear this again and are honoured before play() below.
    // Listen Together guests joining a paused host pass autoPlay: false.
    _wantsPlayback = autoPlay;
    if (!isCrossfade) {
      _cancelCrossfade(stopOutgoing: true);
      _outgoingLoudnessDb = null;
      _outgoingNormGainDb = 0.0;
    }
    // Snap to this track's normalization gain from the learned cache
    // (covers downloads/offline and repeat plays). Fresh metadata from
    // stream resolution below ramps from here if it differs. During a
    // crossfade the ramp automation smooths the incoming side anyway.
    _normRampTimer?.cancel();
    _normRampTimer = null;
    _currentLoudnessDb = _loudnessCache[song.videoId];
    _appliedNormGainDb = _desiredNormGainDb(_currentLoudnessDb);
    if (!_loudnessCache.isLoaded) {
      final songId = song.videoId;
      unawaited(
        _loudnessCache.load().then((_) {
          if (_disposed || currentSong?.videoId != songId) return;
          if (_currentLoudnessDb == null) {
            final cached = _loudnessCache[songId];
            if (cached != null) {
              _currentLoudnessDb = cached;
              _rampNormalizationGain(_desiredNormGainDb(cached));
              notifyListeners();
            }
          }
        }),
      );
    }

    final gen = ++_loadGeneration;
    final metaGen = isRecovery ? null : ++_trackMetadataGen;
    if (!isRecovery) {
      _recoveryAttempts = 0;
      _failedClientsForTrack.clear();
      _streamVideoIdOverride = null;
      _triedAlternateVideoIds.clear();
      _alternateSearchDone = false;
      _autoSkipTimer?.cancel();
      _crossfadeTriggeredGen = -1;
      _autoplayFetchGen = -1;
    }
    _activeStreamInfo = null;
    _inStreamSetup = true;
    _completedGen = -1;
    // Keep _pausedByAudioFocus: if an interruption is active and the
    // system pauses this new track too, its end must still resume.
    if (autoPlay) _userPausedDuringInterruption = false;
    _isLoading = true;
    _errorMessage = null;
    _position = resumePosition;
    // Watchdog arms once a source is set (below) or the engine
    // reports buffering; the resolver phase is bounded by
    // StreamRecoveryPolicy.resolverTimeout instead.
    _bufferedPosition = Duration.zero;
    _duration = Duration(seconds: song.durationSeconds ?? 0);
    if (!isRecovery) {
      _trackLyricsProviderOverride = null;
      _lyrics = null;
      _isLoadingLyrics = true;
      _animatedCoverArt = null;
      _isLoadingAnimatedCover = settings.animatedCoverArtEnabled;
    }
    notifyListeners();

    if (!isRecovery) {
      if (settings.backgroundPlayEnabled) {
        unawaited(
          BackgroundPlaybackService.instance.requestNotificationPermission(),
        );
      }

      DwaniAudioHandler.instance?.updateNowPlaying(
        song,
        duration: _duration > Duration.zero ? _duration : null,
      );
      _syncBackgroundNotification();

      unawaited(_loadLyrics(song, metaGen!));
      if (settings.animatedCoverArtEnabled) {
        unawaited(_loadAnimatedCoverArt(song, metaGen));
      }
      unawaited(_extractDominantColor(song, metaGen));
      unawaited(_precacheTrackArtwork(song, metaGen));
      unawaited(library.recordPlay(song));
    }

    try {
      await _ensurePlayerInitialized();
      if (_disposed || gen != _loadGeneration) return;
      final offlinePath = DownloadService.instance.getLocalFilePath(song.videoId);
      final offlineEntry = DownloadService.instance.getEntry(song.videoId);
      if (offlinePath != null && offlineEntry != null) {
        if (!isCrossfade) {
          if (_useJustAudio) {
            if (!kIsWeb &&
                (defaultTargetPlatform == TargetPlatform.android ||
                    defaultTargetPlatform == TargetPlatform.iOS ||
                    defaultTargetPlatform == TargetPlatform.macOS)) {
              WindowsAudioProxy.instance.invalidateAll();
            }
            await _justPlayer?.stop();
          } else {
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
              WindowsAudioProxy.instance.invalidateAll();
            }
            await _fallbackPlayer?.stop();
          }
        }
        if (_disposed || gen != _loadGeneration) return;
        if (_useJustAudio) {
          unawaited(_audioSession?.setActive(true));
          await _justPlayer!.setAudioSource(ja.AudioSource.file(offlinePath));
          if (_disposed || gen != _loadGeneration) return;
          if (resumePosition > Duration.zero) {
            try {
              await _justPlayer!.seek(resumePosition);
            } catch (_) {}
            if (_disposed || gen != _loadGeneration) return;
          }
          _inStreamSetup = false;
          _isLoading = false;
          notifyListeners();
          _syncBackgroundNotification();
          if (_honourPauseIntent()) return;
          if (isCrossfade) {
            _beginCrossfadeRamp(gen, _crossfadeFadeDuration);
          }
          unawaited(
            _justPlayer!.play().catchError((Object _) {
              if (_disposed || gen != _loadGeneration) return;
              if (_isCrossfading &&
                  _restoreOutgoingAfterCrossfadeFailure()) {
                return;
              }
              if (_isCrossfading) {
                _cancelCrossfade(stopOutgoing: true);
              }
              _recordPauseReason(PlaybackPauseReason.streamError);
              _isLoading = false;
              _isPlaying = false;
              _errorMessage = 'Unable to play downloaded "${song.title}".';
              notifyListeners();
              _syncBackgroundNotification();
            }),
          );
        } else {
          await _fallbackPlayer!.setSource(DeviceFileSource(offlinePath));
          if (_disposed || gen != _loadGeneration) return;
          if (resumePosition > Duration.zero) {
            try {
              await _fallbackPlayer!.seek(resumePosition);
            } catch (_) {}
            if (_disposed || gen != _loadGeneration) return;
          }
          if (_honourPauseIntent()) return;
          await _fallbackPlayer!.resume();
          if (_disposed || gen != _loadGeneration) return;
          _inStreamSetup = false;
          _isLoading = false;
          notifyListeners();
          if (isCrossfade) {
            _beginCrossfadeRamp(gen, _crossfadeFadeDuration);
          }
        }
        return;
      }

      // Offline Mode: a non-downloaded song cannot stream. Say so plainly
      // instead of failing obscurely in the resolver.
      if (_isOffline) {
        if (_isCrossfading && _restoreOutgoingAfterCrossfadeFailure()) {
          return;
        }
        if (_isCrossfading) {
          _cancelCrossfade(stopOutgoing: true);
        }
        _inStreamSetup = false;
        _isLoading = false;
        _isPlaying = false;
        _errorMessage =
            '"${song.title}" is not downloaded. Connect to the internet or '
            'turn off Offline Mode to stream it.';
        notifyListeners();
        _syncBackgroundNotification();
        return;
      }

      // Start resolving the stream URL in parallel with stopping the previous track.
      final resolver = debugStreamResolver ??
          (
            String vid, {
            required AudioQualityTier quality,
            required bool forceRefresh,
            required Set<String> excludeClients,
          }) async {
            if (LosslessModuleService.instance.isConfigured &&
                !excludeClients.contains(LosslessModuleService.clientTag)) {
              final moduleInfo =
                  await LosslessModuleService.instance.resolveStream(
                song,
                quality: quality,
                format: settings.audioFormat,
                forceRefresh: forceRefresh,
              );
              if (moduleInfo != null) {
                return moduleInfo;
              }
            }
            return YtMusicService.instance.getAudioStreamInfo(
              vid,
              quality: quality,
              format: settings.audioFormat,
              forceRefresh: forceRefresh,
              excludeClients: excludeClients,
            );
          };

      final infoFuture = resolver(
        _streamVideoIdOverride ?? song.videoId,
        quality: settings.audioQuality,
        forceRefresh: isRecovery,
        excludeClients: excludeClients,
      ).timeout(StreamRecoveryPolicy.resolverTimeout);
      infoFuture.ignore();

      if (!isCrossfade) {
        if (_useJustAudio) {
          if (!kIsWeb &&
              (defaultTargetPlatform == TargetPlatform.android ||
                  defaultTargetPlatform == TargetPlatform.iOS ||
                  defaultTargetPlatform == TargetPlatform.macOS)) {
            WindowsAudioProxy.instance.invalidateAll();
          }
          await _justPlayer?.stop();
        } else {
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
            WindowsAudioProxy.instance.invalidateAll();
          }
          await _fallbackPlayer?.stop();
        }
      }
      if (_disposed || gen != _loadGeneration) return;

      final info = await infoFuture;
      if (_disposed || gen != _loadGeneration) return;
      _activeStreamInfo = info;
      if (info.loudnessDb != null) {
        // Learn it for downloads/offline/repeat plays, and ramp the
        // live gain if this is the first time we've seen this track's
        // loudness (avoids a sudden volume jump at track start).
        unawaited(_loudnessCache.remember(song.videoId, info.loudnessDb));
        if (_currentLoudnessDb != info.loudnessDb) {
          _currentLoudnessDb = info.loudnessDb;
          _rampNormalizationGain(_desiredNormGainDb(info.loudnessDb));
          notifyListeners();
        }
      }

      if (_useJustAudio) {
        unawaited(_audioSession?.setActive(true));
        var sourceUrl = info.url;
        var sourceHeaders = info.headers;
        final isAndroid =
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
        final isApple = !kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.iOS ||
                defaultTargetPlatform == TargetPlatform.macOS);
        final isHls = WindowsAudioProxy.instance.isHlsStream(info);
        final shouldProxyAndroid = isAndroid &&
            (info.headers.isNotEmpty || (isHls && isRecovery)) &&
            info.clientTag != LosslessModuleService.clientTag &&
            WindowsAudioProxy.instance.shouldProxy(
              info,
              allowHls: isRecovery,
            );
        final shouldProxyApple = isApple &&
            info.clientTag != LosslessModuleService.clientTag &&
            WindowsAudioProxy.instance.shouldProxy(
              info,
              allowHls: true,
            );
        var proxied = false;
        if (shouldProxyAndroid || shouldProxyApple) {
          try {
            sourceUrl = await WindowsAudioProxy.instance.registerStream(
              info,
              patchEdts: false,
              allowHls: isApple || (isAndroid && isRecovery),
              hlsAsPlaylist: isApple,
              dashAsHlsPlaylist: isApple,
              preservePrevious: isCrossfade,
            );
            sourceHeaders = const {};
            proxied = true;
          } catch (_) {}
        }
        if (_disposed || gen != _loadGeneration) return;
        final effectiveHeaders = (isAndroid && isHls && !proxied)
            ? <String, String>{
                ...sourceHeaders,
                'Accept-Encoding': 'identity',
              }
            : sourceHeaders;
        final isPlaylistUrl =
            Uri.tryParse(sourceUrl)?.path.toLowerCase().endsWith('.m3u8') ==
                true;
        final audioSource = ((isHls && !proxied) || isPlaylistUrl)
            ? ja.HlsAudioSource(
                Uri.parse(sourceUrl),
                headers: effectiveHeaders.isEmpty ? null : effectiveHeaders,
              )
            : ja.AudioSource.uri(
                Uri.parse(sourceUrl),
                headers: effectiveHeaders.isEmpty ? null : effectiveHeaders,
              );
        _armStallWatchdog(gen);
        await _justPlayer!.setAudioSource(audioSource);
        if (_disposed || gen != _loadGeneration) return;
        if (resumePosition > Duration.zero) {
          try {
            await _justPlayer!.seek(resumePosition);
          } catch (_) {}
          if (_disposed || gen != _loadGeneration) return;
        }
        _inStreamSetup = false;
        _isLoading = false;
        notifyListeners();
        _syncBackgroundNotification();
        if (_honourPauseIntent()) return;
        if (isCrossfade) {
          _beginCrossfadeRamp(gen, _crossfadeFadeDuration);
        }
        unawaited(
          _justPlayer!.play().catchError((Object e) {
            _onStreamPlaybackFailure(song, gen, error: e);
          }),
        );
        unawaited(_prewarmNextTrack(_trackMetadataGen));
      } else {
        final isWindows =
            !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
        final useProxy = isWindows &&
            WindowsAudioProxy.instance.shouldProxy(info, allowHls: true);
        final sourceUrl = useProxy
            ? await WindowsAudioProxy.instance.registerStream(
                info,
                patchEdts: info.clientTag != LosslessModuleService.clientTag,
                allowHls: true,
                preservePrevious: isCrossfade,
              )
            : info.url;
        if (_disposed || gen != _loadGeneration) return;
        _inStreamSetup = false;
        _armStallWatchdog(gen);
        await _fallbackPlayer!.setSource(
          UrlSource(
            sourceUrl,
            mimeType: useProxy ? null : info.mimeType,
          ),
        );
        if (_disposed || gen != _loadGeneration) return;
        if (resumePosition > Duration.zero) {
          try {
            await _fallbackPlayer!.seek(resumePosition);
          } catch (_) {}
          if (_disposed || gen != _loadGeneration) return;
        }
        if (_honourPauseIntent()) return;
        await _fallbackPlayer!.resume();
        if (_disposed || gen != _loadGeneration) return;
        _isLoading = false;
        notifyListeners();
        if (isCrossfade) {
          _beginCrossfadeRamp(gen, _crossfadeFadeDuration);
        }
        unawaited(_prewarmNextTrack(_trackMetadataGen));
      }
    } catch (e) {
      if (_disposed || gen != _loadGeneration) return;
      _inStreamSetup = false;
      if (!_wantsPlayback) {
        // User paused/stopped during the load; don't recover into playback.
        _isLoading = false;
        _isPlaying = false;
        notifyListeners();
        _syncBackgroundNotification();
        return;
      }
      // During a crossfade the outgoing track keeps playing while
      // recovery retries the incoming one; final-failure handling
      // restores it if recovery gives up. Cancelling here used to
      // stop the still-playing song mid-transition.
      if (_canRecoverTrack(song)) {
        await _triggerStreamRecovery(song, gen, error: e);
        return;
      }
      _handleFinalStreamFailure(song, gen, error: e);
    } finally {
      if (gen == _loadGeneration) {
        _inStreamSetup = false;
      }
    }
  }

  /// Applies EQ memory to the currently playing song, e.g. right
  /// after the user turns the feature on in Audio Pipeline settings.
  Future<void> applyEqMemoryForCurrentSong() async {
    final song = currentSong;
    if (song == null || isLiveRadio) return;
    await settings.applyEqMemoryForSong(song);
  }

  Future<void> retryCurrent() async {
    _cancelSleepTimerForManualAction();
    _autoSkipTimer?.cancel();
    _consecutiveStreamFailures = 0;
    if (isLiveRadio) {
      _liveStreamUrlIndex = 0;
      await _startLiveStream();
      return;
    }
    final song = currentSong;
    if (song != null) {
      LosslessModuleService.instance.invalidateStreamCache(song.videoId);
      YtMusicService.instance.invalidateStreamCache(song.videoId);
    }
    await _startCurrentTrack();
  }

  static const MethodChannel _systemEqChannel =
      MethodChannel('com.music.dwani.dwani_music/system_eq');

  Future<SystemEqResult> openSystemEqualizer() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SystemEqResult(opened: false, isSystemEq: false);
    }
    try {
      final map = await _systemEqChannel.invokeMapMethod<Object?, Object?>(
        'openSystemEq',
        {'audioSessionId': androidAudioSessionId},
      );
      if (map != null) {
        return SystemEqResult(
          opened: (map['opened'] as bool?) ?? false,
          isSystemEq: (map['isSystemEq'] as bool?) ?? false,
        );
      }
    } catch (_) {}
    return const SystemEqResult(opened: false, isSystemEq: false);
  }

  Future<void> _loadLyrics(SongItem song, int metaGen) async {
    // One fetch: Auto and synced-capable providers prefer synced
    // lyrics and fall back to plain within the same request round, so
    // the lyrics view (and Manglish romanization) still has something
    // to show when no synced lyrics exist anywhere.
    final res = await LyricsService.instance.getLyrics(
      song,
      provider: activeLyricsProvider,
    );
    if (_disposed || metaGen != _trackMetadataGen) return;
    _lyrics = (res != null && res.hasAny) ? res : null;
    _isLoadingLyrics = false;
    notifyListeners();
  }

  Future<void> _loadAnimatedCoverArt(
    SongItem song,
    int metaGen, {
    bool preserveIfNull = false,
  }) async {
    if (!settings.animatedCoverArtEnabled) return;
    _isLoadingAnimatedCover = true;
    try {
      final art = await AnimatedCoverService.instance.resolveAnimatedCover(
        song,
        countryCode: settings.countryCode,
        provider: settings.animatedCoverProvider,
        preferVertical:
            settings.fullCoverArtEnabled || settings.canvasFullCoverEnabled,
      );
      if (_disposed ||
          metaGen != _trackMetadataGen ||
          !settings.animatedCoverArtEnabled) {
        return;
      }
      if (art != null || !preserveIfNull) {
        _animatedCoverArt = art;
      }
    } catch (_) {
    } finally {
      if (!_disposed && metaGen == _trackMetadataGen) {
        _isLoadingAnimatedCover = false;
        notifyListeners();
      }
    }
  }

  Future<void> reloadAnimatedCoverArt({
    bool forceRefresh = false,
    bool clearExisting = true,
    bool preserveIfNull = false,
  }) async {
    final song = currentSong;
    if (song == null || !settings.animatedCoverArtEnabled) return;
    if (forceRefresh) {
      AnimatedCoverService.instance.invalidate(song.videoId);
    }
    if (clearExisting) {
      _animatedCoverArt = null;
      notifyListeners();
    }
    await _loadAnimatedCoverArt(
      song,
      _trackMetadataGen,
      preserveIfNull: preserveIfNull,
    );
  }

  Future<void> reloadLyrics({
    LyricsProviderType? provider,
    bool forceRefresh = true,
  }) async {
    final song = currentSong;
    if (provider != null) {
      _trackLyricsProviderOverride = provider;
    }
    if (song == null) {
      notifyListeners();
      return;
    }
    final metaGen = _trackMetadataGen;
    _isLoadingLyrics = true;
    notifyListeners();
    final requested = provider ?? activeLyricsProvider;
    final res = await LyricsService.instance.getLyrics(
      song,
      provider: requested,
      forceRefresh: forceRefresh,
    );
    if (_disposed || metaGen != _trackMetadataGen) return;
    _lyrics = (res != null && res.hasAny) ? res : null;
    _isLoadingLyrics = false;
    notifyListeners();
  }

  Future<void> _prewarmNextTrack(int metaGen) async {
    if (_disposed || metaGen != _trackMetadataGen) return;
    if (debugStreamResolver != null) return;
    final nextIdx = _currentIndex + 1;
    if (nextIdx < 0 || nextIdx >= _queue.length) return;
    final nextSong = _queue[nextIdx];
    if (DownloadService.instance.getLocalFilePath(nextSong.videoId) != null) {
      return;
    }
    if (!_prewarmingVideoIds.add(nextSong.videoId)) return;
    try {
      if (LosslessModuleService.instance.isConfigured) {
        final prewarmed = await LosslessModuleService.instance.resolveStream(
          nextSong,
          quality: settings.audioQuality,
          format: settings.audioFormat,
        );
        if (prewarmed != null) return;
      }
      await YtMusicService.instance.getAudioStreamInfo(
        nextSong.videoId,
        quality: settings.audioQuality,
        format: settings.audioFormat,
      );
    } catch (_) {
    } finally {
      _prewarmingVideoIds.remove(nextSong.videoId);
    }
  }

  Future<void> _precacheTrackArtwork(SongItem song, int metaGen) async {
    try {
      final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
      final dpr = view?.devicePixelRatio ?? 2.0;
      final screenW = view != null ? (view.physicalSize.width / dpr) : 360.0;
      final artSize = (screenW - 52).clamp(230.0, 352.0);
      final targetPx = ArtworkImage.targetCacheWidth(artSize, dpr);

      if (song.highResThumbnail.isNotEmpty) {
        await ArtworkImage.precacheBestCandidate(
          primaryUrl: song.highResThumbnail,
          candidates: [song.highResThumbnail, ...song.thumbnailFallbacks],
          cacheWidth: targetPx,
        );
      }

      if (_disposed || metaGen != _trackMetadataGen) return;
      if (_currentIndex >= 0 && _currentIndex + 1 < _queue.length) {
        final nextSong = _queue[_currentIndex + 1];
        if (nextSong.highResThumbnail.isNotEmpty) {
          unawaited(
            ArtworkImage.precacheBestCandidate(
              primaryUrl: nextSong.highResThumbnail,
              candidates: [
                nextSong.highResThumbnail,
                ...nextSong.thumbnailFallbacks,
              ],
              cacheWidth: targetPx,
            ),
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _extractDominantColor(SongItem song, int metaGen) async {
    try {
      final sourceUrl = song.thumbnailUrl.isNotEmpty
          ? song.thumbnailUrl
          : song.highResThumbnail;
      if (sourceUrl.isEmpty) return;
      final scheme = await ColorScheme.fromImageProvider(
        provider: ResizeImage(NetworkImage(sourceUrl), width: 120),
        brightness: Brightness.dark,
      );
      if (_disposed || metaGen != _trackMetadataGen) return;
      _dominantColor = scheme.primary;
      notifyListeners();
    } catch (_) {
      if (!_disposed && metaGen == _trackMetadataGen) {
        _dominantColor = DwaniColors.seed;
        notifyListeners();
      }
    }
  }

  Future<void> togglePlayPause() async {
    if (currentSong == null) return;
    _pausedByAudioFocus = false;
    if (_isLoading) {
      // Track is still loading: flip the intent the load will honour
      // instead of starting a second load or being ignored.
      _wantsPlayback = !_wantsPlayback;
      if (!_wantsPlayback) {
        _recordPauseReason(PlaybackPauseReason.user);
        if (_pausedByAudioFocus) _userPausedDuringInterruption = true;
        _unexpectedPauseTimer?.cancel();
        _cancelSleepTimerForManualAction();
        _cancelCrossfade(stopOutgoing: true);
      }
      notifyListeners();
      _syncBackgroundNotification();
      return;
    }
    if (_isPlaying) {
      _recordPauseReason(PlaybackPauseReason.user);
      if (_pausedByAudioFocus) _userPausedDuringInterruption = true;
      _unexpectedPauseTimer?.cancel();
      _cancelSleepTimerForManualAction();
      _wantsPlayback = false;
      _cancelCrossfade(stopOutgoing: true);
      if (_useJustAudio) {
        await _justPlayer?.pause();
      } else {
        await _fallbackPlayer?.pause();
      }
    } else {
      _wantsPlayback = true;
      if (_errorMessage != null && isLiveRadio) {
        _liveStreamUrlIndex = 0;
        await _startLiveStream();
      } else if (_errorMessage != null) {
        await _startCurrentTrack();
      } else if (_useJustAudio) {
        unawaited(_audioSession?.setActive(true));
        final player = _justPlayer;
        if (player == null) {
          await _startCurrentTrack();
          return;
        }
        if (player.processingState == ja.ProcessingState.completed) {
          if (isLiveRadio) {
            // Rejoin at the live edge instead of seeking a stream.
            await _startLiveStream();
            return;
          }
          await player.seek(Duration.zero);
        }
        unawaited(player.play());
      } else if (isLiveRadio && _fallbackPlayer == null) {
        await _startLiveStream();
        return;
      } else {
        await _fallbackPlayer?.resume();
      }
    }
    _syncBackgroundNotification();
  }

  Future<void> seekTo(Duration target) async {
    // Live radio has no seekable timeline.
    if (isLiveRadio) return;
    if (_sleepTimerMode == SleepTimerMode.endOfTrack && _isSleepFading) {
      final fadeDur = SleepTimerLogic.endOfTrackFadeDuration(
        settings.sleepFadeDuration,
      );
      if (_duration - target > fadeDur) {
        _cancelSleepFade();
      }
    }
    if (_isCrossfading) {
      _cancelCrossfade(stopOutgoing: true);
    }
    if (_duration > Duration.zero &&
        (_duration - target) > effectiveCrossfadeDuration) {
      _crossfadeTriggeredGen = -1;
    }
    if (_useJustAudio) {
      await _justPlayer?.seek(target);
    } else {
      await _fallbackPlayer?.seek(target);
    }
    _position = target;
    notifyListeners();
    unawaited(_syncHomeWidget(force: true));
    _syncBackgroundNotification();
  }

  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    if ((clamped - _volume).abs() < 0.005) return;
    _volume = clamped;
    notifyListeners();
    // The slider sets the user's base volume; an active sleep fade
    // keeps scaling it until the fade ends or is cancelled.
    _applyEffectiveVolume();
  }

  Future<void> skipNext({bool manual = true}) async {
    if (isLiveRadio) return;
    final nextIdx = _resolveNextIndex();
    if (nextIdx == null) return;
    if (manual) {
      // Manual skip cancels stop-after-this-song, and cancels a running
      // sleep fade (restoring volume). Internal advances on track
      // completion pass manual: false so a duration fade continues
      // across the track boundary until the timer expires.
      _cancelSleepTimerForManualAction();
      // AI DJ: an early manual skip is a dislike signal for this
      // track (not the whole artist — that's "Less like this").
      final session = _djSession;
      final song = currentSong;
      if (session != null && session.active && song != null &&
          _position.inSeconds < 90) {
        session.feedback.skippedIds.add(song.videoId);
      }
    }
    _currentIndex = nextIdx;
    final nextSong = currentSong;
    final session = _djSession;
    if (session != null && session.active && nextSong != null &&
        !session.playedIds.contains(nextSong.videoId)) {
      session.playedIds.add(nextSong.videoId);
    }
    await _startCurrentTrack();
  }

  Future<void> skipPrevious() async {
    if (isLiveRadio || _queue.isEmpty) return;
    if (_position.inSeconds > 4) {
      await seekTo(Duration.zero);
      return;
    }
    if (_currentIndex > 0) {
      _cancelSleepTimerForManualAction();
      _currentIndex--;
      await _startCurrentTrack();
    } else {
      await seekTo(Duration.zero);
    }
  }

  /// Jump to a queue position without replacing the queue. Unlike
  /// [playCollection] this keeps an active AI DJ session alive.
  Future<void> jumpToQueueIndex(int index) async {
    if (isLiveRadio || index < 0 || index >= _queue.length) return;
    _cancelSleepTimerForManualAction();
    _currentIndex = index;
    final session = _djSession;
    final song = currentSong;
    if (session != null && session.active && song != null &&
        !session.playedIds.contains(song.videoId)) {
      session.playedIds.add(song.videoId);
    }
    await _startCurrentTrack();
  }

  void toggleShuffle() {
    if (isLiveRadio) return;
    _shuffle = !_shuffle;
    notifyListeners();
  }

  void cycleRepeatMode() {
    if (isLiveRadio) return;
    final nextIndex = (_repeatMode.index + 1) % DwaniRepeatMode.values.length;
    _repeatMode = DwaniRepeatMode.values[nextIndex];
    notifyListeners();
  }

  void playNextInQueue(SongItem song) {
    if (isLiveRadio) {
      // Queue edits while radio plays land in the saved queue that
      // stopLiveRadio() restores, never in the pseudo-track queue.
      final saved = _savedQueueBeforeRadio ??= [];
      final insertPos =
          (_savedIndexBeforeRadio + 1).clamp(0, saved.length);
      saved.insert(insertPos, song);
      _savedAutoplayIdsBeforeRadio.remove(song.videoId);
      notifyListeners();
      return;
    }
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    final insertPos = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertPos, song);
    _autoplayQueueIds.remove(song.videoId);
    notifyListeners();
    _syncQueueToHandler();
    _syncBackgroundNotification();
    unawaited(_prewarmNextTrack(_trackMetadataGen));
  }

  void addToQueue(SongItem song) {
    if (isLiveRadio) {
      final saved = _savedQueueBeforeRadio ??= [];
      saved.add(song);
      _savedAutoplayIdsBeforeRadio.remove(song.videoId);
      notifyListeners();
      return;
    }
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    _queue.add(song);
    _autoplayQueueIds.remove(song.videoId);
    notifyListeners();
    _syncQueueToHandler();
    _syncBackgroundNotification();
    if (_queue.length == _currentIndex + 2) {
      unawaited(_prewarmNextTrack(_trackMetadataGen));
    }
  }

  void removeFromQueue(int index) {
    if (isLiveRadio) return;
    if (index < 0 || index >= _queue.length || index == _currentIndex) return;
    _autoplayQueueIds.remove(_queue[index].videoId);
    _queue.removeAt(index);
    if (index < _currentIndex) _currentIndex--;
    notifyListeners();
    _syncQueueToHandler();
    _syncBackgroundNotification();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (isLiveRadio) return;
    if (oldIndex < 0 ||
        oldIndex >= _queue.length ||
        newIndex < 0 ||
        newIndex >= _queue.length) {
      return;
    }
    final currentId = currentSong?.videoId;
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);
    if (currentId != null) {
      _currentIndex = _queue.indexWhere((s) => s.videoId == currentId);
    }
    notifyListeners();
    _syncQueueToHandler();
  }

  /// Bulk-remove queue positions (queue multi-select). The current
  /// track is never removed. Returns how many were removed.
  int removeQueueItems(Set<int> indexes) {
    if (isLiveRadio) return 0;
    final targets = indexes
        .where((i) => i >= 0 && i < _queue.length && i != _currentIndex)
        .toList()
      ..sort((a, b) => b.compareTo(a));
    if (targets.isEmpty) return 0;
    var removedBeforeCurrent = 0;
    for (final i in targets) {
      if (i < _currentIndex) removedBeforeCurrent++;
      _autoplayQueueIds.remove(_queue[i].videoId);
      _queue.removeAt(i);
    }
    _currentIndex -= removedBeforeCurrent;
    notifyListeners();
    _syncQueueToHandler();
    _syncBackgroundNotification();
    return targets.length;
  }

  /// Move the selected queue positions to play right after the
  /// current track, preserving their relative order. The current
  /// track itself is ignored. Returns how many were moved.
  int moveQueueItemsToPlayNext(Set<int> indexes) {
    if (isLiveRadio) return 0;
    final sorted = indexes
        .where((i) => i >= 0 && i < _queue.length && i != _currentIndex)
        .toList()
      ..sort();
    if (sorted.isEmpty || _currentIndex < 0) return 0;
    final currentId = currentSong?.videoId;
    final moved = [for (final i in sorted) _queue[i]];
    for (final i in sorted.reversed) {
      _queue.removeAt(i);
    }
    if (currentId != null) {
      _currentIndex = _queue.indexWhere((s) => s.videoId == currentId);
    }
    final insertPos = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insertAll(insertPos, moved);
    notifyListeners();
    _syncQueueToHandler();
    _syncBackgroundNotification();
    unawaited(_prewarmNextTrack(_trackMetadataGen));
    return moved.length;
  }

  /// Arms a duration sleep timer, or cancels any sleep timer when
  /// [duration] is null. During the last [DwaniSettingsProvider.sleepFadeDuration]
  /// the volume fades to zero before playback pauses; a fade of zero
  /// stops abruptly as before.
  void setSleepTimer(Duration? duration) {
    _clearSleepTimer();
    if (duration == null || duration <= Duration.zero) {
      notifyListeners();
      return;
    }
    _sleepTimerMode = SleepTimerMode.duration;
    _sleepDeadline = _now().add(duration);
    _sleepTimerDuration = duration;
    _sleepRemaining = duration;
    final gen = ++_sleepGeneration;
    notifyListeners();

    _sleepTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_disposed || gen != _sleepGeneration) return;
      final deadline = _sleepDeadline;
      if (deadline == null) return;
      final remaining = deadline.difference(_now());
      if (remaining <= Duration.zero) {
        unawaited(_expireSleepTimer(gen));
        return;
      }
      final display = Duration(
        seconds: (remaining.inMilliseconds / 1000).ceil(),
      );
      if (display != _sleepRemaining) {
        _sleepRemaining = display;
        notifyListeners();
      }
      _maybeStartSleepFade(gen, remaining);
    });

    // Backstop expiry in case the ticker is throttled in the background.
    _sleepTimer = Timer(duration, () {
      unawaited(_expireSleepTimer(gen));
    });
    _maybeStartSleepFade(gen, duration);
  }

  /// Arms "stop after this song": playback stops when the current track
  /// finishes (with a short fade over its last seconds), without
  /// crossfading, advancing the queue, or appending autoplay radio.
  /// A manual skip or starting another track cancels it.
  void setSleepTimerEndOfTrack() {
    _clearSleepTimer();
    _sleepTimerMode = SleepTimerMode.endOfTrack;
    _sleepGeneration++;
    notifyListeners();
    // If the track is already inside the fade window, start fading now.
    if (_isPlaying && !_isLoading) {
      _evaluatePlaybackTransitions(_position);
    }
  }

  void _maybeStartSleepFade(int gen, Duration remaining) {
    if (_isSleepFading || _disposed || gen != _sleepGeneration) return;
    if (!_isPlaying && !_isLoading) return;
    final fadeDur = settings.sleepFadeDuration;
    if (!SleepTimerLogic.shouldFade(
      remaining: remaining,
      fadeDuration: fadeDur,
    )) {
      return;
    }
    _isSleepFading = true;
    _sleepFadeGain = SleepTimerLogic.fadeGain(
      remaining: remaining,
      fadeDuration: fadeDur,
    );
    _applyEffectiveVolume();
    notifyListeners();
    _sleepFadeTimer?.cancel();
    _sleepFadeTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_disposed || gen != _sleepGeneration) return;
      final deadline = _sleepDeadline;
      if (deadline == null) return;
      final left = deadline.difference(_now());
      if (left <= Duration.zero) {
        unawaited(_expireSleepTimer(gen));
        return;
      }
      final currentFadeDur = settings.sleepFadeDuration;
      if (!SleepTimerLogic.shouldFade(
        remaining: left,
        fadeDuration: currentFadeDur,
      )) {
        // Fade was shortened/switched off mid-fade: restore volume and
        // let the timer expire normally.
        _cancelSleepFade();
        notifyListeners();
        return;
      }
      _sleepFadeGain = SleepTimerLogic.fadeGain(
        remaining: left,
        fadeDuration: currentFadeDur,
      );
      _applyEffectiveVolume();
    });
  }

  Future<void> _expireSleepTimer(int gen) async {
    if (_disposed || gen != _sleepGeneration) return;
    _sleepGeneration++;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepTimerMode = SleepTimerMode.off;
    _sleepRemaining = null;
    _sleepDeadline = null;
    _sleepTimerDuration = null;
    // Honoured even if a track is still loading when the timer fires:
    // _honourPauseIntent stops the load from auto-playing.
    _recordPauseReason(PlaybackPauseReason.sleepTimer);
    _unexpectedPauseTimer?.cancel();
    _pausedByAudioFocus = false;
    _wantsPlayback = false;
    _cancelCrossfade(stopOutgoing: true);
    if (_useJustAudio) {
      await _justPlayer?.pause();
    } else {
      await _fallbackPlayer?.pause();
    }
    // Restore the user's volume now that playback has stopped, so the
    // next play is at normal level.
    _cancelSleepFade();
    notifyListeners();
    _syncBackgroundNotification();
  }

  /// Cancels any armed sleep timer and restores full volume.
  void _clearSleepTimer({bool restoreVolume = true}) {
    _sleepGeneration++;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepTimerMode = SleepTimerMode.off;
    _sleepRemaining = null;
    _sleepDeadline = null;
    _sleepTimerDuration = null;
    _cancelSleepFade(restoreVolume: restoreVolume);
  }

  /// Manual pause/skip/new-track during a running fade, or with
  /// stop-after-this-song armed, cancels the sleep timer and restores
  /// volume immediately. A duration timer that has not started fading
  /// survives track changes.
  void _cancelSleepTimerForManualAction() {
    if (_isSleepFading ||
        SleepTimerLogic.manualTrackChangeCancels(_sleepTimerMode)) {
      _clearSleepTimer();
      notifyListeners();
    }
  }

  void _cancelSleepFade({bool restoreVolume = true}) {
    _sleepFadeTimer?.cancel();
    _sleepFadeTimer = null;
    if (!_isSleepFading && _sleepFadeGain == 1.0) return;
    _isSleepFading = false;
    _sleepFadeGain = 1.0;
    if (restoreVolume) {
      _applyEffectiveVolume();
    }
  }

  /// Ramps the applied normalization gain toward [desiredDb] over
  /// ~400ms so toggle/target changes and late-arriving metadata don't
  /// jump the volume. Composes through _applyEffectiveVolume, so it
  /// rides along with sleep fade and crossfade automation.
  void _rampNormalizationGain(double desiredDb) {
    _normRampTimer?.cancel();
    _normRampTimer = null;
    if ((_appliedNormGainDb - desiredDb).abs() < 0.01) {
      _appliedNormGainDb = desiredDb;
      _applyEffectiveVolume();
      return;
    }
    final startDb = _appliedNormGainDb;
    const totalMs = 400;
    var elapsedMs = 0;
    _normRampTimer = Timer.periodic(const Duration(milliseconds: 50), (
      timer,
    ) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      elapsedMs += 50;
      final t = (elapsedMs / totalMs).clamp(0.0, 1.0);
      _appliedNormGainDb = startDb + (desiredDb - startDb) * t;
      _applyEffectiveVolume();
      if (t >= 1.0) {
        timer.cancel();
        if (identical(_normRampTimer, timer)) _normRampTimer = null;
      }
    });
  }

  /// Applies user volume × sleep fade gain × normalization gain to
  /// whichever engine(s) are live. During a crossfade both players are
  /// scaled together (each with its own track's normalization); during
  /// crossfade setup the incoming player stays silent until the ramp.
  void _applyEffectiveVolume() {
    if (_disposed) return;
    if (_isCrossfading && _crossfadeStarted) {
      _applyCrossfadeVolumes(_crossfadeProgress);
      return;
    }
    if (_useJustAudio) {
      if (_isCrossfading) {
        unawaited(
          _justPlayer?.setVolume(0.0).catchError((Object _) {}),
        );
        unawaited(
          _outgoingJustPlayer
              ?.setVolume(_outgoingEffectiveVolume)
              .catchError((Object _) {}),
        );
      } else {
        unawaited(
          _justPlayer?.setVolume(_effectiveVolume).catchError((Object _) {}),
        );
        unawaited(
          _outgoingJustPlayer
              ?.setVolume(_outgoingEffectiveVolume)
              .catchError((Object _) {}),
        );
      }
    } else {
      if (_isCrossfading) {
        unawaited(
          _fallbackPlayer?.setVolume(0.0).catchError((Object _) {}),
        );
        unawaited(
          _outgoingFallbackPlayer
              ?.setVolume(_outgoingEffectiveVolume)
              .catchError((Object _) {}),
        );
      } else {
        unawaited(
          _fallbackPlayer
              ?.setVolume(_effectiveVolume)
              .catchError((Object _) {}),
        );
        unawaited(
          _outgoingFallbackPlayer
              ?.setVolume(_outgoingEffectiveVolume)
              .catchError((Object _) {}),
        );
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _unexpectedPauseTimer?.cancel();
    settings.removeListener(_onExternalDepsChanged);
    library.removeListener(_onExternalDepsChanged);
    if (ShakeToSkipService.instance.onShakeTriggered == _handleShakeTriggered) {
      ShakeToSkipService.instance.onShakeTriggered = null;
    }
    final hw = HomeWidgetService.instance;
    if (hw.onPlayPauseRequested == togglePlayPause) {
      hw.onPlayPauseRequested = null;
    }
    if (hw.onSkipNextRequested == skipNext) {
      hw.onSkipNextRequested = null;
    }
    if (hw.onSkipPreviousRequested == skipPrevious) {
      hw.onSkipPreviousRequested = null;
    }
    if (hw.onToggleLikeRequested == _handleWidgetToggleLike) {
      hw.onToggleLikeRequested = null;
    }
    _shakeSkipController.close();
    _loadGeneration++;
    _alarmFadeTimer?.cancel();
    _alarmFadeTimer = null;
    _alarmFadeGain = 1.0;
    _sleepTimer?.cancel();
    _sleepTicker?.cancel();
    // The audio-handler player can outlive this provider; never leave
    // it at a faded volume.
    _cancelSleepFade();
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _isCrossfading = false;
    _clearPlayerSubs();
    for (final sub in _sessionSubs) {
      sub.cancel();
    }
    _sessionSubs.clear();
    _disposeOutgoingPlayer(stopFirst: false);
    if (_justPlayer != null &&
        _justPlayer != DwaniAudioHandler.instance?.player) {
      AudioPipelineEffects.instance.unregister(_justPlayer!);
      _justPlayer?.dispose();
    }
    _fallbackPlayer?.dispose();
    super.dispose();
  }
}

// ==================== JIOSAAVN ACCOUNT PROVIDER ====================

class DwaniJioSaavnProvider extends ChangeNotifier {
  static const _keyCookie = 'dwani_jiosaavn_cookie';
  static const _keyProfile = 'dwani_jiosaavn_profile';

  String? _cookie;
  JioSaavnUserProfile? _profile;

  bool _isAuthorizing = false;
  bool _isLoadingLibrary = false;
  bool _isPreparingQueue = false;
  int _queuePrepGen = 0;

  List<JioSaavnPlaylistItem> _playlists = [];
  List<JioSaavnTrackItem> _likedTracks = [];
  String? _errorMessage;

  bool _disposed = false;

  @visibleForTesting
  Future<List<SongItem>> Function(String query)? debugDwaniSearcher;

  bool get isSignedIn => _cookie != null && _cookie!.isNotEmpty;
  JioSaavnUserProfile? get profile => _profile;
  bool get isAuthorizing => _isAuthorizing;
  bool get isLoadingLibrary => _isLoadingLibrary;
  bool get isPreparingQueue => _isPreparingQueue;

  List<JioSaavnPlaylistItem> get playlists => _playlists;
  List<JioSaavnTrackItem> get likedTracks => _likedTracks;
  String? get errorMessage => _errorMessage;

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedCookie =
        await SecureSecretStore.instance.readMigrating(_keyCookie, prefs);
    final normalized =
        savedCookie != null ? JioSaavnService.normalizeCookieInput(savedCookie) : '';
    _cookie = normalized.isNotEmpty ? normalized : null;

    final rawProfile = prefs.getString(_keyProfile);
    if (rawProfile != null && rawProfile.isNotEmpty) {
      try {
        _profile = JioSaavnUserProfile.fromJson(
          jsonDecode(rawProfile) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    notifyListeners();

    if (isSignedIn) {
      unawaited(refreshLibrary());
    }
  }

  Future<bool> signInWithCookie(String rawCookie) async {
    final normalized = JioSaavnService.normalizeCookieInput(rawCookie);
    if (normalized.isEmpty) {
      _errorMessage = 'Please provide a valid JioSaavn session cookie.';
      notifyListeners();
      return false;
    }

    _isAuthorizing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final user = await JioSaavnService.instance.fetchCurrentUser(normalized);
      if (_disposed) return false;

      _cookie = normalized;
      _profile = user;

      final prefs = await SharedPreferences.getInstance();
      await SecureSecretStore.instance
          .write(_keyCookie, normalized, prefs: prefs);
      await prefs.setString(_keyProfile, jsonEncode(user.toJson()));

      notifyListeners();
      await refreshLibrary();
      return true;
    } on JioSaavnAuthExpiredException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _errorMessage = 'Could not verify JioSaavn sign-in: $e';
      return false;
    } finally {
      _isAuthorizing = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _cookie = null;
    _profile = null;
    _playlists = [];
    _likedTracks = [];
    _errorMessage = null;
    final prefs = await SharedPreferences.getInstance();
    await SecureSecretStore.instance.delete(_keyCookie, prefs: prefs);
    await prefs.remove(_keyProfile);
    notifyListeners();
  }

  Future<void> refreshLibrary() async {
    final cookie = _cookie;
    if (cookie == null || cookie.isEmpty) return;

    _isLoadingLibrary = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final profileFuture = JioSaavnService.instance.fetchCurrentUser(cookie);
      final index = await JioSaavnService.instance.fetchLibraryIndex(cookie);
      final libraryResults = await Future.wait([
        profileFuture,
        JioSaavnService.instance.fetchUserPlaylists(cookie, index: index),
        JioSaavnService.instance.fetchLikedSongs(cookie, index: index),
      ]);
      if (_disposed) return;

      _profile = libraryResults[0] as JioSaavnUserProfile;
      _playlists = libraryResults[1] as List<JioSaavnPlaylistItem>;
      _likedTracks = libraryResults[2] as List<JioSaavnTrackItem>;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyProfile, jsonEncode(_profile!.toJson()));
    } on JioSaavnAuthExpiredException {
      _cookie = null;
      _profile = null;
      unawaited(SecureSecretStore.instance.delete(_keyCookie));
      _errorMessage = 'JioSaavn session expired. Please sign in again.';
    } catch (e) {
      _errorMessage = 'Could not load JioSaavn library: $e';
    } finally {
      _isLoadingLibrary = false;
      notifyListeners();
    }
  }

  Future<List<JioSaavnTrackItem>> fetchPlaylistTracks(
    JioSaavnPlaylistItem playlist,
  ) async {
    final cookie = _cookie;
    try {
      return await JioSaavnService.instance.fetchPlaylistTracks(
        playlist.id,
        fallbackSongIds: playlist.songIds,
        cookie: cookie,
      );
    } on JioSaavnAuthExpiredException {
      _cookie = null;
      _profile = null;
      unawaited(SecureSecretStore.instance.delete(_keyCookie));
      _errorMessage = 'JioSaavn session expired. Please sign in again.';
      notifyListeners();
      return const [];
    } catch (e) {
      _errorMessage = 'Unable to load playlist tracks: $e';
      notifyListeners();
      return const [];
    }
  }

  Future<({JioSaavnPlaylistItem? playlist, List<JioSaavnTrackItem> tracks})>
      fetchPlaylistByLinkForImport(String link) async {
    final id = PlaylistImportLinks.jioSaavnPlaylistId(link);
    if (id == null) {
      throw Exception(
        'That does not look like a JioSaavn playlist link.',
      );
    }
    return JioSaavnService.instance.fetchPlaylistDetail(
      id,
      cookie: _cookie,
    );
  }

  Future<SongItem?> resolveTrackForDwani(
    JioSaavnTrackItem track, {
    String countryCode = 'IN',
  }) async {
    final query = track.searchQuery;
    if (query.isEmpty) return null;

    try {
      final candidates = debugDwaniSearcher != null
          ? await debugDwaniSearcher!(query)
          : (await YtMusicService.instance.search(
              query,
              filter: SearchFilter.songs,
              countryCode: countryCode,
            ))
              .songs;
      if (candidates.isEmpty) return null;

      final best = PlaylistImportMatcher.match(
            ImportSourceTrack(
              sourceId: track.id,
              title: track.title,
              artists: track.artists,
              album: track.album,
              durationSeconds: track.durationSeconds,
              imageUrl: track.imageUrl,
            ),
            candidates,
          ).best ??
          candidates.first;
      return best.thumbnailUrl.isNotEmpty || track.imageUrl.isEmpty
          ? best
          : SongItem(
              videoId: best.videoId,
              title: best.title,
              artists: best.artists,
              album: best.album,
              durationSeconds: best.durationSeconds,
              durationText: best.durationText,
              thumbnailUrl: track.imageUrl,
              isExplicit: best.isExplicit,
              views: best.views,
            );
    } catch (_) {
      return null;
    }
  }

  Future<SongItem?> playTrackInDwani(
    JioSaavnTrackItem track,
    DwaniPlayerProvider dwaniPlayer, {
    String countryCode = 'IN',
  }) async {
    final resolved = await resolveTrackForDwani(
      track,
      countryCode: countryCode,
    );
    if (resolved == null) {
      _errorMessage = 'No matching stream found in Spotune for "${track.title}".';
      notifyListeners();
      return null;
    }
    await dwaniPlayer.playSong(resolved);
    return resolved;
  }

  Future<int> playTracksInDwani(
    List<JioSaavnTrackItem> tracks,
    DwaniPlayerProvider dwaniPlayer, {
    int startIndex = 0,
    bool shuffle = false,
    String countryCode = 'IN',
  }) async {
    if (tracks.isEmpty) return 0;

    final gen = ++_queuePrepGen;
    _isPreparingQueue = true;
    _errorMessage = null;
    notifyListeners();

    final ordered = <JioSaavnTrackItem>[];
    if (shuffle) {
      ordered.addAll(tracks);
      ordered.shuffle(Random());
    } else {
      final safeStart = startIndex.clamp(0, tracks.length - 1);
      ordered.addAll(tracks.sublist(safeStart));
      ordered.addAll(tracks.sublist(0, safeStart));
    }

    final limited = ordered.take(30).toList();
    SongItem? firstSong;
    int firstIdx = -1;

    try {
      for (int i = 0; i < limited.length; i++) {
        if (_disposed || gen != _queuePrepGen) return 0;
        final resolved = await resolveTrackForDwani(
          limited[i],
          countryCode: countryCode,
        );
        if (resolved != null) {
          firstSong = resolved;
          firstIdx = i;
          break;
        }
      }

      if (firstSong == null) {
        _errorMessage =
            'Could not find playable streams for these JioSaavn tracks.';
        return 0;
      }

      if (_disposed || gen != _queuePrepGen) return 0;
      await dwaniPlayer.playSong(
        firstSong,
        newQueue: [firstSong],
        autoFetchRadio: false,
      );

      int queuedCount = 1;
      final remaining = limited.sublist(firstIdx + 1);
      for (int i = 0; i < remaining.length; i += 3) {
        if (_disposed || gen != _queuePrepGen) break;
        if (!dwaniPlayer.queue.any((s) => s.videoId == firstSong!.videoId)) {
          break;
        }
        final batch = remaining.sublist(i, min(i + 3, remaining.length));
        final resolvedBatch = await Future.wait(
          batch.map(
            (t) => resolveTrackForDwani(t, countryCode: countryCode),
          ),
        );
        if (_disposed || gen != _queuePrepGen) break;
        for (final song in resolvedBatch) {
          if (song == null) continue;
          if (!dwaniPlayer.queue.any((s) => s.videoId == song.videoId)) {
            dwaniPlayer.addToQueue(song);
            queuedCount++;
          }
        }
      }
      return queuedCount;
    } finally {
      if (gen == _queuePrepGen) {
        _isPreparingQueue = false;
        notifyListeners();
      }
    }
  }

  Future<int> playPlaylistInDwani(
    JioSaavnPlaylistItem playlist,
    DwaniPlayerProvider dwaniPlayer, {
    bool shuffle = false,
    String countryCode = 'IN',
  }) async {
    final tracks = await fetchPlaylistTracks(playlist);
    if (tracks.isEmpty) {
      _errorMessage = 'No tracks found in this JioSaavn playlist.';
      notifyListeners();
      return 0;
    }
    return playTracksInDwani(
      tracks,
      dwaniPlayer,
      shuffle: shuffle,
      countryCode: countryCode,
    );
  }

  Future<int> playLikedSongsInDwani(
    DwaniPlayerProvider dwaniPlayer, {
    int startIndex = 0,
    bool shuffle = false,
    String countryCode = 'IN',
  }) async {
    if (_likedTracks.isEmpty && isSignedIn) {
      await refreshLibrary();
    }
    if (_likedTracks.isEmpty) {
      _errorMessage = 'No JioSaavn Liked Songs loaded yet.';
      notifyListeners();
      return 0;
    }
    return playTracksInDwani(
      _likedTracks,
      dwaniPlayer,
      startIndex: startIndex,
      shuffle: shuffle,
      countryCode: countryCode,
    );
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

// ==================== SPOTIFY ACCOUNT PROVIDER ====================

class DwaniSpotifyProvider extends ChangeNotifier {
  static const _keyAccessToken = 'dwani_spotify_access_token';
  static const _keyRefreshToken = 'dwani_spotify_refresh_token';
  static const _keyExpiresAtMs = 'dwani_spotify_expires_at_ms';
  static const _keyProfile = 'dwani_spotify_profile';
  static const _keyClientId = 'dwani_spotify_client_id';
  static const _keyScopes = 'dwani_spotify_scopes';

  String _clientId = SpotifyService.defaultClientId;
  String? _accessToken;
  String? _refreshToken;
  int _expiresAtMs = 0;
  SpotifyUserProfile? _profile;

  bool _isAuthorizing = false;
  bool _isLoadingLibrary = false;
  bool _isSearching = false;
  bool _isPreparingQueue = false;
  int _queuePrepGen = 0;

  List<SpotifyPlaylistItem> _playlists = [];
  List<SpotifyTrackItem> _likedTracks = [];
  List<SpotifyTrackItem> _searchResults = [];
  String? _errorMessage;
  List<String> _grantedScopes = const [];
  bool _needsReconnect = false;

  bool _disposed = false;

  @visibleForTesting
  Future<List<SongItem>> Function(String query)? debugDwaniSearcher;

  String get clientId => _clientId;
  String get redirectUri => SpotifyService.defaultRedirectUri;
  bool get isSignedIn => _accessToken != null && _accessToken!.isNotEmpty;
  SpotifyUserProfile? get profile => _profile;
  bool get isAuthorizing => _isAuthorizing;
  bool get isLoadingLibrary => _isLoadingLibrary;
  bool get isSearching => _isSearching;
  bool get isPreparingQueue => _isPreparingQueue;

  List<SpotifyPlaylistItem> get playlists => _playlists;
  List<SpotifyTrackItem> get likedTracks => _likedTracks;
  List<SpotifyTrackItem> get searchResults => _searchResults;
  String? get errorMessage => _errorMessage;

  /// True when the stored token lacks a required scope (or Spotify
  /// said so): UI should offer Reconnect instead of a dead end.
  bool get needsReconnect => _needsReconnect;
  List<String> get grantedScopes => _grantedScopes;

  void _noteSpotifyError(Object e) {
    if (e is SpotifyApiException && e.needsReconnect) {
      _needsReconnect = true;
    }
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedClientId = (prefs.getString(_keyClientId) ?? '').trim();
    _clientId = savedClientId.isNotEmpty
        ? savedClientId
        : SpotifyService.defaultClientId;

    final savedToken = (await SecureSecretStore.instance
                .readMigrating(_keyAccessToken, prefs) ??
            '')
        .trim();
    _accessToken = savedToken.isNotEmpty ? savedToken : null;

    final savedRefresh = (await SecureSecretStore.instance
                .readMigrating(_keyRefreshToken, prefs) ??
            '')
        .trim();
    _refreshToken = savedRefresh.isNotEmpty ? savedRefresh : null;
    _expiresAtMs = prefs.getInt(_keyExpiresAtMs) ?? 0;
    _grantedScopes = prefs.getStringList(_keyScopes) ?? const [];
    _needsReconnect = _grantedScopes.isNotEmpty &&
        !SpotifyService.defaultScopes
            .every((scope) => _grantedScopes.contains(scope));

    final rawProfile = prefs.getString(_keyProfile);
    if (rawProfile != null && rawProfile.isNotEmpty) {
      try {
        _profile = SpotifyUserProfile.fromJson(
          jsonDecode(rawProfile) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    notifyListeners();

    if (isSignedIn) {
      unawaited(refreshLibrary());
    }
  }

  Future<void> setClientId(String clientId) async {
    final normalized = clientId.trim();
    _clientId =
        normalized.isNotEmpty ? normalized : SpotifyService.defaultClientId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyClientId, _clientId);
    notifyListeners();
  }

  Future<void> _saveTokenSet(
    SpotifyTokenSet tokenSet, {
    bool clearMissingRefreshToken = false,
  }) async {
    _accessToken = tokenSet.accessToken;
    if (tokenSet.refreshToken != null && tokenSet.refreshToken!.isNotEmpty) {
      _refreshToken = tokenSet.refreshToken;
    } else if (clearMissingRefreshToken) {
      _refreshToken = null;
    }
    _expiresAtMs = tokenSet.expiresAtMs;
    if (tokenSet.scopes.isNotEmpty) {
      _grantedScopes = tokenSet.scopes;
      _needsReconnect = !SpotifyService.defaultScopes
          .every((scope) => _grantedScopes.contains(scope));
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_keyScopes, _grantedScopes);
    await SecureSecretStore.instance
        .write(_keyAccessToken, _accessToken!, prefs: prefs);
    if (_refreshToken != null && _refreshToken!.isNotEmpty) {
      await SecureSecretStore.instance
          .write(_keyRefreshToken, _refreshToken!, prefs: prefs);
    } else {
      await SecureSecretStore.instance.delete(_keyRefreshToken, prefs: prefs);
    }
    await prefs.setInt(_keyExpiresAtMs, _expiresAtMs);
  }

  Future<void> _clearSessionPrefs() async {
    _accessToken = null;
    _refreshToken = null;
    _expiresAtMs = 0;
    _profile = null;
    _playlists = [];
    _likedTracks = [];
    _searchResults = [];
    _grantedScopes = const [];
    _needsReconnect = false;
    final prefs = await SharedPreferences.getInstance();
    await SecureSecretStore.instance.delete(_keyAccessToken, prefs: prefs);
    await SecureSecretStore.instance.delete(_keyRefreshToken, prefs: prefs);
    await prefs.remove(_keyScopes);
    await prefs.remove(_keyExpiresAtMs);
    await prefs.remove(_keyProfile);
  }

  Future<T> _withValidAccessToken<T>(
    Future<T> Function(String token) fn,
  ) async {
    var token = _accessToken;
    if (token == null || token.isEmpty) {
      throw const SpotifyAuthExpiredException();
    }

    final currentSet = SpotifyTokenSet(
      accessToken: token,
      refreshToken: _refreshToken,
      expiresAtMs: _expiresAtMs,
    );
    if (currentSet.isExpiredOrNearExpiry &&
        _refreshToken != null &&
        _refreshToken!.isNotEmpty) {
      try {
        final refreshed = await SpotifyService.instance.refreshAccessToken(
          refreshToken: _refreshToken!,
          clientId: _clientId,
        );
        await _saveTokenSet(refreshed);
        token = refreshed.accessToken;
      } on SpotifyAuthExpiredException {
        await _clearSessionPrefs();
        rethrow;
      }
    }

    try {
      return await fn(token);
    } on SpotifyAuthExpiredException {
      final refresh = _refreshToken;
      if (refresh == null || refresh.isEmpty) {
        await _clearSessionPrefs();
        rethrow;
      }
      try {
        final refreshed = await SpotifyService.instance.refreshAccessToken(
          refreshToken: refresh,
          clientId: _clientId,
        );
        await _saveTokenSet(refreshed);
        return await fn(refreshed.accessToken);
      } on SpotifyAuthExpiredException {
        await _clearSessionPrefs();
        rethrow;
      }
    }
  }

  Future<bool> completeOAuthLogin({
    required String code,
    required String codeVerifier,
    String? clientId,
    String? redirectUri,
  }) async {
    final activeClientId = (clientId ?? _clientId).trim();
    final effectiveClientId = activeClientId.isNotEmpty
        ? activeClientId
        : SpotifyService.defaultClientId;
    final effectiveRedirect =
        (redirectUri ?? SpotifyService.defaultRedirectUri).trim();

    _isAuthorizing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final tokenSet = await SpotifyService.instance.exchangeCodeForToken(
        code: code,
        codeVerifier: codeVerifier,
        clientId: effectiveClientId,
        redirectUri: effectiveRedirect,
      );
      if (_disposed) return false;

      _clientId = effectiveClientId;
      final user =
          await SpotifyService.instance.fetchCurrentUser(tokenSet.accessToken);
      if (_disposed) return false;

      _profile = user;
      await _saveTokenSet(tokenSet, clearMissingRefreshToken: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyClientId, _clientId);
      await prefs.setString(_keyProfile, jsonEncode(user.toJson()));

      notifyListeners();
      await refreshLibrary();
      return true;
    } on SpotifyAuthExpiredException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _noteSpotifyError(e);
      _errorMessage =
          'Could not complete Spotify sign-in: ${spotifyFriendlyError(e)}';
      return false;
    } finally {
      _isAuthorizing = false;
      notifyListeners();
    }
  }

  Future<bool> signInWithAccessToken(String rawToken) async {
    var token = rawToken.trim();
    if (token.toLowerCase().startsWith('bearer ')) {
      token = token.substring(7).trim();
    }
    if (token.isEmpty) {
      _errorMessage = 'Please provide a valid Spotify OAuth access token.';
      notifyListeners();
      return false;
    }

    _isAuthorizing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final user = await SpotifyService.instance.fetchCurrentUser(token);
      if (_disposed) return false;

      _profile = user;
      await _saveTokenSet(
        SpotifyTokenSet(accessToken: token),
        clearMissingRefreshToken: true,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyProfile, jsonEncode(user.toJson()));

      notifyListeners();
      await refreshLibrary();
      return true;
    } on SpotifyAuthExpiredException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _noteSpotifyError(e);
      _errorMessage =
          'Could not verify Spotify token: ${spotifyFriendlyError(e)}';
      return false;
    } finally {
      _isAuthorizing = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _errorMessage = null;
    await _clearSessionPrefs();
    notifyListeners();
  }

  Future<void> refreshLibrary() async {
    if (!isSignedIn) return;

    _isLoadingLibrary = true;
    _errorMessage = null;
    notifyListeners();

    // Load each part independently: one failing call (e.g. liked
    // songs scope) must not blank playlists that loaded fine.
    Object? firstError;
    Future<T?> attempt<T>(Future<T> Function(String token) fn) async {
      try {
        return await _withValidAccessToken(fn);
      } on SpotifyAuthExpiredException {
        rethrow;
      } catch (e) {
        firstError ??= e;
        return null;
      }
    }

    try {
      final user = await attempt(
        (token) => SpotifyService.instance.fetchCurrentUser(token),
      );
      final playlists = await attempt(
        (token) => SpotifyService.instance.fetchUserPlaylists(token),
      );
      final liked = await attempt(
        (token) => SpotifyService.instance.fetchSavedTracks(token),
      );
      if (_disposed) return;
      if (user != null) _profile = user;
      if (playlists != null) _playlists = playlists;
      if (liked != null) _likedTracks = liked;
      if (_profile != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_keyProfile, jsonEncode(_profile!.toJson()));
      }
      if (firstError != null) {
        _noteSpotifyError(firstError!);
        _errorMessage =
            'Some Spotify data could not load: '
            '${spotifyFriendlyError(firstError!)}';
      }
    } on SpotifyAuthExpiredException catch (e) {
      _errorMessage = e.message;
    } catch (e) {
      _noteSpotifyError(e);
      _errorMessage =
          'Could not load Spotify library: ${spotifyFriendlyError(e)}';
    } finally {
      _isLoadingLibrary = false;
      notifyListeners();
    }
  }

  Future<List<SpotifyTrackItem>> fetchPlaylistTracks(
    SpotifyPlaylistItem playlist,
  ) async {
    if (!isSignedIn) return const [];
    try {
      return await _withValidAccessToken(
        (token) => SpotifyService.instance.fetchPlaylistTracks(
          token,
          playlist.id,
        ),
      );
    } on SpotifyAuthExpiredException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return const [];
    } catch (e) {
      _noteSpotifyError(e);
      // Typed Spotify errors already carry a complete, friendly
      // explanation; don't prefix them into a raw-looking banner.
      _errorMessage = e is SpotifyApiException
          ? e.userMessage
          : 'Unable to load playlist tracks: ${spotifyFriendlyError(e)}';
      notifyListeners();
      return const [];
    }
  }

  // ---- Cross-source import ----

  Future<List<SpotifyPlaylistItem>> fetchPlaylistsForImport() async {
    if (!isSignedIn) {
      throw const SpotifyAuthExpiredException(
        'Sign in with Spotify to import your playlists.',
      );
    }
    final playlists = await _withValidAccessToken(
      (token) => SpotifyService.instance
          .fetchUserPlaylists(token, limit: 50, maxPages: 20),
    );
    _playlists = playlists;
    notifyListeners();
    return playlists;
  }

  Future<List<SpotifyTrackItem>> fetchLikedTracksForImport() async {
    if (!isSignedIn) {
      throw const SpotifyAuthExpiredException(
        'Sign in with Spotify to import Liked Songs.',
      );
    }
    final tracks = await _withValidAccessToken(
      (token) => SpotifyService.instance
          .fetchSavedTracks(token, limit: 50, maxPages: 40),
    );
    _likedTracks = tracks;
    notifyListeners();
    return tracks;
  }

  Future<List<SpotifyTrackItem>> fetchTracksForImport(
    String playlistId,
  ) async {
    if (!isSignedIn) {
      throw const SpotifyAuthExpiredException(
        'Sign in with Spotify to import playlists.',
      );
    }
    try {
      return await _withValidAccessToken(
        (token) => SpotifyService.instance
            .fetchPlaylistTracks(token, playlistId, limit: 100, maxPages: 20),
      );
    } catch (e) {
      _noteSpotifyError(e);
      rethrow;
    }
  }

  Future<({SpotifyPlaylistItem playlist, List<SpotifyTrackItem> tracks})>
      fetchPlaylistByLinkForImport(String link) async {
    final id = PlaylistImportLinks.spotifyPlaylistId(link);
    if (id == null) {
      throw Exception(
        'That does not look like a Spotify playlist link. '
        'Paste an open.spotify.com/playlist/... link.',
      );
    }
    if (!isSignedIn) {
      throw const SpotifyAuthExpiredException(
        'Sign in with Spotify first — Spotify requires an account '
        'token even for public playlist links.',
      );
    }
    final playlist = await _withValidAccessToken(
      (token) => SpotifyService.instance.fetchPlaylistById(token, id),
    );
    final tracks = await fetchTracksForImport(id);
    return (playlist: playlist, tracks: tracks);
  }

  Future<List<SpotifyTrackItem>> searchTracks(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _searchResults = [];
      notifyListeners();
      return const [];
    }
    if (!isSignedIn) {
      _errorMessage = 'Sign in with Spotify to search Spotify tracks.';
      notifyListeners();
      return const [];
    }

    _isSearching = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final results = await _withValidAccessToken(
        (token) => SpotifyService.instance.searchTracks(token, trimmed),
      );
      if (_disposed) return const [];
      _searchResults = results;
      return results;
    } on SpotifyAuthExpiredException catch (e) {
      _errorMessage = e.message;
      return const [];
    } catch (e) {
      _noteSpotifyError(e);
      _errorMessage = 'Spotify search failed: ${spotifyFriendlyError(e)}';
      return const [];
    } finally {
      _isSearching = false;
      notifyListeners();
    }
  }

  Future<SongItem?> resolveTrackForDwani(
    SpotifyTrackItem track, {
    String countryCode = 'IN',
  }) async {
    final query = track.searchQuery;
    if (query.isEmpty) return null;

    try {
      final candidates = debugDwaniSearcher != null
          ? await debugDwaniSearcher!(query)
          : (await YtMusicService.instance.search(
              query,
              filter: SearchFilter.songs,
              countryCode: countryCode,
            ))
              .songs;
      if (candidates.isEmpty) return null;

      final best = PlaylistImportMatcher.match(
            ImportSourceTrack(
              sourceId: track.id,
              title: track.title,
              artists: track.artists,
              album: track.albumName,
              durationSeconds:
                  track.durationMs > 0 ? track.durationMs ~/ 1000 : null,
              imageUrl: track.imageUrl,
            ),
            candidates,
          ).best ??
          candidates.first;
      return best.thumbnailUrl.isNotEmpty || track.imageUrl.isEmpty
          ? best
          : SongItem(
              videoId: best.videoId,
              title: best.title,
              artists: best.artists,
              album: best.album,
              durationSeconds: best.durationSeconds,
              durationText: best.durationText,
              thumbnailUrl: track.imageUrl,
              isExplicit: best.isExplicit,
              views: best.views,
            );
    } catch (_) {
      return null;
    }
  }

  Future<SongItem?> playTrackInDwani(
    SpotifyTrackItem track,
    DwaniPlayerProvider dwaniPlayer, {
    String countryCode = 'IN',
  }) async {
    final resolved = await resolveTrackForDwani(
      track,
      countryCode: countryCode,
    );
    if (resolved == null) {
      _errorMessage = 'No matching stream found in Spotune for "${track.title}".';
      notifyListeners();
      return null;
    }
    await dwaniPlayer.playSong(resolved);
    return resolved;
  }

  Future<int> playTracksInDwani(
    List<SpotifyTrackItem> tracks,
    DwaniPlayerProvider dwaniPlayer, {
    int startIndex = 0,
    bool shuffle = false,
    String countryCode = 'IN',
  }) async {
    if (tracks.isEmpty) return 0;

    final gen = ++_queuePrepGen;
    _isPreparingQueue = true;
    _errorMessage = null;
    notifyListeners();

    final ordered = <SpotifyTrackItem>[];
    if (shuffle) {
      ordered.addAll(tracks);
      ordered.shuffle(Random());
    } else {
      final safeStart = startIndex.clamp(0, tracks.length - 1);
      ordered.addAll(tracks.sublist(safeStart));
      ordered.addAll(tracks.sublist(0, safeStart));
    }

    final limited = ordered.take(30).toList();
    SongItem? firstSong;
    int firstIdx = -1;

    try {
      for (int i = 0; i < limited.length; i++) {
        if (_disposed || gen != _queuePrepGen) return 0;
        final resolved = await resolveTrackForDwani(
          limited[i],
          countryCode: countryCode,
        );
        if (resolved != null) {
          firstSong = resolved;
          firstIdx = i;
          break;
        }
      }

      if (firstSong == null) {
        _errorMessage =
            'Could not find playable streams for these Spotify tracks.';
        return 0;
      }

      if (_disposed || gen != _queuePrepGen) return 0;
      await dwaniPlayer.playSong(
        firstSong,
        newQueue: [firstSong],
        autoFetchRadio: false,
      );

      int queuedCount = 1;
      final remaining = limited.sublist(firstIdx + 1);
      for (int i = 0; i < remaining.length; i += 3) {
        if (_disposed || gen != _queuePrepGen) break;
        if (!dwaniPlayer.queue.any((s) => s.videoId == firstSong!.videoId)) {
          break;
        }
        final batch = remaining.sublist(i, min(i + 3, remaining.length));
        final resolvedBatch = await Future.wait(
          batch.map(
            (t) => resolveTrackForDwani(t, countryCode: countryCode),
          ),
        );
        if (_disposed || gen != _queuePrepGen) break;
        for (final song in resolvedBatch) {
          if (song == null) continue;
          if (!dwaniPlayer.queue.any((s) => s.videoId == song.videoId)) {
            dwaniPlayer.addToQueue(song);
            queuedCount++;
          }
        }
      }
      return queuedCount;
    } finally {
      if (gen == _queuePrepGen) {
        _isPreparingQueue = false;
        notifyListeners();
      }
    }
  }

  Future<int> playPlaylistInDwani(
    SpotifyPlaylistItem playlist,
    DwaniPlayerProvider dwaniPlayer, {
    bool shuffle = false,
    String countryCode = 'IN',
  }) async {
    final tracks = await fetchPlaylistTracks(playlist);
    if (tracks.isEmpty) {
      _errorMessage = 'No tracks found in this Spotify playlist.';
      notifyListeners();
      return 0;
    }
    return playTracksInDwani(
      tracks,
      dwaniPlayer,
      shuffle: shuffle,
      countryCode: countryCode,
    );
  }

  Future<int> playLikedSongsInDwani(
    DwaniPlayerProvider dwaniPlayer, {
    int startIndex = 0,
    bool shuffle = false,
    String countryCode = 'IN',
  }) async {
    if (_likedTracks.isEmpty && isSignedIn) {
      await refreshLibrary();
    }
    if (_likedTracks.isEmpty) {
      _errorMessage = 'No Spotify Liked Songs loaded yet.';
      notifyListeners();
      return 0;
    }
    return playTracksInDwani(
      _likedTracks,
      dwaniPlayer,
      startIndex: startIndex,
      shuffle: shuffle,
      countryCode: countryCode,
    );
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
