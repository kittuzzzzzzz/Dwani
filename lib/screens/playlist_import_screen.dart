import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/jiosaavn_service.dart';
import '../services/playlist_import.dart';
import '../services/spotify_service.dart';
import '../services/ytmusic_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import 'jiosaavn_screen.dart';
import 'spotify_screen.dart';

enum _Stage { pick, matching, review }

class _ImportJob {
  final ImportSource source;
  final String sourcePlaylistId;
  final String defaultName;
  final List<ImportSourceTrack> tracks;

  /// For YouTube Music the tracks are already playable SongItems.
  final Map<int, SongItem> directSongs;

  const _ImportJob({
    required this.source,
    required this.sourcePlaylistId,
    required this.defaultName,
    required this.tracks,
    this.directSongs = const {},
  });
}

/// Cross-source playlist import: pick a Spotify / YouTube Music /
/// JioSaavn playlist, match its tracks to playable Dwani songs, review
/// uncertain matches, save as a local playlist.
class PlaylistImportScreen extends StatefulWidget {
  const PlaylistImportScreen({super.key});

  @override
  State<PlaylistImportScreen> createState() => _PlaylistImportScreenState();
}

class _PlaylistImportScreenState extends State<PlaylistImportScreen> {
  static const _cacheKey = 'dwani_import_match_cache';

  _Stage _stage = _Stage.pick;
  ImportSource _source = ImportSource.spotify;
  final _linkController = TextEditingController();
  final _nameController = TextEditingController();

  bool _loadingSource = false;
  String? _error;
  List<SpotifyPlaylistItem> _spotifyPlaylists = const [];

  _ImportJob? _job;
  List<TrackMatch?> _matches = const [];
  Map<int, SongItem?> _chosen = {};
  int _matchedCount = 0;
  int _searchErrors = 0;
  bool _cancelRequested = false;
  bool _matching = false;
  String _currentTrack = '';
  ImportMatchCache _cache = ImportMatchCache();

