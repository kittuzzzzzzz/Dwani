import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../services/ai_dj.dart';
import '../services/daily_mix.dart';
import '../services/ytmusic_service.dart';
import 'dwani_provider.dart';

/// What the provider asks discovery for. Injectable so tests never
/// touch the network.
class DailyMixFetchRequest {
  final DjMood mood;
  final List<String> queries;
  final SongItem? radioSeed;
  final bool isNewUser;

  const DailyMixFetchRequest({
    required this.mood,
    required this.queries,
    required this.radioSeed,
    required this.isNewUser,
  });
}

typedef DailyMixDiscoveryFetcher = Future<List<SongItem>> Function(
  DailyMixFetchRequest request,
);

/// Owns today's Daily Mix: restore, generate once per calendar day,
/// manual refresh, and persistence.
///
/// Persisted keys (task contract): `dwani_daily_mix_date` +
/// `dwani_daily_mix_song_ids`, plus the full song JSON (discovery
/// songs are not in the library, so ids alone could not restore
/// them), yesterday's ids for freshness, and small metadata.
class DwaniDailyMixProvider extends ChangeNotifier {
  DwaniDailyMixProvider({
    required this.settings,
    required this.library,
    this.smartDownloads,
    this._isOfflineOverride,
    this._discoveryFetcher,
    DateTime Function()? nowOverride,
  }) : _now = nowOverride ?? DateTime.now;

  final DwaniSettingsProvider settings;
  final DwaniLibraryProvider library;
  final DwaniSmartDownloadsProvider? smartDownloads;
  final bool Function()? _isOfflineOverride;
  final DailyMixDiscoveryFetcher? _discoveryFetcher;
  final DateTime Function() _now;

  static const keyDate = 'dwani_daily_mix_date';
  static const keySongIds = 'dwani_daily_mix_song_ids';
  static const keySongs = 'dwani_daily_mix_songs';
  static const keyYesterdayIds = 'dwani_daily_mix_yesterday_ids';
  static const keyMeta = 'dwani_daily_mix_meta';

  DailyMixSnapshot? _snapshot;

  /// In-memory offline variant shown while offline when today's
  /// persisted mix is a streaming one. Never persisted, so going
  /// back online restores the canonical mix untouched.
  DailyMixSnapshot? _offlineOverride;
  bool _building = false;
  Future<bool>? _buildingFuture;
  bool _loaded = false;
  String? _error;
  Set<String> _yesterdayIds = {};

  DailyMixSnapshot? get snapshot => _offlineOverride ?? _snapshot;
  List<SongItem> get songs => snapshot?.songs ?? const [];
  bool get isBuilding => _building;
  bool get isLoaded => _loaded;
  String? get error => _error;
  bool get isOfflineNow =>
      _isOfflineOverride?.call() ?? smartDownloads?.isOffline ?? false;
  bool get hasTodayMix =>
      snapshot != null && !DailyMixLogic.isStale(snapshot, _now());

  String get dateLabel {
    final at = _now();
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${weekdays[at.weekday - 1]} ${at.day} ${months[at.month - 1]}';
  }

  String get subtitle {
    final mix = snapshot;
    if (_building && mix == null) return 'Making today\'s mix…';
    if (mix == null) {
      return _error ?? 'A fresh mix every morning';
    }
    final parts = <String>[
      dateLabel,
      '${mix.songs.length} songs',
      if (mix.isOffline)
        'Offline • downloads'
      else if (mix.isPopularFallback)
        'Popular Malayalam & charts'
      else
        '${mix.mood.label} mood',
    ];
    return parts.join(' • ');
  }

