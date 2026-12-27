import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../services/animated_cover_service.dart';
import '../services/audio_visualizer_service.dart';
import '../services/background_playback_service.dart';
import '../services/download_service.dart';
import '../services/dwani_audio_handler.dart';
import '../services/home_widget_service.dart';
import '../services/jiosaavn_service.dart';
import '../services/lossless_module_service.dart';
import '../services/lyrics_service.dart';
import '../services/shake_to_skip_service.dart';
import '../services/spotify_service.dart';
import '../services/windows_audio_proxy.dart';
import '../services/ytmusic_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';

enum DwaniRepeatMode { off, all, one }

class DwaniSettingsProvider extends ChangeNotifier {
  static const _keyTheme = 'dwani_theme_mode';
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
  static const _keyAnimatedCoverArt = 'dwani_animated_cover_art_enabled';
  static const _keyAnimatedCoverProvider = 'dwani_animated_cover_provider';
  static const _keyFullCoverArt = 'dwani_full_cover_art_enabled';
  static const _keyCanvasFullCover = 'dwani_canvas_full_cover_enabled';
  static const MethodChannel _liquidGlassChannel =
      MethodChannel('com.music.dwani.dwani_music/liquid_glass');

  DwaniThemeMode _themeMode = DwaniThemeMode.arcticBlue;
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
  bool _animatedCoverArtEnabled = true;
  AnimatedCoverProviderPreference _animatedCoverProvider =
      AnimatedCoverProviderPreference.auto;
  bool _fullCoverArtEnabled = false;
  bool _canvasFullCoverEnabled = true;

  DwaniThemeMode get themeMode => _themeMode;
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
  bool get animatedCoverArtEnabled => _animatedCoverArtEnabled;
  AnimatedCoverProviderPreference get animatedCoverProvider =>
      _animatedCoverProvider;
  bool get fullCoverArtEnabled => _fullCoverArtEnabled;
  bool get canvasFullCoverEnabled => _canvasFullCoverEnabled;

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
    _cookie = prefs.getString(_keyCookie);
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
      await prefs.setString(_keyCookie, cookie);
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
    await prefs.remove(_keyCookie);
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
  static const _keyPlaylists = 'dwani_local_playlists';
  static const _keySavedCollections = 'dwani_saved_collections';
  static const _keyFollowedArtists = 'dwani_followed_artists';
  static const _keySearchHistory = 'dwani_search_history';

  List<SongItem> _likedSongs = [];
  List<SongItem> _history = [];
  Map<String, int> _playCounts = {};
  List<LocalPlaylist> _playlists = [];
  List<HomeCardItem> _savedCollections = [];
  List<HomeCardItem> _followedArtists = [];
  List<String> _searchHistory = [];

  List<SongItem> get likedSongs => List.unmodifiable(_likedSongs);
  List<SongItem> get history => List.unmodifiable(_history);
  Map<String, int> get playCounts => Map.unmodifiable(_playCounts);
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

