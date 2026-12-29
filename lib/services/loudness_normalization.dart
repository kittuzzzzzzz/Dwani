import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How loud normalized playback should sit relative to YouTube's own
/// normalization reference (about -14 LUFS integrated).
///
/// YouTube reports a track's integrated loudness as `loudnessDb`: how many
/// decibels the track sits *above* that reference (positive = louder than
/// reference, negative = quieter). Bringing a track to the reference is
/// therefore a gain of `-loudnessDb` dB; each target shifts that by a fixed
/// offset so the whole library sits a little quieter or louder while the
/// track-to-track balance stays normalized.
enum LoudnessTarget {
  quiet(label: 'Quiet', offsetDb: -3.0),
  balanced(label: 'Balanced', offsetDb: 0.0),
  loud(label: 'Loud', offsetDb: 3.0);

  final String label;

  /// Gain offset relative to the -14 LUFS-ish reference, in decibels.
  final double offsetDb;

  const LoudnessTarget({required this.label, required this.offsetDb});

  static LoudnessTarget fromName(String? name) => LoudnessTarget.values
      .firstWhere((e) => e.name == name, orElse: () => LoudnessTarget.balanced);
}

/// Pure loudness-normalization math. No I/O, no player state, so every
/// rule here is unit-testable and a future file analyzer can feed the same
/// [gainDbFor] entry point with a measured loudness value.
abstract final class LoudnessNormalization {
  /// Loud tracks are attenuated at most this much. Beyond ~12 dB the
  /// metadata is almost certainly wrong (or the track is an outlier the
  /// user probably wants loud), and deep cuts sound broken.
  static const double maxAttenuationDb = -12.0;

  /// Quiet tracks are boosted at most this much. Boosting further risks
  /// clipping on peaks the integrated-loudness figure doesn't describe.
  /// The composed player volume is additionally capped at 1.0, so a boost
  /// only ever fills headroom the user's volume setting left unused.
  static const double maxBoostDb = 6.0;

  /// Sanity bounds for accepting a loudness figure from metadata at all.
  /// Real `loudnessDb` values live roughly in [-20, +15]; anything outside
  /// [-40, +40] is corrupt data, not a quiet/loud track.
  static const double minPlausibleLoudnessDb = -40.0;
  static const double maxPlausibleLoudnessDb = 40.0;

  /// Whether [loudnessDb] is a usable measurement.
  static bool isPlausible(double? loudnessDb) =>
      loudnessDb != null &&
      loudnessDb.isFinite &&
      loudnessDb >= minPlausibleLoudnessDb &&
      loudnessDb <= maxPlausibleLoudnessDb;

  /// Normalization gain in decibels for a track whose integrated loudness
  /// is [loudnessDb] dB above the reference. Returns 0 (no change) when
  /// normalization is off or no usable metadata exists — unknown loudness
  /// is never guessed.
  static double gainDbFor(
    double? loudnessDb, {
    required bool enabled,
    LoudnessTarget target = LoudnessTarget.balanced,
  }) {
    if (!enabled || !isPlausible(loudnessDb)) return 0.0;
    return (-loudnessDb! + target.offsetDb)
        .clamp(maxAttenuationDb, maxBoostDb)
        .toDouble();
  }

  /// Decibels to linear amplitude multiplier.
  static double dbToLinear(double db) => pow(10, db / 20).toDouble();

  /// Linear amplitude multiplier to decibels.
  static double linearToDb(double linear) =>
      linear <= 0 ? double.negativeInfinity : 20 * (log(linear) / ln10);

  /// Normalization multiplier for [loudnessDb]; 1.0 means unchanged.
  static double gainFor(
    double? loudnessDb, {
    required bool enabled,
    LoudnessTarget target = LoudnessTarget.balanced,
  }) => dbToLinear(gainDbFor(loudnessDb, enabled: enabled, target: target));

  /// Composes the full player volume: user volume × sleep fade gain ×
  /// normalization gain, capped at 1.0 so a quiet-track boost can never
  /// push the player past full scale into clipping.
  static double composeVolume({
    required double userVolume,
    required double sleepFadeGain,
    required double normalizationGainDb,
    double alarmFadeGain = 1.0,
  }) {
    final composed =
        userVolume *
        sleepFadeGain *
        alarmFadeGain *
        dbToLinear(normalizationGainDb);
    if (!composed.isFinite) return 0.0;
    return composed.clamp(0.0, 1.0).toDouble();
  }

  /// Parses a loudness figure out of loosely-typed metadata (number or
  /// numeric string, optionally suffixed like "-3.2 dB" / "-3.2 LUFS").
  /// Returns null for anything unusable.
  static double? parseLoudnessDb(Object? raw) {
    double? value;
    if (raw is num) {
      value = raw.toDouble();
    } else if (raw is String) {
      final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(raw.trim());
      value = match == null ? null : double.tryParse(match.group(0)!);
    }
    return isPlausible(value) ? value : null;
  }
}

/// Remembers loudness learned during stream resolution, keyed by song id,
/// so downloaded/offline plays and repeat plays normalize from the first
/// second instead of waiting for a fresh stream resolve.
///
/// Bounded (oldest entries evicted), persisted as one JSON map in
/// SharedPreferences, and decoded entry-by-entry so one corrupt value can
/// never wipe the cache or crash startup.
class LoudnessCache {
  static const String prefsKey = 'dwani_loudness_cache';
  static const int maxEntries = 500;

  // Insertion-ordered (Dart maps preserve it): first key is the oldest.
  final Map<String, double> _bySongId = {};
  bool _loaded = false;
  Future<void>? _loadFuture;

  int get length => _bySongId.length;
  bool get isLoaded => _loaded;

  double? operator [](String songId) => _bySongId[songId];

  Future<void> load() {
    if (_loaded) return Future.value();
    return _loadFuture ??= _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final id = entry.key.toString();
            final value = LoudnessNormalization.parseLoudnessDb(entry.value);
            if (id.isNotEmpty && value != null) {
              _bySongId[id] = value;
            }
          }
          _evictOverflow();
        }
      }
    } catch (_) {
      // Corrupt cache is disposable: start empty, never crash startup.
      _bySongId.clear();
    }
    _loaded = true;
  }

  /// Records [loudnessDb] for [songId] and persists. Implausible values
  /// and empty ids are ignored. Returns true when the stored value
  /// actually changed.
  Future<bool> remember(String songId, double? loudnessDb) async {
    if (songId.isEmpty || !LoudnessNormalization.isPlausible(loudnessDb)) {
      return false;
    }
    await load();
    if (_bySongId[songId] == loudnessDb) return false;
    // Re-insert so refreshed entries count as newest for eviction.
    _bySongId.remove(songId);
    _bySongId[songId] = loudnessDb!;
    _evictOverflow();
    await _persist();
    return true;
  }

  void _evictOverflow() {
    while (_bySongId.length > maxEntries) {
      _bySongId.remove(_bySongId.keys.first);
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, jsonEncode(_bySongId));
    } catch (_) {
      // Losing the cache write only costs re-learning loudness later.
    }
  }

  @visibleForTesting
  void debugSeed(Map<String, double> entries) {
    _bySongId
      ..clear()
      ..addAll(entries);
    _loaded = true;
  }
}
