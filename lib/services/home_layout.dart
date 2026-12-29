import '../models/music_models.dart';
import 'ai_dj.dart';

/// Home screen layout style. Default is the YouTube Music-style layout
/// (chips, Quick picks, Listen again, shelves); Spotune style is the
/// previous layout, kept as a revert option in Settings.
enum HomeStyle {
  youtubeMusic('YouTube Music style',
      'Mood chips, Quick picks, Listen again and shelves'),
  spotune('Spotune', 'Playlists first, then the feed');

  final String label;
  final String description;
  const HomeStyle(this.label, this.description);

  static HomeStyle fromName(String? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return HomeStyle.youtubeMusic;
  }
}

enum HomeShelfKind { quickPicks, listenAgain, recommended, newReleases, charts, artists, playlists, other }

/// Pure home-layout logic: chip -> AI DJ mood mapping, Quick picks
/// synthesis, and shelf classification. Unit-testable, no I/O.
class HomeLayoutLogic {
  /// Extra chip shown only in YTM style. YTM's mood-chip params for
  /// devotional are not known, so this chip starts an AI DJ devotional
  /// session instead of filtering the feed with invented params.
  static const String devotionalChipLabel = 'Devotional';

  static DjMood? djMoodForChip(String label) {
    switch (label.toLowerCase()) {
      case 'relax':
      case 'sleep':
        return DjMood.chill;
      case 'energize':
      case 'workout':
        return DjMood.energy;
      case 'focus':
      case 'commute':
        return DjMood.focus;
      case 'party':
        return DjMood.party;
      case 'romance':
        return DjMood.romantic;
      case 'sad':
        return DjMood.sad;
      case 'feel good':
        return DjMood.happy;
      case 'devotional':
        return DjMood.devotional;
      default:
        return null;
    }
  }

  static HomeShelfKind shelfKindForTitle(String title) {
    final t = title.toLowerCase();
    if (t.contains('quick pick')) return HomeShelfKind.quickPicks;
    if (t.contains('listen again') || t.contains('recently played')) {
      return HomeShelfKind.listenAgain;
    }
    if (t.contains('new release') || t.contains('new album')) {
      return HomeShelfKind.newReleases;
    }
    if (t.contains('chart') || t.contains('top songs')) {
      return HomeShelfKind.charts;
    }
    if (t.contains('artist')) return HomeShelfKind.artists;
    if (t.contains('playlist') || t.contains('mix')) {
      return HomeShelfKind.playlists;
    }
    if (t.contains('recommend') || t.contains('for you') ||
        t.contains('similar')) {
      return HomeShelfKind.recommended;
    }
    return HomeShelfKind.other;
  }

  /// Quick picks songs: the feed's own quick-picks section first, then
  /// an interleave of history, liked and other feed songs, deduped by
  /// videoId. Guarantees a Quick picks row even when YTM returns no
  /// quick-picks shelf (common signed-out / mood-filtered).
  static List<SongItem> buildQuickPicks({
    required List<HomeSection> feedSections,
    required List<SongItem> history,
    required List<SongItem> liked,
    int limit = 12,
  }) {
    final seen = <String>{};
    final out = <SongItem>[];
    void add(SongItem s) {
      if (out.length < limit && s.videoId.isNotEmpty && seen.add(s.videoId)) {
        out.add(s);
      }
    }

    for (final section in feedSections) {
      if (section.isQuickPicks) section.songs.forEach(add);
    }
    final feedSongs = [
      for (final section in feedSections)
        if (!section.isQuickPicks) ...section.songs,
    ];
    final pools = [history, liked, feedSongs];
    var i = 0;
    while (out.length < limit &&
        pools.any((p) => i < p.length)) {
      for (final pool in pools) {
        if (i < pool.length) add(pool[i]);
      }
      i++;
    }
    return out;
  }

  /// Feed sections in YTM shelf order: quick-picks removed (rendered
  /// separately at the top), the rest in feed order.
  static List<HomeSection> shelfSections(List<HomeSection> feedSections) =>
      feedSections.where((s) => !s.isQuickPicks).toList();
}
