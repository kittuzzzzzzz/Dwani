import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/ytmusic_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/offline_banner.dart';
import '../widgets/song_tile.dart';
import 'detail_screens.dart';
import 'hum_search_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  SearchFilter _filter = SearchFilter.all;
  List<String> _suggestions = [];
  SearchResults? _results;
  bool _isSearching = false;
  String? _error;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _suggestions = [];
        _results = null;
        _error = null;
      });
      return;
    }
    if (maybeReadSmartDownloads(context)?.isOffline ?? false) {
      // Offline: no suggestions from the network; body filters downloads.
      setState(() => _suggestions = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final list =
            await YtMusicService.instance.getSearchSuggestions(trimmed);
        if (mounted &&
            !_isSearching &&
            _results == null &&
            _controller.text.trim() == trimmed) {
          setState(() => _suggestions = list);
        }
      } catch (_) {}
    });
  }

  Future<void> _executeSearch(
    String query, {
    SearchFilter? filter,
  }) async {
    _debounce?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    final activeFilter = filter ?? _filter;
    _focusNode.unfocus();
    _controller.text = trimmed;
    _controller.selection = TextSelection.collapsed(offset: trimmed.length);

    if (maybeReadSmartDownloads(context)?.isOffline ?? false) {
      // Offline search is local; _buildBody filters downloaded songs.
      setState(() {
        _filter = activeFilter;
        _isSearching = false;
        _error = null;
        _suggestions = [];
        _results = null;
      });
      return;
    }
    context.read<DwaniLibraryProvider>().addSearchQuery(trimmed);
    final country = context.read<DwaniSettingsProvider>().countryCode;

    setState(() {
      _filter = activeFilter;
      _isSearching = true;
      _error = null;
      _suggestions = [];
    });

    try {
      final res = await YtMusicService.instance.search(
        trimmed,
        filter: activeFilter,
        countryCode: country,
      );
      if (!mounted) return;
      setState(() {
        _results = res;
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Search failed. Please try again.';
        _isSearching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final library = context.watch<DwaniLibraryProvider>();
    final player = context.read<DwaniPlayerProvider>();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  textInputAction: TextInputAction.search,
                  onChanged: _onQueryChanged,
                  onSubmitted: (val) => _executeSearch(val),
                  style: TextStyle(color: isDark ? Colors.white : null),
                  decoration: InputDecoration(
                    hintText: 'Search songs, albums, artists...',
                    hintStyle: TextStyle(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.48)
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: glass.accentPrimary,
                    ),
                    suffixIcon: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _controller,
                      builder: (context, value, _) {
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (value.text.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _debounce?.cancel();
                                  _controller.clear();
                                  setState(() {
                                    _suggestions = [];
                                    _results = null;
                                    _error = null;
                                  });
                                },
                              ),
                            IconButton(
                              key: const ValueKey('open_hum_search'),
                              tooltip: 'Hum to Search (experimental)',
                              icon: Icon(
                                Icons.mic_rounded,
                                color: glass.accentPrimary,
                              ),
                              onPressed: () async {
                                final query =
                                    await Navigator.of(context).push<String>(
                                  MaterialPageRoute(
                                    builder: (_) => const HumSearchScreen(),
                                  ),
                                );
                                if (query != null &&
                                    query.trim().isNotEmpty &&
                                    mounted) {
                                  await _executeSearch(query);
                                }
                              },
                            ),
                          ],
                        );
                      },
                    ),
                    filled: true,
                    fillColor: isDark ? glass.glassControlFill : theme.cardColor,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide(color: glass.glassControlBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide(
                        color: glass.accentPrimary,
                        width: 1.4,
                      ),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const OfflineBanner(
                message: 'Offline • searching your downloads',
              ),
              if (_results != null || _isSearching) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: SearchFilter.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final f = SearchFilter.values[idx];
                      final selected = _filter == f;
                      return AuroraGlassPill(
                        label: f.label,
                        selected: selected,
                        onTap: () {
                          if (_controller.text.trim().isNotEmpty) {
                            _executeSearch(_controller.text, filter: f);
                          } else {
                            setState(() => _filter = f);
                          }
                        },
                      );
                    },
                  ),
                ),
              ],
              Expanded(
                child: _buildBody(theme, isDark, library, player),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    bool isDark,
    DwaniLibraryProvider library,
    DwaniPlayerProvider player,
  ) {
    final glass = DwaniGlassTheme.of(context);
    final offline = maybeWatchSmartDownloads(context)?.isOffline ?? false;
    if (offline) {
      final query = _controller.text.trim().toLowerCase();
      final matches = library.downloadedSongs.where((song) {
        if (query.isEmpty) return true;
        return song.title.toLowerCase().contains(query) ||
            song.artistText.toLowerCase().contains(query) ||
            (song.album?.name.toLowerCase().contains(query) ?? false);
      }).toList();
      if (matches.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  query.isEmpty
                      ? 'No downloads yet. Search needs internet, or '
                          'download songs to listen offline.'
                      : 'No downloaded songs match "$query". '
                          'Full search needs internet.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 168),
        children: [
          const _SectionLabel('Downloaded songs'),
          ...matches.asMap().entries.map(
                (entry) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SongTile(
                    song: entry.value,
                    showAlbum: true,
                    onTap: () => player.playCollection(
                      matches,
                      startIndex: entry.key,
                    ),
                  ),
                ),
              ),
        ],
      );
    }
    if (_isSearching) {
      return Center(
        child: CircularProgressIndicator(color: glass.accentPrimary),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AuroraGlassCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => _executeSearch(_controller.text),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Live suggestions while typing
    if (_results == null && _suggestions.isNotEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 168),
        children: [
          AuroraGlassCard(
            child: Column(
              children: [
                for (int i = 0; i < _suggestions.length; i++) ...[
                  ListTile(
                    leading: Icon(
                      Icons.search_rounded,
                      color: isDark
                          ? glass.accentPrimary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    title: Text(_suggestions[i]),
                    trailing: IconButton(
                      icon: const Icon(Icons.north_west_rounded, size: 18),
                      onPressed: () {
                        final s = _suggestions[i];
                        _controller.text = s;
                        _controller.selection =
                            TextSelection.collapsed(offset: s.length);
                        _onQueryChanged(s);
                      },
                    ),
                    onTap: () => _executeSearch(_suggestions[i]),
                  ),
                  if (i < _suggestions.length - 1)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : theme.dividerColor.withValues(alpha: 0.35),
                    ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    // Search Results
    if (_results != null) {
      if (_results!.isEmpty) {
        return const Center(child: Text('No results found.'));
      }
      return ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 168),
        children: [
          if (_results!.artists.isNotEmpty) ...[
            const _SectionLabel('Artists'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AuroraGlassCard(
                child: Column(
                  children: _results!.artists
                      .map(
                        (a) => ListTile(
                          leading: ArtworkImage(
                            url: a.thumbnailUrl,
                            size: 48,
                            circular: true,
                          ),
                          title: Text(
                            a.title,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(a.subtitle),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: a.browseId == null
                              ? null
                              : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ArtistDetailScreen(
                                        browseId: a.browseId!,
                                        artistName: a.title,
                                      ),
                                    ),
                                  ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ],
          if (_results!.songs.isNotEmpty) ...[
            _SectionLabel(_filter == SearchFilter.videos ? 'Videos' : 'Songs'),
            ..._results!.songs.asMap().entries.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: SongTile(
                      song: entry.value,
                      showAlbum: true,
                      onTap: () => player.playCollection(
                        _results!.songs,
                        startIndex: entry.key,
                      ),
                    ),
                  ),
                ),
          ],
          if (_results!.albums.isNotEmpty) ...[
            const _SectionLabel('Albums'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AuroraGlassCard(
                child: Column(
                  children: _results!.albums
                      .map(
                        (alb) => ListTile(
                          leading: ArtworkImage(
                            url: alb.thumbnailUrl,
                            size: 50,
                            borderRadius: 10,
                          ),
                          title: Text(
                            alb.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            alb.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: alb.browseId == null
                              ? null
                              : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          CollectionDetailScreen.remote(
                                        browseId: alb.browseId!,
                                        title: alb.title,
                                        subtitle: alb.subtitle,
                                        thumbnailUrl: alb.thumbnailUrl,
                                        isAlbum: true,
                                      ),
                                    ),
                                  ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ],
          if (_results!.playlists.isNotEmpty) ...[
            const _SectionLabel('Playlists'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AuroraGlassCard(
                child: Column(
                  children: _results!.playlists
                      .map(
                        (pl) => ListTile(
                          leading: ArtworkImage(
                            url: pl.thumbnailUrl,
                            size: 50,
                            borderRadius: 10,
                          ),
                          title: Text(
                            pl.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            pl.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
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
                                        isAlbum: false,
                                      ),
                                    ),
                                  ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ],
        ],
      );
    }

    // Empty state: Recent Searches
    if (library.searchHistory.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AuroraGlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        glass.accentPrimary.withValues(alpha: 0.24),
                        glass.accentSecondary.withValues(alpha: 0.24),
                      ],
                    ),
                    border: Border.all(
                      color: glass.accentPrimary.withValues(alpha: 0.36),
                    ),
                  ),
                  child: Icon(
                    Icons.music_note_rounded,
                    size: 32,
                    color: glass.accentPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Discover music on Spotune',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Search any track, artist, album, or YouTube Music playlist.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 168),
      children: [
        Row(
          children: [
            Text(
              'RECENT SEARCHES',
              style: theme.textTheme.labelMedium?.copyWith(
                fontSize: 12.5,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                color: glass.subtleText,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: library.clearSearchHistory,
              child: Text(
                'Clear',
                style: TextStyle(color: glass.accentPrimary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        AuroraGlassCard(
          child: Column(
            children: [
              for (int i = 0; i < library.searchHistory.length; i++) ...[
                ListTile(
                  leading: Icon(
                    Icons.history_rounded,
                    color: isDark
                        ? glass.accentPrimary.withValues(alpha: 0.85)
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  title: Text(library.searchHistory[i]),
                  trailing: IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () =>
                        library.removeSearchQuery(library.searchHistory[i]),
                  ),
                  onTap: () => _executeSearch(library.searchHistory[i]),
                ),
                if (i < library.searchHistory.length - 1)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: glass.dividerColor,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          fontSize: 12.5,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w800,
          color: glass.isDark
              ? glass.accentPrimary
              : theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}
