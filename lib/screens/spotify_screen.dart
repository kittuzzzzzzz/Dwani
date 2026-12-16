import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/spotify_service.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';

const Color kSpotifyGreen = Color(0xFF1DB954);

DwaniSpotifyProvider? maybeWatchSpotify(BuildContext context) {
  try {
    return context.watch<DwaniSpotifyProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

Future<void> showSpotifyPlaylistSheet(
  BuildContext context,
  SpotifyPlaylistItem playlist,
) async {
  final spotify = context.read<DwaniSpotifyProvider>();
  final dwaniPlayer = context.read<DwaniPlayerProvider>();
  final settings = context.read<DwaniSettingsProvider>();
  final messenger = ScaffoldMessenger.of(context);
  final tracksFuture = spotify.fetchPlaylistTracks(playlist.id);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetCtx) {
      String? loadingTrackId;
      bool startingCollection = false;
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> playFromList(
            List<SpotifyTrackItem> tracks, {
            int startIndex = 0,
            bool shuffle = false,
            String? trackKey,
          }) async {
            setSheetState(() {
              loadingTrackId = trackKey;
              startingCollection = trackKey == null;
            });
            final queued = await spotify.playTracksInDwani(
              tracks,
              dwaniPlayer,
              startIndex: startIndex,
              shuffle: shuffle,
              countryCode: settings.countryCode,
            );
            if (sheetCtx.mounted) {
              setSheetState(() {
                loadingTrackId = null;
                startingCollection = false;
              });
              if (queued > 0) Navigator.pop(sheetCtx);
            }
            if (queued > 0) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    'Playing "${playlist.name}" in Dwani ($queued queued)',
                  ),
                ),
              );
            } else {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    'Could not find playable streams for "${playlist.name}"',
                  ),
                ),
              );
            }
          }

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            minChildSize: 0.45,
            maxChildSize: 0.95,
            builder: (ctx, scrollCtrl) {
              return FutureBuilder<List<SpotifyTrackItem>>(
                future: tracksFuture,
                builder: (context, snap) {
                  final tracks = snap.data ?? const [];
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                        child: Row(
                          children: [
                            ArtworkImage(
                              url: playlist.imageUrl,
                              size: 52,
                              borderRadius: 10,
                              fallbackIcon: Icons.queue_music_rounded,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    playlist.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  Text(
                                    '${tracks.isNotEmpty ? tracks.length : playlist.trackCount} tracks',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            if (tracks.isNotEmpty) ...[
                              IconButton(
                                tooltip: 'Shuffle in Dwani',
                                onPressed: startingCollection
                                    ? null
                                    : () => playFromList(tracks, shuffle: true),
                                icon: const Icon(Icons.shuffle_rounded),
                              ),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: kSpotifyGreen,
                                ),
                                onPressed: startingCollection
                                    ? null
                                    : () => playFromList(tracks),
                                icon: startingCollection
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.play_arrow_rounded),
                                label: const Text('Play'),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      if (snap.connectionState == ConnectionState.waiting)
                        const Expanded(
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (tracks.isEmpty)
                        const Expanded(
                          child: Center(
                            child: Text('No tracks found in this playlist.'),
                          ),
                        )
                      else
                        Expanded(
                          child: ListView.builder(
                            controller: scrollCtrl,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: tracks.length,
                            itemBuilder: (context, idx) {
                              final t = tracks[idx];
                              final key = t.id.isNotEmpty ? t.id : t.uri;
                              return _SpotifyTrackTile(
                                track: t,
                                isLoadingDwani: loadingTrackId == key,
                                onPlayDwani: () => playFromList(
                                  tracks,
                                  startIndex: idx,
                                  trackKey: key,
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          );
        },
      );
    },
  );
}

Future<void> showSpotifyLikedSongsSheet(BuildContext context) async {
  final spotify = context.read<DwaniSpotifyProvider>();
  final dwaniPlayer = context.read<DwaniPlayerProvider>();
  final settings = context.read<DwaniSettingsProvider>();
  final messenger = ScaffoldMessenger.of(context);

  if (spotify.savedTracks.isEmpty && spotify.isSignedIn) {
    await spotify.refreshWebLibrary();
  }
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetCtx) {
      String? loadingTrackId;
      bool startingCollection = false;
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final tracks = spotify.savedTracks;
          Future<void> playLiked({
            int startIndex = 0,
            bool shuffle = false,
            String? trackKey,
          }) async {
            setSheetState(() {
              loadingTrackId = trackKey;
              startingCollection = trackKey == null;
            });
            final queued = await spotify.playLikedSongsInDwani(
              dwaniPlayer,
              startIndex: startIndex,
              shuffle: shuffle,
              countryCode: settings.countryCode,
            );
            if (sheetCtx.mounted) {
              setSheetState(() {
                loadingTrackId = null;
                startingCollection = false;
              });
              if (queued > 0) Navigator.pop(sheetCtx);
            }
            if (queued > 0) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    'Playing Spotify Liked Songs in Dwani ($queued queued)',
                  ),
                ),
              );
            } else {
              messenger.showSnackBar(
                const SnackBar(
                  content: Text(
                    'Could not find playable streams for Liked Songs',
                  ),
                ),
              );
            }
          }

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            minChildSize: 0.45,
            maxChildSize: 0.95,
            builder: (ctx, scrollCtrl) {
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            gradient: const LinearGradient(
                              colors: [Color(0xFF450AF5), Color(0xFF1DB954)],
                            ),
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Spotify Liked Songs',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(ctx)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                '${tracks.length} tracks',
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (tracks.isNotEmpty) ...[
                          IconButton(
                            tooltip: 'Shuffle Liked Songs',
                            onPressed: startingCollection
                                ? null
                                : () => playLiked(shuffle: true),
                            icon: const Icon(Icons.shuffle_rounded),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: kSpotifyGreen,
                            ),
                            onPressed: startingCollection
                                ? null
                                : () => playLiked(),
                            icon: startingCollection
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.play_arrow_rounded),
                            label: const Text('Play'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  if (tracks.isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text('No Spotify Liked Songs found.'),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.builder(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: tracks.length,
                        itemBuilder: (context, idx) {
                          final t = tracks[idx];
                          final key = t.id.isNotEmpty ? t.id : t.uri;
                          return _SpotifyTrackTile(
                            track: t,
                            isLoadingDwani: loadingTrackId == key,
                            onPlayDwani: () => playLiked(
                              startIndex: idx,
                              trackKey: key,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          );
        },
      );
    },
  );
}

class SpotifyScreen extends StatefulWidget {
  final int initialTab;

  const SpotifyScreen({super.key, this.initialTab = 0});

  @override
  State<SpotifyScreen> createState() => _SpotifyScreenState();
}

class _SpotifyScreenState extends State<SpotifyScreen> {
  final TextEditingController _spDcCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  bool _showSetup = false;
  bool _obscureSpDc = true;
  late int _selectedTab;
  String? _loadingTrackId;
  String? _loadingCollectionId;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 2);
    final spotify = context.read<DwaniSpotifyProvider>();
    _spDcCtrl.text = spotify.spDcCookie;
    _showSetup = !spotify.isSignedIn;
    if (spotify.isSignedIn && spotify.playlists.isEmpty) {
      spotify.refreshWebLibrary();
    }
  }

  @override
  void dispose() {
    _spDcCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveCredentials(DwaniSpotifyProvider spotify) async {
    FocusScope.of(context).unfocus();
    await spotify.saveSpDcCookie(_spDcCtrl.text);
    if (!mounted) return;
    _spDcCtrl.text = spotify.spDcCookie;
    final msg = spotify.hasSpDcCookie
        ? 'Spotify sp_dc cookie saved'
        : 'Spotify sp_dc cookie cleared';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  Future<void> _playInDwani(SpotifyTrackItem track) async {
    final spotify = context.read<DwaniSpotifyProvider>();
    final dwaniPlayer = context.read<DwaniPlayerProvider>();
    final settings = context.read<DwaniSettingsProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _loadingTrackId = track.id.isNotEmpty ? track.id : track.uri);
    final played = await spotify.playTrackInDwani(
      track,
      dwaniPlayer,
      countryCode: settings.countryCode,
    );
    if (!mounted) return;
    setState(() => _loadingTrackId = null);

    if (played != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('Playing "${played.title}" in Dwani')),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not find "${track.title}" stream in Dwani'),
        ),
      );
    }
  }

  Future<void> _playPlaylistInDwani(
    SpotifyPlaylistItem playlist, {
    bool shuffle = false,
  }) async {
    final spotify = context.read<DwaniSpotifyProvider>();
    final dwaniPlayer = context.read<DwaniPlayerProvider>();
    final settings = context.read<DwaniSettingsProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _loadingCollectionId = playlist.id);
    final queued = await spotify.playPlaylistInDwani(
      playlist.id,
      dwaniPlayer,
      shuffle: shuffle,
      countryCode: settings.countryCode,
    );
    if (!mounted) return;
    setState(() => _loadingCollectionId = null);

    if (queued > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Playing "${playlist.name}" in Dwani ($queued queued)',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not play "${playlist.name}" in Dwani'),
        ),
      );
    }
  }

  Future<void> _playLikedInDwani({
    int startIndex = 0,
    bool shuffle = false,
    String? loadingKey,
  }) async {
    final spotify = context.read<DwaniSpotifyProvider>();
    final dwaniPlayer = context.read<DwaniPlayerProvider>();
    final settings = context.read<DwaniSettingsProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() {
      if (loadingKey != null) {
        _loadingTrackId = loadingKey;
      } else {
        _loadingCollectionId = '__liked__';
      }
    });
    final queued = await spotify.playLikedSongsInDwani(
      dwaniPlayer,
      startIndex: startIndex,
      shuffle: shuffle,
      countryCode: settings.countryCode,
    );
    if (!mounted) return;
    setState(() {
      _loadingTrackId = null;
      _loadingCollectionId = null;
    });

    if (queued > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Playing Spotify Liked Songs in Dwani ($queued queued)',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not play Spotify Liked Songs in Dwani'),
        ),
      );
    }
  }

  Future<void> _openPlaylistSheet(SpotifyPlaylistItem playlist) =>
      showSpotifyPlaylistSheet(context, playlist);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spotify = context.watch<DwaniSpotifyProvider>();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: kSpotifyGreen.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: kSpotifyGreen.withValues(alpha: 0.36),
                ),
              ),
              child: const Icon(
                Icons.graphic_eq_rounded,
                color: kSpotifyGreen,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            const Text('Spotify'),
          ],
        ),
        actions: [
          AuroraGlassIconButton(
            tooltip: 'Refresh Spotify library',
            icon: Icons.refresh_rounded,
            iconSize: 19,
            onPressed: () async {
              if (spotify.isSignedIn) {
                await spotify.refreshWebLibrary();
              } else if (spotify.hasSpDcCookie) {
                await spotify.authenticateWithSpDc();
              }
            },
          ),
          const SizedBox(width: 8),
          AuroraGlassIconButton(
            tooltip: 'Spotify sp_dc Config',
            icon: _showSetup ? Icons.tune_rounded : Icons.settings_outlined,
            iconSize: 19,
            onPressed: () => setState(() => _showSetup = !_showSetup),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: AuroraBackground(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
            children: [
          if (spotify.errorMessage != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.colorScheme.error.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: theme.colorScheme.error,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      spotify.errorMessage!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: spotify.clearError,
                  ),
                ],
              ),
            ),

          if (_showSetup) _buildSetupCard(theme, spotify),

          _buildConnectionCard(theme, spotify),

          const SizedBox(height: 16),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Playlists')),
              ButtonSegment(value: 1, label: Text('Liked')),
              ButtonSegment(value: 2, label: Text('Search')),
            ],
            selected: {_selectedTab},
            onSelectionChanged: (sel) => setState(() => _selectedTab = sel.first),
          ),
          const SizedBox(height: 14),

          if (_selectedTab == 0) _buildPlaylistsTab(theme, spotify),
          if (_selectedTab == 1) _buildLikedTab(theme, spotify),
          if (_selectedTab == 2) _buildSearchTab(theme, spotify),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSetupCard(ThemeData theme, DwaniSpotifyProvider spotify) {
    return AuroraGlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      borderRadius: 16,
      accentBorderColor: kSpotifyGreen.withValues(alpha: 0.34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cookie_rounded, color: kSpotifyGreen, size: 20),
              const SizedBox(width: 8),
              Text(
                'Spotify sp_dc Session',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Paste your Spotify web sp_dc cookie to sync your playlists, Liked Songs, and Spotify Canvas animated covers.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _spDcCtrl,
            obscureText: _obscureSpDc,
            maxLines: 1,
            decoration: InputDecoration(
              labelText: 'Spotify sp_dc Cookie',
              hintText: 'Paste sp_dc value (or sp_dc=...)',
              helperText:
                  'Enables Web Player auth, library sync, and Spotify Canvas animated covers.',
              helperMaxLines: 2,
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: _obscureSpDc ? 'Show sp_dc' : 'Hide sp_dc',
                    icon: Icon(
                      _obscureSpDc
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded,
                      size: 19,
                    ),
                    onPressed: () =>
                        setState(() => _obscureSpDc = !_obscureSpDc),
                  ),
                  IconButton(
                    tooltip: 'Reset to default sp_dc cookie',
                    icon: const Icon(Icons.restart_alt_rounded, size: 19),
                    onPressed: () {
                      setState(() {
                        _spDcCtrl.text = SpotifyService.defaultSpDcCookie;
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: kSpotifyGreen),
              onPressed: () => _saveCredentials(spotify),
              icon: const Icon(Icons.save_rounded, size: 18),
              label: const Text('Save Credentials'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionCard(ThemeData theme, DwaniSpotifyProvider spotify) {
    final profile = spotify.profile;
    return AuroraGlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      borderRadius: 16,
      accentBorderColor:
          kSpotifyGreen.withValues(alpha: spotify.isSignedIn ? 0.52 : 0.24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (profile != null && profile.avatarUrl.isNotEmpty)
                ArtworkImage(
                  url: profile.avatarUrl,
                  size: 46,
                  circular: true,
                )
              else
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: kSpotifyGreen.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: kSpotifyGreen,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile?.displayName ??
                          (spotify.isSignedIn
                              ? 'Spotify Connected'
                              : 'Connect Spotify'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      spotify.isSignedIn
                          ? 'Web session active • ${spotify.playlists.length} playlists • ${spotify.savedTracks.length} liked'
                          : 'Connect via sp_dc cookie to browse & play Spotify tracks in Dwani',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: spotify.isSignedIn
                            ? kSpotifyGreen
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (spotify.hasSpDcCookie) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            spotify.hasValidSpDcToken
                                ? Icons.verified_rounded
                                : Icons.cookie_outlined,
                            size: 14,
                            color: spotify.hasValidSpDcToken
                                ? kSpotifyGreen
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              spotify.hasValidSpDcToken
                                  ? 'sp_dc session active (Web & Canvas ready)'
                                  : 'sp_dc cookie configured (ready for Canvas & Web)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: spotify.hasValidSpDcToken
                                    ? kSpotifyGreen
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (spotify.isSignedIn)
                TextButton(
                  onPressed: spotify.signOut,
                  child: const Text('Sign Out'),
                ),
            ],
          ),
          if (spotify.hasSpDcCookie) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: kSpotifyGreen),
              onPressed: spotify.isAuthorizing
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final ok = await spotify.authenticateWithSpDc();
                      if (!mounted) return;
                      if (ok) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Connected Spotify via sp_dc'),
                          ),
                        );
                      }
                    },
              icon: spotify.isAuthorizing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.cookie_rounded, size: 18),
              label: Text(
                spotify.hasValidSpDcToken
                    ? 'Refresh sp_dc'
                    : 'Connect with sp_dc',
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPlaylistsTab(ThemeData theme, DwaniSpotifyProvider spotify) {
    if (!spotify.isSignedIn) {
      return const _EmptySpotifyCard(
        icon: Icons.queue_music_rounded,
        title: 'Sign in with Spotify',
        subtitle: 'Authorize Spotify or connect via sp_dc to view your personal playlists and play tracks in Dwani.',
      );
    }
    if (spotify.isLoadingLibrary && spotify.playlists.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (spotify.playlists.isEmpty) {
      return const _EmptySpotifyCard(
        icon: Icons.queue_music_rounded,
        title: 'No playlists found',
        subtitle: 'Tap refresh above to sync your Spotify playlists.',
      );
    }
    return Column(
      children: spotify.playlists
          .map(
            (pl) => Material(
              type: MaterialType.transparency,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ArtworkImage(
                  url: pl.imageUrl,
                  size: 52,
                  borderRadius: 10,
                  fallbackIcon: Icons.queue_music_rounded,
                ),
                title: Text(
                  pl.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${pl.trackCount} tracks${pl.ownerName.isNotEmpty ? ' • ${pl.ownerName}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Play playlist in Dwani',
                      icon: _loadingCollectionId == pl.id
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.play_circle_fill_rounded,
                              color: kSpotifyGreen,
                            ),
                      onPressed: _loadingCollectionId != null
                          ? null
                          : () => _playPlaylistInDwani(pl),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
                onTap: () => _openPlaylistSheet(pl),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildLikedTab(ThemeData theme, DwaniSpotifyProvider spotify) {
    if (!spotify.isSignedIn) {
      return const _EmptySpotifyCard(
        icon: Icons.favorite_outline_rounded,
        title: 'Sign in with Spotify',
        subtitle: 'Authorize Spotify to access and play your Liked Songs.',
      );
    }
    if (spotify.isLoadingLibrary && spotify.savedTracks.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (spotify.savedTracks.isEmpty) {
      return const _EmptySpotifyCard(
        icon: Icons.favorite_outline_rounded,
        title: 'No liked Spotify tracks found',
        subtitle: 'Tap refresh to reload your saved tracks.',
      );
    }
    final isStartingLiked = _loadingCollectionId == '__liked__';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Liked Songs (${spotify.savedTracks.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Shuffle Liked Songs',
                onPressed: isStartingLiked
                    ? null
                    : () => _playLikedInDwani(shuffle: true),
                icon: const Icon(Icons.shuffle_rounded),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: kSpotifyGreen),
                onPressed:
                    isStartingLiked ? null : () => _playLikedInDwani(),
                icon: isStartingLiked
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: const Text('Play All'),
              ),
            ],
          ),
        ),
        for (int i = 0; i < spotify.savedTracks.length; i++)
          _SpotifyTrackTile(
            track: spotify.savedTracks[i],
            isLoadingDwani: _loadingTrackId ==
                (spotify.savedTracks[i].id.isNotEmpty
                    ? spotify.savedTracks[i].id
                    : spotify.savedTracks[i].uri),
            onPlayDwani: () {
              final t = spotify.savedTracks[i];
              _playLikedInDwani(
                startIndex: i,
                loadingKey: t.id.isNotEmpty ? t.id : t.uri,
              );
            },
          ),
      ],
    );
  }

  Widget _buildSearchTab(ThemeData theme, DwaniSpotifyProvider spotify) {
    return Column(
      children: [
        TextField(
          controller: _searchCtrl,
          textInputAction: TextInputAction.search,
          onSubmitted: spotify.searchTracks,
          decoration: InputDecoration(
            hintText: 'Search Spotify tracks...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(
              icon: const Icon(Icons.arrow_forward_rounded),
              onPressed: () => spotify.searchTracks(_searchCtrl.text),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        if (spotify.isSearching)
          const Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(),
          )
        else if (spotify.searchResults.isEmpty)
          _EmptySpotifyCard(
            icon: Icons.search_rounded,
            title: spotify.isSignedIn
                ? 'Search the Spotify catalog'
                : 'Sign in with Spotify to search',
            subtitle:
                'Search tracks from the Spotify catalog and stream them directly in Dwani.',
          )
        else
          ...spotify.searchResults.map(
            (track) => _SpotifyTrackTile(
              track: track,
              isLoadingDwani:
                  _loadingTrackId == (track.id.isNotEmpty ? track.id : track.uri),
              onPlayDwani: () => _playInDwani(track),
            ),
          ),
      ],
    );
  }
}

class _SpotifyTrackTile extends StatelessWidget {
  final SpotifyTrackItem track;
  final bool isLoadingDwani;
  final VoidCallback onPlayDwani;

  const _SpotifyTrackTile({
    required this.track,
    required this.isLoadingDwani,
    required this.onPlayDwani,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: ArtworkImage(
          url: track.imageUrl,
          size: 48,
          borderRadius: 8,
          fallbackIcon: Icons.music_note_rounded,
        ),
        title: Text(
          track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            track.artists,
            if (track.formattedDuration.isNotEmpty) track.formattedDuration,
          ].join(' • '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: isLoadingDwani
            ? const Padding(
                padding: EdgeInsets.all(10),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : IconButton(
                tooltip: 'Play in Dwani',
                icon: const Icon(
                  Icons.play_circle_fill_rounded,
                  color: kSpotifyGreen,
                ),
                onPressed: onPlayDwani,
              ),
        onTap: onPlayDwani,
      ),
    );
  }
}

class _EmptySpotifyCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptySpotifyCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AuroraGlassCard(
      padding: const EdgeInsets.all(20),
      borderRadius: 16,
      child: Column(
        children: [
          Icon(icon, size: 34, color: kSpotifyGreen),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
