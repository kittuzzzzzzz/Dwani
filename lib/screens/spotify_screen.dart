import 'package:flutter/services.dart';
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
                            if (spotify.isConnected &&
                                playlist.uri.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Play in Spotify App',
                                onPressed: () {
                                  Navigator.pop(sheetCtx);
                                  spotify.playSpotifyUri(playlist.uri);
                                },
                                icon: const Icon(
                                  Icons.cast_rounded,
                                  color: kSpotifyGreen,
                                ),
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
                                canUseRemote: spotify.isConnected,
                                isLoadingDwani: loadingTrackId == key,
                                onPlaySpotify: t.uri.isEmpty
                                    ? null
                                    : () => spotify.playSpotifyUri(t.uri),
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
                            canUseRemote: spotify.isConnected,
                            isLoadingDwani: loadingTrackId == key,
                            onPlaySpotify: t.uri.isEmpty
                                ? null
                                : () => spotify.playSpotifyUri(t.uri),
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
  final TextEditingController _clientIdCtrl = TextEditingController();
  final TextEditingController _redirectCtrl = TextEditingController();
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
    _selectedTab = widget.initialTab.clamp(0, 3);
    final spotify = context.read<DwaniSpotifyProvider>();
    _clientIdCtrl.text = spotify.clientId;
    _redirectCtrl.text = spotify.redirectUri;
    _spDcCtrl.text = spotify.spDcCookie;
    _showSetup = !spotify.hasClientId;
    if (spotify.isSignedIn && spotify.playlists.isEmpty) {
      spotify.refreshWebLibrary();
    }
    spotify.refreshEnvironmentStatus();
  }

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    _redirectCtrl.dispose();
    _spDcCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatMs(int ms) {
    if (ms <= 0) return '0:00';
    final total = ms ~/ 1000;
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _copyText(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied $label: $value')),
    );
  }

  Future<void> _saveCredentials(DwaniSpotifyProvider spotify) async {
    FocusScope.of(context).unfocus();
    await spotify.saveConfig(
      clientId: _clientIdCtrl.text,
      redirectUri: _redirectCtrl.text,
      spDcCookie: _spDcCtrl.text,
    );
    if (!mounted) return;
    _spDcCtrl.text = spotify.spDcCookie;
    if (spotify.hasClientId) {
      setState(() => _showSetup = false);
    }
    final msg = spotify.hasClientId
        ? 'Spotify SDK credentials saved'
        : (spotify.hasSpDcCookie
            ? 'Spotify sp_dc cookie saved'
            : 'Spotify credentials cleared');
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

  Future<void> _openRemoteChildrenSheet(SpotifyRemoteItem item) async {
    final spotify = context.read<DwaniSpotifyProvider>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          builder: (ctx, scrollCtrl) {
            return FutureBuilder<List<SpotifyRemoteItem>>(
              future: spotify.loadRemoteChildren(item.uri),
              builder: (context, snap) {
                final children = snap.data ?? const [];
                return Column(
                  children: [
                    ListTile(
                      title: Text(
                        item.title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: item.subtitle.isNotEmpty
                          ? Text(item.subtitle)
                          : null,
                      trailing: item.playable
                          ? FilledButton.tonalIcon(
                              onPressed: () {
                                Navigator.pop(sheetCtx);
                                spotify.playSpotifyUri(item.uri);
                              },
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Play'),
                            )
                          : null,
                    ),
                    const Divider(height: 1),
                    if (snap.connectionState == ConnectionState.waiting)
                      const Expanded(
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (children.isEmpty)
                      const Expanded(
                        child: Center(child: Text('No items available.')),
                      )
                    else
                      Expanded(
                        child: ListView.builder(
                          controller: scrollCtrl,
                          itemCount: children.length,
                          itemBuilder: (context, idx) {
                            final c = children[idx];
                            return ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0x221DB954),
                                child: Icon(
                                  Icons.music_note_rounded,
                                  color: kSpotifyGreen,
                                ),
                              ),
                              title: Text(
                                c.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: c.subtitle.isNotEmpty
                                  ? Text(
                                      c.subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  : null,
                              trailing: c.playable
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.play_circle_fill_rounded,
                                        color: kSpotifyGreen,
                                      ),
                                      onPressed: () {
                                        Navigator.pop(sheetCtx);
                                        spotify.playSpotifyUri(c.uri);
                                      },
                                    )
                                  : null,
                              onTap: c.playable
                                  ? () {
                                      Navigator.pop(sheetCtx);
                                      spotify.playSpotifyUri(c.uri);
                                    }
                                  : null,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spotify = context.watch<DwaniSpotifyProvider>();
    final playerState = spotify.playerState;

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
            const Text('Spotify SDK'),
          ],
        ),
        actions: [
          AuroraGlassIconButton(
            tooltip: 'Refresh Spotify status',
            icon: Icons.refresh_rounded,
            iconSize: 19,
            onPressed: () async {
              await spotify.refreshEnvironmentStatus();
              if (spotify.hasValidToken) {
                await spotify.refreshWebLibrary();
              }
            },
          ),
          const SizedBox(width: 8),
          AuroraGlassIconButton(
            tooltip: 'Spotify Developer Config',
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

          if (spotify.isConnected && playerState != null)
            _buildRemotePlayerCard(theme, spotify, playerState),

          const SizedBox(height: 16),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Remote')),
              ButtonSegment(value: 1, label: Text('Playlists')),
              ButtonSegment(value: 2, label: Text('Liked')),
              ButtonSegment(value: 3, label: Text('Search')),
            ],
            selected: {_selectedTab},
            onSelectionChanged: (sel) => setState(() => _selectedTab = sel.first),
          ),
          const SizedBox(height: 14),

          if (_selectedTab == 0) _buildRemoteTab(theme, spotify),
          if (_selectedTab == 1) _buildPlaylistsTab(theme, spotify),
          if (_selectedTab == 2) _buildLikedTab(theme, spotify),
          if (_selectedTab == 3) _buildSearchTab(theme, spotify),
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
              const Icon(Icons.key_rounded, color: kSpotifyGreen, size: 20),
              const SizedBox(width: 8),
              Text(
                'Spotify Developer Credentials',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Register an app at developer.spotify.com with your Android package, signing SHA-1, and redirect URI below.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _clientIdCtrl,
            decoration: const InputDecoration(
              labelText: 'Spotify Client ID',
              hintText: 'Paste 32-character Client ID',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _redirectCtrl,
            decoration: const InputDecoration(
              labelText: 'Redirect URI',
              hintText: SpotifyService.defaultRedirectUri,
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.copy_rounded, size: 15),
                label: const Text(SpotifyService.defaultRedirectUri),
                onPressed: () => _copyText(
                  'Redirect URI',
                  SpotifyService.defaultRedirectUri,
                ),
              ),
              ActionChip(
                avatar: const Icon(Icons.copy_rounded, size: 15),
                label: const Text(SpotifyService.androidPackageName),
                onPressed: () => _copyText(
                  'Android Package',
                  SpotifyService.androidPackageName,
                ),
              ),
            ],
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
          kSpotifyGreen.withValues(alpha: spotify.isConnected ? 0.52 : 0.24),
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
                      !spotify.androidSupported
                          ? 'Spotify App Remote requires Android; Web API & Play in Dwani remain available'
                          : spotify.isConnected
                              ? 'App Remote connected${spotify.canPlayOnDemand ? ' • Premium On-Demand' : ' • Remote Control'}'
                              : spotify.isSpotifyInstalled
                                  ? 'Spotify app detected on this device'
                                  : 'Spotify app not installed — install Spotify for App Remote',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: spotify.isConnected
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
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: kSpotifyGreen),
                onPressed: spotify.isAuthorizing
                    ? null
                    : () => spotify.authorize(),
                icon: spotify.isAuthorizing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login_rounded, size: 18),
                label: Text(
                  spotify.isSignedIn
                      ? 'Refresh Spotify Login'
                      : 'Sign In with Spotify',
                ),
              ),
              if (spotify.hasSpDcCookie)
                FilledButton.tonalIcon(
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
                  icon: const Icon(Icons.cookie_rounded, size: 18),
                  label: Text(
                    spotify.hasValidSpDcToken
                        ? 'Refresh sp_dc'
                        : 'Connect with sp_dc',
                  ),
                ),
              if (spotify.isConnected)
                OutlinedButton.icon(
                  onPressed: spotify.disconnectAppRemote,
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                  label: const Text('Disconnect Remote'),
                )
              else
                FilledButton.tonalIcon(
                  onPressed: spotify.isConnecting
                      ? null
                      : () => spotify.connectAppRemote(),
                  icon: spotify.isConnecting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cast_connected_rounded, size: 18),
                  label: const Text('Connect App Remote'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRemotePlayerCard(
    ThemeData theme,
    DwaniSpotifyProvider spotify,
    SpotifyPlayerState state,
  ) {
    final maxMs = state.durationMs > 0 ? state.durationMs.toDouble() : 1.0;
    final posMs = state.positionMs.toDouble().clamp(0.0, maxMs);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            kSpotifyGreen.withValues(alpha: 0.22),
            theme.cardColor,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kSpotifyGreen.withValues(alpha: 0.4)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: spotify.currentArtBytes != null
                    ? Image.memory(
                        spotify.currentArtBytes!,
                        width: 58,
                        height: 58,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: 58,
                        height: 58,
                        color: kSpotifyGreen.withValues(alpha: 0.16),
                        child: const Icon(
                          Icons.album_rounded,
                          color: kSpotifyGreen,
                          size: 30,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.trackName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      state.artistName.isNotEmpty
                          ? state.artistName
                          : state.albumName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Play in Dwani instead',
                icon: const Icon(Icons.headphones_rounded),
                onPressed: state.trackName == 'Not Playing'
                    ? null
                    : () => _playInDwani(
                          SpotifyTrackItem(
                            id: state.trackUri,
                            uri: state.trackUri,
                            title: state.trackName,
                            artists: state.artistName,
                            albumName: state.albumName,
                            durationMs: state.durationMs,
                          ),
                        ),
              ),
            ],
          ),
          Slider(
            value: posMs,
            max: maxMs,
            activeColor: kSpotifyGreen,
            onChanged: state.durationMs > 0
                ? (v) => spotify.seekTo(Duration(milliseconds: v.round()))
                : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatMs(state.positionMs),
                  style: theme.textTheme.labelSmall,
                ),
                Text(
                  _formatMs(state.durationMs),
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: 'Shuffle',
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: state.isShuffling
                      ? kSpotifyGreen
                      : theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: spotify.toggleShuffle,
              ),
              IconButton(
                tooltip: 'Previous',
                icon: const Icon(Icons.skip_previous_rounded, size: 30),
                onPressed: spotify.skipPrevious,
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: kSpotifyGreen,
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(14),
                ),
                onPressed: spotify.togglePlayPause,
                child: Icon(
                  state.isPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  size: 28,
                ),
              ),
              IconButton(
                tooltip: 'Next',
                icon: const Icon(Icons.skip_next_rounded, size: 30),
                onPressed: spotify.skipNext,
              ),
              IconButton(
                tooltip: 'Repeat (${state.repeatMode})',
                icon: Icon(
                  state.repeatMode == 'one'
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  color: state.repeatMode != 'off'
                      ? kSpotifyGreen
                      : theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: spotify.toggleRepeat,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRemoteTab(ThemeData theme, DwaniSpotifyProvider spotify) {
    if (!spotify.isConnected) {
      return _EmptySpotifyCard(
        icon: Icons.cast_rounded,
        title: 'Spotify App Remote not connected',
        subtitle:
            'Save your Spotify Client ID above and tap "Connect App Remote" to browse Spotify recommendations and control the Spotify Android app.',
      );
    }
    if (spotify.recommendedItems.isEmpty) {
      return _EmptySpotifyCard(
        icon: Icons.explore_outlined,
        title: 'No recommended items loaded',
        subtitle: 'Tap refresh to fetch recommended shelves from Spotify App Remote.',
      );
    }
    return Column(
      children: spotify.recommendedItems
          .map(
            (item) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x221DB954),
                  child: Icon(Icons.library_music_rounded, color: kSpotifyGreen),
                ),
                title: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: item.subtitle.isNotEmpty
                    ? Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.hasChildren)
                      IconButton(
                        tooltip: 'Browse items',
                        icon: const Icon(Icons.chevron_right_rounded),
                        onPressed: () => _openRemoteChildrenSheet(item),
                      ),
                    if (item.playable)
                      IconButton(
                        tooltip: 'Play in Spotify',
                        icon: const Icon(
                          Icons.play_circle_fill_rounded,
                          color: kSpotifyGreen,
                        ),
                        onPressed: () => spotify.playSpotifyUri(item.uri),
                      ),
                  ],
                ),
                onTap: item.hasChildren
                    ? () => _openRemoteChildrenSheet(item)
                    : (item.playable
                        ? () => spotify.playSpotifyUri(item.uri)
                        : null),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildPlaylistsTab(ThemeData theme, DwaniSpotifyProvider spotify) {
    if (!spotify.isSignedIn) {
      return const _EmptySpotifyCard(
        icon: Icons.queue_music_rounded,
        title: 'Sign in with Spotify',
        subtitle: 'Authorize Spotify to view your personal playlists and play tracks in Spotify or Dwani.',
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
            canUseRemote: spotify.isConnected,
            isLoadingDwani: _loadingTrackId ==
                (spotify.savedTracks[i].id.isNotEmpty
                    ? spotify.savedTracks[i].id
                    : spotify.savedTracks[i].uri),
            onPlaySpotify: spotify.savedTracks[i].uri.isEmpty
                ? null
                : () => spotify.playSpotifyUri(spotify.savedTracks[i].uri),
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
                'Search tracks and play them via Spotify App Remote or stream directly in Dwani.',
          )
        else
          ...spotify.searchResults.map(
            (track) => _SpotifyTrackTile(
              track: track,
              canUseRemote: spotify.isConnected,
              isLoadingDwani:
                  _loadingTrackId == (track.id.isNotEmpty ? track.id : track.uri),
              onPlaySpotify: track.uri.isEmpty
                  ? null
                  : () => spotify.playSpotifyUri(track.uri),
              onPlayDwani: () => _playInDwani(track),
            ),
          ),
      ],
    );
  }
}

class _SpotifyTrackTile extends StatelessWidget {
  final SpotifyTrackItem track;
  final bool canUseRemote;
  final bool isLoadingDwani;
  final VoidCallback? onPlaySpotify;
  final VoidCallback onPlayDwani;

  const _SpotifyTrackTile({
    required this.track,
    required this.canUseRemote,
    required this.isLoadingDwani,
    required this.onPlaySpotify,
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
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canUseRemote && onPlaySpotify != null)
              IconButton(
                tooltip: 'Play in Spotify',
                icon: const Icon(
                  Icons.play_circle_fill_rounded,
                  color: kSpotifyGreen,
                ),
                onPressed: onPlaySpotify,
              ),
            if (isLoadingDwani)
              const Padding(
                padding: EdgeInsets.all(10),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                tooltip: 'Play in Dwani',
                icon: const Icon(Icons.headphones_rounded),
                onPressed: onPlayDwani,
              ),
          ],
        ),
        onTap: (canUseRemote && onPlaySpotify != null)
            ? onPlaySpotify
            : onPlayDwani,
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
