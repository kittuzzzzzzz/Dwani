import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'audio_pipeline_screen.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../providers/playlist_auto_sync_provider.dart';
import '../providers/wake_alarm_provider.dart';
import '../services/wake_alarm.dart';
import 'wake_alarm_screen.dart';
import '../services/app_update_service.dart';
import '../services/download_service.dart';
import '../services/home_layout.dart';
import '../services/home_widget_service.dart';
import '../services/lyrics_romanizer.dart';
import '../services/playlist_auto_sync.dart';
import '../services/playlist_import.dart';
import '../services/lyrics_service.dart';
import '../services/shake_to_skip_service.dart';
import '../services/ytmusic_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/app_update_sheet.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/lossless_module_dialog.dart';
import '../widgets/mini_player.dart';
import '../services/smart_downloads.dart';
import '../services/smart_playlists.dart';
import '../widgets/offline_banner.dart';
import '../widgets/section_widgets.dart';
import '../widgets/song_tile.dart';
import 'jiosaavn_screen.dart';
import 'now_playing_screen.dart';
import 'spotify_screen.dart';
import 'ytm_signin_screen.dart';
import '../services/loudness_normalization.dart';

// ==================== ALBUM / PLAYLIST / LOCAL COLLECTION DETAIL ====================

class CollectionDetailScreen extends StatefulWidget {
  final String? browseId;
  final String? localPlaylistId;
  final bool isDownloads;
  final SmartPlaylistKind? smartKind;
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final bool isAlbum;
  final List<SongItem>? initialSongs;

  const CollectionDetailScreen._({
    this.browseId,
    this.localPlaylistId,
    this.isDownloads = false,
    this.smartKind,
    required this.title,
    this.subtitle = '',
    this.thumbnailUrl = '',
    this.isAlbum = false,
    this.initialSongs,
  });

  factory CollectionDetailScreen.remote({
    required String browseId,
    required String title,
    String subtitle = '',
    String thumbnailUrl = '',
    bool isAlbum = false,
  }) =>
      CollectionDetailScreen._(
        browseId: browseId,
        title: title,
        subtitle: subtitle,
        thumbnailUrl: thumbnailUrl,
        isAlbum: isAlbum,
      );

  factory CollectionDetailScreen.local({
    required String title,
    String subtitle = '',
    required List<SongItem> songs,
  }) =>
      CollectionDetailScreen._(
        title: title,
        subtitle: subtitle,
        thumbnailUrl: songs.isNotEmpty ? songs.first.thumbnailUrl : '',
        initialSongs: songs,
      );

  factory CollectionDetailScreen.playlist({required String playlistId}) =>
      CollectionDetailScreen._(
        localPlaylistId: playlistId,
        title: 'Playlist',
      );

  factory CollectionDetailScreen.downloads() => const CollectionDetailScreen._(
        isDownloads: true,
        title: 'Downloads',
      );

  /// Auto-updating smart playlist (On Repeat / Forgotten
  /// Favourites): songs are recomputed from listening stats on every
  /// rebuild, so the list reshapes itself as you listen.
  factory CollectionDetailScreen.smart(SmartPlaylistKind kind) =>
      CollectionDetailScreen._(
        smartKind: kind,
        title: kind.title,
        subtitle: kind.description,
      );

  @override
  State<CollectionDetailScreen> createState() => _CollectionDetailScreenState();
}

