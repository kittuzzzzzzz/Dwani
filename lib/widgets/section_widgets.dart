import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../screens/detail_screens.dart';
import '../screens/spotify_screen.dart';
import '../theme/dwani_theme.dart';
import 'artwork_image.dart';
import 'song_tile.dart';

DwaniAuthProvider? _maybeWatchAuth(BuildContext context) {
  try {
    return context.watch<DwaniAuthProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

class HomePlaylistsSection extends StatelessWidget {
  const HomePlaylistsSection({super.key});

  Future<void> _showCreatePlaylist(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _CreatePlaylistDialog(),
    );
    if (name != null && name.isNotEmpty && context.mounted) {
      await context.read<DwaniLibraryProvider>().createPlaylist(name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final library = context.watch<DwaniLibraryProvider>();
    final auth = _maybeWatchAuth(context);
    final spotify = maybeWatchSpotify(context);

    final tiles = <Widget>[];
    final seenBrowseIds = <String>{};

    for (final pl in library.playlists) {
      final idx = tiles.length;
      tiles.add(
        _HomeCardTile(
          title: pl.name,
          subtitle:
              '${pl.songs.length} ${pl.songs.length == 1 ? 'track' : 'tracks'}',
          thumbnailUrl: pl.songs.isNotEmpty ? pl.songs.first.thumbnailUrl : '',
          isCircular: false,
          cyberIndex: idx,
          fallbackIcon: Icons.queue_music_rounded,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CollectionDetailScreen.playlist(
                  playlistId: pl.id,
                ),
              ),
            );
          },
        ),
      );
    }

    if (library.likedSongs.isNotEmpty) {
      final idx = tiles.length;
      tiles.add(
        _HomeCardTile(
          title: 'Liked Songs',
          subtitle:
              '${library.likedSongs.length} ${library.likedSongs.length == 1 ? 'track' : 'tracks'}',
          thumbnailUrl: library.likedSongs.first.thumbnailUrl,
          isCircular: false,
          cyberIndex: idx,
          fallbackIcon: Icons.favorite_rounded,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CollectionDetailScreen.local(
                  title: 'Liked Songs',
                  subtitle: '${library.likedSongs.length} favorite tracks',
                  songs: library.likedSongs,
                ),
              ),
            );
          },
        ),
      );
    }

    if (library.replayMix.isNotEmpty) {
      final idx = tiles.length;
      tiles.add(
        _HomeCardTile(
          title: 'Replay Mix',
          subtitle: '${library.replayMix.length} top tracks',
          thumbnailUrl: library.replayMix.first.thumbnailUrl,
          isCircular: false,
          cyberIndex: idx,
          fallbackIcon: Icons.auto_awesome_rounded,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CollectionDetailScreen.local(
                  title: 'Replay Mix',
                  subtitle: 'Your most played songs on Dwani',
                  songs: library.replayMix,
                ),
              ),
            );
          },
        ),
      );
    }

    for (final saved in library.savedCollections) {
      if (saved.type != HomeCardType.playlist || saved.browseId == null) {
        continue;
      }
      seenBrowseIds.add(saved.browseId!);
      final idx = tiles.length;
      tiles.add(
        _HomeCardTile(
          title: saved.title,
          subtitle:
              saved.subtitle.isNotEmpty ? saved.subtitle : 'Saved playlist',
          thumbnailUrl: saved.thumbnailUrl,
          isCircular: false,
          cyberIndex: idx,
          fallbackIcon: Icons.queue_music_rounded,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CollectionDetailScreen.remote(
                  browseId: saved.browseId!,
                  title: saved.title,
                  subtitle: saved.subtitle,
                  thumbnailUrl: saved.thumbnailUrl,
                ),
              ),
            );
          },
        ),
      );
    }

    if (auth != null && auth.isSignedIn) {
      for (final pl in auth.ytmPlaylists) {
        if (pl.browseId == null || !seenBrowseIds.add(pl.browseId!)) continue;
        final idx = tiles.length;
        tiles.add(
          _HomeCardTile(
            title: pl.title,
            subtitle:
                pl.subtitle.isNotEmpty ? pl.subtitle : 'YouTube Music',
            thumbnailUrl: pl.thumbnailUrl,
            isCircular: false,
            cyberIndex: idx,
            fallbackIcon: Icons.queue_music_rounded,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CollectionDetailScreen.remote(
                    browseId: pl.browseId!,
                    title: pl.title,
                    subtitle: pl.subtitle,
                    thumbnailUrl: pl.thumbnailUrl,
                  ),
                ),
              );
            },
          ),
        );
      }
    }

    if (spotify != null &&
        spotify.isSignedIn &&
        spotify.savedTracks.isNotEmpty) {
      final idx = tiles.length;
      tiles.add(
        _HomeCardTile(
          title: 'Spotify Liked Songs',
          subtitle: 'Spotify • ${spotify.savedTracks.length} tracks',
          thumbnailUrl: spotify.savedTracks.first.imageUrl,
          isCircular: false,
          cyberIndex: idx,
          fallbackIcon: Icons.favorite_rounded,
          onTap: () => showSpotifyLikedSongsSheet(context),
        ),
      );
    }

    if (spotify != null && spotify.playlists.isNotEmpty) {
      for (final sp in spotify.playlists) {
        final idx = tiles.length;
        tiles.add(
          _HomeCardTile(
            title: sp.name,
            subtitle: 'Spotify • ${sp.trackCount} tracks',
            thumbnailUrl: sp.imageUrl,
            isCircular: false,
            cyberIndex: idx,
            fallbackIcon: Icons.queue_music_rounded,
            onTap: () => showSpotifyPlaylistSheet(context, sp),
          ),
        );
      }
    }

    if (tiles.isEmpty) {
      final glass = DwaniGlassTheme.of(context);
      final isDark = glass.isDark;
      final isCyber = glass.isCyber;
      tiles.add(
        InkWell(
          onTap: () => _showCreatePlaylist(context),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: 142,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: isDark
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [glass.glassTopTint, glass.glassBottomTint],
                    )
                  : null,
              color: isDark ? null : theme.cardColor,
              border: Border.all(
                color: isCyber
                    ? glass.accentPrimary.withValues(alpha: 0.72)
                    : (isDark
                        ? glass.glassBorder
                        : glass.accentPrimary.withValues(alpha: 0.35)),
                width: isCyber ? 1.25 : 1.0,
              ),
              boxShadow: isCyber
                  ? [
                      BoxShadow(
                        color: glass.accentPrimary.withValues(alpha: 0.16),
                        blurRadius: 14,
                      ),
                    ]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 126,
                  height: 126,
                  decoration: BoxDecoration(
                    color: isDark
                        ? glass.glassControlFill
                        : theme.scaffoldBackgroundColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: glass.accentPrimary.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          color: glass.accentPrimary,
                          size: 26,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Create Playlist',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: glass.accentPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'New Playlist',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Add your favorite tracks',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CyberSectionHeader(
          title: 'Playlists',
          subtitle: 'YOUR COLLECTION',
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          trailing: TextButton.icon(
            onPressed: () => _showCreatePlaylist(context),
            style: TextButton.styleFrom(
              foregroundColor: isDark
                  ? (glass.isCyber
                      ? glass.accentPrimary
                      : Color.lerp(
                          glass.accentPrimary, glass.accentSecondary, 0.35))
                  : glass.accentPrimary,
              visualDensity: VisualDensity.compact,
            ),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text(
              'New',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        SizedBox(
          height: 204,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: tiles.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, idx) => tiles[idx],
          ),
        ),
      ],
    );
  }
}

