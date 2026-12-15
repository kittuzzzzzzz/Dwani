import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/jiosaavn_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/mini_player.dart';
import '../widgets/section_widgets.dart';
import '../widgets/song_tile.dart';

const Color kJioSaavnTeal = Color(0xFF2BC5B4);

class JioSaavnScreen extends StatefulWidget {
  const JioSaavnScreen({super.key});

  @override
  State<JioSaavnScreen> createState() => _JioSaavnScreenState();
}

class _JioSaavnScreenState extends State<JioSaavnScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _selectedCategoryIdx = 0;

  JioSaavnHomeFeed? _feed;
  SearchResults? _searchResults;
  bool _isLoading = true;
  bool _isSearching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadExplore();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExplore() async {
    final category = JioSaavnService.exploreCategories[_selectedCategoryIdx];
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final data =
          await JioSaavnService.instance.getExploreFeed(category: category);
      if (!mounted) return;
      setState(() {
        _feed = data;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not reach JioSaavn API (${JioSaavnService.instance.baseUrl}).';
        _isLoading = false;
      });
    }
  }

  Future<void> _runSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _searchResults = null;
        _isSearching = false;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isSearching = true;
      _error = null;
    });
    try {
      final res = await JioSaavnService.instance.search(trimmed);
      if (!mounted) return;
      setState(() {
        _searchResults = res;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'JioSaavn search failed. Check your connection or API server.';
        _isSearching = false;
      });
    }
  }

  Future<void> _showServerConfigSheet() async {
    final messenger = ScaffoldMessenger.of(context);
    final updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _JioSaavnServerSheet(),
    );
    if (updated == true && mounted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'JioSaavn API server set to ${JioSaavnService.instance.baseUrl}',
          ),
        ),
      );
      if (_searchCtrl.text.trim().isNotEmpty) {
        _runSearch(_searchCtrl.text);
      } else {
        _loadExplore();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final player = context.read<DwaniPlayerProvider>();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: kJioSaavnTeal.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: kJioSaavnTeal.withValues(alpha: 0.36),
                ),
              ),
              child: const Icon(
                Icons.music_video_rounded,
                color: kJioSaavnTeal,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'JioSaavn',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: AuroraGlassIconButton(
              tooltip: 'JioSaavn API Server',
              icon: Icons.dns_outlined,
              iconSize: 19,
              onPressed: _showServerConfigSheet,
            ),
          ),
        ],
      ),
      body: AuroraBackground(
        child: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              RefreshIndicator(
                color: kJioSaavnTeal,
                onRefresh: () async {
                  if (_searchCtrl.text.trim().isNotEmpty) {
                    await _runSearch(_searchCtrl.text);
                  } else {
                    await _loadExplore();
                  }
                },
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 130),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      child: TextField(
                        controller: _searchCtrl,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _runSearch,
                        style: TextStyle(color: isDark ? Colors.white : null),
                        decoration: InputDecoration(
                          hintText:
                              'Search JioSaavn songs, albums, playlists...',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: kJioSaavnTeal,
                          ),
                          suffixIcon: ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _searchCtrl,
                            builder: (context, val, _) {
                              if (val.text.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              return IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {
                                    _searchResults = null;
                                    _error = null;
                                  });
                                },
                              );
                            },
                          ),
                          filled: true,
                          fillColor: isDark
                              ? Colors.white.withValues(alpha: 0.07)
                              : theme.cardColor,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : theme.colorScheme.outline
                                      .withValues(alpha: 0.18),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: const BorderSide(
                              color: kJioSaavnTeal,
                              width: 1.4,
                            ),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                      ),
                    ),
                    if (_searchResults == null && !_isSearching)
                      SizedBox(
                        height: 44,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: JioSaavnService.exploreCategories.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            final label = JioSaavnService.exploreCategories[idx];
                            final selected = _selectedCategoryIdx == idx;
                            return AuroraGlassPill(
                              label: label,
                              selected: selected,
                              selectedGradient: const [
                                Color(0xFF2BC5B4),
                                Color(0xFF42D9FF),
                              ],
                              selectedGlowColor: kJioSaavnTeal,
                              onTap: () {
                                if (_selectedCategoryIdx == idx) return;
                                setState(() => _selectedCategoryIdx = idx);
                                _loadExplore();
                              },
                            );
                          },
                        ),
                      ),
                if (_isLoading || _isSearching)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 64),
                    child: Center(
                      child: CircularProgressIndicator(color: kJioSaavnTeal),
                    ),
                  )
                else if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          children: [
                            FilledButton.icon(
                              onPressed: () {
                                if (_searchCtrl.text.trim().isNotEmpty) {
                                  _runSearch(_searchCtrl.text);
                                } else {
                                  _loadExplore();
                                }
                              },
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Retry'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _showServerConfigSheet,
                              icon: const Icon(Icons.dns_outlined),
                              label: const Text('API Server'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else if (_searchResults != null) ...[
                  if (_searchResults!.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('No JioSaavn results found.')),
                    )
                  else ...[
                    if (_searchResults!.artists.isNotEmpty)
                      HomeCarouselSection(
                        section: HomeSection(
                          title: 'Artists',
                          cards: _searchResults!.artists,
                        ),
                      ),
                    if (_searchResults!.songs.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                        child: Row(
                          children: [
                            Text(
                              'Songs',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: () =>
                                  player.playCollection(_searchResults!.songs),
                              child: const Text('Play all'),
                            ),
                          ],
                        ),
                      ),
                      ..._searchResults!.songs.asMap().entries.map(
                            (e) => SongTile(
                              song: e.value,
                              showAlbum: true,
                              onTap: () => player.playCollection(
                                _searchResults!.songs,
                                startIndex: e.key,
                              ),
                            ),
                          ),
                    ],
                    if (_searchResults!.albums.isNotEmpty)
                      HomeCarouselSection(
                        section: HomeSection(
                          title: 'Albums',
                          cards: _searchResults!.albums,
                        ),
                      ),
                    if (_searchResults!.playlists.isNotEmpty)
                      HomeCarouselSection(
                        section: HomeSection(
                          title: 'Playlists',
                          cards: _searchResults!.playlists,
                        ),
                      ),
                  ],
                ] else if (_feed != null) ...[
                  if (_feed!.playlists.isNotEmpty)
                    HomeCarouselSection(
                      section: HomeSection(
                        title:
                            '${JioSaavnService.exploreCategories[_selectedCategoryIdx]} Playlists',
                        subtitle: 'JIOSAAVN EDITORIAL',
                        cards: _feed!.playlists,
                      ),
                    ),
                  if (_feed!.albums.isNotEmpty)
                    HomeCarouselSection(
                      section: HomeSection(
                        title: 'Albums',
                        subtitle: 'JIOSAAVN RELEASES',
                        cards: _feed!.albums,
                      ),
                    ),
                  if (_feed!.songs.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '320 KBPS AAC',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: kJioSaavnTeal,
                                    letterSpacing: 1.0,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'Top Tracks',
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () =>
                                player.playCollection(_feed!.songs),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('Play all'),
                          ),
                        ],
                      ),
                    ),
                    ..._feed!.songs.asMap().entries.map(
                          (e) => SongTile(
                            song: e.value,
                            showAlbum: true,
                            onTap: () => player.playCollection(
                              _feed!.songs,
                              startIndex: e.key,
                            ),
                          ),
                        ),
                  ],
                ],
                AuroraGlassCard(
                  margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  padding: const EdgeInsets.all(14),
                  accentBorderColor: kJioSaavnTeal.withValues(alpha: 0.26),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.hub_outlined,
                        color: kJioSaavnTeal,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'JioSaavn API Endpoint',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              JioSaavnService.instance.baseUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: _showServerConfigSheet,
                        child: const Text(
                          'Configure',
                          style: TextStyle(color: kJioSaavnTeal),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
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

class _JioSaavnServerSheet extends StatefulWidget {
  const _JioSaavnServerSheet();

  @override
  State<_JioSaavnServerSheet> createState() => _JioSaavnServerSheetState();
}

class _JioSaavnServerSheetState extends State<_JioSaavnServerSheet> {
  late final TextEditingController _urlCtrl = TextEditingController(
    text: JioSaavnService.instance.baseUrl,
  );
  bool _testing = false;
  bool? _reachable;

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndClose({String? overrideUrl}) async {
    await JioSaavnService.instance.setBaseUrl(overrideUrl ?? _urlCtrl.text);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _testServer() async {
    final prev = JioSaavnService.instance.baseUrl;
    setState(() {
      _testing = true;
      _reachable = null;
    });
    await JioSaavnService.instance.setBaseUrl(_urlCtrl.text);
    final ok = await JioSaavnService.instance.testConnection();
    if (!ok) {
      await JioSaavnService.instance.setBaseUrl(prev);
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _reachable = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'JioSaavn API Server',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Powered by sumitkolhe/jiosaavn-api. Use the public server or point to your own Vercel / Cloudflare Workers / local instance.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _urlCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Base URL',
              hintText: JioSaavnService.defaultBaseUrl,
              border: OutlineInputBorder(),
            ),
          ),
          if (_reachable != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  _reachable! ? Icons.check_circle_rounded : Icons.error_outline,
                  color: _reachable! ? Colors.greenAccent : DwaniColors.favorite,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  _reachable!
                      ? 'Connected to JioSaavn API!'
                      : 'Could not reach this server.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton(
                onPressed: _testing
                    ? null
                    : () => _saveAndClose(
                          overrideUrl: JioSaavnService.defaultBaseUrl,
                        ),
                child: const Text('Reset Default'),
              ),
              const Spacer(),
              OutlinedButton(
                onPressed: _testing ? null : _testServer,
                child: _testing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Test'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _testing ? null : () => _saveAndClose(),
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
