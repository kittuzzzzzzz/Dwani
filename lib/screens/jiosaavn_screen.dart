import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/jiosaavn_service.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import 'jiosaavn_signin_screen.dart';

const Color kJioSaavnTeal = Color(0xFF2BC5B4);

DwaniJioSaavnProvider? maybeWatchJioSaavn(BuildContext context) {
  try {
    return context.watch<DwaniJioSaavnProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

Future<void> showJioSaavnPlaylistSheet(
  BuildContext context,
  JioSaavnPlaylistItem playlist,
) async {
  final jioSaavn = context.read<DwaniJioSaavnProvider>();
  final dwaniPlayer = context.read<DwaniPlayerProvider>();
  final settings = context.read<DwaniSettingsProvider>();
  final messenger = ScaffoldMessenger.of(context);
  final tracksFuture = jioSaavn.fetchPlaylistTracks(playlist);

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
            List<JioSaavnTrackItem> tracks, {
            int startIndex = 0,
            bool shuffle = false,
            String? trackKey,
          }) async {
            setSheetState(() {
              loadingTrackId = trackKey;
              startingCollection = trackKey == null;
            });
            final queued = await jioSaavn.playTracksInDwani(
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
              return FutureBuilder<List<JioSaavnTrackItem>>(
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
                                  backgroundColor: kJioSaavnTeal,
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
                              return _JioSaavnTrackTile(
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

Future<void> showJioSaavnLikedSongsSheet(BuildContext context) async {
  final jioSaavn = context.read<DwaniJioSaavnProvider>();
  final dwaniPlayer = context.read<DwaniPlayerProvider>();
  final settings = context.read<DwaniSettingsProvider>();
  final messenger = ScaffoldMessenger.of(context);

  if (jioSaavn.likedTracks.isEmpty && jioSaavn.isSignedIn) {
    await jioSaavn.refreshLibrary();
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
          final tracks = jioSaavn.likedTracks;
          Future<void> playLiked({
            int startIndex = 0,
            bool shuffle = false,
            String? trackKey,
          }) async {
            setSheetState(() {
              loadingTrackId = trackKey;
              startingCollection = trackKey == null;
            });
            final queued = await jioSaavn.playLikedSongsInDwani(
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
                    'Playing JioSaavn Liked Songs in Spotune ($queued queued)',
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
                              colors: [Color(0xFF0E7C7B), kJioSaavnTeal],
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
                                'JioSaavn Liked Songs',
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
                              backgroundColor: kJioSaavnTeal,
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
                        child: Text('No JioSaavn Liked Songs found.'),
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
                          return _JioSaavnTrackTile(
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

class JioSaavnScreen extends StatefulWidget {
  final int initialTab;

  const JioSaavnScreen({super.key, this.initialTab = 0});

  @override
  State<JioSaavnScreen> createState() => _JioSaavnScreenState();
}

class _JioSaavnScreenState extends State<JioSaavnScreen> {
  late int _selectedTab;
  String? _loadingTrackId;
  String? _loadingCollectionId;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 1);
    final jioSaavn = context.read<DwaniJioSaavnProvider>();
    if (jioSaavn.isSignedIn &&
        jioSaavn.playlists.isEmpty &&
        jioSaavn.likedTracks.isEmpty &&
        !jioSaavn.isLoadingLibrary) {
      jioSaavn.refreshLibrary();
    }
  }

  Future<void> _openSignIn() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const JioSaavnSignInScreen()),
    );
  }

  Future<void> _showPasteCookieDialog() async {
    final controller = TextEditingController();
    final cookie = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste JioSaavn Cookie'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Paste your www.jiosaavn.com Cookie header, DevTools "Copy as cURL", JSON cookie export, or cookies.txt:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 3,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'L=...; I=...; user_id=...; or curl ...',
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
            style: FilledButton.styleFrom(backgroundColor: kJioSaavnTeal),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Sign In'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (cookie == null || cookie.isEmpty || !mounted) return;
    final jioSaavn = context.read<DwaniJioSaavnProvider>();
    final ok = await jioSaavn.signInWithCookie(cookie);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signed in to JioSaavn!')),
      );
    }
  }

  Future<void> _playPlaylistInDwani(
    JioSaavnPlaylistItem playlist, {
    bool shuffle = false,
  }) async {
    final jioSaavn = context.read<DwaniJioSaavnProvider>();
    final dwaniPlayer = context.read<DwaniPlayerProvider>();
    final settings = context.read<DwaniSettingsProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _loadingCollectionId = playlist.id);
    final queued = await jioSaavn.playPlaylistInDwani(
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
    final jioSaavn = context.read<DwaniJioSaavnProvider>();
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
    final queued = await jioSaavn.playLikedSongsInDwani(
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
            'Playing JioSaavn Liked Songs in Spotune ($queued queued)',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not play JioSaavn Liked Songs in Spotune'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final jioSaavn = context.watch<DwaniJioSaavnProvider>();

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
                color: kJioSaavnTeal.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: kJioSaavnTeal.withValues(alpha: 0.36),
                ),
              ),
              child: const Icon(
                Icons.music_note_rounded,
                color: kJioSaavnTeal,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            const Text('JioSaavn'),
          ],
        ),
        actions: [
          AuroraGlassIconButton(
            tooltip: 'Refresh JioSaavn library',
            icon: Icons.refresh_rounded,
            iconSize: 19,
            onPressed: () {
              if (jioSaavn.isSignedIn) {
                jioSaavn.refreshLibrary();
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
              if (jioSaavn.errorMessage != null)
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
                          jioSaavn.errorMessage!,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: jioSaavn.clearError,
                      ),
                    ],
                  ),
                ),
              _buildConnectionCard(theme, jioSaavn),
              const SizedBox(height: 16),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Playlists')),
                  ButtonSegment(value: 1, label: Text('Liked')),
                ],
                selected: {_selectedTab},
                onSelectionChanged: (sel) =>
                    setState(() => _selectedTab = sel.first),
              ),
              const SizedBox(height: 14),
              if (_selectedTab == 0) _buildPlaylistsTab(theme, jioSaavn),
              if (_selectedTab == 1) _buildLikedTab(theme, jioSaavn),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConnectionCard(
    ThemeData theme,
    DwaniJioSaavnProvider jioSaavn,
  ) {
    final profile = jioSaavn.profile;
    return AuroraGlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      borderRadius: 16,
      accentBorderColor:
          kJioSaavnTeal.withValues(alpha: jioSaavn.isSignedIn ? 0.52 : 0.24),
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
                    color: kJioSaavnTeal.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: kJioSaavnTeal,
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
                                (jioSaavn.isSignedIn
                                    ? 'JioSaavn Connected'
                                    : 'Connect JioSaavn'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (profile?.isPro == true) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: kJioSaavnTeal.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'PRO',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: kJioSaavnTeal,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      jioSaavn.isSignedIn
                          ? 'Session active • ${jioSaavn.playlists.length} playlists • ${jioSaavn.likedTracks.length} liked'
                          : 'Sign in with your JioSaavn account to browse & play your playlists and Liked Songs in Spotune',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: jioSaavn.isSignedIn
                            ? kJioSaavnTeal
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (jioSaavn.isSignedIn)
                TextButton(
                  onPressed: jioSaavn.signOut,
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
                style: FilledButton.styleFrom(backgroundColor: kJioSaavnTeal),
                onPressed: jioSaavn.isAuthorizing ? null : _openSignIn,
                icon: jioSaavn.isAuthorizing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login_rounded, size: 18),
                label: Text(
                  jioSaavn.isSignedIn
                      ? 'Switch Account'
                      : 'Sign In with JioSaavn',
                ),
              ),
              FilledButton.tonalIcon(
                onPressed:
                    jioSaavn.isAuthorizing ? null : _showPasteCookieDialog,
                icon: const Icon(Icons.key_rounded, size: 18),
                label: const Text('Paste Cookie'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistsTab(
    ThemeData theme,
    DwaniJioSaavnProvider jioSaavn,
  ) {
    if (!jioSaavn.isSignedIn) {
      return const _EmptyJioSaavnCard(
        icon: Icons.queue_music_rounded,
        title: 'Sign in to JioSaavn',
        subtitle:
            'Sign in with your JioSaavn account to view your personal playlists and play tracks in Spotune.',
      );
    }
    if (jioSaavn.isLoadingLibrary && jioSaavn.playlists.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(color: kJioSaavnTeal),
        ),
      );
    }
    if (jioSaavn.playlists.isEmpty) {
      return const _EmptyJioSaavnCard(
        icon: Icons.queue_music_rounded,
        title: 'No playlists found',
        subtitle: 'Tap refresh above to sync your JioSaavn playlists.',
      );
    }
    return Column(
      children: jioSaavn.playlists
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
                              color: kJioSaavnTeal,
                            ),
                      onPressed: _loadingCollectionId != null
                          ? null
                          : () => _playPlaylistInDwani(pl),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
                onTap: () => showJioSaavnPlaylistSheet(context, pl),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildLikedTab(
    ThemeData theme,
    DwaniJioSaavnProvider jioSaavn,
  ) {
    if (!jioSaavn.isSignedIn) {
      return const _EmptyJioSaavnCard(
        icon: Icons.favorite_outline_rounded,
        title: 'Sign in to JioSaavn',
        subtitle: 'Sign in to access and play your JioSaavn Liked Songs.',
      );
    }
    if (jioSaavn.isLoadingLibrary && jioSaavn.likedTracks.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(color: kJioSaavnTeal),
        ),
      );
    }
    if (jioSaavn.likedTracks.isEmpty) {
      return const _EmptyJioSaavnCard(
        icon: Icons.favorite_outline_rounded,
        title: 'No liked JioSaavn tracks found',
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
                  'Liked Songs (${jioSaavn.likedTracks.length})',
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
                style: FilledButton.styleFrom(backgroundColor: kJioSaavnTeal),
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
        for (int i = 0; i < jioSaavn.likedTracks.length; i++)
          _JioSaavnTrackTile(
            track: jioSaavn.likedTracks[i],
            isLoadingDwani: _loadingTrackId == jioSaavn.likedTracks[i].id,
            onPlayDwani: () => _playLikedInDwani(
              startIndex: i,
              loadingKey: jioSaavn.likedTracks[i].id,
            ),
          ),
      ],
    );
  }
}

class _JioSaavnTrackTile extends StatelessWidget {
  final JioSaavnTrackItem track;
  final bool isLoadingDwani;
  final VoidCallback onPlayDwani;

  const _JioSaavnTrackTile({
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
                  color: kJioSaavnTeal,
                ),
                onPressed: onPlayDwani,
              ),
        onTap: onPlayDwani,
      ),
    );
  }
}

class _EmptyJioSaavnCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyJioSaavnCard({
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
          Icon(icon, size: 34, color: kJioSaavnTeal),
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
