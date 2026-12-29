import 'dart:convert';

import '../models/music_models.dart';
import 'audio_pipeline.dart';

/// Per-artist (and, when track metadata carries it, per-genre) EQ
/// memory: remember the equalizer setup for an artist and re-apply
/// it automatically when one of their songs starts.
///
/// Track metadata in Spotune usually has no genre — [SongItem.genre]
/// is only populated when a source provides one — so in practice
/// memory is per artist, and the UI labels it that way. Genre
/// entries are supported for songs that do carry a genre and are
/// used as a fallback when the artist has no entry of their own.

enum EqMemoryKind {
  artist('Artist'),
  genre('Genre');

  final String label;
  const EqMemoryKind(this.label);

  static EqMemoryKind fromName(String? name) => EqMemoryKind.values
      .firstWhere((k) => k.name == name, orElse: () => EqMemoryKind.artist);
}

/// Normalizes an artist/genre name for matching: case-insensitive,
/// whitespace-collapsed, curly apostrophes folded. Deliberately
/// conservative — "A. R. Rahman" and "AR Rahman" stay distinct
/// rather than risk merging two different artists.
String normalizeEqMemoryName(String name) {
  return name
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ');
}

/// The primary (first credited) artist of [song], or null when the
/// track has no usable artist credit. Featured artists are ignored:
/// memory follows the headline artist.
String? primaryArtistName(SongItem song) {
  for (final artist in song.artists) {
    final name = artist.name.trim();
    if (name.isNotEmpty && normalizeEqMemoryName(name) != 'unknown artist') {
      return name;
    }
  }
  return null;
}

class EqMemoryEntry {
  final EqMemoryKind kind;

  /// Name as shown in the UI (original casing).
  final String displayName;
  final EqPreset preset;

  /// Custom gains (dB) at [EqPreset.canonicalFrequencies]; used
  /// when [preset] is [EqPreset.custom].
  final List<double> customEqGainsDb;

  /// Whether the equalizer was on. Remembering "EQ off for this
  /// artist" is a valid memory.
  final bool equalizerEnabled;
  final int updatedAtMs;

  const EqMemoryEntry({
    required this.kind,
    required this.displayName,
    required this.preset,
    this.customEqGainsDb = const [0, 0, 0, 0, 0],
    this.equalizerEnabled = true,
    this.updatedAtMs = 0,
  });

  String get key => '${kind.name}:${normalizeEqMemoryName(displayName)}';

  /// Short human summary, e.g. "Artist · Malayalam Melody".
  String get summary =>
      '${kind.label} · ${equalizerEnabled ? preset.label : 'EQ off'}';

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'name': displayName,
        'preset': preset.name,
        'gains': customEqGainsDb,
        'eqEnabled': equalizerEnabled,
        'updatedAtMs': updatedAtMs,
      };

  static EqMemoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = (raw['name'] as String?)?.trim() ?? '';
    if (name.isEmpty) return null;
    final gainsRaw = raw['gains'];
    final gains = (gainsRaw is List && gainsRaw.length == 5)
        ? gainsRaw
            .map<double>(
                (e) => e is num ? e.toDouble().clamp(-15, 15).toDouble() : 0)
            .toList()
        : const <double>[0, 0, 0, 0, 0];
    return EqMemoryEntry(
      kind: EqMemoryKind.fromName(raw['kind'] as String?),
      displayName: name,
      preset: EqPreset.fromName(raw['preset'] as String?),
      customEqGainsDb: gains,
      equalizerEnabled: raw['eqEnabled'] as bool? ?? true,
      updatedAtMs: (raw['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EqMemoryEntry &&
      other.kind == kind &&
      other.displayName == displayName &&
      other.preset == preset &&
      other.equalizerEnabled == equalizerEnabled &&
      other.updatedAtMs == updatedAtMs &&
      other.customEqGainsDb.length == customEqGainsDb.length &&
      List.generate(customEqGainsDb.length,
              (i) => other.customEqGainsDb[i] == customEqGainsDb[i])
          .every((e) => e);

  @override
  int get hashCode => Object.hash(kind, displayName, preset,
      equalizerEnabled, updatedAtMs, Object.hashAll(customEqGainsDb));
}

/// Pure list logic for EQ memory entries, kept separate from
/// settings persistence so it is directly unit-testable.
class EqMemoryStore {
  /// Hard cap so the remembered list (and its prefs payload) stays
  /// bounded; the least-recently-updated entries fall off.
  static const int maxEntries = 200;

  static List<EqMemoryEntry> decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final byKey = <String, EqMemoryEntry>{};
        for (final item in decoded) {
          final entry = EqMemoryEntry.fromJson(item);
          if (entry != null) byKey[entry.key] = entry;
        }
        return sorted(byKey.values);
      }
    } catch (_) {
      // Corrupt memory must never break startup; start empty.
    }
    return const [];
  }

  static String encode(List<EqMemoryEntry> entries) =>
      jsonEncode(entries.map((e) => e.toJson()).toList());

  static List<EqMemoryEntry> sorted(Iterable<EqMemoryEntry> entries) {
    final list = List<EqMemoryEntry>.of(entries);
    list.sort((a, b) {
      final byKind = a.kind.index.compareTo(b.kind.index);
      if (byKind != 0) return byKind;
      return normalizeEqMemoryName(a.displayName)
          .compareTo(normalizeEqMemoryName(b.displayName));
    });
    return list;
  }

  /// Inserts or replaces [entry] (matched by key), evicting the
  /// least-recently-updated entries beyond [maxEntries].
  static List<EqMemoryEntry> upsert(
      List<EqMemoryEntry> entries, EqMemoryEntry entry) {
    final byKey = {for (final e in entries) e.key: e};
    byKey[entry.key] = entry;
    var list = byKey.values.toList();
    if (list.length > maxEntries) {
      list.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      list = list.take(maxEntries).toList();
    }
    return sorted(list);
  }

  /// The entry that should apply to [song]: the primary artist's
  /// entry wins; a genre entry is the fallback when the song
  /// carries genre metadata and the artist has none.
  static EqMemoryEntry? lookup(List<EqMemoryEntry> entries, SongItem song) {
    final artist = primaryArtistName(song);
    if (artist != null) {
      final key = 'artist:${normalizeEqMemoryName(artist)}';
      for (final entry in entries) {
        if (entry.key == key) return entry;
      }
    }
    final genre = song.genre?.trim() ?? '';
    if (genre.isNotEmpty) {
      final key = 'genre:${normalizeEqMemoryName(genre)}';
      for (final entry in entries) {
        if (entry.key == key) return entry;
      }
    }
    return null;
  }
}
