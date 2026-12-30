import '../models/music_models.dart';
import 'playlist_import.dart';

/// Weekly re-sync for imported playlists.
///
/// Pure logic only: when a playlist is due, which source tracks are
/// actually new, and how a successful sync merges. Network fetching
/// and matching are injected by the coordinator provider, so a failed
/// fetch/match can never touch the stored playlist — the caller only
/// applies [PlaylistSyncOutcome.updatedPlaylist] on success.

/// Tracks fetched from the source playlist. For YouTube Music the
/// tracks are already playable, so [directSongs] maps sourceId ->
/// song and no matching search is needed.
class PlaylistSyncSource {
  final List<ImportSourceTrack> tracks;
  final Map<String, SongItem> directSongs;

  const PlaylistSyncSource({required this.tracks, this.directSongs = const {}});
}

class PlaylistSyncOutcome {
  final String playlistId;
  final bool success;

  /// The merged playlist to store. Null on failure — the existing
  /// playlist must be left exactly as it was.
  final LocalPlaylist? updatedPlaylist;
  final int added;
  final int unmatched;
  final String message;

  const PlaylistSyncOutcome({
    required this.playlistId,
    required this.success,
    this.updatedPlaylist,
    this.added = 0,
    this.unmatched = 0,
    required this.message,
  });

  factory PlaylistSyncOutcome.failure(String playlistId, String message) =>
      PlaylistSyncOutcome(
        playlistId: playlistId,
        success: false,
        message: message,
      );
}

abstract final class PlaylistAutoSync {
  static const Duration interval = Duration(days: 7);

  /// Due when auto-sync is on for an imported playlist and at least
  /// [interval] has passed since the last successful sync/import.
  /// Unknown last-sync time counts as due (it will stamp on success).
  static bool isDue(LocalPlaylist playlist, DateTime now) {
    if (!playlist.effectiveAutoSync) return false;
    final last = playlist.lastSyncMs;
    if (last == null) return true;
    return now.millisecondsSinceEpoch - last >= interval.inMilliseconds;
  }

  static List<LocalPlaylist> duePlaylists(
    List<LocalPlaylist> playlists,
    DateTime now,
  ) => playlists.where((pl) => isDue(pl, now)).toList();

  /// Human label, e.g. "Last synced today", "Last synced 3d ago",
  /// "Last synced 2w ago", "Never synced".
  static String lastSyncedLabel(LocalPlaylist playlist, DateTime now) {
    final last = playlist.lastSyncMs;
    if (last == null) return 'Never synced';
    final diffMs = now.millisecondsSinceEpoch - last;
    if (diffMs < const Duration(days: 1).inMilliseconds) {
      return 'Last synced today';
    }
    final days = diffMs ~/ const Duration(days: 1).inMilliseconds;
    if (days < 7) return 'Last synced ${days}d ago';
    final weeks = days ~/ 7;
    if (weeks < 5) return 'Last synced ${weeks}w ago';
    final months = days ~/ 30;
    return 'Last synced ${months}mo ago';
  }

  /// Source tracks that are not already in [playlist], by source
  /// track id (and, for direct songs, by videoId). Existing songs are
  /// never re-matched, so a weekly sync only searches for new tracks.
  static List<ImportSourceTrack> newTracks(
    LocalPlaylist playlist,
    PlaylistSyncSource source,
  ) {
    final knownSourceIds = playlist.importTrackSourceIds.values.toSet();
    final knownVideoIds = playlist.songs.map((s) => s.videoId).toSet();
    final seen = <String>{};
    final fresh = <ImportSourceTrack>[];
    for (final track in source.tracks) {
      if (track.sourceId.isEmpty || !seen.add(track.sourceId)) continue;
      if (knownSourceIds.contains(track.sourceId)) continue;
      final direct = source.directSongs[track.sourceId];
      if (direct != null && knownVideoIds.contains(direct.videoId)) {
        continue;
      }
      fresh.add(track);
    }
    return fresh;
  }
}

class PlaylistAutoSyncEngine {
  /// Fetch the current source tracks for [playlist]. Throwing means
  /// failure: the playlist is left untouched.
  final Future<PlaylistSyncSource> Function(LocalPlaylist playlist) fetchSource;

  /// Match one new source track to a playable song, or null when no
  /// confident match exists. Only called for tracks not already in
  /// the playlist.
  final Future<SongItem?> Function(ImportSource source, ImportSourceTrack track)
  matchTrack;

  const PlaylistAutoSyncEngine({
    required this.fetchSource,
    required this.matchTrack,
  });

  /// Sync one playlist. Never throws: failures come back as an
  /// unsuccessful outcome with a user-facing message and no updated
  /// playlist, so the stored playlist (and its last-synced stamp)
  /// stay exactly as they were and the next launch can retry.
  Future<PlaylistSyncOutcome> syncOne(
    LocalPlaylist playlist, {
    required DateTime now,
  }) async {
    final source = ImportSourceLabel.fromKey(playlist.importSource);
    if (!playlist.isImported || source == null) {
      return PlaylistSyncOutcome.failure(
        playlist.id,
        '"${playlist.name}" is not an imported playlist, so it '
        'cannot be synced.',
      );
    }
    try {
      final fetched = await fetchSource(playlist);
      if (fetched.tracks.isEmpty) {
        return PlaylistSyncOutcome.failure(
          playlist.id,
          'Sync failed for "${playlist.name}": the '
          '${source.label} playlist came back empty. '
          'Your playlist was left unchanged.',
        );
      }
      final fresh = PlaylistAutoSync.newTracks(playlist, fetched);
      final entries = <ImportedSongEntry>[];
      var unmatched = 0;
      for (final track in fresh) {
        final direct = fetched.directSongs[track.sourceId];
        if (direct != null) {
          entries.add(ImportedSongEntry(direct, track.sourceId));
          continue;
        }
        SongItem? song;
        try {
          song = await matchTrack(source, track);
        } catch (_) {
          song = null;
        }
        if (song == null || song.videoId.isEmpty) {
          unmatched++;
        } else {
          entries.add(ImportedSongEntry(song, track.sourceId));
        }
      }
      // Existing dedupe: merge only ever appends new songs and keeps
      // the current order; removed source tracks are NOT deleted.
      final merged = PlaylistImportMerge.merge(
        existing: playlist.songs,
        existingSourceIds: playlist.importTrackSourceIds,
        incoming: entries,
      );
      final updated = playlist.copyWith(
        songs: merged.songs,
        importTrackSourceIds: merged.sourceIds,
        lastSyncedAtMs: now.millisecondsSinceEpoch,
      );
      final addedText = merged.added == 0
          ? 'no new songs'
          : '${merged.added} new '
                '${merged.added == 1 ? 'song' : 'songs'} added';
      final unmatchedText = unmatched == 0
          ? ''
          : ' ($unmatched could not be matched)';
      return PlaylistSyncOutcome(
        playlistId: playlist.id,
        success: true,
        updatedPlaylist: updated,
        added: merged.added,
        unmatched: unmatched,
        message: 'Synced "${playlist.name}" — $addedText$unmatchedText.',
      );
    } catch (e) {
      return PlaylistSyncOutcome.failure(
        playlist.id,
        'Sync failed for "${playlist.name}": '
        '${_friendly(e)} Your playlist was left unchanged.',
      );
    }
  }

  static String _friendly(Object e) {
    final text = e.toString().replaceFirst('Exception: ', '').trim();
    if (text.isEmpty) return 'something went wrong.';
    return text.endsWith('.') ? text : '$text.';
  }
}