  @override
  void initState() {
    super.initState();
    _loadCache();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshSpotify());
  }

  @override
  void dispose() {
    _cancelRequested = true;
    _linkController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    _cache = ImportMatchCache.decode(prefs.getString(_cacheKey));
  }

  Future<void> _saveCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, _cache.encode());
  }

  DwaniSpotifyProvider? get _spotify {
    try {
      return context.read<DwaniSpotifyProvider>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  DwaniJioSaavnProvider? get _jioSaavn {
    try {
      return context.read<DwaniJioSaavnProvider>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _refreshSpotify() async {
    final spotify = _spotify;
    if (spotify == null || !spotify.isSignedIn) return;
    setState(() => _loadingSource = true);
    try {
      final playlists = await spotify.fetchPlaylistsForImport();
      if (mounted) setState(() => _spotifyPlaylists = playlists);
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingSource = false);
    }
  }

  String _friendlyError(Object e) {
    final msg = e.toString().replaceFirst('Exception: ', '');
    if (msg.contains('SocketException') ||
        msg.contains('Failed host lookup') ||
        msg.contains('TimeoutException')) {
      return 'Network problem. Check your connection and try again.';
    }
    return msg;
  }

  // ---------- job starters ----------

  Future<void> _startJob(_ImportJob job) async {
    if (job.tracks.isEmpty) {
      setState(() => _error = 'That playlist has no tracks to import.');
      return;
    }
    _job = job;
    _nameController.text = job.defaultName;
    _matches = List<TrackMatch?>.filled(job.tracks.length, null);
    _chosen = {};
    _matchedCount = 0;
    _searchErrors = 0;
    _cancelRequested = false;
    // Direct (YTM) songs need no matching.
    job.directSongs.forEach((i, song) {
      _matches[i] = TrackMatch(
        source: job.tracks[i],
        candidates: [ScoredCandidate(song, 1)],
        confidence: MatchConfidence.high,
      );
      _chosen[i] = song;
      _matchedCount++;
    });
    setState(() {
      _error = null;
      _stage = _Stage.matching;
    });
    await _runMatching();
  }

  Future<void> _runMatching() async {
    final job = _job;
    if (job == null || _matching) return;
    _matching = true;
    _cancelRequested = false;
    final country = context.read<DwaniSettingsProvider>().countryCode;
    final pending = <int>[
      for (var i = 0; i < job.tracks.length; i++)
        if (_matches[i] == null) i,
    ];
    var cursor = 0;

    Future<void> worker() async {
      while (!_cancelRequested && mounted) {
        if (cursor >= pending.length) return;
        final i = pending[cursor++];
        final track = job.tracks[i];
        if (mounted) setState(() => _currentTrack = track.title);

        final cached = _cache.get(job.source, track.sourceId);
        if (cached != null) {
          _recordMatch(
            i,
            TrackMatch(
              source: track,
              candidates: [ScoredCandidate(cached.song, cached.score)],
              confidence: cached.score >= PlaylistImportMatcher.highThreshold
                  ? MatchConfidence.high
                  : MatchConfidence.medium,
            ),
          );
          continue;
        }
        try {
          final results = await YtMusicService.instance.search(
            track.searchQuery,
            filter: SearchFilter.songs,
            countryCode: country,
          );
          final match =
              PlaylistImportMatcher.match(track, results.songs);
          if (match.isMatched) {
            _cache.put(
              job.source,
              track.sourceId,
              match.best!,
              match.bestScore,
            );
          }
          _recordMatch(i, match);
        } catch (_) {
          _searchErrors++;
          _recordMatch(
            i,
            TrackMatch(
              source: track,
              candidates: const [],
              confidence: MatchConfidence.none,
            ),
          );
        }
      }
    }

    // Small concurrency: fast enough, gentle on the search endpoint.
    await Future.wait([worker(), worker(), worker()]);
    _matching = false;
    unawaited(_saveCache());
    if (!mounted) return;
    setState(() => _stage = _Stage.review);
  }

  void _recordMatch(int i, TrackMatch match) {
    _matches[i] = match;
    _chosen[i] = match.isMatched ? match.best : null;
    _matchedCount++;
    if (mounted) setState(() {});
  }

  int get _pendingCount => _matches.where((m) => m == null).length;

  // ---------- source actions ----------

  Future<void> _importSpotifyPlaylist(SpotifyPlaylistItem pl) async {
    final spotify = _spotify;
    if (spotify == null) return;
    await _guarded(() async {
      final tracks = await spotify.fetchTracksForImport(pl.id);
      await _startJob(_ImportJob(
        source: ImportSource.spotify,
        sourcePlaylistId: pl.id,
        defaultName: pl.name,
        tracks: tracks.map(_fromSpotify).toList(),
      ));
    });
  }

  Future<void> _importSpotifyLiked() async {
    final spotify = _spotify;
    if (spotify == null) return;
    await _guarded(() async {
      final tracks = await spotify.fetchLikedTracksForImport();
      await _startJob(_ImportJob(
        source: ImportSource.spotify,
        sourcePlaylistId: 'liked-songs',
        defaultName: 'Spotify Liked Songs',
        tracks: tracks.map(_fromSpotify).toList(),
      ));
    });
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

  Future<void> _importJioPlaylist(JioSaavnPlaylistItem pl) async {
    final jio = _jioSaavn;
    if (jio == null) return;
    await _guarded(() async {
      final tracks = await jio.fetchPlaylistTracks(pl);
      await _startJob(_ImportJob(
        source: ImportSource.jioSaavn,
        sourcePlaylistId: pl.id,
        defaultName: pl.name,
        tracks: tracks.map(_fromJioSaavn).toList(),
      ));
    });
  }

  Future<void> _importJioLiked() async {
    final jio = _jioSaavn;
    if (jio == null) return;
    await _guarded(() async {
      if (jio.likedTracks.isEmpty) await jio.refreshLibrary();
      await _startJob(_ImportJob(
        source: ImportSource.jioSaavn,
        sourcePlaylistId: 'liked-songs',
        defaultName: 'JioSaavn Liked Songs',
        tracks: jio.likedTracks.map(_fromJioSaavn).toList(),
      ));
    });
  }

  Future<void> _importYtmBrowse(String browseId, String fallbackName) async {
    await _guarded(() async {
      final country = context.read<DwaniSettingsProvider>().countryCode;
      final detail = await YtMusicService.instance
          .getBrowseDetail(browseId, countryCode: country);
      final tracks = <ImportSourceTrack>[];
      final direct = <int, SongItem>{};
      for (var i = 0; i < detail.tracks.length; i++) {
        final s = detail.tracks[i];
        tracks.add(ImportSourceTrack(
          sourceId: s.videoId,
          title: s.title,
          artists: s.artistText,
          album: s.album?.name ?? '',
          durationSeconds: s.durationSeconds,
          imageUrl: s.thumbnailUrl,
        ));
        direct[i] = s;
      }
      await _startJob(_ImportJob(
        source: ImportSource.youtubeMusic,
        sourcePlaylistId: browseId,
        defaultName: detail.title.isEmpty || detail.title == 'Collection'
            ? fallbackName
            : detail.title,
        tracks: tracks,
        directSongs: direct,
      ));
    });
  }

  Future<void> _importFromLink() async {
    final link = _linkController.text.trim();
    if (link.isEmpty) return;
    switch (_source) {
      case ImportSource.spotify:
        final spotify = _spotify;
        if (spotify == null) return;
        await _guarded(() async {
          final result = await spotify.fetchPlaylistByLinkForImport(link);
          await _startJob(_ImportJob(
            source: ImportSource.spotify,
            sourcePlaylistId: result.playlist.id,
            defaultName: result.playlist.name,
            tracks: result.tracks.map(_fromSpotify).toList(),
          ));
        });
      case ImportSource.youtubeMusic:
        final id = PlaylistImportLinks.youTubeMusicPlaylistId(link);
        if (id == null) {
          setState(() => _error =
              'That does not look like a YouTube Music playlist link.');
          return;
        }
        await _importYtmBrowse(
          id.startsWith('VL') ? id : 'VL$id',
          'YouTube Music Playlist',
        );
      case ImportSource.jioSaavn:
        final jio = _jioSaavn;
        if (jio == null) return;
        await _guarded(() async {
          final result = await jio.fetchPlaylistByLinkForImport(link);
          if (result.tracks.isEmpty) {
            throw Exception(
              'No tracks found for that JioSaavn link. '
              'It may be private or unsupported.',
            );
          }
          await _startJob(_ImportJob(
            source: ImportSource.jioSaavn,
            sourcePlaylistId:
                result.playlist?.id ?? PlaylistImportLinks.jioSaavnPlaylistId(link)!,
            defaultName: result.playlist?.name ?? 'JioSaavn Playlist',
            tracks: result.tracks.map(_fromJioSaavn).toList(),
          ));
        });
    }
  }

  Future<void> _guarded(Future<void> Function() fn) async {
    setState(() {
      _loadingSource = true;
      _error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingSource = false);
    }
  }

  Future<void> _save() async {
    final job = _job;
    if (job == null) return;
    final entries = <ImportedSongEntry>[];
    for (var i = 0; i < job.tracks.length; i++) {
      final song = _chosen[i];
      if (song != null) {
        entries.add(ImportedSongEntry(song, job.tracks[i].sourceId));
      }
    }
    if (entries.isEmpty) {
      setState(() => _error = 'No matched songs selected to save.');
      return;
    }
    final library = context.read<DwaniLibraryProvider>();
    final result = await library.saveImportedPlaylist(
      name: _nameController.text,
      source: job.source,
      sourcePlaylistId: job.sourcePlaylistId,
      entries: entries,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.updated
              ? 'Updated "${result.playlist.name}" — '
                  '${result.added} new songs added '
                  '(${result.playlist.songs.length} total).'
              : 'Imported "${result.playlist.name}" — '
                  '${result.playlist.songs.length} songs.',
        ),
      ),
    );
    Navigator.of(context).pop();
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Import Playlist',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: AuroraBackground(
        child: switch (_stage) {
          _Stage.pick => _buildPick(context),
          _Stage.matching => _buildMatching(context),
          _Stage.review => _buildReview(context),
        },
      ),
    );
  }

  Widget _buildPick(BuildContext context) {
    final glass = DwaniGlassTheme.of(context);
    final spotify = maybeWatchSpotify(context);
    final jio = maybeWatchJioSaavn(context);
    final auth = context.watch<DwaniAuthProvider>();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        Text(
          'Bring a playlist from another app. Spotune matches each track '
          'to a playable song and saves it as a local playlist.',
          style: TextStyle(
            color: glass.isDark
                ? Colors.white.withValues(alpha: 0.7)
                : null,
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            for (final s in ImportSource.values)
              ChoiceChip(
                label: Text(s.label),
                selected: _source == s,
                onSelected: (_) => setState(() {
                  _source = s;
                  _error = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        AuroraGlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Import from link',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _linkController,
                decoration: InputDecoration(
                  hintText: switch (_source) {
                    ImportSource.spotify =>
                      'open.spotify.com/playlist/...',
                    ImportSource.youtubeMusic =>
                      'music.youtube.com/playlist?list=...',
                    ImportSource.jioSaavn => 'jiosaavn.com/... playlist link',
                  },
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _loadingSource ? null : _importFromLink,
                icon: const Icon(Icons.link_rounded, size: 18),
                label: const Text('Import from link'),
              ),
              if (_source == ImportSource.spotify &&
                  !(spotify?.isSignedIn ?? false))
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Spotify requires sign-in even for public links.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: Colors.red.shade300)),
        ],
        if (_loadingSource) ...[
          const SizedBox(height: 20),
          const Center(child: CircularProgressIndicator()),
        ],
        const SizedBox(height: 20),
        if (_source == ImportSource.spotify) ...[
          if (!(spotify?.isSignedIn ?? false))
            _signInCard(
              'Sign in with Spotify',
              'Import your playlists and Liked Songs.',
              () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SpotifyScreen()),
              ).then((_) => _refreshSpotify()),
            )
          else ...[
            _sectionTitle('Your Spotify'),
            _sourceTile(
              icon: Icons.favorite_rounded,
              title: 'Liked Songs',
              subtitle: 'Import all your Spotify liked tracks',
              onTap: _importSpotifyLiked,
            ),
            for (final pl in _spotifyPlaylists)
              _sourceTile(
                imageUrl: pl.imageUrl,
                title: pl.name,
                subtitle:
                    '${pl.trackCount} tracks${pl.ownerName.isEmpty ? '' : ' • ${pl.ownerName}'}',
                onTap: () => _importSpotifyPlaylist(pl),
              ),
            if (_spotifyPlaylists.isEmpty && !_loadingSource)
              const Text('No Spotify playlists found.'),
          ],
        ],
        if (_source == ImportSource.jioSaavn) ...[
          if (!(jio?.isSignedIn ?? false))
            _signInCard(
              'Sign in with JioSaavn',
              'Import your playlists and Liked Songs.',
              () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const JioSaavnScreen()),
              ),
            )
          else ...[
            _sectionTitle('Your JioSaavn'),
            _sourceTile(
              icon: Icons.favorite_rounded,
              title: 'Liked Songs',
              subtitle: '${jio!.likedTracks.length} tracks',
              onTap: _importJioLiked,
            ),
            for (final pl in jio.playlists)
              _sourceTile(
                imageUrl: pl.imageUrl,
                title: pl.name,
                subtitle: '${pl.trackCount} tracks',
                onTap: () => _importJioPlaylist(pl),
              ),
          ],
        ],
        if (_source == ImportSource.youtubeMusic) ...[
          _sectionTitle('Your YouTube Music'),
          if (!auth.isSignedIn)
            const Text(
              'Paste a playlist link above, or sign in with YouTube '
              'Music in Library to import your own playlists here.',
            )
          else if (auth.ytmPlaylists.isEmpty)
            const Text('No YouTube Music playlists loaded yet.')
          else
            for (final pl in auth.ytmPlaylists)
              _sourceTile(
                imageUrl: pl.thumbnailUrl,
                title: pl.title,
                subtitle: pl.subtitle,
                onTap: pl.browseId == null
                    ? null
                    : () => _importYtmBrowse(pl.browseId!, pl.title),
              ),
        ],
      ],
    );
  }

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
      );

  Widget _signInCard(String title, String subtitle, VoidCallback onTap) {
    return AuroraGlassCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(subtitle, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
          FilledButton(onPressed: onTap, child: const Text('Sign in')),
        ],
      ),
    );
  }

  Widget _sourceTile({
    IconData? icon,
    String imageUrl = '',
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return AuroraGlassCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: icon != null
            ? Icon(icon, size: 28)
            : ArtworkImage(url: imageUrl, size: 48, borderRadius: 10),
        title: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.download_rounded),
        onTap: _loadingSource ? null : onTap,
      ),
    );
  }

  Widget _buildMatching(BuildContext context) {
    final total = _job?.tracks.length ?? 0;
    final progress = total == 0 ? 0.0 : _matchedCount / total;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_awesome_rounded, size: 44),
            const SizedBox(height: 16),
            Text(
              'Matching songs… $_matchedCount of $total',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _currentTrack,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () => setState(() => _cancelRequested = true),
              child: const Text('Stop matching'),
            ),
            const SizedBox(height: 8),
            const Text(
              'You can review and save what matched so far.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReview(BuildContext context) {
    final job = _job!;
    final library = context.watch<DwaniLibraryProvider>();
    final existing =
        library.findImportedPlaylist(job.source, job.sourcePlaylistId);
    final high = <int>[];
    final medium = <int>[];
    final unmatched = <int>[];
    for (var i = 0; i < _matches.length; i++) {
      final m = _matches[i];
      if (m == null) continue;
      switch (m.confidence) {
        case MatchConfidence.high:
          high.add(i);
        case MatchConfidence.medium:
          medium.add(i);
        case MatchConfidence.none:
          unmatched.add(i);
      }
    }
    final selected = _chosen.values.where((s) => s != null).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        Text(
          '${job.source.label} • ${job.tracks.length} tracks',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          '${high.length} matched • ${medium.length} to review • '
          '${unmatched.length} not found'
          '${_pendingCount > 0 ? ' • $_pendingCount not checked yet' : ''}',
        ),
        if (_searchErrors > 0)
          Text(
            '$_searchErrors searches failed (network) — those tracks '
            'are listed as not found.',
            style: TextStyle(color: Colors.orange.shade300, fontSize: 12),
          ),
        if (existing != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Already imported as "${existing.name}" '
              '(${existing.songs.length} songs). Saving will add only '
              'new songs, no duplicates.',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _nameController,
          decoration: const InputDecoration(
            labelText: 'Playlist name',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: selected == 0 ? null : _save,
          icon: const Icon(Icons.save_rounded, size: 18),
          label: Text(
            existing != null
                ? 'Update playlist ($selected selected)'
                : 'Save playlist ($selected songs)',
          ),
        ),
        if (_pendingCount > 0) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              setState(() => _stage = _Stage.matching);
              _runMatching();
            },
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: Text('Resume matching ($_pendingCount left)'),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: Colors.red.shade300)),
        ],
        if (medium.isNotEmpty) ...[
          const SizedBox(height: 24),
          _sectionTitle('Check these matches'),
          for (final i in medium) _mediumTile(i),
        ],
        if (unmatched.isNotEmpty) ...[
          const SizedBox(height: 24),
          _sectionTitle('Not found'),
          for (final i in unmatched)
            ListTile(
              dense: true,
              leading: const Icon(Icons.search_off_rounded),
              title: Text(job.tracks[i].title,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(job.tracks[i].artists,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        if (high.isNotEmpty) ...[
          const SizedBox(height: 24),
          ExpansionTile(
            title: Text('Matched (${high.length})'),
            children: [
              for (final i in high)
                ListTile(
                  dense: true,
                  leading: ArtworkImage(
                    url: _matches[i]!.best!.thumbnailUrl,
                    size: 40,
                    borderRadius: 8,
                  ),
                  title: Text(_matches[i]!.best!.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_matches[i]!.best!.artistText,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Checkbox(
                    value: _chosen[i] != null,
                    onChanged: (v) => setState(
                      () => _chosen[i] = v == true ? _matches[i]!.best : null,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _mediumTile(int i) {
    final match = _matches[i]!;
    final source = match.source;
    return AuroraGlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${source.title} — ${source.artists}',
            style: const TextStyle(fontWeight: FontWeight.w700),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in match.candidates)
                ChoiceChip(
                  label: Text(
                    '${c.song.title} • ${c.song.artistText} '
                    '(${(c.score * 100).round()}%)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: _chosen[i]?.videoId == c.song.videoId,
                  onSelected: (_) => setState(() => _chosen[i] = c.song),
                ),
              ChoiceChip(
                label: const Text('Skip'),
                selected: _chosen[i] == null,
                onSelected: (_) => setState(() => _chosen[i] = null),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
