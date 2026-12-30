import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/ai_dj.dart';
import '../services/app_update_service.dart';
import '../services/home_layout.dart';
import '../services/ytmusic_service.dart';
import '../theme/dwani_theme.dart';
import '../widgets/app_update_sheet.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/offline_banner.dart';
import '../widgets/song_tile.dart';
import '../widgets/section_widgets.dart';
import 'ai_dj_screen.dart';
import 'daily_mix_screen.dart';
import 'detail_screens.dart';
import 'live_radio_screen.dart';
import 'ytm_signin_screen.dart';

class HomeScreen extends StatefulWidget {
  final HomeFeedData? debugInitialFeed;

  const HomeScreen({super.key, this.debugInitialFeed});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  HomeFeedData? _feed;
  bool _isLoading = true;
  bool _isLoadingChart = false;
  String? _error;
  int _selectedMoodIdx = 0;
  String? _lastCountry;
  bool? _lastSignedIn;
  bool? _lastOffline;
  bool _dismissedSignInBanner = false;
  bool _devotionalChipSelected = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final country = context.watch<DwaniSettingsProvider>().countryCode;
    final auth = context.watch<DwaniAuthProvider>();
    final signedIn = auth.isSignedIn;
    final offline = maybeWatchSmartDownloads(context)?.isOffline ?? false;
    if (_lastOffline != offline) {
      final wasOffline = _lastOffline;
      _lastOffline = offline;
      if (offline) {
        // Stop showing a network spinner; downloads take over the screen.
        if (_isLoading || _error != null) {
          setState(() {
            _isLoading = false;
            _error = null;
          });
        }
      } else if (wasOffline == true && widget.debugInitialFeed == null) {
        _loadHome();
      }
    }
    if (_lastCountry != country || _lastSignedIn != signedIn) {
      final signedInChanged = _lastSignedIn != signedIn;
      _lastCountry = country;
      _lastSignedIn = signedIn;
      if (!signedIn) {
        _dismissedSignInBanner = false;
      } else if (signedInChanged &&
          widget.debugInitialFeed == null &&
          auth.ytmLikedSongs.isEmpty &&
          auth.ytmPlaylists.isEmpty &&
          !auth.isLoading) {
        Future.microtask(
          () => auth.refreshYtmLibrary(countryCode: country),
        );
      }
      _loadHome();
    }
  }

  Future<void> _loadHome() async {
    if (widget.debugInitialFeed != null) {
      setState(() {
        _feed = widget.debugInitialFeed;
        _isLoading = false;
        _error = null;
      });
      return;
    }

    if (maybeReadSmartDownloads(context)?.isOffline ?? false) {
      setState(() {
        _isLoading = false;
        _error = null;
      });
      return;
    }
    final country = context.read<DwaniSettingsProvider>().countryCode;
    final chip = YtMusicService.homeMoodChips[_selectedMoodIdx];

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final data = await YtMusicService.instance.getHomeFeed(
        countryCode: country,
        moodParams: chip.params,
        moodLabel: chip.label,
      );
      if (!mounted) return;
      setState(() {
        _feed = data;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load YouTube Music feed. Check your connection.';
        _isLoading = false;
      });
    }
  }

  Future<void> _changeChartCountry(String code) async {
    await context.read<DwaniSettingsProvider>().setCountryCode(code);
    setState(() => _isLoadingChart = true);
    try {
      final chart = await YtMusicService.instance.getCharts(countryCode: code);
      if (!mounted) return;
      setState(() {
        _feed = HomeFeedData(
          sections: _feed?.sections ?? [],
          moodsAndGenres: _feed?.moodsAndGenres ?? [],
          chart: chart,
          featuredPlaylists: _feed?.featuredPlaylists ?? [],
        );
        _isLoadingChart = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingChart = false);
    }
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Good Morning';
    if (hour >= 12 && hour < 17) return 'Good Afternoon';
    if (hour >= 17 && hour < 22) return 'Good Evening';
    return 'Good Night';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final country = context.watch<DwaniSettingsProvider>().countryCode;
    final isYtmStyle =
        context.watch<DwaniSettingsProvider>().homeStyle ==
            HomeStyle.youtubeMusic;
    final library = context.watch<DwaniLibraryProvider>();
    final auth = context.watch<DwaniAuthProvider>();
    final firstName = auth.isSignedIn && (auth.account?.name.trim().isNotEmpty ?? false)
        ? auth.account!.name.trim().split(RegExp(r'\s+')).first
        : null;
    final greetingText =
        firstName != null ? '${_greeting()}, $firstName' : _greeting();

    final isCyber = glass.isCyber;
    final cyberPillColors = [
      glass.accentPrimary,
      glass.accentSecondary,
      glass.accentTertiary,
      const Color(0xFFFFB84D),
    ];

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AuroraBackground(
        child: RefreshIndicator(
          onRefresh: _loadHome,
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
                titleSpacing: 16,
                title: Row(
                  children: [
                    if (isCyber) ...[
                      _CyberBrandEqualizerIcon(
                        cyan: glass.accentPrimary,
                        magenta: glass.accentSecondary,
                      ),
                      const SizedBox(width: 10),
                    ],
                    Flexible(
                      child: Text(
                        greetingText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: isCyber ? 0.3 : -0.4,
                          color: isCyber
                              ? glass.accentPrimary
                              : (isDark ? Colors.white : null),
                          shadows: isCyber
                              ? [
                                  Shadow(
                                    color: glass.accentPrimary
                                        .withValues(alpha: 0.55),
                                    blurRadius: 12,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => auth.isSignedIn
                                ? const SettingsScreen()
                                : const YtmSignInScreen(),
                          ),
                        );
                      },
                      child: Container(
                        width: isCyber ? 36 : null,
                        height: isCyber ? 36 : null,
                        padding: isCyber
                            ? EdgeInsets.zero
                            : const EdgeInsets.all(4),
                        decoration: isCyber
                            ? BoxDecoration(
                                shape: BoxShape.circle,
                                color: glass.glassControlFill,
                                border: Border.all(
                                  color: glass.accentPrimary
                                      .withValues(alpha: 0.78),
                                  width: 1.3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: glass.accentPrimary
                                        .withValues(alpha: 0.28),
                                    blurRadius: 12,
                                  ),
                                ],
                              )
                            : null,
                        child: Center(
                          widthFactor: isCyber ? null : 1.0,
                          heightFactor: isCyber ? null : 1.0,
                          child: auth.isSignedIn &&
                                  auth.account?.avatarUrl.isNotEmpty == true
                              ? ArtworkImage(
                                  url: auth.account!.avatarUrl,
                                  size: 24,
                                  circular: true,
                                )
                              : Icon(
                                  auth.isSignedIn
                                      ? Icons.person_rounded
                                      : Icons.person_outline_rounded,
                                  size: isCyber ? 19 : 21,
                                  color: isCyber
                                      ? glass.accentPrimary
                                      : (auth.isSignedIn
                                          ? glass.accentPrimary
                                          : glass.accentSecondary),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
                actions: [
                  ListenableBuilder(
                    listenable: AppUpdateService.instance,
                    builder: (context, _) {
                      final hasUpdate = AppUpdateService.instance.hasUpdate;
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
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
                          if (hasUpdate)
                            Positioned(
                              right: 5,
                              top: 5,
                              child: IgnorePointer(
                                child: Container(
                                  key: const ValueKey('home_update_badge_dot'),
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: glass.accentPrimary,
                                    border: Border.all(
                                      color: theme.scaffoldBackgroundColor,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(width: 14),
                ],
              ),
              const SliverToBoxAdapter(child: OfflineBanner()),
              if (maybeWatchSmartDownloads(context)?.isOffline ?? false)
                SliverToBoxAdapter(
                  child: _OfflineDownloadsSection(library: library),
                ),
              // Daily Mix: one personalised playlist per day, in
              // both home styles and while offline (downloads mix).
              const SliverToBoxAdapter(child: DailyMixCard()),
              // Glowing Neon Glass Mood Filter Pills
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    itemCount: YtMusicService.homeMoodChips.length +
                        (isYtmStyle ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final isDevotional =
                          idx >= YtMusicService.homeMoodChips.length;
                      final label = isDevotional
                          ? HomeLayoutLogic.devotionalChipLabel
                          : YtMusicService.homeMoodChips[idx].label;
                      return AuroraGlassPill(
                        label: label,
                        selected: isDevotional
                            ? _devotionalChipSelected
                            : (!_devotionalChipSelected &&
                                _selectedMoodIdx == idx),
                        inactiveBorderColor: isCyber
                            ? cyberPillColors[idx % cyberPillColors.length]
                                .withValues(alpha: 0.65)
                            : null,
                        onTap: () {
                          if (isDevotional) {
                            // No known YTM mood params for devotional;
                            // start an AI DJ devotional session instead.
                            setState(() => _devotionalChipSelected = true);
                            context
                                .read<DwaniPlayerProvider>()
                                .startAiDj(mood: DjMood.devotional);
                            return;
                          }
                          if (!_devotionalChipSelected &&
                              _selectedMoodIdx == idx) {
                            return;
                          }
                          setState(() {
                            _devotionalChipSelected = false;
                            _selectedMoodIdx = idx;
                          });
                          _loadHome();
                        },
                      );
                    },
                  ),
                ),
              ),
              // AI DJ + Live Radio entries, side by side
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: AuroraGlassCard(
                          padding: EdgeInsets.zero,
                          accentBorderColor:
                              glass.accentPrimary.withValues(alpha: 0.45),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const AiDjScreen(),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(11),
                                      gradient: LinearGradient(
                                        colors: glass.activePillGradient,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.graphic_eq_rounded,
                                      color: Colors.black,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          context
                                                  .watch<DwaniPlayerProvider>()
                                                  .isDjActive
                                              ? 'AI DJ · ${context.watch<DwaniPlayerProvider>().djSession!.label}'
                                              : 'AI DJ',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 14.5,
                                            color:
                                                isDark ? Colors.white : null,
                                          ),
                                        ),
                                        Text(
                                          context
                                                  .watch<DwaniPlayerProvider>()
                                                  .isDjActive
                                              ? 'Session playing'
                                              : 'Mood radio for you',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: glass.subtleText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AuroraGlassCard(
                          padding: EdgeInsets.zero,
                          accentBorderColor: const Color(0xFFE53935)
                              .withValues(alpha: 0.45),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const LiveRadioScreen(),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(11),
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFFE53935),
                                          Color(0xFFFF7043),
                                        ],
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.radio_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                context
                                                        .watch<
                                                            DwaniPlayerProvider>()
                                                        .isLiveRadio
                                                    ? context
                                                        .watch<
                                                            DwaniPlayerProvider>()
                                                        .liveStation!
                                                        .name
                                                    : 'Live Radio',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 14.5,
                                                  color: isDark
                                                      ? Colors.white
                                                      : null,
                                                ),
                                              ),
                                            ),
                                            if (context
                                                .watch<DwaniPlayerProvider>()
                                                .isLiveRadio) ...[
                                              const SizedBox(width: 6),
                                              const LiveBadge(),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          context
                                                  .watch<DwaniPlayerProvider>()
                                                  .isLiveRadio
                                              ? (context
                                                      .watch<
                                                          DwaniPlayerProvider>()
                                                      .liveNowPlaying ??
                                                  'On air now')
                                              : 'Malayalam FM & India',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: glass.subtleText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      ],
                    ),
                  ),
                ),
              ),
              // In-App Update Notification Banner
              SliverToBoxAdapter(
                child: ListenableBuilder(
                  listenable: AppUpdateService.instance,
                  builder: (context, _) {
                    final updater = AppUpdateService.instance;
                    final release = updater.availableRelease;
                    if (!updater.hasUpdate ||
                        updater.isUpdateBannerDismissed ||
                        release == null) {
                      return const SizedBox.shrink();
                    }
                    final isReady =
                        updater.status == AppUpdateStatus.readyToInstall;
                    final isDownloading =
                        updater.status == AppUpdateStatus.downloading;
                    final subtitle = isDownloading
                        ? 'Downloading ${(updater.downloadProgress * 100).round()}%'
                        : isReady
                            ? 'Downloaded • Tap to install'
                            : 'New release ${release.displayVersion} is ready';
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const ValueKey('home_update_banner'),
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => showAppUpdateSheet(context),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              color: isDark
                                  ? glass.glassControlFill
                                  : theme.cardColor,
                              border: Border.all(
                                color: glass.accentPrimary.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    gradient: LinearGradient(
                                      colors: glass.activePillGradient,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.system_update_rounded,
                                    color: Colors.black,
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Update Available • ${release.displayVersion}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: isDark ? Colors.white : null,
                                        ),
                                      ),
                                      Text(
                                        subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: glass.accentPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => showAppUpdateSheet(context),
                                  style: TextButton.styleFrom(
                                    foregroundColor: glass.accentPrimary,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  child: Text(
                                    isReady ? 'Install' : 'Update',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                if (!release.mandatory)
                                  IconButton(
                                    tooltip: 'Dismiss',
                                    visualDensity: VisualDensity.compact,
                                    iconSize: 18,
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.55)
                                        : theme.colorScheme.onSurfaceVariant,
                                    onPressed: updater.dismissUpdateBanner,
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
                if (!isYtmStyle &&
                    _selectedMoodIdx == 0 &&
                    !(maybeWatchSmartDownloads(context)?.isOffline ?? false))
                  const SliverToBoxAdapter(
                    child: HomePlaylistsSection(),
                  ),
                if (maybeWatchSmartDownloads(context)?.isOffline ?? false)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: Text(
                        'Streaming sections are hidden while offline. '
                        'Your downloaded songs above play normally.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else if (_isLoading && isYtmStyle)
                  const SliverToBoxAdapter(child: _HomeLoadingSkeleton())
                else if (_isLoading)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(
                            color: DwaniGlassTheme.of(context).accentPrimary,
                          ),
                          const SizedBox(height: 14),
                          const Text('Tuning into YouTube Music...'),
                        ],
                      ),
                    ),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.wifi_off_rounded,
                              size: 52,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge,
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _loadHome,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else ...[
                  SliverList(
                    delegate: SliverChildListDelegate([
                      if (isYtmStyle) ...[
                        Builder(builder: (context) {
                          final quickPicks = HomeLayoutLogic.buildQuickPicks(
                            feedSections: _feed?.sections ?? const [],
                            history: library.history,
                            liked: library.likedSongs,
                          );
                          if (quickPicks.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return QuickPicksSection(
                            section: HomeSection(
                              title: 'Quick picks',
                              subtitle: 'START RADIO FROM A SONG',
                              songs: quickPicks,
                              isQuickPicks: true,
                            ),
                          );
                        }),
                        if (_selectedMoodIdx == 0 &&
                            library.history.isNotEmpty)
                          HomeCarouselSection(
                            section: HomeSection(
                              title: 'Listen again',
                              songs: library.history.take(15).toList(),
                            ),
                          ),
                        if ((_feed?.sections.isEmpty ?? true) &&
                            library.history.isEmpty &&
                            library.likedSongs.isEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 32, 24, 8),
                            child: Column(
                              children: [
                                Icon(Icons.library_music_outlined,
                                    size: 44, color: glass.subtleText),
                                const SizedBox(height: 10),
                                const Text('Nothing here yet',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Text(
                                  'Pull to refresh, or play a song and your '
                                  'Quick picks and Listen again will fill up.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: glass.subtleText),
                                ),
                              ],
                            ),
                          ),
                      ],
                      for (int i = 0;
                          i < (_feed?.sections.length ?? 0);
                          i++) ...[
                        if (_feed!.sections[i].isQuickPicks && !isYtmStyle)
                          QuickPicksSection(section: _feed!.sections[i])
                        else if (!_feed!.sections[i].isQuickPicks)
                          HomeCarouselSection(section: _feed!.sections[i]),
                        if (i == 0 &&
                            _selectedMoodIdx == 0 &&
                            !auth.isSignedIn &&
                            !_dismissedSignInBanner)
                          _GoogleSignInPromptCard(
                            onSignIn: () async {
                              final ok = await Navigator.of(context).push<bool>(
                                MaterialPageRoute(
                                  builder: (_) => const YtmSignInScreen(),
                                ),
                              );
                              if (ok == true && mounted) {
                                _loadHome();
                              }
                            },
                            onDismiss: () {
                              setState(() => _dismissedSignInBanner = true);
                            },
                          ),
                      ],
                      if ((_feed?.sections.isEmpty ?? true) &&
                          _selectedMoodIdx == 0 &&
                          !auth.isSignedIn &&
                          !_dismissedSignInBanner)
                        _GoogleSignInPromptCard(
                          onSignIn: () async {
                            final ok = await Navigator.of(context).push<bool>(
                              MaterialPageRoute(
                                builder: (_) => const YtmSignInScreen(),
                              ),
                            );
                            if (ok == true && mounted) {
                              _loadHome();
                            }
                          },
                          onDismiss: () {
                            setState(() => _dismissedSignInBanner = true);
                          },
                        ),
                      if (_selectedMoodIdx == 0 &&
                          auth.isSignedIn &&
                          auth.ytmLikedSongs.isNotEmpty)
                        QuickPicksSection(
                          section: HomeSection(
                            title: 'Your YouTube Music Likes',
                            subtitle: 'PERSONALIZED',
                            songs: auth.ytmLikedSongs.take(12).toList(),
                            isQuickPicks: true,
                          ),
                        ),
                      if (_selectedMoodIdx == 0 &&
                          auth.isSignedIn &&
                          auth.ytmArtists.isNotEmpty)
                        HomeCarouselSection(
                          section: HomeSection(
                            title: 'Subscribed Artists',
                            subtitle: 'GOOGLE ACCOUNT',
                            cards: auth.ytmArtists,
                          ),
                        ),
                      if (!isYtmStyle &&
                          _selectedMoodIdx == 0 &&
                          library.history.isNotEmpty)
                        HomeCarouselSection(
                          section: HomeSection(
                            title: 'Recently Played',
                            songs: library.history.take(15).toList(),
                          ),
                        ),
                      if (_feed?.featuredPlaylists.isNotEmpty == true)
                        HomeCarouselSection(
                          section: HomeSection(
                            title: _selectedMoodIdx == 0
                                ? 'Top Mixes for You'
                                : '${YtMusicService.homeMoodChips[_selectedMoodIdx].label} Playlists',
                            cards: _feed!.featuredPlaylists,
                          ),
                        ),
                      if (_selectedMoodIdx == 0) ...[
                        ChartsSection(
                          chart: _feed?.chart,
                          selectedCountry: country,
                          isLoading: _isLoadingChart,
                          onCountryChanged: _changeChartCountry,
                        ),
                        MoodsGenresSection(
                          items: _feed?.moodsAndGenres ?? const [],
                        ),
                      ],
                      const SizedBox(height: 176),
                    ]),
                  ),
                ],
              ],
            ),
          ),
        ),
    );
  }
}

class _CyberBrandEqualizerIcon extends StatelessWidget {
  final Color cyan;
  final Color magenta;

  const _CyberBrandEqualizerIcon({
    required this.cyan,
    required this.magenta,
  });

  @override
  Widget build(BuildContext context) {
    const heights = [8.0, 14.0, 20.0, 13.0, 7.0];
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (int i = 0; i < heights.length; i++)
          Container(
            width: 3,
            height: heights[i],
            margin: EdgeInsets.only(right: i < heights.length - 1 ? 2.2 : 0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: Color.lerp(cyan, magenta, i / (heights.length - 1)),
              boxShadow: [
                BoxShadow(
                  color: Color.lerp(cyan, magenta, i / (heights.length - 1))!
                      .withValues(alpha: 0.65),
                  blurRadius: 6,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _GoogleSignInPromptCard extends StatelessWidget {
  final VoidCallback onSignIn;
  final VoidCallback onDismiss;

  const _GoogleSignInPromptCard({
    required this.onSignIn,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    return AuroraGlassCard(
      key: const ValueKey('google_personalized_card'),
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      accentBorderColor: glass.accentPrimary.withValues(alpha: 0.34),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: glass.activePillGradient),
            ),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDark
                    ? glass.sheetBackground
                    : theme.scaffoldBackgroundColor,
              ),
              child: Center(
                child: Text(
                  'G',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: glass.accentPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sign in with Google',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: isDark ? Colors.white : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Sign in with your Google account for personalized content.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: glass.subtleText,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onSignIn,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(colors: glass.activePillGradient),
              ),
              child: const Text(
                'Sign In',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: glass.subtleText,
            ),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}



/// Downloaded songs, shown prominently on Home while offline.
class _OfflineDownloadsSection extends StatelessWidget {
  final DwaniLibraryProvider library;

  const _OfflineDownloadsSection({required this.library});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final songs = library.downloadedSongs;
    final player = context.read<DwaniPlayerProvider>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.download_done_rounded,
                size: 20,
                color: glass.accentPrimary,
              ),
              const SizedBox(width: 8),
              Text(
                'Your Downloads',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : null,
                ),
              ),
              const Spacer(),
              if (songs.isNotEmpty)
                TextButton.icon(
                  onPressed: () =>
                      player.playCollection(songs, startIndex: 0),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Play all'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (songs.isEmpty)
            AuroraGlassCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 40,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'No downloads yet',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Download songs or turn on Smart Downloads in '
                    'Settings to listen offline.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: glass.subtleText,
                    ),
                  ),
                ],
              ),
            )
          else
            AuroraGlassCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (int i = 0; i < songs.length && i < 10; i++)
                    SongTile(
                      song: songs[i],
                      onTap: () =>
                          player.playCollection(songs, startIndex: i),
                    ),
                  if (songs.length > 10)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                CollectionDetailScreen.downloads(),
                          ),
                        ),
                        child: Text('See all ${songs.length} downloads'),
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

/// YTM-style loading skeleton: chip row + quick-pick rows + shelf cards,
/// gently pulsing. Shown only in YouTube Music home style.
class _HomeLoadingSkeleton extends StatefulWidget {
  const _HomeLoadingSkeleton();

  @override
  State<_HomeLoadingSkeleton> createState() => _HomeLoadingSkeletonState();
}

class _HomeLoadingSkeletonState extends State<_HomeLoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = DwaniGlassTheme.of(context);
    Widget box(double w, double h, {double r = 10}) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: glass.glassControlFill,
            borderRadius: BorderRadius.circular(r),
          ),
        );
    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 1).animate(_pulse),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            box(140, 20),
            const SizedBox(height: 14),
            for (int r = 0; r < 3; r++) ...[
              Row(children: [
                Expanded(child: box(double.infinity, 62, r: 14)),
                const SizedBox(width: 10),
                Expanded(child: box(double.infinity, 62, r: 14)),
              ]),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 18),
            box(160, 20),
            const SizedBox(height: 14),
            Row(children: [
              for (int i = 0; i < 3; i++) ...[
                box(132, 150, r: 14),
                if (i < 2) const SizedBox(width: 12),
              ],
            ]),
          ],
        ),
      ),
    );
  }
}
