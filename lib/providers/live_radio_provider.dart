import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/live_radio.dart';

/// Browse/search state plus persisted favorites and recently played
/// stations for Live Radio. Playback itself lives in
/// DwaniPlayerProvider so radio shares the one audio pipeline
/// (background playback, notification, EQ, sleep timer).
class DwaniLiveRadioProvider extends ChangeNotifier {
  DwaniLiveRadioProvider({RadioBrowserClient? client})
    : _client = client ?? RadioBrowserClient();

  static const _keyFavorites = 'dwani_live_radio_favorites';
  static const _keyRecents = 'dwani_live_radio_recents';
  static const int maxRecents = 20;

  final RadioBrowserClient _client;
  RadioBrowserClient get client => _client;

  bool _loaded = false;
  bool _isLoadingHome = false;
  bool _isSearching = false;
  String? _homeError;
  String? _searchError;
  bool _usingFallback = false;
  bool _disposed = false;

  List<RadioStation> _malayalam = const [];
  List<RadioStation> _india = const [];
  List<RadioStation> _searchResults = const [];
  String _searchQuery = '';
  List<RadioStation> _favorites = const [];
  List<RadioStation> _recents = const [];

  bool get isLoadingHome => _isLoadingHome;
  bool get isSearching => _isSearching;
  String? get homeError => _homeError;
  String? get searchError => _searchError;

  /// True when the directory was unreachable and the sections show
  /// the small built-in fallback list instead (labeled in the UI).
  bool get usingFallback => _usingFallback;
  List<RadioStation> get malayalamStations => _malayalam;
  List<RadioStation> get indianStations => _india;
  List<RadioStation> get searchResults => _searchResults;
  String get searchQuery => _searchQuery;
  List<RadioStation> get favorites => List.unmodifiable(_favorites);
  List<RadioStation> get recents => List.unmodifiable(_recents);

  bool isFavorite(RadioStation station) =>
      _favorites.any((s) => s.id == station.id);

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _favorites = _decode(prefs.getString(_keyFavorites));
      _recents = _decode(prefs.getString(_keyRecents));
      notifyListeners();
    } catch (_) {
      // Corrupt radio prefs must never break startup.
    }
  }

  static List<RadioStation> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => RadioStation.fromJson(e.cast<String, dynamic>()))
          .where((s) => s.streamUrls.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _keyFavorites,
        jsonEncode(_favorites.map((s) => s.toJson()).toList()),
      );
      await prefs.setString(
        _keyRecents,
        jsonEncode(_recents.map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// Malayalam FM first, then popular Indian stations. If every
  /// mirror fails, both sections fall back to the labeled built-in
  /// list rather than an empty screen.
  Future<void> loadHome({bool force = false}) async {
    await load();
    if (_isLoadingHome) return;
    if (!force && (_malayalam.isNotEmpty || _india.isNotEmpty)) return;
    _isLoadingHome = true;
    _homeError = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        _client.malayalamStations(),
        _client.popularIndianStations(),
      ]);
      _malayalam = results[0];
      _india = results[1]
          .where((s) => !_malayalam.any((m) => m.id == s.id))
          .toList(growable: false);
      _usingFallback = false;
    } catch (e) {
      _malayalam = curatedFallbackStations
          .where((s) => s.language == 'malayalam')
          .toList(growable: false);
      _india = curatedFallbackStations
          .where((s) => s.language != 'malayalam')
          .toList(growable: false);
      _usingFallback = true;
      _homeError = e is RadioBrowserException
          ? e.message
          : 'Could not load live radio stations.';
    } finally {
      _isLoadingHome = false;
      notifyListeners();
    }
  }

  Future<void> search(
    String query, {
    RadioSearchField field = RadioSearchField.name,
  }) async {
    final q = query.trim();
    _searchQuery = q;
    if (q.isEmpty) {
      _searchResults = const [];
      _searchError = null;
      _isSearching = false;
      notifyListeners();
      return;
    }
    _isSearching = true;
    _searchError = null;
    notifyListeners();
    try {
      final results = await _client.search(q, field: field);
      // A newer search may have superseded this one.
      if (_searchQuery != q) return;
      _searchResults = results;
    } catch (e) {
      if (_searchQuery != q) return;
      _searchResults = const [];
      _searchError = e is RadioBrowserException
          ? e.message
          : 'Station search failed. Try again.';
    } finally {
      if (_searchQuery == q) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  void clearSearch() {
    _searchQuery = '';
    _searchResults = const [];
    _searchError = null;
    _isSearching = false;
    notifyListeners();
  }

  Future<void> toggleFavorite(RadioStation station) async {
    await load();
    if (isFavorite(station)) {
      _favorites = _favorites.where((s) => s.id != station.id).toList();
    } else {
      _favorites = [station, ..._favorites];
    }
    notifyListeners();
    await _persist();
  }

  /// Records a station the user actually started, most recent first.
  Future<void> recordRecent(RadioStation station) async {
    await load();
    _recents = [
      station,
      ..._recents.where((s) => s.id != station.id),
    ].take(maxRecents).toList(growable: false);
    notifyListeners();
    await _persist();
  }

  Future<void> clearRecents() async {
    _recents = const [];
    notifyListeners();
    await _persist();
  }

  @override
  void dispose() {
    _disposed = true;
    _client.close();
    super.dispose();
  }
}