class _CollectionDetailScreenState extends State<CollectionDetailScreen> {
  BrowseDetail? _remoteDetail;
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.browseId != null) {
      _loadRemote();
    }
  }

  Future<void> _loadRemote() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final country = context.read<DwaniSettingsProvider>().countryCode;
      final detail = await YtMusicService.instance.getBrowseDetail(
        widget.browseId!,
        countryCode: country,
      );
      if (!mounted) return;
      setState(() {
        _remoteDetail = detail;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load collection tracks.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = context.read<DwaniPlayerProvider>();
    final library = context.watch<DwaniLibraryProvider>();

    LocalPlaylist? localPl;
    if (widget.localPlaylistId != null) {
      localPl = library.playlists
          .where((p) => p.id == widget.localPlaylistId)
          .firstOrNull;
    }

    final downloadedSongs =
        widget.isDownloads ? library.downloadedSongs : const <SongItem>[];
    final smartEntries = widget.smartKind == null
        ? const <SmartPlaylistEntry>[]
        : library.smartPlaylist(widget.smartKind!);
    final songs = widget.smartKind != null
        ? smartEntries.map((e) => e.song).toList()
        : widget.isDownloads
            ? downloadedSongs
            : (localPl?.songs ?? _remoteDetail?.tracks ?? widget.initialSongs ?? []);
    final displayTitle = localPl?.name ?? _remoteDetail?.title ?? widget.title;
    final displaySubtitle = widget.smartKind != null
        ? (songs.isEmpty
            ? widget.smartKind!.description
            : '${songs.length} ${songs.length == 1 ? 'track' : 'tracks'}'
                ' • ${widget.smartKind!.description}'
                ' • Updates automatically')
        : widget.isDownloads
        ? (downloadedSongs.isEmpty
            ? 'No offline tracks saved yet'
            : '${downloadedSongs.length} offline ${downloadedSongs.length == 1 ? 'track' : 'tracks'} • ${DownloadedSong.formatByteSize(library.totalDownloadBytes)}')
        : localPl != null
            ? '${localPl.songs.length} tracks'
            : (_remoteDetail?.subtitle.isNotEmpty == true
                ? _remoteDetail!.subtitle
                : widget.subtitle);
    final displayThumb = widget.smartKind != null
        ? (songs.isNotEmpty ? songs.first.thumbnailUrl : '')
        : widget.isDownloads
        ? (downloadedSongs.isNotEmpty ? downloadedSongs.first.thumbnailUrl : '')
        : localPl != null
            ? (localPl.songs.isNotEmpty ? localPl.songs.first.thumbnailUrl : '')
            : (_remoteDetail?.thumbnailUrl.isNotEmpty == true
                ? _remoteDetail!.thumbnailUrl
                : widget.thumbnailUrl);

    final isSaved = widget.browseId != null &&
        library.isCollectionSaved(widget.browseId!);

    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AuroraBackground(
        child: Stack(
          children: [
            CustomScrollView(
              slivers: [
                SliverAppBar(
                  pinned: true,
                  expandedHeight: 280,
                  backgroundColor: isDark
                      ? glass.navBarTint.withValues(alpha: 0.85)
                      : null,
                  surfaceTintColor: Colors.transparent,
                  flexibleSpace: FlexibleSpaceBar(
                    title: Text(
                      displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    background: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            (isDark
                                    ? glass.accentSecondary
                                    : glass.accentPrimary)
                                .withValues(alpha: 0.28),
                            isDark
                                ? glass.backgroundGradient.last
                                    .withValues(alpha: 0.1)
                                : theme.scaffoldBackgroundColor,
                          ],
                        ),
                      ),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 32, bottom: 28),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: isDark
                                  ? [
                                      BoxShadow(
                                        color: glass.accentPrimary
                                            .withValues(alpha: 0.16),
                                        blurRadius: 28,
                                        spreadRadius: 2,
                                      ),
                                      BoxShadow(
                                        color: glass.accentTertiary
                                            .withValues(alpha: 0.14),
                                        blurRadius: 32,
                                        offset: const Offset(0, 10),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: ArtworkImage(
                              url: displayThumb,
                              size: 168,
                              borderRadius: 18,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    if (widget.browseId != null)
                      IconButton(
                        tooltip: isSaved
                            ? 'Remove from Library'
                            : 'Save to Library',
                        icon: Icon(
                          isSaved
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          color: isSaved ? glass.accentPrimary : null,
                        ),
                        onPressed: () {
                          library.toggleSaveCollection(
                            HomeCardItem(
                              type: widget.isAlbum
                                  ? HomeCardType.album
                                  : HomeCardType.playlist,
                              title: displayTitle,
                              subtitle: displaySubtitle,
                              thumbnailUrl: displayThumb,
                              browseId: widget.browseId,
                            ),
                          );
                        },
                      ),
                  ],
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (displaySubtitle.isNotEmpty)
                          Text(
                            displaySubtitle,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.65)
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  gradient: songs.isEmpty
                                      ? null
                                      : LinearGradient(
                                          colors: glass.activePillGradient
                                              .take(2)
                                              .toList(),
                                        ),
                                  boxShadow: songs.isEmpty || !isDark
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: glass.accentPrimary
                                                .withValues(alpha: 0.28),
                                            blurRadius: 14,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                ),
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: songs.isEmpty
                                        ? null
                                        : Colors.transparent,
                                    foregroundColor: Colors.white,
                                    shadowColor: Colors.transparent,
                                  ),
                                  onPressed: songs.isEmpty
                                      ? null
                                      : () => player.playCollection(songs),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Play All'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor:
                                      isDark ? glass.glassControlFill : null,
                                  side: BorderSide(
                                    color: isDark
                                        ? glass.glassControlBorder
                                        : theme.colorScheme.outline
                                            .withValues(alpha: 0.3),
                                  ),
                                ),
                                onPressed: songs.isEmpty
                                    ? null
                                    : () => player.playCollection(
                                          songs,
                                          shuffled: true,
                                        ),
                                icon: const Icon(Icons.shuffle_rounded),
                                label: const Text('Shuffle'),
                              ),
                            ),
                          ],
                        ),
                        if (localPl != null && localPl.isImported) ...[
                          const SizedBox(height: 14),
                          _ImportedPlaylistSyncCard(playlist: localPl),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_isLoading)
                  SliverFillRemaining(
                    child: Center(
                      child: CircularProgressIndicator(
                        color: glass.accentPrimary,
                      ),
                    ),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!),
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: _loadRemote,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (songs.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.smartKind ==
                                      SmartPlaylistKind.forgottenFavourites
                                  ? Icons.history_rounded
                                  : widget.smartKind ==
                                          SmartPlaylistKind.onRepeat
                                      ? Icons.repeat_rounded
                                      : Icons.music_off_rounded,
                              size: 40,
                              color: glass.accentPrimary,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              widget.smartKind?.emptyMessage ??
                                  'No tracks found.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.7)
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 110),
                    sliver: SliverList.builder(
                      itemCount: songs.length,
                      itemBuilder: (context, idx) {
                        final song = songs[idx];
                        return SongTile(
                          song: song,
                          leadingBadge: SizedBox(
                            width: 24,
                            child: Text(
                              '${idx + 1}',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          onRemove: localPl != null
                              ? () => library.removeSongFromPlaylist(
                                    localPl!.id,
                                    song.videoId,
                                  )
                              : null,
                          onTap: () =>
                              player.playCollection(songs, startIndex: idx),
                        );
                      },
                    ),
                  ),
              ],
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: MiniPlayer(),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== ARTIST DETAIL ====================

class ArtistDetailScreen extends StatefulWidget {
  final String browseId;
  final String artistName;

  const ArtistDetailScreen({
    super.key,
    required this.browseId,
    required this.artistName,
  });

  @override
  State<ArtistDetailScreen> createState() => _ArtistDetailScreenState();
}

class _ArtistDetailScreenState extends State<ArtistDetailScreen> {
  ArtistDetail? _detail;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final country = context.read<DwaniSettingsProvider>().countryCode;
      final res = await YtMusicService.instance.getArtistDetail(
        widget.browseId,
        countryCode: country,
      );
      if (!mounted) return;
      setState(() {
        _detail = res;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load artist page.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final player = context.read<DwaniPlayerProvider>();
    final library = context.watch<DwaniLibraryProvider>();
    final isFollowed = library.isArtistFollowed(widget.browseId);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AuroraBackground(
        child: Stack(
          children: [
            CustomScrollView(
              slivers: [
                SliverAppBar(
                  pinned: true,
                  expandedHeight: 260,
                  backgroundColor: isDark
                      ? glass.navBarTint.withValues(alpha: 0.85)
                      : null,
                  surfaceTintColor: Colors.transparent,
                  flexibleSpace: FlexibleSpaceBar(
                    title: Text(
                      _detail?.name ?? widget.artistName,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    background: _detail?.thumbnailUrl.isNotEmpty == true
                        ? Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.network(
                                _detail!.thumbnailUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      theme.scaffoldBackgroundColor,
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          )
                        : null,
                  ),
                  actions: [
                    if (_detail != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            backgroundColor: isFollowed
                                ? glass.accentPrimary.withValues(alpha: 0.22)
                                : (isDark
                                    ? glass.glassControlFill
                                    : null),
                          ),
                          onPressed: () {
                            library.toggleFollowArtist(
                              HomeCardItem(
                                type: HomeCardType.artist,
                                title: _detail!.name,
                                subtitle: _detail!.subscribers,
                                thumbnailUrl: _detail!.thumbnailUrl,
                                browseId: widget.browseId,
                              ),
                            );
                          },
                          child: Text(isFollowed ? 'Following' : 'Follow'),
                        ),
                      ),
                  ],
                ),
                if (_isLoading)
                  SliverFillRemaining(
                    child: Center(
                      child: CircularProgressIndicator(
                        color: glass.accentPrimary,
                      ),
                    ),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!),
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: _load,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_detail != null)
                  SliverList(
                    delegate: SliverChildListDelegate([
                      if (_detail!.subscribers.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: Text(
                            _detail!.subscribers,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: isDark
                                  ? glass.accentPrimary
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      if (_detail!.topSongs.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                          child: Row(
                            children: [
                              Text(
                                'Top Songs',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const Spacer(),
                              TextButton(
                                onPressed: () =>
                                    player.playCollection(_detail!.topSongs),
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
                        ),
                        ..._detail!.topSongs.asMap().entries.map(
                              (e) => SongTile(
                                song: e.value,
                                onTap: () => player.playCollection(
                                  _detail!.topSongs,
                                  startIndex: e.key,
                                ),
                              ),
                            ),
                      ],
                      if (_detail!.albums.isNotEmpty)
                        HomeCarouselSection(
                          section: HomeSection(
                            title: 'Albums',
                            cards: _detail!.albums,
                          ),
                        ),
                      if (_detail!.singles.isNotEmpty)
                        HomeCarouselSection(
                          section: HomeSection(
                            title: 'Singles & EPs',
                            cards: _detail!.singles,
                          ),
                        ),
                      if (_detail!.relatedArtists.isNotEmpty)
                        HomeCarouselSection(
                          section: HomeSection(
                            title: 'Fans might also like',
                            cards: _detail!.relatedArtists,
                          ),
                        ),
                      const SizedBox(height: 120),
                    ]),
                  ),
              ],
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: MiniPlayer(),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== MOOD / GENRE DETAIL ====================

class MoodDetailScreen extends StatefulWidget {
  final MoodGenreItem mood;

  const MoodDetailScreen({super.key, required this.mood});

  @override
  State<MoodDetailScreen> createState() => _MoodDetailScreenState();
}

class _MoodDetailScreenState extends State<MoodDetailScreen> {
  List<HomeSection> _sections = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    try {
      final country = context.read<DwaniSettingsProvider>().countryCode;
      final res = await YtMusicService.instance.getMoodDetail(
        params: widget.mood.params,
        countryCode: country,
      );
      if (!mounted) return;
      setState(() {
        _sections = res;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(widget.mood.title),
      ),
      body: AuroraBackground(
        child: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              if (_isLoading)
                Center(
                  child: CircularProgressIndicator(
                    color: glass.accentPrimary,
                  ),
                )
              else if (_sections.isEmpty)
                const Center(
                  child: Text('No playlists found for this mood.'),
                )
              else
                ListView(
                  padding: const EdgeInsets.only(bottom: 120),
                  children: _sections
                      .map(
                        (s) => s.isQuickPicks
                            ? QuickPicksSection(section: s)
                            : HomeCarouselSection(section: s),
                      )
                      .toList(),
                ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 8,
                child: MiniPlayer(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== SETTINGS SCREEN ====================

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isSearching = false;
  bool _retaggingDownloads = false;
  String? _retagProgress;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matchesQuery(List<String> keywords) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return keywords.any((k) => k.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final settings = context.watch<DwaniSettingsProvider>();
    final library = context.read<DwaniLibraryProvider>();
    final auth = context.watch<DwaniAuthProvider>();
    final jioSaavn = maybeWatchJioSaavn(context);
    final spotify = maybeWatchSpotify(context);
    final player = context.watch<DwaniPlayerProvider>();
    final smart = maybeWatchSmartDownloads(context);
    DwaniWakeAlarmProvider? wakeAlarm;
    try {
      wakeAlarm = context.watch<DwaniWakeAlarmProvider>();
    } on ProviderNotFoundException {
      wakeAlarm = null;
    }
    final messenger = ScaffoldMessenger.of(context);

    final showAccount = _matchesQuery([
      'YouTube Music',
      'Google',
      'Personalized',
      'JioSaavn',
      'Spotify',
      'Account',
      'Sign In',
      'Sign Out',
    ]);
    final showWakeAlarm = _matchesQuery([
      'Wake-up Alarm',
      'Wake Up',
      'Alarm',
      'Snooze',
      'Fade-in',
      'Fade In',
      'Morning',
      'Radio Alarm',
      'AI DJ Alarm',
    ]);
    final showPlayback = _matchesQuery([
      'Playback',
      'Background',
      'Autoplay',
      'Automix',
      'Crossfade',
      'Transition',
      'Shake',
      'Sensitivity',
    ]);
    final showAudio = _matchesQuery([
      'Audio',
      'Quality',
      'Lossless',
      'Hi-Res',
      'FLAC',
      'ALAC',
      'WAV',
      'Module',
      'Equalizer',
      'Audio Pipeline',
      'Pipeline',
      'Bass Boost',
      'Preset',
      'Normalize',
      'Normalization',
      'Loudness',
      'Volume',
    ]);
    final showAppearance = _matchesQuery([
      'Appearance',
      'Theme',
      'Arctic Sapphire',
      'Cyber Pulse',
      'Cyber',
      'Player Theme',
      'Now Playing',
      'Cyber HUD',
      'Aurora Glass',
      'Glassmorphism',
      'Midnight',
      'Emerald',
      'Crimson',
      'Sunset',
      'Arctic',
      'Dark',
      'AMOLED',
      'Light',
      'Liquid Glass',
      'Country',
      'Region',
      'Lyrics',
      'Manglish',
      'Romanization',
      'Malayalam',
      'Widget',
      'Widgets',
      'Home Screen',
      'Home Style',
      'YouTube Music style',
      'Quick picks',
      'Background Album Art',
      'Visualizer',
      'Spectrum',
      'Waveform',
      'Background Art',
      'Blur',
      'Album Art Background',
      'Lock Screen',
      'Lock Screen Artwork',
      'Now Playing Artwork',
    ]);
    final showStorage = _matchesQuery([
      'Storage',
      'History',
      'Clear',
    ]);
    final showDownloads = _matchesQuery([
      'Downloads',
      'Smart Downloads',
      'Offline',
      'Wi-Fi',
      'Liked Songs',
      'Storage Limit',
      'Album Art',
      'Metadata',
      'Embed',
      'Cover',
    ]);
    final showUpdates = _matchesQuery([
      'App Updates',
      'Update',
      'Updates',
      'Version',
      'Check for Updates',
      'Auto-check',
    ]);
    final showAbout = _matchesQuery([
      'About',
      'Last Pause',
      'Auto Pause',
      'GitHub',
      'Source Code',
      'Report an Issue',
      'Issues',
      'Releases',
    ]);

    final glass = DwaniGlassTheme.of(context);
    final themeLabel = settings.themeMode.label;

    final countryLabel = DwaniRegion.supported
        .firstWhere(
          (r) => r.code == settings.countryCode,
          orElse: () => const DwaniRegion('IN', 'India'),
        )
        .label;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AuroraBackground(
        child: Stack(
          fit: StackFit.expand,
          children: [
            SafeArea(
            bottom: false,
            child: Column(
              children: [
                // Frosted Glass Top Header Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      _GlassCircleButton(
                        tooltip: 'Back',
                        icon: Icons.arrow_back_ios_new_rounded,
                        iconSize: 17,
                        isDark: isDark,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      Expanded(
                        child: _isSearching
                            ? Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                child: Container(
                                  height: 38,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(19),
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : theme.cardColor,
                                    border: Border.all(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.16)
                                          : theme.colorScheme.outline
                                              .withValues(alpha: 0.2),
                                    ),
                                  ),
                                  child: TextField(
                                    controller: _searchController,
                                    autofocus: true,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: isDark ? Colors.white : null,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Search settings...',
                                      hintStyle: TextStyle(
                                        color: isDark
                                            ? Colors.white
                                                .withValues(alpha: 0.45)
                                            : null,
                                      ),
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              vertical: 9),
                                    ),
                                    onChanged: (val) =>
                                        setState(() => _searchQuery = val),
                                  ),
                                ),
                              )
                            : Text(
                                'Settings',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: isDark ? Colors.white : null,
                                ),
                              ),
                      ),
                      _GlassCircleButton(
                        tooltip: _isSearching ? 'Close search' : 'Search',
                        icon: _isSearching
                            ? Icons.close_rounded
                            : Icons.search_rounded,
                        iconSize: 20,
                        isDark: isDark,
                        onPressed: () {
                          setState(() {
                            _isSearching = !_isSearching;
                            if (!_isSearching) {
                              _searchQuery = '';
                              _searchController.clear();
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ),

                // Main Scrollable Glass Settings List
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                    children: [
                      // Profile / Account Header Card with Neon Gradient Ring
                      if (_searchQuery.trim().isEmpty) ...[
                        _SettingsGlassCard(
                          isDark: isDark,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                padding: const EdgeInsets.all(2.2),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: glass.activePillGradient,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: glass.accentPrimary
                                          .withValues(alpha: 0.25),
                                      blurRadius: 12,
                                    ),
                                  ],
                                ),
                                child: ClipOval(
                                  child: auth.isSignedIn &&
                                          (auth.account?.avatarUrl.isNotEmpty ??
                                              false)
                                      ? ArtworkImage(
                                          url: auth.account!.avatarUrl,
                                          size: 52,
                                          circular: true,
                                          fallbackIcon: Icons.person_rounded,
                                        )
                                      : Image.asset(
                                          'assets/images/dwani_logo.png',
                                          width: 52,
                                          height: 52,
                                          fit: BoxFit.cover,
                                        ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      auth.isSignedIn
                                          ? (auth.account?.name ?? 'Signed In')
                                          : 'Spotune',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? Colors.white : null,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      auth.isSignedIn
                                          ? (auth.account?.handle.isNotEmpty ==
                                                  true
                                              ? '${auth.account!.handle} • YouTube Music'
                                              : 'YouTube Music Connected')
                                          : 'Sign in with your Google account for personalized content',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 12,
                                        color: isDark
                                            ? Colors.white
                                                .withValues(alpha: 0.62)
                                            : theme
                                                .colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () async {
                                  if (auth.isSignedIn) {
                                    await auth.signOut();
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                            'Signed out of YouTube Music'),
                                      ),
                                    );
                                  } else {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const YtmSignInScreen(),
                                      ),
                                    );
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : DwaniColors.seed
                                            .withValues(alpha: 0.12),
                                    border: Border.all(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.20)
                                          : DwaniColors.seed
                                              .withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Text(
                                    auth.isSignedIn ? 'Sign Out' : 'Sign In',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: glass.accentPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // ACCOUNT & SERVICES
                      if (showAccount) ...[
                        _SettingsSectionHeader(
                          title: 'YouTube Music Account',
                          isDark: isDark,
                        ),
                        _SettingsGlassCard(
                          isDark: isDark,
                          child: Column(
                            children: [
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Google Account',
                                subtitle: auth.isSignedIn
                                    ? '${auth.account?.name ?? 'Connected'}${auth.account?.handle.isNotEmpty == true ? ' • ${auth.account!.handle}' : ''} • Personalized content active'
                                    : 'Sign in with your Google account for personalized content.',
                                trailingValue: auth.isSignedIn
                                    ? (auth.isLoading ? 'Syncing…' : 'Synced')
                                    : 'Connect',
                                showChevron: true,
                                onTap: () async {
                                  if (!auth.isSignedIn) {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const YtmSignInScreen(),
                                      ),
                                    );
                                  } else {
                                    await auth.refreshYtmLibrary(
                                      countryCode: settings.countryCode,
                                    );
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Synced Google account library & personalized content',
                                        ),
                                      ),
                                    );
                                  }
                                },
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'JioSaavn',
                                subtitle: jioSaavn?.isSignedIn == true
                                    ? 'Signed in as ${jioSaavn?.profile?.displayName ?? 'JioSaavn User'} • ${jioSaavn?.playlists.length ?? 0} playlists • ${jioSaavn?.likedTracks.length ?? 0} liked'
                                    : 'Sign in to connect your playlists and Liked Songs',
                                trailingValue: jioSaavn?.isSignedIn == true
                                    ? 'Connected'
                                    : null,
                                showChevron: true,
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const JioSaavnScreen(),
                                    ),
                                  );
                                },
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Spotify',
                                subtitle: spotify?.isSignedIn == true
                                    ? 'Signed in as ${spotify?.profile?.displayName ?? 'Spotify User'} • ${spotify?.playlists.length ?? 0} playlists • ${spotify?.likedTracks.length ?? 0} liked'
                                    : 'Sign in via OAuth to connect playlists, Liked Songs & search',
                                trailingValue: spotify?.isSignedIn == true
                                    ? 'Connected'
                                    : null,
                                showChevron: true,
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const SpotifyScreen(),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // PLAYBACK & BACKGROUND
                      if (showPlayback) ...[
                        _SettingsSectionHeader(
                          title: 'Playback & Background',
                          isDark: isDark,
                        ),
                        _SettingsGlassCard(
                          isDark: isDark,
                          child: Column(
                            children: [
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Background Playback',
                                subtitle: !kIsWeb &&
                                        defaultTargetPlatform ==
                                            TargetPlatform.windows
                                    ? 'Keep playing in system tray when minimized'
                                    : 'Notification, lockscreen & headset controls',
                                trailing: Switch(
                                  value: settings.backgroundPlayEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setBackgroundPlayEnabled(val),
                                ),
                                onTap: () => settings.setBackgroundPlayEnabled(
                                  !settings.backgroundPlayEnabled,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Autoplay',
                                subtitle:
                                    'Keep playing similar songs when your queue ends',
                                trailing: Switch(
                                  value: settings.autoplayEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setAutoplayEnabled(val),
                                ),
                                onTap: () => settings.setAutoplayEnabled(
                                  !settings.autoplayEnabled,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Automix',
                                subtitle: settings.automixEnabled
                                    ? 'Adaptive DJ-style transitions between tracks'
                                    : 'Smart seamless transitions based on track length',
                                trailing: Switch(
                                  value: settings.automixEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setAutomixEnabled(val),
                                ),
                                onTap: () => settings.setAutomixEnabled(
                                  !settings.automixEnabled,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Crossfade',
                                subtitle: settings.crossfadeDurationSeconds == 0
                                    ? (settings.automixEnabled
                                        ? 'Managed by Automix (adaptive blend)'
                                        : 'Off — play tracks back to back')
                                    : 'Blend songs over ${settings.crossfadeDurationSeconds}s',
                                trailingValue:
                                    settings.crossfadeDurationSeconds == 0
                                        ? (settings.automixEnabled
                                            ? 'Auto'
                                            : 'Off')
                                        : '${settings.crossfadeDurationSeconds}s',
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                child: Column(
                                  children: [
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        activeTrackColor: glass.accentPrimary,
                                        inactiveTrackColor: isDark
                                            ? Colors.white
                                                .withValues(alpha: 0.14)
                                            : Colors.black
                                                .withValues(alpha: 0.12),
                                        thumbColor: Colors.white,
                                        overlayColor: glass.accentPrimary
                                            .withValues(alpha: 0.18),
                                      ),
                                      child: Slider(
                                        value: settings.crossfadeDurationSeconds
                                            .toDouble(),
                                        min: 0,
                                        max: 12,
                                        divisions: 12,
                                        label: settings
                                                    .crossfadeDurationSeconds ==
                                                0
                                            ? (settings.automixEnabled
                                                ? 'Auto'
                                                : 'Off')
                                            : '${settings.crossfadeDurationSeconds}s',
                                        onChanged: (val) =>
                                            settings.setCrossfadeDurationSeconds(
                                          val.round(),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            settings.automixEnabled
                                                ? 'Auto'
                                                : 'Off',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: theme.colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                          ),
                                          Text(
                                            '6s',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: theme.colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                          ),
                                          Text(
                                            '12s',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                              color: theme.colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Shake to Change Track',
                                subtitle: !settings.shakeSupported
                                    ? 'Requires a device accelerometer sensor'
                                    : settings.shakeToSkipEnabled
                                        ? '${settings.shakeSensitivity.label} sensitivity (${settings.shakeSensitivity.description})'
                                        : 'Off — shake phone to skip next',
                                trailing: Switch(
                                  value: settings.shakeSupported
                                      ? settings.shakeToSkipEnabled
                                      : false,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: settings.shakeSupported
                                      ? (val) =>
                                          settings.setShakeToSkipEnabled(val)
                                      : null,
                                ),
                                onTap: settings.shakeSupported
                                    ? () => settings.setShakeToSkipEnabled(
                                          !settings.shakeToSkipEnabled,
                                        )
                                    : null,
                              ),
                              if (settings.shakeSupported &&
                                  settings.shakeToSkipEnabled) ...[
                                _SettingsGlassDivider(isDark: isDark),
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 10, 16, 12),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: SegmentedButton<ShakeSensitivity>(
                                      segments: ShakeSensitivity.values
                                          .map(
                                            (s) =>
                                                ButtonSegment<ShakeSensitivity>(
                                              value: s,
                                              label: Text(s.label),
                                            ),
                                          )
                                          .toList(),
                                      selected: {settings.shakeSensitivity},
                                      onSelectionChanged: (sel) =>
                                          settings.setShakeSensitivity(sel.first),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // WAKE-UP ALARM
                      if (showWakeAlarm) ...[
                        _SettingsSectionHeader(
                          title: 'Wake-up Alarm',
                          isDark: isDark,
                        ),
                        _SettingsGlassCard(
                          isDark: isDark,
                          child: Column(
                            children: [
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Wake-up Alarm',
                                subtitle: wakeAlarm == null ||
                                        !wakeAlarm.config.enabled
                                    ? 'Off · wake to a playlist, Liked Songs, downloads, AI DJ or radio'
                                    : 'Next: ${wakeAlarm.nextAlarmLabel ?? WakeAlarmLogic.formatTime(wakeAlarm.config.hour, wakeAlarm.config.minute)} · ${wakeAlarm.config.sourceLabel}',
                                trailingValue:
                                    wakeAlarm?.config.enabled == true
                                        ? WakeAlarmLogic.formatTime(
                                            wakeAlarm!.config.hour,
                                            wakeAlarm.config.minute,
                                          )
                                        : 'Off',
                                showChevron: true,
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const WakeAlarmScreen(),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // AUDIO QUALITY & EQUALIZER
                      if (showAudio) ...[
                        _SettingsSectionHeader(
                          title: 'Audio Quality & Equalizer',
                          isDark: isDark,
                        ),
                        _SettingsGlassCard(
                          isDark: isDark,
                          child: Column(
                            children: [
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Streaming Audio Quality',
                                subtitle: settings.audioQuality.description,
                                trailingValue: settings.audioQuality.label,
                                showChevron: true,
                                onTap: () => _showAudioQualityPickerSheet(
                                  context,
                                  settings,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Audio Format',
                                subtitle: settings.audioFormat.description,
                                trailingValue: settings.audioFormat.label,
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                child: SizedBox(
                                  width: double.infinity,
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: AudioFormatPreference.values
                                        .map(
                                          (fmt) => ChoiceChip(
                                            label: Text(fmt.label),
                                            visualDensity:
                                                VisualDensity.compact,
                                            selected:
                                                settings.audioFormat == fmt,
                                            onSelected: (_) =>
                                                settings.setAudioFormat(fmt),
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Normalize Volume',
                                subtitle: settings.normalizeVolumeEnabled
                                    ? 'Evens out loud and quiet songs (${settings.loudnessTarget.label.toLowerCase()} level)'
                                    : 'Songs play at their original loudness',
                                trailing: Switch(
                                  value: settings.normalizeVolumeEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setNormalizeVolumeEnabled(val),
                                ),
                                onTap: () =>
                                    settings.setNormalizeVolumeEnabled(
                                  !settings.normalizeVolumeEnabled,
                                ),
                              ),
                              if (settings.normalizeVolumeEnabled)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: SegmentedButton<LoudnessTarget>(
                                      segments: LoudnessTarget.values
                                          .map(
                                            (t) =>
                                                ButtonSegment<LoudnessTarget>(
                                              value: t,
                                              label: Text(t.label),
                                            ),
                                          )
                                          .toList(),
                                      selected: {settings.loudnessTarget},
                                      onSelectionChanged: (sel) =>
                                          settings.setLoudnessTarget(sel.first),
                                    ),
                                  ),
                                ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: settings.losslessModuleName,
                                subtitle: settings.losslessModuleConfigured
                                    ? 'FLAC / ALAC / WAV • Falls back to YouTube Music'
                                    : 'Configure Hi-Res source (YouTube Music fallback)',
                                trailingValue: settings.losslessModuleConfigured
                                    ? 'Active'
                                    : 'Setup',
                                showChevron: true,
                                onTap: () =>
                                    showLosslessModuleConfigDialog(context),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Audio Pipeline',
                                subtitle:
                                    'Normalization, EQ presets, enhancer, crossfade — one chain',
                                trailingValue: settings.equalizerEnabled
                                    ? settings.eqPreset.label
                                    : 'Open',
                                showChevron: true,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const AudioPipelineScreen(),
                                  ),
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'System Equalizer',
                                subtitle: player.androidAudioSessionId != null &&
                                        player.androidAudioSessionId! > 0
                                    ? 'Tune EQ & sound effects for active playback'
                                    : 'Open device equalizer & audio effects panel',
                                trailingValue: 'Open',
                                showChevron: true,
                                onTap: () async {
                                  final result =
                                      await player.openSystemEqualizer();
                                  if (!context.mounted) return;
                                  if (!result.opened) {
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                            'No system equalizer app found on this device.'),
                                      ),
                                    );
                                  } else if (!result.isSystemEq) {
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Opened device Sound Settings (no dedicated EQ panel).',
                                        ),
                                      ),
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // PREFERENCES & APPEARANCE
                      if (showAppearance) ...[
                        _SettingsSectionHeader(
                          title: 'Preferences & Appearance',
                          isDark: isDark,
                        ),
                        _SettingsGlassCard(
                          isDark: isDark,
                          child: Column(
                            children: [
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Theme',
                                trailingValue: themeLabel,
                                showChevron: true,
                                onTap: () => _showThemePickerSheet(
                                  context,
                                  settings,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Player Theme',
                                subtitle: settings.playerTheme.description,
                                trailingValue: settings.playerTheme.label,
                                showChevron: true,
                                onTap: () => showPlayerThemePickerSheet(
                                  context,
                                  settings,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Home Style',
                                subtitle: settings.homeStyle.description,
                                trailingValue: settings.homeStyle.label,
                                showChevron: true,
                                onTap: () => _showHomeStyleSheet(
                                  context,
                                  settings,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Animated Cover Art',
                                subtitle:
                                    'Play looping motion sleeves from Apple Music, BetterLyrics & iTunes Video.',
                                trailing: Switch(
                                  value: settings.animatedCoverArtEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setAnimatedCoverArtEnabled(val),
                                ),
                                onTap: () =>
                                    settings.setAnimatedCoverArtEnabled(
                                  !settings.animatedCoverArtEnabled,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Animated Cover Provider',
                                subtitle:
                                    settings.animatedCoverProvider.description,
                                trailingValue:
                                    settings.animatedCoverProvider.label,
                                showChevron: true,
                                onTap: () => _showAnimatedCoverProviderSheet(
                                  context,
                                  settings,
                                  player,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Full Cover Art',
                                subtitle:
                                    'Run cover art edge-to-edge across the player instead of a square sleeve.',
                                trailing: Switch(
                                  value: settings.fullCoverArtEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setFullCoverArtEnabled(val),
                                ),
                                onTap: () => settings.setFullCoverArtEnabled(
                                  !settings.fullCoverArtEnabled,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Background Album Art',
                                subtitle:
                                    'Blurred cover art behind Now Playing, karaoke and the mini player.',
                                trailing: Switch(
                                  value: settings.backgroundAlbumArtEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) => settings
                                      .setBackgroundAlbumArtEnabled(val),
                                ),
                                onTap: () =>
                                    settings.setBackgroundAlbumArtEnabled(
                                  !settings.backgroundAlbumArtEnabled,
                                ),
                              ),
                              if (settings.backgroundAlbumArtEnabled)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                      16, 0, 16, 12),
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: glass.accentPrimary,
                                      inactiveTrackColor: isDark
                                          ? Colors.white
                                              .withValues(alpha: 0.14)
                                          : Colors.black
                                              .withValues(alpha: 0.12),
                                      thumbColor: Colors.white,
                                      overlayColor: glass.accentPrimary
                                          .withValues(alpha: 0.18),
                                    ),
                                    child: Slider(
                                      value: settings.backgroundAlbumArtBlur,
                                      min: 0,
                                      max: 60,
                                      divisions: 30,
                                      label:
                                          'Blur ${settings.backgroundAlbumArtBlur.round()}',
                                      onChanged: (val) => settings
                                          .setBackgroundAlbumArtBlur(val),
                                    ),
                                  ),
                                ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Visualizer',
                                subtitle:
                                    'Beat-synced waveform and spectrum in Now Playing. Off stops audio capture and saves battery.',
                                trailing: Switch(
                                  value: settings.visualizerEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setVisualizerEnabled(val),
                                ),
                                onTap: () => settings.setVisualizerEnabled(
                                  !settings.visualizerEnabled,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Lock Screen Artwork',
                                subtitle: settings.fullLockScreenArtwork
                                    ? 'Full: large square album art on the lock screen and media notification. iOS/Android decide the layout; Spotune supplies full-size art.'
                                    : 'Standard: original thumbnail on the lock screen. Turn on for large square album art.',
                                trailing: Switch(
                                  value: settings.fullLockScreenArtwork,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setFullLockScreenArtwork(val),
                                ),
                                onTap: () =>
                                    settings.setFullLockScreenArtwork(
                                  !settings.fullLockScreenArtwork,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Auto Play Full Cover',
                                subtitle:
                                    'Automatically play Canvas, motion art & videos edge-to-edge in Now Playing.',
                                trailing: Switch(
                                  value: settings.canvasFullCoverEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setCanvasFullCoverEnabled(val),
                                ),
                                onTap: () => settings.setCanvasFullCoverEnabled(
                                  !settings.canvasFullCoverEnabled,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Liquid Glass',
                                subtitle:
                                    'Real refracting glass on the floating nav bar and mini player. Android 12+ only; uses more GPU.',
                                trailing: Switch(
                                  value: settings.liquidGlassSupported
                                      ? settings.liquidGlassEnabled
                                      : false,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: settings.liquidGlassSupported
                                      ? (val) =>
                                          settings.setLiquidGlassEnabled(val)
                                      : null,
                                ),
                                onTap: settings.liquidGlassSupported
                                    ? () => settings.setLiquidGlassEnabled(
                                        !settings.liquidGlassEnabled,
                                      )
                                    : () {
                                        messenger.showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Liquid Glass requires Android 12 or higher.',
                                            ),
                                          ),
                                        );
                                      },
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Country / Region',
                                trailingValue: countryLabel,
                                showChevron: true,
                                onTap: () => _showCountryPickerSheet(
                                  context,
                                  settings,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Lyrics Provider',
                                subtitle: settings.lyricsProvider.description,
                                trailingValue: settings.lyricsProvider.label,
                                showChevron: true,
                                onTap: () => _showDefaultLyricsProviderSheet(
                                  context,
                                  settings,
                                  player,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Lyrics Script',
                                subtitle:
                                    'Show Malayalam lyrics in Manglish (Latin letters)',
                                trailingValue:
                                    settings.lyricsScriptMode.label,
                                showChevron: true,
                                onTap: () => _showLyricsScriptSheet(
                                  context,
                                  settings,
                                ),
                              ),
                              if (!kIsWeb &&
                                  defaultTargetPlatform ==
                                      TargetPlatform.android) ...[
                                _SettingsGlassDivider(isDark: isDark),
                                _SettingsGlassRow(
                                  isDark: isDark,
                                  title: 'Home Screen Widgets',
                                  subtitle:
                                      '4×2 player & 4×1 mini bar synced with your theme',
                                  trailingValue: '2 styles',
                                  showChevron: true,
                                  onTap: () => _showHomeWidgetsSheet(
                                    context,
                                    settings,
                                    player,
                                    library,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // DOWNLOADS & OFFLINE
                      if (showDownloads) ...[
                        _SettingsSectionHeader(
                          title: 'Downloads & Offline',
                          isDark: isDark,
                        ),
                        _SettingsGlassCard(
                          isDark: isDark,
                          child: Column(
                            children: [
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Smart Downloads',
                                subtitle: smart?.statusText ??
                                    'Automatically keep liked songs '
                                        'downloaded for offline listening',
                                trailing: Switch(
                                  value: settings.smartDownloadsEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setSmartDownloadsEnabled(val),
                                ),
                                onTap: () =>
                                    settings.setSmartDownloadsEnabled(
                                  !settings.smartDownloadsEnabled,
                                ),
                              ),
                              if (settings.smartDownloadsEnabled) ...[
                                _SettingsGlassDivider(isDark: isDark),
                                _SettingsGlassRow(
                                  isDark: isDark,
                                  title: 'Download Liked Songs',
                                  subtitle:
                                      'New likes are downloaded automatically',
                                  trailing: Switch(
                                    value: settings.smartDownloadLiked,
                                    activeThumbColor: Colors.white,
                                    activeTrackColor: glass.accentPrimary,
                                    onChanged: (val) =>
                                        settings.setSmartDownloadLiked(val),
                                  ),
                                  onTap: () =>
                                      settings.setSmartDownloadLiked(
                                    !settings.smartDownloadLiked,
                                  ),
                                ),
                                _SettingsGlassDivider(isDark: isDark),
                                _SettingsGlassRow(
                                  isDark: isDark,
                                  title: 'Wi-Fi Only',
                                  subtitle:
                                      'Pause smart downloads on mobile data',
                                  trailing: Switch(
                                    value: settings.smartWifiOnly,
                                    activeThumbColor: Colors.white,
                                    activeTrackColor: glass.accentPrimary,
                                    onChanged: (val) =>
                                        settings.setSmartWifiOnly(val),
                                  ),
                                  onTap: () => settings.setSmartWifiOnly(
                                    !settings.smartWifiOnly,
                                  ),
                                ),
                                _SettingsGlassDivider(isDark: isDark),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                      16, 10, 16, 12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Storage limit • '
                                        '${DownloadedSong.formatByteSize(library.totalDownloadBytes)} used',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          fontSize: 12,
                                          color: isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.56)
                                              : theme.colorScheme
                                                  .onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      SizedBox(
                                        width: double.infinity,
                                        child:
                                            SegmentedButton<SmartStorageLimit>(
                                          segments: SmartStorageLimit.values
                                              .map(
                                                (l) => ButtonSegment<
                                                    SmartStorageLimit>(
                                                  value: l,
                                                  label: Text(l.label),
                                                ),
                                              )
                                              .toList(),
                                          selected: {
                                            settings.smartStorageLimit
                                          },
                                          onSelectionChanged: (sel) =>
                                              settings.setSmartStorageLimit(
                                                  sel.first),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Over the limit, least-played smart '
                                        'downloads are removed. Manual '
                                        'downloads are never deleted.',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          fontSize: 11.5,
                                          color: isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.45)
                                              : theme.colorScheme
                                                  .onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Offline Mode',
                                subtitle: smart == null
                                    ? 'Only downloaded songs will play'
                                    : smart.manualOffline
                                        ? 'On • only downloaded songs play'
                                        : smart.isOffline
                                            ? 'No connection • showing downloads'
                                            : 'Only downloaded songs will play',
                                trailing: Switch(
                                  value: smart?.manualOffline ?? false,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: smart == null
                                      ? null
                                      : (val) => smart.setManualOffline(val),
                                ),
                                onTap: smart == null
                                    ? null
                                    : () => smart.setManualOffline(
                                          !smart.manualOffline,
                                        ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Embed Album Art',
                                subtitle:
                                    'Save cover art, title, artist and album '
                                    'inside downloaded files',
                                trailing: Switch(
                                  value: settings.embedAlbumArtEnabled,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: glass.accentPrimary,
                                  onChanged: (val) =>
                                      settings.setEmbedAlbumArtEnabled(val),
                                ),
                                onTap: () =>
                                    settings.setEmbedAlbumArtEnabled(
                                  !settings.embedAlbumArtEnabled,
                                ),
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Fix Existing Downloads',
                                subtitle: _retaggingDownloads
                                    ? (_retagProgress ??
                                        'Embedding album art…')
                                    : 'Add album art & metadata to songs '
                                        'already downloaded',
                                showChevron: !_retaggingDownloads,
                                onTap: _retaggingDownloads
                                    ? null
                                    : () async {
                                        if (library.downloadedEntries
                                            .isEmpty) {
                                          messenger.showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                  'No downloads yet'),
                                            ),
                                          );
                                          return;
                                        }
                                        setState(() {
                                          _retaggingDownloads = true;
                                          _retagProgress = null;
                                        });
                                        try {
                                          final result = await library
                                              .retagExistingDownloads(
                                            onProgress: (done, total) {
                                              if (mounted) {
                                                setState(() {
                                                  _retagProgress =
                                                      'Embedding album art… '
                                                      '$done/$total';
                                                });
                                              }
                                            },
                                          );
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                'Album art added to '
                                                '${result.tagged} of '
                                                '${result.total} downloads'
                                                '${result.skipped > 0 ? ' • ${result.skipped} unsupported format' : ''}'
                                                '${result.failed > 0 ? ' • ${result.failed} failed' : ''}'
                                                '${result.artworkMissing > 0 ? ' • ${result.artworkMissing} without artwork' : ''}',
                                              ),
                                            ),
                                          );
                                        } finally {
                                          if (mounted) {
                                            setState(() {
                                              _retaggingDownloads = false;
                                              _retagProgress = null;
                                            });
                                          }
                                        }
                                      },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // STORAGE & HISTORY
                      if (showStorage) ...[
                        _SettingsSectionHeader(
                          title: 'Storage & History',
                          isDark: isDark,
                        ),
                        _SettingsGlassCard(
                          isDark: isDark,
                          child: Column(
                            children: [
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Clear listening history',
                                showChevron: true,
                                onTap: () async {
                                  await library.clearHistory();
                                  messenger.showSnackBar(
                                    const SnackBar(
                                        content:
                                            Text('Listening history cleared')),
                                  );
                                },
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Clear search history',
                                showChevron: true,
                                onTap: () async {
                                  await library.clearSearchHistory();
                                  messenger.showSnackBar(
                                    const SnackBar(
                                        content:
                                            Text('Search history cleared')),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // APP UPDATES
                      if (showUpdates) ...[
                        _SettingsSectionHeader(
                          title: 'App Updates',
                          isDark: isDark,
                        ),
                        ListenableBuilder(
                          listenable: AppUpdateService.instance,
                          builder: (context, _) {
                            final updater = AppUpdateService.instance;
                            final release = updater.availableRelease;
                            final String subtitle;
                            if (updater.status == AppUpdateStatus.checking) {
                              subtitle = 'Checking for updates...';
                            } else if (updater.status ==
                                AppUpdateStatus.downloading) {
                              final pct =
                                  (updater.downloadProgress * 100).round();
                              subtitle = 'Downloading update • $pct%';
                            } else if (updater.status ==
                                AppUpdateStatus.readyToInstall) {
                              subtitle =
                                  '${release?.displayVersion ?? 'Update'} downloaded • Tap to install';
                            } else if (updater.hasUpdate && release != null) {
                              subtitle =
                                  'New version ${release.displayVersion} available';
                            } else if (updater.status ==
                                AppUpdateStatus.upToDate) {
                              subtitle =
                                  'Up to date • ${updater.currentVersion.shortVersion}';
                            } else if (updater.hasConfiguredSource) {
                              subtitle =
                                  '${updater.currentVersion.shortVersion} • ${updater.rawSourceInput}';
                            } else {
                              subtitle =
                                  '${updater.currentVersion.shortVersion} • Configure update source';
                            }

                            return _SettingsGlassCard(
                              isDark: isDark,
                              child: Column(
                                children: [
                                  _SettingsGlassRow(
                                    isDark: isDark,
                                    title: 'Check for Updates',
                                    subtitle: subtitle,
                                    trailingValue: updater.hasUpdate
                                        ? (release?.displayVersion ?? 'New')
                                        : updater.currentVersion.shortVersion,
                                    showChevron: true,
                                    onTap: () => showAppUpdateSheet(context),
                                  ),
                                  _SettingsGlassDivider(isDark: isDark),
                                  _SettingsGlassRow(
                                    isDark: isDark,
                                    title: 'Auto-Check on Launch',
                                    subtitle:
                                        'Silently check for new Spotune releases',
                                    trailing: Switch(
                                      value: updater.autoCheckEnabled,
                                      activeThumbColor: Colors.white,
                                      activeTrackColor: glass.accentPrimary,
                                      onChanged: (val) =>
                                          updater.setAutoCheckEnabled(val),
                                    ),
                                    onTap: () => updater.setAutoCheckEnabled(
                                      !updater.autoCheckEnabled,
                                    ),
                                  ),
                                  _SettingsGlassDivider(isDark: isDark),
                                  _SettingsGlassRow(
                                    isDark: isDark,
                                    title: 'Update Notifications',
                                    subtitle:
                                        'Show a notification when a new update is ready',
                                    trailing: Switch(
                                      value: updater.updateNotificationsEnabled,
                                      activeThumbColor: Colors.white,
                                      activeTrackColor: glass.accentPrimary,
                                      onChanged: (val) => updater
                                          .setUpdateNotificationsEnabled(val),
                                    ),
                                    onTap: () =>
                                        updater.setUpdateNotificationsEnabled(
                                      !updater.updateNotificationsEnabled,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 18),
                      ],

                      // ABOUT
                      if (showAbout) ...[
                        _SettingsSectionHeader(
                          title: 'About',
                          isDark: isDark,
                        ),
                        _SettingsGlassCard(
                          isDark: isDark,
                          child: Column(
                            children: [
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'GitHub',
                                subtitle:
                                    'Source code, releases and issues',
                                trailingValue: 'kittuzzzzzzz/Dwani',
                                showChevron: true,
                                onTap: () async {
                                  final opened = await AppUpdateService
                                      .instance
                                      .openExternalUrl(
                                    'https://github.com/kittuzzzzzzz/Dwani',
                                  );
                                  if (!opened) {
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content:
                                            Text('Could not open GitHub'),
                                      ),
                                    );
                                  }
                                },
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Last Pause Reason',
                                subtitle: player.lastPauseReasonLabel ??
                                    'No pause recorded yet',
                                trailingValue: player.lastPauseAt == null
                                    ? null
                                    : '${player.lastPauseAt!.hour.toString().padLeft(2, '0')}:${player.lastPauseAt!.minute.toString().padLeft(2, '0')}',
                              ),
                              _SettingsGlassDivider(isDark: isDark),
                              _SettingsGlassRow(
                                isDark: isDark,
                                title: 'Report an Issue',
                                subtitle: 'Bugs and feature requests',
                                showChevron: true,
                                onTap: () async {
                                  final opened = await AppUpdateService
                                      .instance
                                      .openExternalUrl(
                                    'https://github.com/kittuzzzzzzz/Dwani/issues',
                                  );
                                  if (!opened) {
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content:
                                            Text('Could not open GitHub'),
                                      ),
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // Version & Account Footer Bar
                      _SettingsGlassCard(
                        isDark: isDark,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            ListenableBuilder(
                              listenable: AppUpdateService.instance,
                              builder: (context, _) {
                                final updater = AppUpdateService.instance;
                                return GestureDetector(
                                  onTap: () => showAppUpdateSheet(context),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Spotune ${updater.currentVersion.shortVersion}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.56)
                                              : theme
                                                  .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                      if (updater.hasUpdate) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            color: glass.accentPrimary
                                                .withValues(alpha: 0.18),
                                            border: Border.all(
                                              color: glass.accentPrimary
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: Text(
                                            'Update available',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: glass.accentPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                            GestureDetector(
                              onTap: () async {
                                if (auth.isSignedIn) {
                                  await auth.signOut();
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                          'Signed out of YouTube Music'),
                                    ),
                                  );
                                } else {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const YtmSignInScreen(),
                                    ),
                                  );
                                }
                              },
                              child: Text(
                                auth.isSignedIn ? 'Log Out' : 'Sign In',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: auth.isSignedIn
                                      ? const Color(0xFFFF7A85)
                                      : DwaniGlassTheme.of(context)
                                          .accentPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }

  void _showHomeStyleSheet(
    BuildContext context,
    DwaniSettingsProvider settings,
  ) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Home Style',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ),
            for (final style in HomeStyle.values)
              ListTile(
                title: Text(style.label),
                subtitle: Text(style.description),
                trailing: settings.homeStyle == style
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  settings.setHomeStyle(style);
                  Navigator.of(ctx).pop();
                },
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  void _showThemePickerSheet(
    BuildContext context,
    DwaniSettingsProvider settings,
  ) {
    final activeGlass = DwaniGlassTheme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (_, scrollController) => ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Appearance Theme',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                ),
                subtitle: Text('Choose your glassmorphism UI style'),
              ),
              const SizedBox(height: 6),
              ...DwaniThemeMode.values.map((mode) {
                final selected = settings.themeMode == mode;
                final preview = DwaniGlassTheme.forMode(mode);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () {
                        settings.setThemeMode(mode);
                        Navigator.pop(ctx);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          gradient: activeGlass.isDark
                              ? LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    activeGlass.glassTopTint,
                                    activeGlass.glassBottomTint,
                                  ],
                                )
                              : null,
                          color: activeGlass.isDark
                              ? null
                              : Theme.of(context).cardColor,
                          border: Border.all(
                            color: selected
                                ? preview.accentPrimary
                                : activeGlass.glassBorder,
                            width: selected ? 1.6 : 1.0,
                          ),
                          boxShadow: selected
                              ? [
                                  BoxShadow(
                                    color: preview.accentPrimary
                                        .withValues(alpha: 0.22),
                                    blurRadius: 14,
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          children: [
                            // Miniature live glassmorphism UI preview card
                            _ThemeMiniPreview(
                              preview: preview,
                              selected: selected,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    mode.label,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: selected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    mode.description,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: activeGlass.isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.60)
                                              : Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              selected
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: selected ? activeGlass.accentPrimary : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _showAudioQualityPickerSheet(
    BuildContext context,
    DwaniSettingsProvider settings,
  ) {
    final activeGlass = DwaniGlassTheme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const ListTile(
              title: Text(
                'Streaming Audio Quality',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text('Choose preferred quality tier for playback'),
            ),
            ...AudioQualityTier.values.map((tier) {
              final selected = settings.audioQuality == tier;
              return ListTile(
                leading: Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? activeGlass.accentPrimary : null,
                ),
                title: Text(
                  tier.label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                subtitle: Text(tier.description),
                onTap: () {
                  settings.setAudioQuality(tier);
                  Navigator.pop(ctx);
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  void _showCountryPickerSheet(
    BuildContext context,
    DwaniSettingsProvider settings,
  ) {
    final activeGlass = DwaniGlassTheme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const ListTile(
              title: Text(
                'Country / Region',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text('Used for charts and regional discovery'),
            ),
            ...DwaniRegion.supported.map((r) {
              final selected = settings.countryCode == r.code;
              return ListTile(
                leading: Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? activeGlass.accentPrimary : null,
                ),
                title: Text(
                  r.label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                onTap: () {
                  settings.setCountryCode(r.code);
                  Navigator.pop(ctx);
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  void _showDefaultLyricsProviderSheet(
    BuildContext context,
    DwaniSettingsProvider settings,
    DwaniPlayerProvider player,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              const ListTile(
                title: Text(
                  'Default Lyrics Provider',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  'Choose preferred source for song lyrics\nCredit: lrc.red, BiniLyrics, BetterLyrics, LyricsPlus, SimpMusic, Unison, Megalobiz, KuGou, LRCLIB & Genius',
                ),
              ),
              ...LyricsProviderType.values.map((p) {
                final selected = p == settings.lyricsProvider;
                return ListTile(
                  leading: Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected ? DwaniColors.seed : null,
                  ),
                  title: Text(
                    p.label,
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(p.description),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await settings.setLyricsProvider(p);
                    if (player.currentSong != null) {
                      await player.reloadLyrics(provider: p);
                    }
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _showLyricsScriptSheet(
    BuildContext context,
    DwaniSettingsProvider settings,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const ListTile(
              title: Text(
                'Lyrics Script',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                'Malayalam lyrics can be shown in Manglish — '
                'e.g. സ്നേഹം becomes "sneham". Converted on-device, works offline.',
              ),
            ),
            ...LyricsScriptMode.values.map((m) {
              final selected = m == settings.lyricsScriptMode;
              return ListTile(
                leading: Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? DwaniColors.seed : null,
                ),
                title: Text(
                  m.label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                subtitle: Text(m.description),
                onTap: () async {
                  Navigator.pop(ctx);
                  await settings.setLyricsScriptMode(m);
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  void _showAnimatedCoverProviderSheet(
    BuildContext context,
    DwaniSettingsProvider settings,
    DwaniPlayerProvider player,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              const ListTile(
                title: Text(
                  'Animated Cover Provider',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  'Choose source for looping motion artwork across Apple Music, BetterLyrics, and iTunes Video.',
                ),
              ),
              ...AnimatedCoverProviderPreference.values.map((p) {
                final selected = p == settings.animatedCoverProvider;
                return ListTile(
                  leading: Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected ? DwaniColors.seed : null,
                  ),
                  title: Text(
                    p.label,
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(p.description),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await settings.setAnimatedCoverProvider(p);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _showHomeWidgetsSheet(
    BuildContext context,
    DwaniSettingsProvider settings,
    DwaniPlayerProvider player,
    DwaniLibraryProvider library,
  ) {
    final glass = DwaniGlassTheme.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final song = player.currentSong;
    final title = song?.title ?? 'Neon Pulse';
    final artist = song != null && song.artistText.isNotEmpty
        ? song.artistText
        : 'Astral Drift';
    final isPlaying = player.isPlaying;
    final isLiked = song != null && library.isLiked(song.videoId);
    final progress = player.duration.inMilliseconds > 0
        ? (player.position.inMilliseconds / player.duration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.42;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.48,
          maxChildSize: 0.92,
          builder: (_, scrollController) => FutureBuilder<bool>(
            future: HomeWidgetService.instance.isPinSupported(),
            builder: (ctx, snap) {
              final pinSupported = snap.data ?? false;
              return ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Home Screen Widgets',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    subtitle: Text(
                      'Live frosted glass widgets styled with ${settings.themeMode.label}',
                    ),
                  ),
                  const SizedBox(height: 8),
                  _WidgetPreviewCard(
                    kind: DwaniAppWidgetKind.player,
                    glass: glass,
                    pinSupported: pinSupported,
                    onPinTap: () async {
                      final ok = await HomeWidgetService.instance
                          .requestPinWidget(DwaniAppWidgetKind.player);
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Follow your launcher prompt to place Spotune Now Playing.'
                                : 'Long-press your Home Screen → Widgets → Spotune to add this widget.',
                          ),
                        ),
                      );
                    },
                    previewChild: _DwaniPlayerWidgetPreview(
                      glass: glass,
                      song: song,
                      title: title,
                      artist: artist,
                      isPlaying: isPlaying,
                      isLiked: isLiked,
                      progress: progress,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _WidgetPreviewCard(
                    kind: DwaniAppWidgetKind.mini,
                    glass: glass,
                    pinSupported: pinSupported,
                    onPinTap: () async {
                      final ok = await HomeWidgetService.instance
                          .requestPinWidget(DwaniAppWidgetKind.mini);
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Follow your launcher prompt to place Spotune Mini Bar.'
                                : 'Long-press your Home Screen → Widgets → Spotune to add this widget.',
                          ),
                        ),
                      );
                    },
                    previewChild: _DwaniMiniWidgetPreview(
                      glass: glass,
                      song: song,
                      title: title,
                      artist: artist,
                      isPlaying: isPlaying,
                      progress: progress,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Tip: You can also long-press your Home Screen, open Widgets, and drag any Spotune widget onto your home screen.',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: glass.subtleText,
                        ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isDark;

  const _GlassCircleButton({
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    required this.onPressed,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onPressed,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark ? glass.glassControlFill : theme.cardColor,
              border: Border.all(color: glass.glassControlBorder),
            ),
            child: Icon(
              icon,
              size: iconSize,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.88)
                  : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsSectionHeader extends StatelessWidget {
  final String title;
  final bool isDark;

  const _SettingsSectionHeader({
    required this.title,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        title,
        style: theme.textTheme.labelMedium?.copyWith(
          fontSize: 12.5,
          letterSpacing: 0.7,
          fontWeight: FontWeight.w700,
          color: glass.subtleText,
        ),
      ),
    );
  }
}

class _SettingsGlassCard extends StatelessWidget {
  final Widget child;
  final bool isDark;
  final EdgeInsetsGeometry? padding;

  const _SettingsGlassCard({
    required this.child,
    required this.isDark,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return AuroraGlassCard(
      padding: padding,
      borderRadius: 18,
      child: child,
    );
  }
}

class _SettingsGlassDivider extends StatelessWidget {
  final bool isDark;

  const _SettingsGlassDivider({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.6,
      indent: 16,
      endIndent: 16,
      color: DwaniGlassTheme.of(context).dividerColor,
    );
  }
}

class _SettingsGlassRow extends StatelessWidget {
  final bool isDark;
  final String title;
  final String? subtitle;
  final String? trailingValue;
  final bool showChevron;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _SettingsGlassRow({
    required this.isDark,
    required this.title,
    this.subtitle,
    this.trailingValue,
    this.showChevron = false,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : null,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.56)
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingValue != null) ...[
                const SizedBox(width: 8),
                Text(
                  trailingValue!,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: DwaniGlassTheme.of(context).accentPrimary,
                  ),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ] else if (showChevron) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.45)
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeMiniPreview extends StatelessWidget {
  final DwaniGlassTheme preview;
  final bool selected;

  const _ThemeMiniPreview({
    required this.preview,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 58,
      height: 54,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: preview.backgroundGradient,
        ),
        border: Border.all(
          color: selected ? preview.accentPrimary : preview.glassBorder,
          width: selected ? 1.8 : 1.0,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -8,
            top: -8,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: preview.topRightGlow.withValues(
                  alpha: preview.isDark ? 0.42 : 0.22,
                ),
              ),
            ),
          ),
          Positioned(
            left: -8,
            bottom: -10,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: preview.topLeftGlow.withValues(
                  alpha: preview.isDark ? 0.34 : 0.18,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Mini frosted glass card inside preview
                Container(
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    gradient: LinearGradient(
                      colors: [preview.glassTopTint, preview.glassBottomTint],
                    ),
                    border: Border.all(
                      color: preview.glassBorder,
                      width: 0.7,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: preview.activePillGradient,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Container(
                          height: 3.5,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(2),
                            color: preview.isDark
                                ? Colors.white.withValues(alpha: 0.55)
                                : Colors.black.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Mini glowing progress / pill accent bar
                Container(
                  height: 6,
                  width: 34,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    gradient: LinearGradient(
                      colors: preview.activePillGradient,
                    ),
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

class _WidgetPreviewCard extends StatelessWidget {
  final DwaniAppWidgetKind kind;
  final DwaniGlassTheme glass;
  final bool pinSupported;
  final VoidCallback onPinTap;
  final Widget previewChild;

  const _WidgetPreviewCard({
    required this.kind,
    required this.glass,
    required this.pinSupported,
    required this.onPinTap,
    required this.previewChild,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = glass.isDark ? Colors.white : const Color(0xFF0F172A);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: glass.isDark
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [glass.glassTopTint, glass.glassBottomTint],
              )
            : null,
        color: glass.isDark ? null : Theme.of(context).cardColor,
        border: Border.all(color: glass.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kind.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      kind.subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: glass.subtleText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: onPinTap,
                style: FilledButton.styleFrom(
                  backgroundColor: glass.accentPrimary,
                  foregroundColor:
                      glass.isDark ? const Color(0xFF070812) : Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  pinSupported
                      ? Icons.add_to_home_screen_rounded
                      : Icons.widgets_rounded,
                  size: 16,
                ),
                label: Text(
                  pinSupported ? 'Add to Home' : 'How to Add',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          previewChild,
        ],
      ),
    );
  }
}

class _DwaniPlayerWidgetPreview extends StatelessWidget {
  final DwaniGlassTheme glass;
  final SongItem? song;
  final String title;
  final String artist;
  final bool isPlaying;
  final bool isLiked;
  final double progress;

  const _DwaniPlayerWidgetPreview({
    required this.glass,
    required this.song,
    required this.title,
    required this.artist,
    required this.isPlaying,
    required this.isLiked,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = glass.isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = glass.isDark
        ? Colors.white.withValues(alpha: 0.72)
        : const Color(0xFF475569);

    return _AuroraWidgetFrame(
      glass: glass,
      borderRadius: 22,
      padding: const EdgeInsets.all(13),
      child: Row(
        children: [
          _WidgetPreviewArt(
            song: song,
            glass: glass,
            size: 76,
            radius: 14,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: glass.glassControlFill,
                        border: Border.all(color: glass.glassControlBorder),
                      ),
                      child: Text(
                        'DWANI',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: glass.accentPrimary,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      isPlaying ? 'Playing' : 'Ready',
                      style: TextStyle(fontSize: 10.5, color: glass.subtleText),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      isLiked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 16,
                      color: isLiked ? DwaniColors.favorite : textColor,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: textColor,
                  ),
                ),
                Text(
                  artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: subColor),
                ),
                const SizedBox(height: 8),
                _PreviewProgressBar(glass: glass, progress: progress, height: 4),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _PreviewControlBtn(
                      glass: glass,
                      icon: Icons.skip_previous_rounded,
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: glass.activePillGradient,
                        ),
                      ),
                      child: Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    _PreviewControlBtn(
                      glass: glass,
                      icon: Icons.skip_next_rounded,
                      size: 30,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DwaniMiniWidgetPreview extends StatelessWidget {
  final DwaniGlassTheme glass;
  final SongItem? song;
  final String title;
  final String artist;
  final bool isPlaying;
  final double progress;

  const _DwaniMiniWidgetPreview({
    required this.glass,
    required this.song,
    required this.title,
    required this.artist,
    required this.isPlaying,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = glass.isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = glass.isDark
        ? Colors.white.withValues(alpha: 0.72)
        : const Color(0xFF475569);

    return _AuroraWidgetFrame(
      glass: glass,
      borderRadius: 20,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _WidgetPreviewArt(
                song: song,
                glass: glass,
                size: 40,
                radius: 10,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: textColor,
                      ),
                    ),
                    Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: subColor),
                    ),
                  ],
                ),
              ),
              _PreviewControlBtn(
                glass: glass,
                icon: Icons.skip_previous_rounded,
                size: 28,
              ),
              const SizedBox(width: 6),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: glass.activePillGradient),
                ),
                child: Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 6),
              _PreviewControlBtn(
                glass: glass,
                icon: Icons.skip_next_rounded,
                size: 28,
              ),
            ],
          ),
          const SizedBox(height: 6),
          _PreviewProgressBar(glass: glass, progress: progress, height: 3),
        ],
      ),
    );
  }
}

class _AuroraWidgetFrame extends StatelessWidget {
  final DwaniGlassTheme glass;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const _AuroraWidgetFrame({
    required this.glass,
    required this.borderRadius,
    required this.padding,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: glass.backgroundGradient,
        ),
        border: Border.all(color: glass.glassBorder, width: 1.1),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            top: -18,
            child: Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: glass.topRightGlow.withValues(
                  alpha: glass.isDark ? 0.28 : 0.14,
                ),
              ),
            ),
          ),
          Positioned(
            left: -18,
            bottom: -18,
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: glass.topLeftGlow.withValues(
                  alpha: glass.isDark ? 0.22 : 0.10,
                ),
              ),
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

class _WidgetPreviewArt extends StatelessWidget {
  final SongItem? song;
  final DwaniGlassTheme glass;
  final double size;
  final double radius;

  const _WidgetPreviewArt({
    required this.song,
    required this.glass,
    required this.size,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    if (song != null && song!.thumbnailUrl.isNotEmpty) {
      return ArtworkImage(
        url: song!.highResThumbnail,
        fallbackUrls: song!.thumbnailFallbacks,
        size: size,
        borderRadius: radius,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: glass.activePillGradient,
        ),
      ),
      child: Icon(
        Icons.music_note_rounded,
        color: Colors.white,
        size: size * 0.48,
      ),
    );
  }
}

class _PreviewProgressBar extends StatelessWidget {
  final DwaniGlassTheme glass;
  final double progress;
  final double height;

  const _PreviewProgressBar({
    required this.glass,
    required this.progress,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Container(
        height: height,
        width: double.infinity,
        color: glass.isDark
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.black.withValues(alpha: 0.10),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: progress.clamp(0.05, 1.0),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: glass.progressGradient),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewControlBtn extends StatelessWidget {
  final DwaniGlassTheme glass;
  final IconData icon;
  final double size;

  const _PreviewControlBtn({
    required this.glass,
    required this.icon,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: glass.glassControlFill,
        border: Border.all(color: glass.glassControlBorder),
      ),
      child: Icon(
        icon,
        size: size * 0.54,
        color: glass.isDark ? Colors.white : const Color(0xFF1E293B),
      ),
    );
  }
}

/// Auto-sync controls for an imported playlist: source + last-synced
/// label, weekly auto-sync toggle (default on), and manual Sync now.
/// A failed sync leaves the playlist untouched and shows why.
class _ImportedPlaylistSyncCard extends StatelessWidget {
  final LocalPlaylist playlist;

  const _ImportedPlaylistSyncCard({required this.playlist});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final library = context.read<DwaniLibraryProvider>();
    DwaniPlaylistAutoSyncProvider? sync;
    try {
      sync = context.watch<DwaniPlaylistAutoSyncProvider>();
    } on ProviderNotFoundException {
      sync = null;
    }
    final syncing = sync?.isSyncing(playlist.id) ?? false;
    final sourceLabel =
        ImportSourceLabel.fromKey(playlist.importSource)?.label ??
            playlist.importSource ??
            'source';
    return AuroraGlassCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.sync_rounded, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Imported from $sourceLabel • '
                  '${PlaylistAutoSync.lastSyncedLabel(playlist, DateTime.now())}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (syncing)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                TextButton(
                  onPressed: sync == null
                      ? null
                      : () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final outcome = await sync!.syncNow(playlist.id);
                          messenger.showSnackBar(
                            SnackBar(content: Text(outcome.message)),
                          );
                        },
                  child: const Text('Sync now'),
                ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Auto-sync weekly'),
            subtitle: const Text(
              'Adds new songs from the source playlist. '
              'Songs are never removed.',
            ),
            value: playlist.autoSyncEnabled,
            onChanged: (value) =>
                library.setPlaylistAutoSync(playlist.id, value),
          ),
        ],
      ),
    );
  }
}