    final countsRaw = prefs.getString(_keyPlayCounts);
    if (countsRaw != null) {
      final decoded = jsonDecode(countsRaw) as Map<String, dynamic>;
      _playCounts = decoded.map((k, v) => MapEntry(k, (v as num).toInt()));
    }
    await DownloadService.instance.load();
    notifyListeners();
  }

  List<T> _decodeList<T>(String? raw, T Function(Map<String, dynamic>) fromJson) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => fromJson(e as Map<String, dynamic>)).toList();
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
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyHistory, jsonEncode(_history.map((s) => s.toJson()).toList()));
    await prefs.setString(_keyPlayCounts, jsonEncode(_playCounts));
  }

  Future<void> clearHistory() async {
    _history.clear();
    _playCounts.clear();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyHistory);
    await prefs.remove(_keyPlayCounts);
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

  Future<void> deletePlaylist(String playlistId) async {
    _playlists.removeWhere((p) => p.id == playlistId);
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
  }) async {
    var lastNotifiedProgress = -1.0;
    var lastNotifiedMs = 0;
    try {
      final result = await DownloadService.instance.downloadSong(
        song,
        quality: quality,
        format: format,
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
}

class DwaniPlayerProvider extends ChangeNotifier {
  final DwaniLibraryProvider library;
  final DwaniSettingsProvider settings;

  ja.AudioPlayer? _justPlayer;
  ja.AudioPlayer? _outgoingJustPlayer;
  AudioPlayer? _fallbackPlayer;
  AudioPlayer? _outgoingFallbackPlayer;
  AudioSession? _audioSession;
  final List<StreamSubscription<dynamic>> _playerSubs = [];
  bool _playerInitialized = false;
  int _completedGen = -1;
  bool _handlingCompletion = false;
  bool _pausedByAudioFocus = false;
  Timer? _crossfadeTimer;
  bool _isCrossfading = false;
  bool _crossfadeStarted = false;
  double _crossfadeProgress = 0.0;
  Duration _crossfadeFadeDuration = Duration.zero;
  int _crossfadeTriggeredGen = -1;
  int _autoplayFetchGen = -1;

  final List<SongItem> _queue = [];
  int _currentIndex = -1;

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

  int _loadGeneration = 0;
  int _trackMetadataGen = 0;
  bool _inStreamSetup = false;
  int _recoveryAttempts = 0;
  final Set<String> _failedClientsForTrack = {};
  static const int _maxRecoveryAttempts = 4;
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
  void debugSetQueue(List<SongItem> songs, {int currentIndex = 0}) {
    _queue
      ..clear()
      ..addAll(songs);
    _currentIndex = songs.isEmpty ? -1 : currentIndex.clamp(0, songs.length - 1);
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
  }) {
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
  }

  void _onExternalDepsChanged() {
    if (_disposed) return;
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
  bool get hasNext =>
      _queue.isNotEmpty &&
      (_currentIndex < _queue.length - 1 || _repeatMode == DwaniRepeatMode.all || _shuffle);
  bool get hasPrevious => _queue.isNotEmpty && _currentIndex > 0;

  void _syncQueueToHandler() {
    DwaniAudioHandler.instance?.updateQueueItems(_queue);
  }

  void _syncBackgroundNotification() {
    unawaited(
      BackgroundPlaybackService.instance.syncNowPlaying(
        song: currentSong,
        isPlaying: _isPlaying,
        hasNext: hasNext,
        hasPrevious: _queue.isNotEmpty,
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
      hasPrevious: _queue.isNotEmpty,
    );
  }

  Future<void> _initAudioSession() async {
    if (!_useJustAudio || kIsWeb) return;
    try {
      final session = await AudioSession.instance;
      _audioSession = session;
      await session.configure(const AudioSessionConfiguration.music());
      _playerSubs.add(
        session.becomingNoisyEventStream.listen((_) {
          if (_disposed) return;
          if (_isPlaying) {
            unawaited(_pauseInternal());
          }
        }),
      );
      _playerSubs.add(
        session.interruptionEventStream.listen((event) {
          if (_disposed) return;
          if (event.begin) {
            switch (event.type) {
              case AudioInterruptionType.duck:
                unawaited(_justPlayer?.setVolume(0.3));
              case AudioInterruptionType.pause:
              case AudioInterruptionType.unknown:
                if (_isPlaying) {
                  _pausedByAudioFocus = true;
                  unawaited(_pauseInternal());
                }
            }
          } else {
            switch (event.type) {
              case AudioInterruptionType.duck:
                unawaited(_justPlayer?.setVolume(_volume));
              case AudioInterruptionType.pause:
                if (_pausedByAudioFocus) {
                  _pausedByAudioFocus = false;
                  unawaited(_resumeInternal());
                }
              case AudioInterruptionType.unknown:
                break;
            }
          }
        }),
      );
    } catch (_) {
      // Ignore in widget/unit test environments without platform AudioSession.
    }
  }

  Future<void> _pauseInternal() async {
    _cancelCrossfade(stopOutgoing: true);
    if (!_isPlaying) return;
    if (_useJustAudio) {
      await _justPlayer?.pause();
    } else {
      await _fallbackPlayer?.pause();
    }
    _syncBackgroundNotification();
  }

  Future<void> _resumeInternal() async {
    if (_isPlaying || currentSong == null) return;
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
  }

  Future<void> pauseIfPlaying() async {
    _pausedByAudioFocus = false;
    await _pauseInternal();
  }

  Future<void> stopPlayback() async {
    _pausedByAudioFocus = false;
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
    if (_playerInitialized) return;
    _playerInitialized = true;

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
      if (_volume != 1.0) {
        unawaited(player.setVolume(_volume));
      }
      _bindJustPlayerListeners(player);
    } else {
      final player = AudioPlayer();
      _fallbackPlayer = player;
      if (_volume != 1.0) {
        unawaited(player.setVolume(_volume));
      }
      _bindFallbackPlayerListeners(player);
    }
  }

  ja.AudioPlayer _createJustAudioPlayer() {
    return ja.AudioPlayer(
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
        if (state.processingState == ja.ProcessingState.completed &&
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
          _onStreamPlaybackFailure(currentSong, _loadGeneration);
        },
      ),
    );
  }

  void _bindFallbackPlayerListeners(AudioPlayer player) {
    _clearPlayerSubs();
    _playerSubs.add(
      player.onPlayerStateChanged.listen(
        (state) {
          if (_disposed) return;
          _isPlaying = state == PlayerState.playing;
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
    if (_disposed ||
        !_isPlaying ||
        _isLoading ||
        _isCrossfading ||
        _duration < const Duration(seconds: 15)) {
      return;
    }
    final remaining = _duration - pos;
    if (remaining <= Duration.zero) return;

    // Prefetch similar tracks near the end of the queue when Autoplay is on
    // so playback continues (and can crossfade) without a gap.
    if (!hasNext &&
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

  int? _resolveNextIndex() {
    if (_queue.isEmpty) return null;
    if (_shuffle && _queue.length > 1) {
      final rng = Random();
      int nextIdx;
      do {
        nextIdx = rng.nextInt(_queue.length);
      } while (nextIdx == _currentIndex);
      return nextIdx;
    }
    if (_currentIndex < _queue.length - 1) {
      return _currentIndex + 1;
    }
    if (_repeatMode == DwaniRepeatMode.all) {
      return 0;
    }
    return null;
  }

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

    _crossfadeTriggeredGen = _loadGeneration;
    _isCrossfading = true;
    _crossfadeFadeDuration = fadeDuration;
    _crossfadeStarted = false;

    _disposeOutgoingPlayer(stopFirst: true);

    if (_useJustAudio) {
      final outgoing = _justPlayer;
      if (outgoing == null) {
        _isCrossfading = false;
        return;
      }
      _clearPlayerSubs();
      _outgoingJustPlayer = outgoing;
      final incoming = _acquireIncomingJustPlayer(exclude: outgoing);
      await incoming.setVolume(0.0);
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
      await incoming.setVolume(0.0);
      _fallbackPlayer = incoming;
      _bindFallbackPlayerListeners(incoming);
    }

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
    final inGain = sin(t * pi * 0.5) * _volume;
    final outGain = cos(t * pi * 0.5) * _volume;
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
    _isCrossfading = false;
    _crossfadeStarted = false;
    _crossfadeProgress = 0.0;
    _disposeOutgoingPlayer(stopFirst: true);
    if (_useJustAudio) {
      unawaited(_justPlayer?.setVolume(_volume).catchError((Object _) {}));
    } else {
      unawaited(_fallbackPlayer?.setVolume(_volume).catchError((Object _) {}));
    }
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
    if (_useJustAudio) {
      unawaited(_justPlayer?.setVolume(_volume).catchError((Object _) {}));
    } else {
      unawaited(_fallbackPlayer?.setVolume(_volume).catchError((Object _) {}));
    }
    if (wasCrossfading) {
      notifyListeners();
    }
  }

  void _onFallbackCompleteEvent() {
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
        await skipNext();
        return;
      }
      if (settings.autoplayEnabled && currentSong != null) {
        final genBefore = _loadGeneration;
        await _appendRadioTracks(currentSong!.videoId);
        if (_disposed || _loadGeneration != genBefore) return;
        if (hasNext) {
          await skipNext();
          return;
        }
      }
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
    if (newQueue != null && newQueue.isNotEmpty) {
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
  }) async {
    if (songs.isEmpty) return;
    final list = List<SongItem>.from(songs);
    if (shuffled) {
      _shuffle = true;
      list.shuffle(Random());
      _currentIndex = 0;
    } else {
      _currentIndex = startIndex.clamp(0, list.length - 1);
    }
    _queue
      ..clear()
      ..addAll(list);
    _syncQueueToHandler();
    await _startCurrentTrack();
  }

  Future<void> startRadio(SongItem song) async {
    _queue
      ..clear()
      ..add(song);
    _currentIndex = 0;
    _syncQueueToHandler();
    await _startCurrentTrack();
    await _appendRadioTracks(song.videoId);
  }

  Future<void> _appendRadioTracks(String videoId) async {
    try {
      final fetcher = debugRadioFetcher;
      final tracks = fetcher != null
          ? await fetcher(videoId)
          : await YtMusicService.instance.getRadioQueue(
              videoId,
              countryCode: settings.countryCode,
            );
      if (_disposed) return;
      final existingIds = _queue.map((s) => s.videoId).toSet();
      final fresh = tracks.where((t) => !existingIds.contains(t.videoId)).toList();
      if (fresh.isNotEmpty) {
        _queue.addAll(fresh);
        notifyListeners();
        _syncQueueToHandler();
        _syncBackgroundNotification();
        unawaited(_prewarmNextTrack(_trackMetadataGen));
      }
    } catch (_) {}
  }

  bool _canRecoverTrack(SongItem? song) {
    if (song == null) return false;
    if (_recoveryAttempts >= _maxRecoveryAttempts) return false;
    final failedInfo = _activeStreamInfo;
    if (failedInfo == null) return false;
    if (!failedInfo.fromCache &&
        failedInfo.clientTag != null &&
        _failedClientsForTrack.contains(failedInfo.clientTag)) {
      return false;
    }
    return true;
  }

  Future<void> _triggerStreamRecovery(SongItem song, int gen) async {
    if (_disposed || gen != _loadGeneration || !_canRecoverTrack(song)) return;
    _recoveryAttempts++;
    final failedInfo = _activeStreamInfo;
    LosslessModuleService.instance.invalidateStreamCache(song.videoId);
    YtMusicService.instance.invalidateStreamCache(song.videoId);
    if (failedInfo != null &&
        !failedInfo.fromCache &&
        failedInfo.clientTag != null) {
      _failedClientsForTrack.add(failedInfo.clientTag!);
    }
    await _startCurrentTrack(
      isRecovery: true,
      excludeClients: Set<String>.unmodifiable(_failedClientsForTrack),
    );
  }

  void _onStreamPlaybackFailure(SongItem? song, int gen) {
    if (_disposed || gen != _loadGeneration || _inStreamSetup) return;
    if (song != null && _canRecoverTrack(song)) {
      unawaited(_triggerStreamRecovery(song, gen));
      return;
    }
    if (_isCrossfading) {
      _cancelCrossfade(stopOutgoing: true);
    }
    _isLoading = false;
    _isPlaying = false;
    final title = song?.title ?? 'track';
    _errorMessage = 'Unable to stream "$title". Tap retry or skip.';
    notifyListeners();
    _syncBackgroundNotification();
  }

  Future<void> _startCurrentTrack({
    bool isRecovery = false,
    bool isCrossfade = false,
    Set<String> excludeClients = const {},
  }) async {
    final song = currentSong;
    if (song == null) return;

    if (!isCrossfade) {
      _cancelCrossfade(stopOutgoing: true);
    }

    final gen = ++_loadGeneration;
    final metaGen = isRecovery ? null : ++_trackMetadataGen;
    if (!isRecovery) {
      _recoveryAttempts = 0;
      _failedClientsForTrack.clear();
      _crossfadeTriggeredGen = -1;
      _autoplayFetchGen = -1;
    }
    _activeStreamInfo = null;
    _inStreamSetup = true;
    _completedGen = -1;
    _pausedByAudioFocus = false;
    _isLoading = true;
    _errorMessage = null;
    _position = Duration.zero;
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
          _inStreamSetup = false;
          _isLoading = false;
          notifyListeners();
          _syncBackgroundNotification();
          if (isCrossfade) {
            _beginCrossfadeRamp(gen, _crossfadeFadeDuration);
          }
          unawaited(
            _justPlayer!.play().catchError((Object _) {
              if (_disposed || gen != _loadGeneration) return;
              if (_isCrossfading) {
                _cancelCrossfade(stopOutgoing: true);
              }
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
        song.videoId,
        quality: settings.audioQuality,
        forceRefresh: isRecovery,
        excludeClients: excludeClients,
      );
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
        await _justPlayer!.setAudioSource(audioSource);
        if (_disposed || gen != _loadGeneration) return;
        _inStreamSetup = false;
        _isLoading = false;
        notifyListeners();
        _syncBackgroundNotification();
        if (isCrossfade) {
          _beginCrossfadeRamp(gen, _crossfadeFadeDuration);
        }
        unawaited(
          _justPlayer!.play().catchError((Object _) {
            _onStreamPlaybackFailure(song, gen);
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
        await _fallbackPlayer!.setSource(
          UrlSource(
            sourceUrl,
            mimeType: useProxy ? null : info.mimeType,
          ),
        );
        if (_disposed || gen != _loadGeneration) return;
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
      if (isCrossfade) {
        _cancelCrossfade(stopOutgoing: true);
      }
      if (_canRecoverTrack(song)) {
        await _triggerStreamRecovery(song, gen);
        return;
      }
      _isLoading = false;
      _isPlaying = false;
      _errorMessage = 'Unable to stream "${song.title}". Tap retry or skip.';
      notifyListeners();
      _syncBackgroundNotification();
    } finally {
      if (gen == _loadGeneration) {
        _inStreamSetup = false;
      }
    }
  }

  Future<void> retryCurrent() async {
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
    final preferred = activeLyricsProvider.supportsSynced
        ? activeLyricsProvider
        : LyricsProviderType.auto;
    final res = await LyricsService.instance.getLyrics(
      song,
      provider: preferred,
      syncedOnly: true,
    );
    if (_disposed || metaGen != _trackMetadataGen) return;
    _lyrics = (res != null && res.hasSynced) ? res : null;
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
    final targetProvider =
        requested.supportsSynced ? requested : LyricsProviderType.auto;
    final res = await LyricsService.instance.getLyrics(
      song,
      provider: targetProvider,
      forceRefresh: forceRefresh,
      syncedOnly: true,
    );
    if (_disposed || metaGen != _trackMetadataGen) return;
    _lyrics = (res != null && res.hasSynced) ? res : null;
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
    if (_isPlaying) {
      _cancelCrossfade(stopOutgoing: true);
      if (_useJustAudio) {
        await _justPlayer?.pause();
      } else {
        await _fallbackPlayer?.pause();
      }
    } else {
      if (_errorMessage != null) {
        await _startCurrentTrack();
      } else if (_useJustAudio) {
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
    }
    _syncBackgroundNotification();
  }

  Future<void> seekTo(Duration target) async {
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
    if (_isCrossfading && _crossfadeStarted) {
      _applyCrossfadeVolumes(_crossfadeProgress);
    } else if (_useJustAudio) {
      await _justPlayer?.setVolume(_volume);
    } else {
      await _fallbackPlayer?.setVolume(_volume);
    }
  }

  Future<void> skipNext() async {
    final nextIdx = _resolveNextIndex();
    if (nextIdx == null) return;
    _currentIndex = nextIdx;
    await _startCurrentTrack();
  }

  Future<void> skipPrevious() async {
    if (_queue.isEmpty) return;
    if (_position.inSeconds > 4) {
      await seekTo(Duration.zero);
      return;
    }
    if (_currentIndex > 0) {
      _currentIndex--;
      await _startCurrentTrack();
    } else {
      await seekTo(Duration.zero);
    }
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    notifyListeners();
  }

  void cycleRepeatMode() {
    final nextIndex = (_repeatMode.index + 1) % DwaniRepeatMode.values.length;
    _repeatMode = DwaniRepeatMode.values[nextIndex];
    notifyListeners();
  }

  void playNextInQueue(SongItem song) {
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    final insertPos = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertPos, song);
    notifyListeners();
    _syncQueueToHandler();
    _syncBackgroundNotification();
    unawaited(_prewarmNextTrack(_trackMetadataGen));
  }

  void addToQueue(SongItem song) {
    if (_queue.isEmpty) {
      playSong(song);
      return;
    }
    _queue.add(song);
    notifyListeners();
    _syncQueueToHandler();
    _syncBackgroundNotification();
    if (_queue.length == _currentIndex + 2) {
      unawaited(_prewarmNextTrack(_trackMetadataGen));
    }
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length || index == _currentIndex) return;
    _queue.removeAt(index);
    if (index < _currentIndex) _currentIndex--;
    notifyListeners();
    _syncQueueToHandler();
    _syncBackgroundNotification();
  }

  void reorderQueue(int oldIndex, int newIndex) {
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

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTicker?.cancel();
    if (duration == null) {
      _sleepRemaining = null;
      notifyListeners();
      return;
    }
    _sleepRemaining = duration;
    notifyListeners();

    _sleepTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_sleepRemaining == null) return;
      final next = _sleepRemaining! - const Duration(seconds: 1);
      if (next <= Duration.zero) {
        _sleepRemaining = null;
        _sleepTicker?.cancel();
      } else {
        _sleepRemaining = next;
      }
      notifyListeners();
    });

    _sleepTimer = Timer(duration, () async {
      _sleepRemaining = null;
      _sleepTicker?.cancel();
      _cancelCrossfade(stopOutgoing: true);
      if (_useJustAudio) {
        await _justPlayer?.pause();
      } else {
        await _fallbackPlayer?.pause();
      }
      notifyListeners();
      _syncBackgroundNotification();
    });
  }

  @override
  void dispose() {
    _disposed = true;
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
    _sleepTimer?.cancel();
    _sleepTicker?.cancel();
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _isCrossfading = false;
    _clearPlayerSubs();
    _disposeOutgoingPlayer(stopFirst: false);
    if (_justPlayer != null &&
        _justPlayer != DwaniAudioHandler.instance?.player) {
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
    final savedCookie = prefs.getString(_keyCookie);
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
      await prefs.setString(_keyCookie, normalized);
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
    await prefs.remove(_keyCookie);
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
      _errorMessage = 'JioSaavn session expired. Please sign in again.';
      notifyListeners();
      return const [];
    } catch (e) {
      _errorMessage = 'Unable to load playlist tracks: $e';
      notifyListeners();
      return const [];
    }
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

      final best = candidates.first;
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
      _errorMessage = 'No matching stream found in Dwani for "${track.title}".';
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

    final savedToken = (prefs.getString(_keyAccessToken) ?? '').trim();
    _accessToken = savedToken.isNotEmpty ? savedToken : null;

    final savedRefresh = (prefs.getString(_keyRefreshToken) ?? '').trim();
    _refreshToken = savedRefresh.isNotEmpty ? savedRefresh : null;
    _expiresAtMs = prefs.getInt(_keyExpiresAtMs) ?? 0;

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

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAccessToken, _accessToken!);
    if (_refreshToken != null && _refreshToken!.isNotEmpty) {
      await prefs.setString(_keyRefreshToken, _refreshToken!);
    } else {
      await prefs.remove(_keyRefreshToken);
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyAccessToken);
    await prefs.remove(_keyRefreshToken);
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
      _errorMessage = 'Could not complete Spotify sign-in: $e';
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
      _errorMessage = 'Could not verify Spotify token: $e';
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

    try {
      final results = await _withValidAccessToken(
        (token) => Future.wait([
          SpotifyService.instance.fetchCurrentUser(token),
          SpotifyService.instance.fetchUserPlaylists(token),
          SpotifyService.instance.fetchSavedTracks(token),
        ]),
      );
      if (_disposed) return;

      _profile = results[0] as SpotifyUserProfile;
      _playlists = results[1] as List<SpotifyPlaylistItem>;
      _likedTracks = results[2] as List<SpotifyTrackItem>;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyProfile, jsonEncode(_profile!.toJson()));
    } on SpotifyAuthExpiredException catch (e) {
      _errorMessage = e.message;
    } catch (e) {
      _errorMessage = 'Could not load Spotify library: $e';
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
      _errorMessage = 'Unable to load playlist tracks: $e';
      notifyListeners();
      return const [];
    }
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
      _errorMessage = 'Spotify search failed: $e';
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

      final best = candidates.first;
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
      _errorMessage = 'No matching stream found in Dwani for "${track.title}".';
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
