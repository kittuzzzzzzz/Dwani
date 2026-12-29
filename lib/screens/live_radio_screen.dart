import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../providers/live_radio_provider.dart';
import '../services/live_radio.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';

/// Small red LIVE pill shared by the radio screen, mini player and
/// now-playing screen.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: const Color(0xFFE53935),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 6, color: Colors.white),
          SizedBox(width: 4),
          Text(
            'LIVE',
            style: TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }
}

/// Live internet radio: Malayalam FM first, popular Indian stations,
/// search by name/language/country, favorites and recently played.
/// Station directory: Radio Browser (radio-browser.info).
class LiveRadioScreen extends StatefulWidget {
  const LiveRadioScreen({super.key});

  @override
  State<LiveRadioScreen> createState() => _LiveRadioScreenState();
}

class _LiveRadioScreenState extends State<LiveRadioScreen> {
  final TextEditingController _searchController = TextEditingController();
  RadioSearchField _searchField = RadioSearchField.name;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<DwaniLiveRadioProvider>().loadHome());
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      unawaited(
        context.read<DwaniLiveRadioProvider>().search(
              value,
              field: _searchField,
            ),
      );
    });
    setState(() {});
  }

  Future<void> _play(RadioStation station) async {
    final player = context.read<DwaniPlayerProvider>();
    final radio = context.read<DwaniLiveRadioProvider>();
    if (player.isLiveRadio && player.liveStation?.id == station.id) {
      await player.togglePlayPause();
      return;
    }
    unawaited(radio.recordRecent(station));
    await player.playLiveStation(
      station,
      clickRegistrar: radio.client.registerClick,
    );
    if (!mounted) return;
    final error = player.errorMessage;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final radio = context.watch<DwaniLiveRadioProvider>();
    final player = context.watch<DwaniPlayerProvider>();
    final searching = _searchController.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AuroraBackground(
        child: RefreshIndicator(
          onRefresh: () => radio.loadHome(force: true),
          color: glass.accentPrimary,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverAppBar(
                floating: true,
                snap: true,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                toolbarHeight: 64,
                titleSpacing: 4,
                title: Row(
                  children: [
                    Icon(Icons.radio_rounded, color: glass.accentPrimary),
                    const SizedBox(width: 10),
                    Text(
                      'Live Radio',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: isDark ? Colors.white : null,
                      ),
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 176),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    _buildSearch(context, glass, isDark),
                    const SizedBox(height: 10),
                    _buildFieldChips(context, glass),
                    const SizedBox(height: 14),
                    if (player.isLiveRadio) ...[
                      _buildNowPlaying(context, glass, isDark, player),
                      const SizedBox(height: 16),
                    ],
                    if (searching)
                      ..._buildSearchResults(context, radio, player, glass)
                    else ...[
                      if (radio.usingFallback)
                        _buildFallbackBanner(context, radio, glass, isDark),
                      if (radio.favorites.isNotEmpty)
                        _buildSection(
                          context,
                          title: 'Favorite stations',
                          stations: radio.favorites,
                          radio: radio,
                          player: player,
                          glass: glass,
                          isDark: isDark,
                        ),
                      if (radio.recents.isNotEmpty)
                        _buildSection(
                          context,
                          title: 'Recently played',
                          stations: radio.recents,
                          radio: radio,
                          player: player,
                          glass: glass,
                          isDark: isDark,
                          trailing: TextButton(
                            onPressed: radio.clearRecents,
                            child: const Text('Clear'),
                          ),
                        ),
                      if (radio.isLoadingHome &&
                          radio.malayalamStations.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 14),
                                Text('Tuning in to Malayalam FM…'),
                              ],
                            ),
                          ),
                        )
                      else ...[
                        _buildSection(
                          context,
                          title: 'Malayalam FM',
                          subtitle: 'Live stations in Malayalam',
                          stations: radio.malayalamStations,
                          radio: radio,
                          player: player,
                          glass: glass,
                          isDark: isDark,
                          emptyText:
                              'No Malayalam stations found right now. '
                              'Pull to refresh.',
                        ),
                        _buildSection(
                          context,
                          title: 'Popular in India',
                          subtitle: 'Most-played Indian stations',
                          stations: radio.indianStations,
                          radio: radio,
                          player: player,
                          glass: glass,
                          isDark: isDark,
                          emptyText: 'No Indian stations found right now.',
                        ),
                      ],
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Station directory by Radio Browser '
                          '(radio-browser.info), a free community index. '
                          'Streams play directly from each station.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: glass.subtleText,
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
      ),
    );
  }

  Widget _buildSearch(
    BuildContext context,
    DwaniGlassTheme glass,
    bool isDark,
  ) {
    return TextField(
      controller: _searchController,
      onChanged: _onQueryChanged,
      textInputAction: TextInputAction.search,
      onSubmitted: (value) {
        _debounce?.cancel();
        unawaited(
          context.read<DwaniLiveRadioProvider>().search(
                value,
                field: _searchField,
              ),
        );
      },
      decoration: InputDecoration(
        hintText: switch (_searchField) {
          RadioSearchField.name => 'Search stations by name…',
          RadioSearchField.language => 'Search by language, e.g. malayalam',
          RadioSearchField.country => 'Search by country, e.g. India',
        },
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  _searchController.clear();
                  context.read<DwaniLiveRadioProvider>().clearSearch();
                  setState(() {});
                },
              ),
        filled: true,
        fillColor: glass.glassControlFill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: glass.glassBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: glass.glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: glass.accentPrimary),
        ),
      ),
    );
  }

  Widget _buildFieldChips(BuildContext context, DwaniGlassTheme glass) {
    const labels = {
      RadioSearchField.name: 'Name',
      RadioSearchField.language: 'Language',
      RadioSearchField.country: 'Country',
    };
    return Row(
      children: [
        for (final field in RadioSearchField.values) ...[
          AuroraGlassPill(
            label: labels[field]!,
            selected: _searchField == field,
            onTap: () {
              setState(() => _searchField = field);
              final query = _searchController.text.trim();
              if (query.isNotEmpty) {
                unawaited(
                  context
                      .read<DwaniLiveRadioProvider>()
                      .search(query, field: field),
                );
              }
            },
          ),
          const SizedBox(width: 8),
        ],
      ],
    );
  }

  Widget _buildNowPlaying(
    BuildContext context,
    DwaniGlassTheme glass,
    bool isDark,
    DwaniPlayerProvider player,
  ) {
    final station = player.liveStation!;
    final nowPlaying = player.liveNowPlaying;
    return AuroraGlassCard(
      padding: const EdgeInsets.all(14),
      accentBorderColor: const Color(0xFFE53935).withValues(alpha: 0.55),
      child: Row(
        children: [
          ArtworkImage(
            url: station.favicon,
            size: 52,
            borderRadius: 12,
            fallbackIcon: Icons.radio_rounded,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const LiveBadge(),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        station.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: isDark ? Colors.white : null,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  player.errorMessage ??
                      (nowPlaying != null && nowPlaying.isNotEmpty
                          ? nowPlaying
                          : station.subtitle),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: player.errorMessage != null
                        ? Colors.orangeAccent
                        : glass.subtleText,
                  ),
                ),
              ],
            ),
          ),
          if (player.isLoading)
            const Padding(
              padding: EdgeInsets.all(10),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
            )
          else
            IconButton(
              tooltip: player.isPlaying ? 'Pause' : 'Play',
              icon: Icon(
                player.isPlaying
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_fill_rounded,
                size: 38,
                color: glass.accentPrimary,
              ),
              onPressed: player.togglePlayPause,
            ),
          IconButton(
            tooltip: 'Stop radio',
            icon: const Icon(Icons.stop_circle_outlined, size: 28),
            onPressed: player.stopLiveRadio,
          ),
        ],
      ),
    );
  }

  Widget _buildFallbackBanner(
    BuildContext context,
    DwaniLiveRadioProvider radio,
    DwaniGlassTheme glass,
    bool isDark,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AuroraGlassCard(
        padding: const EdgeInsets.all(14),
        accentBorderColor: Colors.orangeAccent.withValues(alpha: 0.5),
        child: Row(
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              color: Colors.orangeAccent,
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Radio directory unreachable',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : null,
                    ),
                  ),
                  Text(
                    'Showing a small built-in fallback list. '
                    'Favorites and recents still work.',
                    style: TextStyle(fontSize: 12.5, color: glass.subtleText),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => radio.loadHome(force: true),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSearchResults(
    BuildContext context,
    DwaniLiveRadioProvider radio,
    DwaniPlayerProvider player,
    DwaniGlassTheme glass,
  ) {
    if (radio.isSearching) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (radio.searchError != null) {
      return [
        _messageCard(
          context,
          icon: Icons.wifi_off_rounded,
          text: radio.searchError!,
          actionLabel: 'Retry',
          onAction: () => radio.search(
            _searchController.text,
            field: _searchField,
          ),
        ),
      ];
    }
    if (radio.searchResults.isEmpty) {
      return [
        _messageCard(
          context,
          icon: Icons.radio_outlined,
          text: 'No stations matched "${_searchController.text.trim()}". '
              'Try a different ${_searchField.name} search.',
        ),
      ];
    }
    return [
      _buildSection(
        context,
        title: 'Results',
        subtitle: '${radio.searchResults.length} stations',
        stations: radio.searchResults,
        radio: radio,
        player: player,
        glass: glass,
        isDark: glass.isDark,
      ),
    ];
  }

  Widget _messageCard(
    BuildContext context, {
    required IconData icon,
    required String text,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final glass = DwaniGlassTheme.of(context);
    return AuroraGlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Icon(icon, size: 36, color: glass.subtleText),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 10),
            FilledButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ],
      ),
    );
  }

  Widget _buildSection(
    BuildContext context, {
    required String title,
    String? subtitle,
    required List<RadioStation> stations,
    required DwaniLiveRadioProvider radio,
    required DwaniPlayerProvider player,
    required DwaniGlassTheme glass,
    required bool isDark,
    String? emptyText,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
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
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : null,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: glass.subtleText,
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          if (stations.isEmpty)
            Text(
              emptyText ?? 'Nothing here yet.',
              style: TextStyle(color: glass.subtleText),
            )
          else
            for (final station in stations)
              _StationTile(
                station: station,
                isCurrent: player.isLiveRadio &&
                    player.liveStation?.id == station.id,
                isPlaying: player.isPlaying,
                isLoading: player.isLoading,
                isFavorite: radio.isFavorite(station),
                onTap: () => _play(station),
                onToggleFavorite: () => radio.toggleFavorite(station),
              ),
        ],
      ),
    );
  }
}