class QuickPicksSection extends StatefulWidget {
  final HomeSection section;

  const QuickPicksSection({super.key, required this.section});

  @override
  State<QuickPicksSection> createState() => _QuickPicksSectionState();
}

class _QuickPicksSectionState extends State<QuickPicksSection> {
  late final PageController _pageController =
      PageController(viewportFraction: 0.94);

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final player = context.read<DwaniPlayerProvider>();
    final section = widget.section;
    final songs = section.songs;
    if (songs.isEmpty) return const SizedBox.shrink();

    final isWide = MediaQuery.sizeOf(context).width >= 340;
    final perPage = isWide ? 6 : 4;
    final pages = <List<SongItem>>[];
    for (int i = 0; i < songs.length; i += perPage) {
      pages.add(songs.sublist(i, (i + perPage).clamp(0, songs.length)));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CyberSectionHeader(
          title: section.title,
          subtitle: section.subtitle,
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
          trailing: TextButton(
            onPressed: () => player.playCollection(songs),
            style: TextButton.styleFrom(
              foregroundColor: isDark
                  ? (glass.isCyber
                      ? glass.accentPrimary
                      : Color.lerp(
                          glass.accentPrimary, glass.accentSecondary, 0.35))
                  : glass.accentPrimary,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text(
              'Play all',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        SizedBox(
          height: isWide ? 206 : 272,
          child: PageView.builder(
            controller: _pageController,
            padEnds: false,
            itemCount: pages.length,
            itemBuilder: (context, pageIdx) {
              final pageSongs = pages[pageIdx];
              if (!isWide) {
                return Padding(
                  padding: EdgeInsets.only(
                    left: pageIdx == 0 ? 16 : 8,
                    right: 8,
                  ),
                  child: Column(
                    children: [
                      for (int i = 0; i < pageSongs.length; i++) ...[
                        _QuickPickGlassCard(
                          song: pageSongs[i],
                          showPlayHint: i.isEven,
                          cyberIndex: i,
                          onTap: () => player.playCollection(
                            songs,
                            startIndex: songs.indexOf(pageSongs[i]),
                          ),
                        ),
                        if (i < pageSongs.length - 1) const SizedBox(height: 8),
                      ],
                    ],
                  ),
                );
              }

              final rows = <Widget>[];
              for (int r = 0; r < 3; r++) {
                final leftIdx = r * 2;
                final rightIdx = r * 2 + 1;
                if (leftIdx >= pageSongs.length) break;
                final leftSong = pageSongs[leftIdx];
                final rightSong =
                    rightIdx < pageSongs.length ? pageSongs[rightIdx] : null;
                rows.add(
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: _QuickPickGlassCard(
                            song: leftSong,
                            showPlayHint: true,
                            cyberIndex: leftIdx,
                            onTap: () => player.playCollection(
                              songs,
                              startIndex: songs.indexOf(leftSong),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: rightSong != null
                              ? _QuickPickGlassCard(
                                  song: rightSong,
                                  showPlayHint: false,
                                  cyberIndex: rightIdx,
                                  onTap: () => player.playCollection(
                                    songs,
                                    startIndex: songs.indexOf(rightSong),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                );
                if (r < 2) rows.add(const SizedBox(height: 8));
              }

              return Padding(
                padding: EdgeInsets.only(
                  left: pageIdx == 0 ? 16 : 8,
                  right: 8,
                ),
                child: Column(children: rows),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _QuickPickGlassCard extends StatelessWidget {
  final SongItem song;
  final VoidCallback onTap;
  final bool showPlayHint;
  final int cyberIndex;

  const _QuickPickGlassCard({
    required this.song,
    required this.onTap,
    this.showPlayHint = false,
    this.cyberIndex = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final isCyber = glass.isCyber;
    final currentId = context.select<DwaniPlayerProvider, String?>(
      (p) => p.currentSong?.videoId,
    );
    final isPlaying = context.select<DwaniPlayerProvider, bool>(
      (p) => p.isPlaying,
    );
    final isCurrent = currentId == song.videoId;
    final cyberNeon =
        cyberIndex.isEven ? glass.accentSecondary : glass.accentPrimary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: () => showSongActionsSheet(context, song),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 62,
          padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: isDark
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isCurrent
                        ? [
                            glass.accentPrimary.withValues(alpha: 0.18),
                            glass.accentSecondary.withValues(alpha: 0.14),
                          ]
                        : [glass.glassTopTint, glass.glassBottomTint],
                  )
                : null,
            color: isDark ? null : theme.cardColor,
            border: Border.all(
              color: isCurrent
                  ? glass.accentPrimary.withValues(alpha: 0.78)
                  : (isCyber
                      ? cyberNeon.withValues(alpha: 0.52)
                      : glass.glassBorder),
              width: isCyber ? 1.15 : 1.0,
            ),
            boxShadow: isCyber
                ? [
                    BoxShadow(
                      color: (isCurrent ? glass.accentPrimary : cyberNeon)
                          .withValues(alpha: isCurrent ? 0.24 : 0.12),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  ArtworkImage(
                    url: song.thumbnailUrl,
                    size: 44,
                    borderRadius: 9,
                  ),
                  if (isCurrent)
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        isPlaying
                            ? Icons.equalizer_rounded
                            : Icons.play_arrow_rounded,
                        color: glass.accentPrimary,
                        size: 20,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w700,
                        color: isCurrent ? glass.accentPrimary : null,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      song.artistText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (showPlayHint)
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  icon: Icon(
                    isCurrent && isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 18,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.85)
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  onPressed: onTap,
                )
              else
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  icon: Icon(
                    Icons.more_vert_rounded,
                    size: 17,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => showSongActionsSheet(context, song),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeCarouselSection extends StatelessWidget {
  final HomeSection section;

  const HomeCarouselSection({super.key, required this.section});

  @override
  Widget build(BuildContext context) {
    final player = context.read<DwaniPlayerProvider>();

    if (section.cards.isEmpty && section.songs.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CyberSectionHeader(
          title: section.title,
          subtitle: section.subtitle,
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
        ),
        SizedBox(
          height: 204,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: section.cards.isNotEmpty
                ? section.cards.length
                : section.songs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              if (section.cards.isEmpty) {
                final song = section.songs[index];
                return _HomeCardTile(
                  title: song.title,
                  subtitle: song.artistText,
                  thumbnailUrl: song.thumbnailUrl,
                  isCircular: false,
                  cyberIndex: index,
                  onTap: () => player.playCollection(
                    section.songs,
                    startIndex: index,
                  ),
                );
              }

              final card = section.cards[index];
              return _HomeCardTile(
                title: card.title,
                subtitle: card.subtitle,
                thumbnailUrl: card.thumbnailUrl,
                isCircular: card.type == HomeCardType.artist,
                cyberIndex: index,
                fallbackIcon: card.type == HomeCardType.playlist
                    ? Icons.queue_music_rounded
                    : Icons.music_note_rounded,
                onTap: () {
                  if (card.song != null) {
                    player.playSong(card.song!);
                  } else if (card.type == HomeCardType.artist &&
                      card.browseId != null) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ArtistDetailScreen(
                          browseId: card.browseId!,
                          artistName: card.title,
                        ),
                      ),
                    );
                  } else if (card.browseId != null) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => CollectionDetailScreen.remote(
                          browseId: card.browseId!,
                          title: card.title,
                          subtitle: card.subtitle,
                          thumbnailUrl: card.thumbnailUrl,
                          isAlbum: card.type == HomeCardType.album,
                        ),
                      ),
                    );
                  }
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HomeCardTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final bool isCircular;
  final int cyberIndex;
  final IconData fallbackIcon;
  final VoidCallback onTap;

  const _HomeCardTile({
    required this.title,
    required this.subtitle,
    required this.thumbnailUrl,
    required this.isCircular,
    this.cyberIndex = 0,
    this.fallbackIcon = Icons.music_note_rounded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final isCyber = glass.isCyber;
    final cyberNeon =
        cyberIndex.isEven ? glass.accentSecondary : glass.accentPrimary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 142,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: isDark
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [glass.glassTopTint, glass.glassBottomTint],
                )
              : null,
          color: isDark ? null : theme.cardColor,
          border: Border.all(
            color: isCyber
                ? cyberNeon.withValues(alpha: 0.72)
                : glass.glassBorder,
            width: isCyber ? 1.25 : 1.0,
          ),
          boxShadow: isDark
              ? (isCyber
                  ? [
                      BoxShadow(
                        color: cyberNeon.withValues(alpha: 0.20),
                        blurRadius: 15,
                      ),
                    ]
                  : [
                      BoxShadow(
                        color: glass.accentPrimary.withValues(alpha: 0.06),
                        blurRadius: 14,
                        offset: const Offset(-2, -2),
                      ),
                      BoxShadow(
                        color: glass.accentSecondary.withValues(alpha: 0.07),
                        blurRadius: 14,
                        offset: const Offset(2, 4),
                      ),
                    ])
              : null,
        ),
        child: Column(
          crossAxisAlignment:
              isCircular ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            ArtworkImage(
              url: thumbnailUrl,
              size: 126,
              borderRadius: 12,
              circular: isCircular,
              fallbackIcon: fallbackIcon,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: isCircular ? TextAlign.center : TextAlign.start,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: isCircular ? TextAlign.center : TextAlign.start,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class MoodsGenresSection extends StatelessWidget {
  final List<MoodGenreItem> items;

  const MoodsGenresSection({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final isCyber = glass.isCyber;

    // Arrange in 3-row horizontal scrolling grid like SimpMusic
    final cols = <List<MoodGenreItem>>[];
    for (int i = 0; i < items.length; i += 3) {
      cols.add(items.sublist(i, (i + 3).clamp(0, items.length)));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CyberSectionHeader(
          title: 'Moods & genres',
          subtitle: isCyber ? 'SPECTRUM' : null,
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 12),
        ),
        SizedBox(
          height: 174,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: cols.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, colIndex) {
              return SizedBox(
                width: 172,
                child: Column(
                  children: cols[colIndex].map((mood) {
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: InkWell(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => MoodDetailScreen(mood: mood),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? (isCyber
                                      ? glass.glassControlFill
                                      : Colors.white.withValues(alpha: 0.06))
                                  : theme.cardColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isCyber
                                    ? mood.accentColor.withValues(alpha: 0.52)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.14)
                                        : theme.colorScheme.outline
                                            .withValues(alpha: 0.12)),
                              ),
                              boxShadow: isCyber
                                  ? [
                                      BoxShadow(
                                        color: mood.accentColor
                                            .withValues(alpha: 0.14),
                                        blurRadius: 10,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 6,
                                  decoration: BoxDecoration(
                                    color: mood.accentColor,
                                    borderRadius: const BorderRadius.horizontal(
                                      left: Radius.circular(10),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    mood.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class ChartsSection extends StatelessWidget {
  final ChartData? chart;
  final String selectedCountry;
  final bool isLoading;
  final ValueChanged<String> onCountryChanged;

  const ChartsSection({
    super.key,
    required this.chart,
    required this.selectedCountry,
    required this.isLoading,
    required this.onCountryChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final player = context.read<DwaniPlayerProvider>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CyberSectionHeader(
          title: 'Charts',
          subtitle: glass.isCyber ? 'TOP RANK' : null,
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 10),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: isDark
                  ? glass.glassControlFill
                  : theme.cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark
                    ? glass.glassControlBorder
                    : theme.colorScheme.outline.withValues(alpha: 0.2),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: DwaniRegion.supported
                        .any((r) => r.code == selectedCountry)
                    ? selectedCountry
                    : 'IN',
                isDense: true,
                items: DwaniRegion.supported
                    .map(
                      (r) => DropdownMenuItem(
                        value: r.code,
                        child: Text(
                          r.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) onCountryChanged(val);
                },
              ),
            ),
          ),
        ),
        if (isLoading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (chart == null ||
            (chart!.topSongs.isEmpty && chart!.topArtists.isEmpty))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'Charts unavailable right now.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else ...[
          if (chart!.topSongs.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Text(
                    'Top Tracks',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => player.playCollection(chart!.topSongs),
                    child: const Text('Play all'),
                  ),
                ],
              ),
            ),
            ...chart!.topSongs.take(10).toList().asMap().entries.map((entry) {
              final idx = entry.key;
              final song = entry.value;
              return SongTile(
                song: song,
                leadingBadge: SizedBox(
                  width: 24,
                  child: Text(
                    '${idx + 1}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: idx < 3
                          ? DwaniGlassTheme.of(context).accentPrimary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                onTap: () => player.playCollection(
                  chart!.topSongs,
                  startIndex: idx,
                ),
              );
            }),
          ],
          if (chart!.topArtists.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: Text(
                'Top Artists',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SizedBox(
              height: 158,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: chart!.topArtists.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (context, idx) {
                  final artist = chart!.topArtists[idx];
                  return InkWell(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ArtistDetailScreen(
                            browseId: artist.browseId,
                            artistName: artist.name,
                          ),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 112,
                      child: Column(
                        children: [
                          ArtworkImage(
                            url: artist.thumbnailUrl,
                            size: 98,
                            circular: true,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${artist.rank}. ${artist.name}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _CreatePlaylistDialog extends StatefulWidget {
  const _CreatePlaylistDialog();

  @override
  State<_CreatePlaylistDialog> createState() => _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends State<_CreatePlaylistDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Playlist'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (val) => Navigator.pop(context, val.trim()),
        decoration: const InputDecoration(hintText: 'Enter playlist name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _CyberSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final EdgeInsetsGeometry padding;
  final Widget? trailing;

  const _CyberSectionHeader({
    required this.title,
    this.subtitle,
    required this.padding,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);

    if (!glass.isCyber) {
      return Padding(
        padding: padding,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: glass.accentPrimary,
                        letterSpacing: 1.0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  Text(
                    title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      );
    }

    return Padding(
      padding: padding,
      child: Row(
        children: [
          Flexible(
            flex: 0,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: Colors.white,
              ),
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty)
            Flexible(
              flex: 0,
              child: Text(
                ' // ${subtitle!.toUpperCase()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: glass.accentPrimary.withValues(alpha: 0.92),
                ),
              ),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 12,
              child: CustomPaint(
                painter: _CyberHudRulePainter(
                  cyan: glass.accentPrimary,
                  magenta: glass.accentSecondary,
                ),
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _CyberHudRulePainter extends CustomPainter {
  final Color cyan;
  final Color magenta;

  const _CyberHudRulePainter({
    required this.cyan,
    required this.magenta,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 20) return;
    final cy = size.height / 2;
    final slashPaint = Paint()
      ..color = cyan.withValues(alpha: 0.78)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    const slashCount = 4;
    for (int i = 0; i < slashCount; i++) {
      final sx = 4.0 + i * 7.5;
      if (sx > size.width - 14) break;
      canvas.drawLine(
        Offset(sx, cy + 3.5),
        Offset(sx + 4.0, cy - 3.5),
        slashPaint,
      );
    }

    final lineStart = (4.0 + slashCount * 7.5 + 4.0).clamp(0.0, size.width);
    if (lineStart < size.width - 6) {
      final linePaint = Paint()
        ..color = cyan.withValues(alpha: 0.30)
        ..strokeWidth = 1.0;
      canvas.drawLine(
        Offset(lineStart, cy),
        Offset(size.width - 5, cy),
        linePaint,
      );

      final dotPaint = Paint()..color = cyan.withValues(alpha: 0.65);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(size.width - 3, cy),
          width: 4,
          height: 4,
        ),
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CyberHudRulePainter oldDelegate) =>
      oldDelegate.cyan != cyan || oldDelegate.magenta != magenta;
}

