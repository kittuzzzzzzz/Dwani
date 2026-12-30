import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../services/jiosaavn_service.dart';
import '../services/playlist_auto_sync.dart';
import '../services/playlist_import.dart';
import '../services/spotify_service.dart';
import '../services/ytmusic_service.dart';
import 'dwani_provider.dart';

/// Coordinates weekly re-sync of imported playlists.
///
/// On app launch, [syncDueOnLaunch] syncs every imported playlist
/// whose auto-sync toggle is on and whose last successful sync was
/// 7+ days ago. [syncNow] is the manual per-playlist action. Only new
/// source tracks are matched/searched; existing songs are deduped by
/// the import merge and never removed. A failure leaves the playlist
/// (and its last-synced stamp) untouched and surfaces [lastMessage].
class DwaniPlaylistAutoSyncProvider extends ChangeNotifier {
  DwaniPlaylistAutoSyncProvider({
    required this.library,
    required this.settings,
    required this.spotify,
    required this.jioSaavn,
    PlaylistAutoSyncEngine? engine,
  }) : _engineOverride = engine;

  final DwaniLibraryProvider library;
  final DwaniSettingsProvider settings;
  final DwaniSpotifyProvider spotify;
  final DwaniJioSaavnProvider jioSaavn;
  final PlaylistAutoSyncEngine? _engineOverride;

  static const _cacheKey = 'dwani_import_match_cache';

  final Set<String> _syncingIds = {};
  bool _launchCheckDone = false;
  String? _lastMessage;
  ImportMatchCache? _cache;

  bool isSyncing(String playlistId) => _syncingIds.contains(playlistId);
  bool get isSyncingAny => _syncingIds.isNotEmpty;

  /// Most recent sync result/failure message, for UI snackbars.
  String? get lastMessage => _lastMessage;

  PlaylistAutoSyncEngine get _engine =>
      _engineOverride ??
      PlaylistAutoSyncEngine(
        fetchSource: _fetchSource,
        matchTrack: _matchTrack,
      );

  /// Launch check: sync due playlists one at a time (gentle on the
  /// source APIs). Runs at most once per app session.
  Future<List<PlaylistSyncOutcome>> syncDueOnLaunch({DateTime? now}) async {
    if (_launchCheckDone) return const [];
    _launchCheckDone = true;
    final due = PlaylistAutoSync.duePlaylists(
      library.playlists,
      now ?? DateTime.now(),
    );
    final outcomes = <PlaylistSyncOutcome>[];
    for (final playlist in due) {
      outcomes.add(await syncNow(playlist.id, now: now));
    }
    return outcomes;
  }

  /// Manual "Sync now" for one playlist, regardless of the toggle or
  /// when it last synced.
  Future<PlaylistSyncOutcome> syncNow(
    String playlistId, {
    DateTime? now,
  }) async {
    final playlist = library.playlists
        .where((p) => p.id == playlistId)
        .firstOrNull;
    if (playlist == null) {
      return PlaylistSyncOutcome.failure(
        playlistId,
        'That playlist no longer exists.',
      );
    }
    if (_syncingIds.contains(playlistId)) {
      return PlaylistSyncOutcome.failure(
        playlistId,
        '"${playlist.name}" is already syncing.',
      );
    }
    _syncingIds.add(playlistId);
    notifyListeners();
    try {
      final outcome = await _engine.syncOne(
        playlist,
        now: now ?? DateTime.now(),
      );
      if (outcome.success && outcome.updatedPlaylist != null) {
        await library.applySyncedPlaylist(outcome.updatedPlaylist!);
      }
      _lastMessage = outcome.message;
      return outcome;
    } finally {
      _syncingIds.remove(playlistId);
      notifyListeners();
    }
  }

  // ---- source fetching ----

  Future<PlaylistSyncSource> _fetchSource(LocalPlaylist playlist) async {
    final source = ImportSourceLabel.fromKey(playlist.importSource);
    final sourceId = playlist.importSourcePlaylistId ?? '';
    switch (source) {
      case ImportSource.spotify:
        final tracks = sourceId == 'liked-songs'
            ? await spotify.fetchLikedTracksForImport()
            : await spotify.fetchTracksForImport(sourceId);
        return PlaylistSyncSource(tracks: tracks.map(_fromSpotify).toList());
      case ImportSource.jioSaavn:
        if (sourceId == 'liked-songs') {
          if (jioSaavn.likedTracks.isEmpty) {
            await jioSaavn.refreshLibrary();
          }
          if (jioSaavn.likedTracks.isEmpty) {
            throw Exception(
              'No JioSaavn Liked Songs loaded. '
              'Sign in to JioSaavn and try again.',
            );
          }
          return PlaylistSyncSource(
            tracks: jioSaavn.likedTracks.map(_fromJioSaavn).toList(),
          );
        }
        final result = await jioSaavn.fetchPlaylistByLinkForImport(sourceId);
        return PlaylistSyncSource(
          tracks: result.tracks.map(_fromJioSaavn).toList(),
        );
      case ImportSource.youtubeMusic:
        final detail = await YtMusicService.instance.getBrowseDetail(
          sourceId,
          countryCode: settings.countryCode,
        );
        final tracks = <ImportSourceTrack>[];
        final direct = <String, SongItem>{};
        for (final song in detail.tracks) {
          tracks.add(
            ImportSourceTrack(
              sourceId: song.videoId,
              title: song.title,
              artists: song.artistText,
              album: song.album?.name ?? '',
              durationSeconds: song.durationSeconds,
              imageUrl: song.thumbnailUrl,
            ),
          );
          direct[song.videoId] = song;
        }
        return PlaylistSyncSource(tracks: tracks, directSongs: direct);
      case null:
        throw Exception('Unknown import source "${playlist.importSource}".');
    }
  }

  ImportSourceTrack _fromSpotify(SpotifyTrackItem t) => ImportSourceTrack(
    sourceId: t.id,
    title: t.title,
    artists: t.artists,
    album: t.albumName,
    durationSeconds: t.durationMs > 0 ? t.durationMs ~/ 1000 : null,
    imageUrl: t.imageUrl,
  );

  ImportSourceTrack _fromJioSaavn(JioSaavnTrackItem t) => ImportSourceTrack(
    sourceId: t.id,
    title: t.title,
    artists: t.artists,
    album: t.album,
    durationSeconds: t.durationSeconds,
    imageUrl: t.imageUrl,
  );

  // ---- matching (new tracks only; engine filters the rest) ----

  Future<SongItem?> _matchTrack(
    ImportSource source,
    ImportSourceTrack track,
  ) async {
    _cache ??= ImportMatchCache.decode(
      (await SharedPreferences.getInstance()).getString(_cacheKey),
    );
    final cached = _cache!.get(source, track.sourceId);
    if (cached != null) return cached.song;
    final results = await YtMusicService.instance.search(
      track.searchQuery,
      filter: SearchFilter.songs,
      countryCode: settings.countryCode,
    );
    final match = PlaylistImportMatcher.match(track, results.songs);
    if (!match.isMatched) return null;
    _cache!.put(source, track.sourceId, match.best!, match.bestScore);
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setString(_cacheKey, _cache!.encode()),
      ),
    );
    return match.best;
  }
}
