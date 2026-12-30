import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/download_service.dart';
import '../services/playlist_auto_sync.dart';
import '../services/playlist_import.dart';
import '../services/smart_playlists.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/offline_banner.dart';
import '../widgets/song_tile.dart';
import 'detail_screens.dart';
import 'listen_together_screen.dart';
import 'listening_stats_screen.dart';
import 'playlist_import_screen.dart';
import 'jiosaavn_screen.dart';
import 'spotify_screen.dart';
import 'ytm_signin_screen.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final library = context.watch<DwaniLibraryProvider>();
    final auth = context.watch<DwaniAuthProvider>();
    final jioSaavn = maybeWatchJioSaavn(context);
    final spotify = maybeWatchSpotify(context);
    final settings = context.read<DwaniSettingsProvider>();
    final player = context.read<DwaniPlayerProvider>();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AuroraBackground(
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              snap: true,
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              toolbarHeight: 64,
              titleSpacing: 16,
              title: Text(
                'Your Library',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: isDark ? Colors.white : null,
                ),
              ),
              actions: [
                AuroraGlassIconButton(
                  tooltip: 'Create Playlist',
                  icon: Icons.add_rounded,
                  iconSize: 22,
                  onPressed: () => _showCreatePlaylist(context),
                ),
                const SizedBox(width: 8),
                AuroraGlassIconButton(
                  tooltip: 'Settings',
                  icon: Icons.settings_outlined,
                  iconSize: 20,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const SettingsScreen(),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 14),
              ],
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 176),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  const OfflineBanner(),
                  AuroraGlassCard(
                    margin: const EdgeInsets.only(bottom: 14),
                    child: ListTile(
                      leading: Icon(
                        Icons.group_rounded,
                        color: glass.accentPrimary,
                      ),
                      title: const Text(
                        'Listen Together',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(
                        'Share your queue with a code/QR, join a friend, '
                        'or sync on the same Wi-Fi.',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ListenTogetherScreen(),
                        ),
                      ),
                    ),
                  ),
                  // YouTube Music Account Sync Card
                  if (!auth.isSignedIn)
                    AuroraGlassCard(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(14),
                      accentBorderColor:
                          glass.accentPrimary.withValues(alpha: 0.25),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: glass.activePillGradient,
                              ),
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDark
                                    ? glass.sheetBackground
                                    : theme.scaffoldBackgroundColor,
                              ),
                              child: Icon(
                                Icons.account_circle_outlined,
                                color: glass.accentPrimary,
                                size: 26,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Connect YouTube Music',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? Colors.white : null,
                                  ),
                                ),
                                Text(
                                  'Sign in with your Google account for personalized content.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: glass.subtleText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _GlassPillButton(
                            label: 'Sign In',
                            isDark: isDark,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const YtmSignInScreen(),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    )
                  else ...[
                    AuroraGlassCard(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(14),
                      accentBorderColor:
                          glass.accentPrimary.withValues(alpha: 0.28),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            padding: const EdgeInsets.all(2.2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: glass.activePillGradient,
                              ),
                            ),
                            child: ArtworkImage(
                              url: auth.account?.avatarUrl ?? '',
                              size: 42,
                              circular: true,
                              fallbackIcon: Icons.person_rounded,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  auth.account?.name ?? 'YouTube Music Account',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? Colors.white : null,
                                  ),
                                ),
                                Text(
                                  '${auth.ytmLikedSongs.length} liked • ${auth.ytmPlaylists.length} playlists',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: glass.accentPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Sync YouTube Music Library',
                            icon: auth.isLoading
                                ? SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: glass.accentPrimary,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded),
                            onPressed: auth.isLoading
                                ? null
                                : () => auth.refreshYtmLibrary(
                                      countryCode: settings.countryCode,
                                    ),
                          ),
                          _GlassPillButton(
                            label: 'Likes',
                            isDark: isDark,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => CollectionDetailScreen.local(
                                    title: 'YouTube Music Likes',
                                    subtitle:
                                        '${auth.ytmLikedSongs.length} synced tracks',
                                    songs: auth.ytmLikedSongs,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    if (auth.ytmPlaylists.isNotEmpty) ...[
                      _LibrarySectionHeader(
                        title: 'YouTube Music Playlists',
                        isDark: isDark,
                      ),
                      AuroraGlassCard(
                        margin: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          children: auth.ytmPlaylists
                              .take(6)
                              .map(
                                (pl) => ListTile(
                                  leading: ArtworkImage(
                                    url: pl.thumbnailUrl,
                                    size: 48,
                                    borderRadius: 10,
                                  ),
                                  title: Text(
                                    pl.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    pl.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing:
                                      const Icon(Icons.chevron_right_rounded),
                                  onTap: pl.browseId == null
                                      ? null
                                      : () => Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  CollectionDetailScreen.remote(
                                                browseId: pl.browseId!,
                                                title: pl.title,
                                                subtitle: pl.subtitle,
                                                thumbnailUrl: pl.thumbnailUrl,
                                              ),
                                            ),
                                          ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                    if (auth.ytmArtists.isNotEmpty) ...[
                      _LibrarySectionHeader(
                        title: 'Subscribed Artists',
                        isDark: isDark,
                      ),
                      AuroraGlassCard(
                        margin: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          children: auth.ytmArtists
                              .take(6)
                              .map(
                                (artist) => ListTile(
                                  leading: ArtworkImage(
                                    url: artist.thumbnailUrl,
                                    size: 46,
                                    circular: true,
                                    fallbackIcon: Icons.person_rounded,
                                  ),
                                  title: Text(
                                    artist.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    artist.subtitle.isNotEmpty
                                        ? artist.subtitle
                                        : 'YouTube Music Artist',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing:
                                      const Icon(Icons.chevron_right_rounded),
                                  onTap: artist.browseId == null
                                      ? null
                                      : () => Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  CollectionDetailScreen.remote(
                                                browseId: artist.browseId!,
                                                title: artist.title,
                                                subtitle: artist.subtitle,
                                                thumbnailUrl:
                                                    artist.thumbnailUrl,
                                              ),
                                            ),
                                          ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                  ],

                  // Services & Offline Glass Cards
                  _LibrarySectionHeader(
                    title: 'Services & Offline',
                    isDark: isDark,
                  ),

                  // Spotify Account Card
                  AuroraGlassCard(
                    margin: const EdgeInsets.only(bottom: 12),
                    accentBorderColor: kSpotifyGreen.withValues(alpha: 0.30),
                    child: ListTile(
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: kSpotifyGreen.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(
                          Icons.graphic_eq_rounded,
                          color: kSpotifyGreen,
                        ),
                      ),
                      title: const Text(
                        'Spotify',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        spotify?.isSignedIn == true
                            ? 'Signed in as ${spotify?.profile?.displayName ?? 'Spotify User'}'
                            : 'Connect your Spotify account for playlists, Liked Songs & search',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: _GlassPillButton(
                        label: spotify?.isSignedIn == true ? 'Open' : 'Connect',
                        isDark: isDark,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const SpotifyScreen(),
                            ),
                          );
                        },
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SpotifyScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                  if (spotify != null &&
                      spotify.isSignedIn &&
                      spotify.likedTracks.isNotEmpty)
                    AuroraGlassCard(
                      margin: const EdgeInsets.only(bottom: 12),
                      accentBorderColor: kSpotifyGreen.withValues(alpha: 0.25),
                      child: ListTile(
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            gradient: const LinearGradient(
                              colors: [Color(0xFF450AF5), kSpotifyGreen],
                            ),
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        title: const Text(
                          'Spotify Liked Songs',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          '${spotify.likedTracks.length} liked tracks • Tap to browse or play',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: _GlassPillButton(
                          label: 'Play',
                          isDark: isDark,
                          onTap: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final queued = await spotify.playLikedSongsInDwani(
                              player,
                              countryCode: settings.countryCode,
                            );
                            if (context.mounted && queued > 0) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Playing Spotify Liked Songs ($queued queued)',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                        onTap: () => showSpotifyLikedSongsSheet(context),
                      ),
                    ),
                  if (spotify != null &&
                      spotify.isSignedIn &&
                      spotify.playlists.isNotEmpty) ...[
                    _LibrarySectionHeader(
                      title: 'Spotify Playlists',
                      isDark: isDark,
                    ),
                    AuroraGlassCard(
                      margin: const EdgeInsets.only(bottom: 12),
                      accentBorderColor: kSpotifyGreen.withValues(alpha: 0.25),
                      child: Column(
                        children: [
                          for (final pl in spotify.playlists.take(6))
                            ListTile(
                              leading: ArtworkImage(
                                url: pl.imageUrl,
                                size: 46,
                                borderRadius: 10,
                                fallbackIcon: Icons.queue_music_rounded,
                              ),
                              title: Text(
                                pl.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${pl.trackCount} tracks${pl.ownerName.isNotEmpty ? ' • ${pl.ownerName}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () => showSpotifyPlaylistSheet(context, pl),
                            ),
                          if (spotify.playlists.length > 6)
                            ListTile(
                              leading: const Icon(
                                Icons.library_music_rounded,
                                color: kSpotifyGreen,
                              ),
                              title: Text(
                                'View all ${spotify.playlists.length} Spotify playlists',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: kSpotifyGreen,
                                ),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const SpotifyScreen(initialTab: 0),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ],

                  // JioSaavn Account Card
                  AuroraGlassCard(
                    margin: const EdgeInsets.only(bottom: 12),
                    accentBorderColor: kJioSaavnTeal.withValues(alpha: 0.30),
                    child: ListTile(
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: kJioSaavnTeal.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(
                          Icons.music_note_rounded,
                          color: kJioSaavnTeal,
                        ),
                      ),
                      title: const Text(
                        'JioSaavn',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        jioSaavn?.isSignedIn == true
                            ? 'Signed in as ${jioSaavn?.profile?.displayName ?? 'JioSaavn User'}'
                            : 'Connect your account to access playlists and Liked Songs',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: _GlassPillButton(
                        label: jioSaavn?.isSignedIn == true ? 'Open' : 'Connect',
                        isDark: isDark,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const JioSaavnScreen(),
                            ),
                          );
                        },
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const JioSaavnScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                  if (jioSaavn != null &&
                      jioSaavn.isSignedIn &&
                      jioSaavn.likedTracks.isNotEmpty)
                    AuroraGlassCard(
                      margin: const EdgeInsets.only(bottom: 12),
                      accentBorderColor: kJioSaavnTeal.withValues(alpha: 0.25),
                      child: ListTile(
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            gradient: const LinearGradient(
                              colors: [Color(0xFF0E7C7B), kJioSaavnTeal],
                            ),
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        title: const Text(
                          'JioSaavn Liked Songs',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          '${jioSaavn.likedTracks.length} liked tracks • Tap to browse or play',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: _GlassPillButton(
                          label: 'Play',
                          isDark: isDark,
                          onTap: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final queued =
                                await jioSaavn.playLikedSongsInDwani(
                              player,
                              countryCode: settings.countryCode,
                            );
                            if (context.mounted && queued > 0) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Playing JioSaavn Liked Songs ($queued queued)',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                        onTap: () => showJioSaavnLikedSongsSheet(context),
                      ),
                    ),
                  if (jioSaavn != null &&
                      jioSaavn.isSignedIn &&
                      jioSaavn.playlists.isNotEmpty) ...[
                    _LibrarySectionHeader(
                      title: 'JioSaavn Playlists',
                      isDark: isDark,
                    ),
                    AuroraGlassCard(
                      margin: const EdgeInsets.only(bottom: 12),
                      accentBorderColor: kJioSaavnTeal.withValues(alpha: 0.25),
                      child: Column(
                        children: [
                          for (final pl in jioSaavn.playlists.take(6))
                            ListTile(
                              leading: ArtworkImage(
                                url: pl.imageUrl,
                                size: 46,
                                borderRadius: 10,
                                fallbackIcon: Icons.queue_music_rounded,
                              ),
                              title: Text(
                                pl.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${pl.trackCount} tracks${pl.ownerName.isNotEmpty ? ' • ${pl.ownerName}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () =>
                                  showJioSaavnPlaylistSheet(context, pl),
                            ),
                          if (jioSaavn.playlists.length > 6)
                            ListTile(
                              leading: const Icon(
                                Icons.library_music_rounded,
                                color: kJioSaavnTeal,
                              ),
                              title: Text(
                                'View all ${jioSaavn.playlists.length} JioSaavn playlists',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: kJioSaavnTeal,
                                ),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const JioSaavnScreen(initialTab: 0),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ],

                  // Downloads Card
                  AuroraGlassCard(
                    margin: const EdgeInsets.only(bottom: 16),
                    accentBorderColor:
                        glass.accentPrimary.withValues(alpha: 0.28),
                    child: ListTile(
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: glass.accentPrimary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          Icons.download_for_offline_rounded,
                          color: glass.accentPrimary,
                        ),
                      ),
                      title: const Text(
                        'Downloads',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        library.downloadedSongs.isEmpty
                            ? 'Save songs for offline playback'
                            : '${library.downloadedSongs.length} offline ${library.downloadedSongs.length == 1 ? 'track' : 'tracks'} • ${DownloadedSong.formatByteSize(library.totalDownloadBytes)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CollectionDetailScreen.downloads(),
                          ),
                        );
                      },
                    ),
                  ),

                  // Smart playlists: derived from listening stats and
                  // recomputed on every build, so they auto-update.
                  _LibrarySectionHeader(
                    title: 'Smart Playlists',
                    isDark: isDark,
                  ),
                  for (final kind in SmartPlaylistKind.values)
                    _SmartPlaylistCard(
                      kind: kind,
                      songs: library
                          .smartPlaylist(kind)
                          .map((e) => e.song)
                          .toList(),
                      isDark: isDark,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                CollectionDetailScreen.smart(kind),
                          ),
                        );
                      },
                      onPlay: (songs) => player.playCollection(songs),
                      onShuffle: (songs) =>
                          player.playCollection(songs, shuffled: true),
                    ),
                  const SizedBox(height: 6),

                  // Quick-access 2x2 grid
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 2.35,
                    children: [
                      _LibraryQuickTile(
                        icon: Icons.favorite_rounded,
                        color: DwaniColors.favorite,
                        title: 'Liked Songs',
                        subtitle: '${library.likedSongs.length} tracks',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => CollectionDetailScreen.local(
                                title: 'Liked Songs',
                                subtitle:
                                    '${library.likedSongs.length} favorite tracks',
                                songs: library.likedSongs,
                              ),
                            ),
                          );
                        },
                      ),
                      _LibraryQuickTile(
                        icon: Icons.auto_awesome_rounded,
                        color: glass.accentPrimary,
                        title: 'Replay Mix',
                        subtitle: '${library.replayMix.length} top tracks',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => CollectionDetailScreen.local(
                                title: 'Replay Mix',
                                subtitle: 'Your most played songs on Spotune',
                                songs: library.replayMix,
                              ),
                            ),
                          );
                        },
                      ),
                      _LibraryQuickTile(
                        icon: Icons.history_rounded,
                        color: glass.accentSecondary,
                        title: 'History',
                        subtitle: '${library.history.length} recent',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => CollectionDetailScreen.local(
                                title: 'Listening History',
                                subtitle:
                                    '${library.history.length} recently played',
                                songs: library.history,
                              ),
                            ),
                          );
                        },
                      ),
                      _LibraryQuickTile(
                        icon: Icons.insights_rounded,
                        color: Colors.tealAccent,
                        title: 'Listening Stats',
                        subtitle: '${library.totalPlays} total plays',
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const ListeningStatsScreen(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Local Playlists
                  Row(
                    children: [
                      _LibrarySectionHeader(
                        title: 'Your Playlists',
                        isDark: isDark,
                        bottomPadding: 0,
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const PlaylistImportScreen(),
                            ),
                          );
                        },
                        icon: Icon(
                          Icons.playlist_add_rounded,
                          size: 18,
                          color: glass.accentPrimary,
                        ),
                        label: Text(
                          'Import',
                          style: TextStyle(
                            color: glass.accentPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _showCreatePlaylist(context),
                        icon: Icon(
                          Icons.add_rounded,
                          size: 18,
                          color: glass.accentPrimary,
                        ),
                        label: Text(
                          'New',
                          style: TextStyle(
                            color: glass.accentPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (library.playlists.isEmpty)
                    AuroraGlassCard(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        'Create custom playlists to organize your favorite tracks.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.62)
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    AuroraGlassCard(
                      child: Column(
                        children: library.playlists
                            .map(
                              (pl) => ListTile(
                                leading: ArtworkImage(
                                  url: pl.songs.isNotEmpty
                                      ? pl.songs.first.thumbnailUrl
                                      : '',
                                  size: 48,
                                  borderRadius: 10,
                                  fallbackIcon: Icons.queue_music_rounded,
                                ),
                                title: Text(
                                  pl.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  pl.isImported
                                      ? '${pl.songs.length} songs • '
                                          'Imported from '
                                          '${ImportSourceLabel.fromKey(pl.importSource)?.label ?? pl.importSource}'
                                          ' • ${PlaylistAutoSync.lastSyncedLabel(pl, DateTime.now())}'
                                          '${pl.autoSyncEnabled ? '' : ' • Auto-sync off'}'
                                      : '${pl.songs.length} songs',
                                ),
                                trailing: IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 20,
                                  ),
                                  onPressed: () => library.deletePlaylist(pl.id),
                                ),
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          CollectionDetailScreen.playlist(
                                        playlistId: pl.id,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            )
                            .toList(),
                      ),
                    ),

                  // Saved Albums & Playlists
                  if (library.savedCollections.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _LibrarySectionHeader(
                      title: 'Saved Albums & Playlists',
                      isDark: isDark,
                    ),
                    AuroraGlassCard(
                      child: Column(
                        children: library.savedCollections
                            .map(
                              (c) => ListTile(
                                leading: ArtworkImage(
                                  url: c.thumbnailUrl,
                                  size: 48,
                                  borderRadius: 10,
                                ),
                                title: Text(
                                  c.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  c.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing:
                                    const Icon(Icons.chevron_right_rounded),
                                onTap: c.browseId == null
                                    ? null
                                    : () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                CollectionDetailScreen.remote(
                                              browseId: c.browseId!,
                                              title: c.title,
                                              subtitle: c.subtitle,
                                              thumbnailUrl: c.thumbnailUrl,
                                              isAlbum: c.type.name == 'album',
                                            ),
                                          ),
                                        ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],

                  // Followed Artists
                  if (library.followedArtists.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _LibrarySectionHeader(
                      title: 'Followed Artists',
                      isDark: isDark,
                    ),
                    SizedBox(
                      height: 132,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: library.followedArtists.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 14),
                        itemBuilder: (context, idx) {
                          final artist = library.followedArtists[idx];
                          return InkWell(
                            onTap: artist.browseId == null
                                ? null
                                : () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => ArtistDetailScreen(
                                          browseId: artist.browseId!,
                                          artistName: artist.title,
                                        ),
                                      ),
                                    ),
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              width: 96,
                              child: Column(
                                children: [
                                  ArtworkImage(
                                    url: artist.thumbnailUrl,
                                    size: 86,
                                    circular: true,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    artist.title,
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

                  // Recently Played quick list
                  if (library.history.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        _LibrarySectionHeader(
                          title: 'Recently Played',
                          isDark: isDark,
                          bottomPadding: 0,
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () =>
                              player.playCollection(library.history),
                          child: Text(
                            'Play all',
                            style: TextStyle(
                              color: glass.accentPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ...library.history.take(8).toList().asMap().entries.map(
                          (entry) => SongTile(
                            song: entry.value,
                            onTap: () => player.playCollection(
                              library.history,
                              startIndex: entry.key,
                            ),
                          ),
                        ),
                  ],
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreatePlaylist(BuildContext context) async {
    final controller = TextEditingController();
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: const Text('Create Playlist'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (val) => Navigator.pop(dCtx, val.trim()),
            decoration: const InputDecoration(hintText: 'Enter playlist name'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dCtx, controller.text.trim()),
              child: const Text('Create'),
            ),
          ],
        ),
      );
      if (name != null && name.isNotEmpty && context.mounted) {
        await context.read<DwaniLibraryProvider>().createPlaylist(name);
      }
    } finally {
      controller.dispose();
    }
  }
}

class _LibrarySectionHeader extends StatelessWidget {
  final String title;
  final bool isDark;
  final double bottomPadding;

  const _LibrarySectionHeader({
    required this.title,
    required this.isDark,
    this.bottomPadding = 8,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(4, 0, 4, bottomPadding),
      child: Text(
        title.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          fontSize: 12.2,
          letterSpacing: 0.75,
          fontWeight: FontWeight.w700,
          color: isDark
              ? Colors.white.withValues(alpha: 0.60)
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _GlassPillButton extends StatelessWidget {
  final String label;
  final bool isDark;
  final VoidCallback onTap;

  const _GlassPillButton({
    required this.label,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: isDark
                ? Colors.white.withValues(alpha: 0.10)
                : theme.colorScheme.primary.withValues(alpha: 0.12),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.22)
                  : theme.colorScheme.primary.withValues(alpha: 0.30),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: isDark
                  ? const Color(0xFF7DEEFF)
                  : theme.colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _SmartPlaylistCard extends StatelessWidget {
  final SmartPlaylistKind kind;
  final List<SongItem> songs;
  final bool isDark;
  final VoidCallback onTap;
  final void Function(List<SongItem> songs) onPlay;
  final void Function(List<SongItem> songs) onShuffle;

  const _SmartPlaylistCard({
    required this.kind,
    required this.songs,
    required this.isDark,
    required this.onTap,
    required this.onPlay,
    required this.onShuffle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isOnRepeat = kind == SmartPlaylistKind.onRepeat;
    final gradient = isOnRepeat
        ? [glass.accentSecondary, glass.accentTertiary]
        : [glass.accentPrimary, glass.accentSecondary];
    return AuroraGlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      accentBorderColor: gradient.first.withValues(alpha: 0.30),
      onTap: onTap,
      child: ListTile(
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(colors: gradient),
          ),
          child: Icon(
            isOnRepeat ? Icons.repeat_rounded : Icons.history_rounded,
            color: Colors.white,
            size: 22,
          ),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                kind.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: gradient.first.withValues(alpha: 0.16),
                border: Border.all(
                  color: gradient.first.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                'AUTO',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: gradient.first,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(
          songs.isEmpty
              ? '${kind.description} — nothing here yet, tap to see '
                  'what it needs'
              : '${songs.length} ${songs.length == 1 ? 'track' : 'tracks'}'
                  ' • ${kind.description}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: isDark
                ? Colors.white.withValues(alpha: 0.62)
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: songs.isEmpty
            ? const Icon(Icons.chevron_right_rounded)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Shuffle ${kind.title}',
                    icon: const Icon(Icons.shuffle_rounded, size: 20),
                    onPressed: () => onShuffle(songs),
                  ),
                  IconButton(
                    tooltip: 'Play ${kind.title}',
                    icon: Icon(
                      Icons.play_circle_fill_rounded,
                      size: 28,
                      color: gradient.first,
                    ),
                    onPressed: () => onPlay(songs),
                  ),
                ],
              ),
      ),
    );
  }
}

class _LibraryQuickTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _LibraryQuickTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return AuroraGlassCard(
      borderRadius: 16,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(11),
              border: isDark
                  ? Border.all(color: color.withValues(alpha: 0.32))
                  : null,
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : null,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.56)
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