  /// Restore the persisted mix. Generation for a stale day runs
  /// unawaited so app startup is never blocked on the network; the
  /// home card also calls [ensureToday] when it appears.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _yesterdayIds = (prefs.getStringList(keyYesterdayIds) ?? const [])
          .toSet();
      final songs = _decodeSongs(prefs.getString(keySongs));
      Map<String, dynamic>? meta;
      final metaRaw = prefs.getString(keyMeta);
      if (metaRaw != null && metaRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(metaRaw);
          if (decoded is Map) meta = Map<String, dynamic>.from(decoded);
        } catch (_) {}
      }
      _snapshot = DailyMixSnapshot.tryRestore(
        dateKey: prefs.getString(keyDate),
        songs: songs,
        meta: meta,
      );
    } catch (_) {
      _snapshot = null;
    }
    _loaded = true;
    notifyListeners();
    if (DailyMixLogic.isStale(_snapshot, _now())) {
      unawaited(ensureToday());
    }
  }

  List<SongItem> _decodeSongs(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final out = <SongItem>[];
      for (final entry in decoded) {
        try {
          if (entry is Map) {
            final song = SongItem.fromJson(Map<String, dynamic>.from(entry));
            if (song.videoId.isNotEmpty) out.add(song);
          }
        } catch (_) {
          // One corrupt entry must not wipe the whole mix.
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Make sure today's mix exists. Same-day calls are no-ops
  /// (deterministic list); [force] is the manual refresh button.
  Future<bool> ensureToday({bool force = false}) {
    // Concurrent callers (load + home card + screen) share the
    // in-flight generation instead of racing or returning early.
    final inFlight = _buildingFuture;
    if (inFlight != null) return inFlight;
    final future = _ensureToday(force: force);
    _buildingFuture = future;
    return future.whenComplete(() {
      if (identical(_buildingFuture, future)) _buildingFuture = null;
    });
  }

  Future<bool> _ensureToday({bool force = false}) async {
    final now = _now();
    final offline = isOfflineNow;

    if (!force && !DailyMixLogic.isStale(_snapshot, now)) {
      // Today's canonical mix exists. While offline, swap in a
      // downloads-only variant in memory if we have downloads and
      // the canonical mix is a streaming one.
      if (offline &&
          _snapshot != null &&
          !_snapshot!.isOffline &&
          library.downloadedSongs.isNotEmpty) {
        _offlineOverride = _build(
          offline: true,
          nonce: _snapshot!.refreshNonce,
        );
        notifyListeners();
      } else if (!offline && _offlineOverride != null) {
        _offlineOverride = null;
        notifyListeners();
      }
      return snapshot != null && songs.isNotEmpty;
    }

    _building = true;
    _error = null;
    notifyListeners();
    try {
      final previous = _snapshot;
      final nonce = force ? (previous?.refreshNonce ?? 0) + 1 : 0;
      // Freshness pool: a manual refresh avoids the mix it replaces;
      // a new day avoids the last persisted mix.
      final avoid = <String>{
        ..._yesterdayIds,
        if (previous != null) ...previous.songIds,
      };

      List<SongItem> discovery = const [];
      if (!offline) {
        discovery = await _fetchDiscovery(now);
      }
      final mix = _build(
        offline: offline,
        nonce: nonce,
        discovery: discovery,
        avoidIds: avoid,
      );
      if (mix.songs.isEmpty) {
        _error = offline
            ? 'You are offline and have no downloads for today\'s mix.'
            : 'Could not make today\'s mix. Check your connection '
                  'and try refresh.';
        // Do not persist an empty day: retrying later (back online,
        // downloads added) should still generate today's mix.
        return false;
      }
      _yesterdayIds = avoid;
      _snapshot = mix;
      _offlineOverride = null;
      await _persist(mix);
      return true;
    } catch (_) {
      _error = 'Could not make today\'s mix. Try refresh.';
      return false;
    } finally {
      _building = false;
      notifyListeners();
    }
  }

  Future<bool> refresh() => ensureToday(force: true);

  DailyMixSnapshot _build({
    required bool offline,
    required int nonce,
    List<SongItem> discovery = const [],
    Set<String>? avoidIds,
  }) {
    return DailyMixLogic.build(
      now: _now(),
      likedSongs: library.likedSongs,
      history: library.history,
      playCounts: library.playCounts,
      playEvents: library.playEvents,
      knownSongs: library.knownSongs,
      discovery: discovery,
      downloads: library.downloadedSongs,
      offline: offline,
      yesterdayIds: avoidIds ?? _yesterdayIds,
      refreshNonce: nonce,
    );
  }

  Future<List<SongItem>> _fetchDiscovery(DateTime now) async {
    final isNewUser =
        library.likedSongs.isEmpty &&
        library.history.isEmpty &&
        library.playCounts.isEmpty;
    final taste = DjTasteProfile.fromLibrary(
      likedSongs: library.likedSongs,
      history: library.history,
      playCounts: library.playCounts,
      playEvents: library.playEvents,
      knownSongs: library.knownSongs,
    );
    final mood = DailyMixLogic.moodOfDay(now);
    // Rotate the anchor artist by day so discovery queries vary.
    final topArtists = taste.topArtists;
    final rotated = topArtists.isEmpty
        ? topArtists
        : [
            topArtists[now.day % topArtists.length],
            ...topArtists.where(
              (a) => a != topArtists[now.day % topArtists.length],
            ),
          ];
    final queries = DailyMixLogic.discoveryQueries(
      mood: mood,
      isNewUser: isNewUser,
      malayalamWeight: DailyMixLogic.malayalamShare([
        ...library.likedSongs,
        ...library.history,
      ]),
      topArtists: rotated,
    );
    SongItem? seed;
    for (final s in [...library.likedSongs, ...library.history]) {
      if (taste.artistWeight(s.artistText) >= 3) {
        seed = s;
        break;
      }
    }
    seed ??= library.likedSongs.firstOrNull ?? library.history.firstOrNull;

    final request = DailyMixFetchRequest(
      mood: mood,
      queries: queries,
      radioSeed: seed,
      isNewUser: isNewUser,
    );
    final fetcher = _discoveryFetcher;
    if (fetcher != null) return fetcher(request);
    return _defaultDiscovery(request);
  }

  /// YTM search (mood/popular queries) + radio seeded from taste;
  /// new users also get the country chart. Every leg fails soft.
  Future<List<SongItem>> _defaultDiscovery(DailyMixFetchRequest request) async {
    final found = <SongItem>[];
    Future<void> search(String query) async {
      try {
        final results = await YtMusicService.instance.search(
          query,
          filter: SearchFilter.songs,
          countryCode: settings.countryCode,
        );
        found.addAll(results.songs);
      } catch (_) {}
    }

    Future<void> radio() async {
      final seed = request.radioSeed;
      if (seed == null) return;
      try {
        found.addAll(
          await YtMusicService.instance.getRadioQueue(
            seed.videoId,
            countryCode: settings.countryCode,
          ),
        );
      } catch (_) {}
    }

    Future<void> charts() async {
      try {
        final chart = await YtMusicService.instance.getCharts(
          countryCode: settings.countryCode,
        );
        if (chart != null) found.addAll(chart.topSongs);
      } catch (_) {}
    }

    await Future.wait([
      for (final q in request.queries.take(3)) search(q),
      radio(),
      if (request.isNewUser) charts(),
    ]);
    return found;
  }

  Future<void> _persist(DailyMixSnapshot mix) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(keyDate, mix.dateKey);
      await prefs.setStringList(keySongIds, mix.songIds);
      await prefs.setString(
        keySongs,
        jsonEncode(mix.songs.map((s) => s.toJson()).toList()),
      );
      await prefs.setStringList(keyYesterdayIds, _yesterdayIds.toList());
      await prefs.setString(keyMeta, jsonEncode(mix.toMetaJson()));
    } catch (_) {
      // A failed persist only means tomorrow regenerates; the
      // in-memory mix for today is unaffected.
    }
  }

  /// Save today's mix as a normal local playlist. Returns the
  /// playlist name, or null when there is nothing to save.
  Future<String?> saveAsPlaylist() async {
    final mix = snapshot;
    if (mix == null || mix.songs.isEmpty) return null;
    final name = 'Daily Mix • $dateLabel';
    final playlist = await library.createPlaylist(name);
    await library.addSongsToPlaylist(playlist.id, mix.songs);
    return name;
  }
}