class _StationTile extends StatelessWidget {
  final RadioStation station;
  final bool isCurrent;
  final bool isPlaying;
  final bool isLoading;
  final bool isFavorite;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  const _StationTile({
    required this.station,
    required this.isCurrent,
    required this.isPlaying,
    required this.isLoading,
    required this.isFavorite,
    required this.onTap,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AuroraGlassCard(
        padding: EdgeInsets.zero,
        accentBorderColor: isCurrent
            ? const Color(0xFFE53935).withValues(alpha: 0.55)
            : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                ArtworkImage(
                  url: station.favicon,
                  size: 48,
                  borderRadius: 12,
                  fallbackIcon: Icons.radio_rounded,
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
                              station.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                                color: isDark ? Colors.white : null,
                              ),
                            ),
                          ),
                          if (isCurrent) ...[
                            const SizedBox(width: 8),
                            const LiveBadge(),
                          ],
                          if (station.isCuratedFallback) ...[
                            const SizedBox(width: 8),
                            Text(
                              'FALLBACK',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: Colors.orangeAccent,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        station.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: glass.subtleText,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isCurrent && isLoading)
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  )
                else
                  Icon(
                    isCurrent && isPlaying
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_fill_rounded,
                    size: 32,
                    color: isCurrent
                        ? const Color(0xFFE53935)
                        : glass.accentPrimary,
                  ),
                IconButton(
                  tooltip: isFavorite
                      ? 'Remove from favorites'
                      : 'Add to favorites',
                  icon: Icon(
                    isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 21,
                    color: isFavorite
                        ? const Color(0xFFE53935)
                        : glass.subtleText,
                  ),
                  onPressed: onToggleFavorite,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
