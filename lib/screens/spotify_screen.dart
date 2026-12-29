import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/spotify_service.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import 'spotify_signin_screen.dart';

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
  final tracksFuture = spotify.fetchPlaylistTracks(playlist);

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
                    'Playing "${playlist.name}" in Spotune ($queued queued)',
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
                                tooltip: 'Shuffle in Spotune',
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
                          child: Center(
                            child: CircularProgressIndicator(
                              color: kSpotifyGreen,
                            ),
                          ),
                        )
                      else if (tracks.isEmpty)
                        Expanded(
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                spotify.errorMessage ??
                                    'No tracks found in this playlist.',
                                textAlign: TextAlign.center,
                              ),
                            ),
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
                              return _SpotifyTrackTile(
                                track: t,
                                isLoadingDwani: loadingTrackId == t.id,
                                onPlayDwani: () => playFromList(
                                  tracks,
                                  startIndex: idx,
                                  trackKey: t.id,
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

  if (spotify.likedTracks.isEmpty && spotify.isSignedIn) {
    await spotify.refreshLibrary();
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
          final tracks = spotify.likedTracks;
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
                    'Playing Spotify Liked Songs in Spotune ($queued queued)',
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
                              colors: [Color(0xFF450AF5), kSpotifyGreen],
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
                          return _SpotifyTrackTile(
                            track: t,
                            isLoadingDwani: loadingTrackId == t.id,
                            onPlayDwani: () => playLiked(
                              startIndex: idx,
                              trackKey: t.id,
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
  late int _selectedTab;
  final TextEditingController _searchCtrl = TextEditingController();
  String? _loadingTrackId;
  String? _loadingCollectionId;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 2);
    final spotify = context.read<DwaniSpotifyProvider>();
    if (spotify.isSignedIn &&
        spotify.playlists.isEmpty &&
        spotify.likedTracks.isEmpty &&
        !spotify.isLoadingLibrary) {
      spotify.refreshLibrary();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openSignIn() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const SpotifySignInScreen()),
    );
  }

  Future<void> _showClientIdDialog() async {
    final spotify = context.read<DwaniSpotifyProvider>();
    final controller = TextEditingController(text: spotify.clientId);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Spotify API App Config'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Redirect URI: ${spotify.redirectUri}\nAdd this Redirect URI in your Spotify Developer Dashboard.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Spotify Client ID',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                controller.text = SpotifyService.defaultClientId,
            child: const Text('Reset Default'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kSpotifyGreen),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (saved == null || !mounted) return;
    await spotify.setClientId(saved);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Spotify Client ID set to ${spotify.clientId}'),
      ),
    );
  }

  Future<void> _showPasteTokenDialog() async {
    final controller = TextEditingController();
    final token = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign in with Access Token'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Paste a valid Spotify OAuth access token (Bearer token):',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 3,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'BQ...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kSpotifyGreen),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Sign In'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (token == null || token.isEmpty || !mounted) return;
    final spotify = context.read<DwaniSpotifyProvider>();
    final ok = await spotify.signInWithAccessToken(token);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signed in to Spotify!')),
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
      playlist,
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
            'Playing "${playlist.name}" in Spotune ($queued queued)',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not play "${playlist.name}" in Spotune'),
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
            'Playing Spotify Liked Songs in Spotune ($queued queued)',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not play Spotify Liked Songs in Spotune'),
        ),
      );
    }
  }

  Future<void> _playSearchTrackInDwani(
    List<SpotifyTrackItem> results,
    int index,
  ) async {
    final spotify = context.read<DwaniSpotifyProvider>();
    final dwaniPlayer = context.read<DwaniPlayerProvider>();
    final settings = context.read<DwaniSettingsProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final track = results[index];

    setState(() => _loadingTrackId = track.id);
    final queued = await spotify.playTracksInDwani(
      results,
      dwaniPlayer,
      startIndex: index,
      countryCode: settings.countryCode,
    );
    if (!mounted) return;
    setState(() => _loadingTrackId = null);

    if (queued > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Playing "${track.title}" in Spotune ($queued queued)'),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not play "${track.title}" in Spotune'),
        ),
      );
    }
  }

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
            tooltip: 'Spotify Client ID & Redirect URI',
            icon: Icons.tune_rounded,
            iconSize: 19,
            onPressed: _showClientIdDialog,
          ),
          const SizedBox(width: 8),
          AuroraGlassIconButton(
            tooltip: 'Refresh Spotify library',
            icon: Icons.refresh_rounded,
            iconSize: 19,
            onPressed: () {
              if (spotify.isSignedIn) {
                spotify.refreshLibrary();
              } else {
                _openSignIn();
              }
            },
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color:
                        theme.colorScheme.errorContainer.withValues(alpha: 0.4),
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
                      if (spotify.needsReconnect)
                        TextButton(
                          onPressed: _openSignIn,
                          child: const Text('Reconnect'),
                        ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: spotify.clearError,
                      ),
                    ],
                  ),
                ),
              _buildConnectionCard(theme, spotify),
              const SizedBox(height: 16),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Playlists')),
                  ButtonSegment(value: 1, label: Text('Liked')),
                  ButtonSegment(value: 2, label: Text('Search')),
                ],
                selected: {_selectedTab},
                onSelectionChanged: (sel) =>
                    setState(() => _selectedTab = sel.first),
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

  Widget _buildConnectionCard(
    ThemeData theme,
    DwaniSpotifyProvider spotify,
  ) {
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
                    Icons.graphic_eq_rounded,
                    color: kSpotifyGreen,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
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
                        ),
                        if (profile?.isPremium == true) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: kSpotifyGreen.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'PREMIUM',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: kSpotifyGreen,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      spotify.isSignedIn
                          ? 'OAuth connected • ${spotify.playlists.length} playlists • ${spotify.likedTracks.length} liked'
                          : 'Sign in with Spotify OAuth PKCE to browse & play your playlists, Liked Songs, and search tracks in Spotune',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: spotify.isSignedIn
                            ? kSpotifyGreen
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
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
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: kSpotifyGreen),
                onPressed: spotify.isAuthorizing ? null : _openSignIn,
                icon: spotify.isAuthorizing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login_rounded, size: 18),
                label: Text(
                  spotify.isSignedIn
                      ? 'Switch Account'
                      : 'Sign In with Spotify',
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: spotify.isAuthorizing ? null : _showPasteTokenDialog,
                icon: const Icon(Icons.key_rounded, size: 18),
                label: const Text('Paste Token'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistsTab(
    ThemeData theme,
    DwaniSpotifyProvider spotify,
  ) {
    if (!spotify.isSignedIn) {
      return const _EmptySpotifyCard(
        icon: Icons.queue_music_rounded,
        title: 'Sign in to Spotify',
        subtitle:
            'Connect with Spotify OAuth to view your personal playlists and play tracks in Spotune.',
      );
    }
    if (spotify.isLoadingLibrary && spotify.playlists.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(color: kSpotifyGreen),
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
                      tooltip: 'Play playlist in Spotune',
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
                onTap: () => showSpotifyPlaylistSheet(context, pl),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildLikedTab(
    ThemeData theme,
    DwaniSpotifyProvider spotify,
  ) {
    if (!spotify.isSignedIn) {
      return const _EmptySpotifyCard(
        icon: Icons.favorite_outline_rounded,
        title: 'Sign in to Spotify',
        subtitle: 'Sign in to access and play your Spotify Liked Songs.',
      );
    }
    if (spotify.isLoadingLibrary && spotify.likedTracks.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(color: kSpotifyGreen),
        ),
      );
    }
    if (spotify.likedTracks.isEmpty) {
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
                  'Liked Songs (${spotify.likedTracks.length})',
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
                onPressed: isStartingLiked ? null : () => _playLikedInDwani(),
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
        for (int i = 0; i < spotify.likedTracks.length; i++)
          _SpotifyTrackTile(
            track: spotify.likedTracks[i],
            isLoadingDwani: _loadingTrackId == spotify.likedTracks[i].id,
            onPlayDwani: () => _playLikedInDwani(
              startIndex: i,
              loadingKey: spotify.likedTracks[i].id,
            ),
          ),
      ],
    );
  }

  Widget _buildSearchTab(
    ThemeData theme,
    DwaniSpotifyProvider spotify,
  ) {
    if (!spotify.isSignedIn) {
      return const _EmptySpotifyCard(
        icon: Icons.search_rounded,
        title: 'Sign in to search Spotify',
        subtitle:
            'Connect your Spotify account to search the Spotify catalog and play tracks in Spotune.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onSubmitted: spotify.searchTracks,
                decoration: InputDecoration(
                  hintText: 'Search songs or artists on Spotify…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () {
                            _searchCtrl.clear();
                            spotify.searchTracks('');
                            setState(() {});
                          },
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kSpotifyGreen),
              onPressed: spotify.isSearching
                  ? null
                  : () => spotify.searchTracks(_searchCtrl.text),
              child: const Text('Search'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (spotify.isSearching)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(color: kSpotifyGreen),
            ),
          )
        else if (spotify.searchResults.isEmpty)
          const _EmptySpotifyCard(
            icon: Icons.music_note_rounded,
            title: 'Search Spotify Catalog',
            subtitle:
                'Enter a song or artist above to find Spotify tracks and play them in Spotune.',
          )
        else
          for (int i = 0; i < spotify.searchResults.length; i++)
            _SpotifyTrackTile(
              track: spotify.searchResults[i],
              isLoadingDwani: _loadingTrackId == spotify.searchResults[i].id,
              onPlayDwani: () =>
                  _playSearchTrackInDwani(spotify.searchResults, i),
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
          ].where((e) => e.isNotEmpty).join(' • '),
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
                tooltip: 'Play in Spotune',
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
