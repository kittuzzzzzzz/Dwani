import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/daily_mix_provider.dart';
import '../providers/dwani_provider.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/song_tile.dart';

/// Daily Mix provider if wired (it always is in the app; direct
/// HomeScreen widget tests may not provide one).
DwaniDailyMixProvider? maybeWatchDailyMix(BuildContext context) {
  try {
    return context.watch<DwaniDailyMixProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

DwaniDailyMixProvider? maybeReadDailyMix(BuildContext context) {
  try {
    return context.read<DwaniDailyMixProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// Home entry: today's mix with date, mood/source label and a
/// quick-play button. Shown in both home styles, online or offline.
class DailyMixCard extends StatefulWidget {
  const DailyMixCard({super.key});

  @override
  State<DailyMixCard> createState() => _DailyMixCardState();
}

class _DailyMixCardState extends State<DailyMixCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeReadDailyMix(context)?.ensureToday();
    });
  }

  @override
  Widget build(BuildContext context) {
    final dailyMix = maybeWatchDailyMix(context);
    if (dailyMix == null) return const SizedBox.shrink();
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final songs = dailyMix.songs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: AuroraGlassCard(
        padding: EdgeInsets.zero,
        accentBorderColor: glass.accentSecondary.withValues(alpha: 0.5),
        child: InkWell(
          key: const ValueKey('daily_mix_card'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const DailyMixScreen())),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                if (songs.isNotEmpty)
                  ArtworkImage(
                    url: songs.first.thumbnailUrl,
                    size: 46,
                    borderRadius: 12,
                  )
                else
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: LinearGradient(
                        colors: glass.activePillGradient,
                      ),
                    ),
                    child: const Icon(
                      Icons.wb_sunny_rounded,
                      color: Colors.black,
                      size: 22,
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Daily Mix',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15.5,
                                color: isDark ? Colors.white : null,
                              ),
                            ),
                          ),
                          if (dailyMix.isBuilding) ...[
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: glass.accentPrimary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dailyMix.subtitle,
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
                IconButton(
                  key: const ValueKey('daily_mix_play'),
                  tooltip: 'Play Daily Mix',
                  onPressed: songs.isEmpty
                      ? null
                      : () => context
                            .read<DwaniPlayerProvider>()
                            .playCollection(songs, startIndex: 0),
                  icon: Icon(
                    Icons.play_circle_fill_rounded,
                    size: 34,
                    color: songs.isEmpty
                        ? glass.subtleText
                        : glass.accentPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Playlist-style Daily Mix screen: Play / Shuffle / Refresh /
/// Save as playlist over today's songs.
class DailyMixScreen extends StatefulWidget {
  const DailyMixScreen({super.key});

  @override
  State<DailyMixScreen> createState() => _DailyMixScreenState();
}

class _DailyMixScreenState extends State<DailyMixScreen> {
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeReadDailyMix(context)?.ensureToday();
    });
  }

  Future<void> _refresh() async {
    final dailyMix = maybeReadDailyMix(context);
    if (dailyMix == null) return;
    final ok = await dailyMix.refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Daily Mix refreshed for today'
              : dailyMix.error ?? 'Could not refresh Daily Mix',
        ),
      ),
    );
  }

  Future<void> _save() async {
    final dailyMix = maybeReadDailyMix(context);
    if (dailyMix == null || _saving) return;
    setState(() => _saving = true);
    final name = await dailyMix.saveAsPlaylist();
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          name != null ? 'Saved as playlist "$name"' : 'Nothing to save yet',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final dailyMix = maybeWatchDailyMix(context);
    final player = context.read<DwaniPlayerProvider>();
    final songs = dailyMix?.songs ?? const [];
    final mix = dailyMix?.snapshot;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Daily Mix',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            key: const ValueKey('daily_mix_refresh'),
            tooltip: 'Refresh today\'s mix',
            onPressed: (dailyMix?.isBuilding ?? false) ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 176),
          children: [
            AuroraGlassCard(
              padding: const EdgeInsets.all(16),
              accentBorderColor: glass.accentSecondary.withValues(alpha: 0.5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (songs.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            width: 76,
                            height: 76,
                            child: GridView.count(
                              crossAxisCount: 2,
                              physics: const NeverScrollableScrollPhysics(),
                              children: [
                                for (var i = 0; i < 4; i++)
                                  ArtworkImage(
                                    url: songs[i % songs.length].thumbnailUrl,
                                    size: 38,
                                    borderRadius: 0,
                                  ),
                              ],
                            ),
                          ),
                        )
                      else
                        Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            gradient: LinearGradient(
                              colors: glass.activePillGradient,
                            ),
                          ),
                          child: const Icon(
                            Icons.wb_sunny_rounded,
                            color: Colors.black,
                            size: 34,
                          ),
                        ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Daily Mix',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: isDark ? Colors.white : null,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              dailyMix?.subtitle ?? 'A fresh mix every morning',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: glass.subtleText,
                              ),
                            ),
                            if (mix != null && mix.isPopularFallback) ...[
                              const SizedBox(height: 3),
                              Text(
                                'Play and like songs and tomorrow\'s mix '
                                'will be made for you.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: glass.subtleText,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('daily_mix_play_all'),
                          onPressed: songs.isEmpty
                              ? null
                              : () =>
                                    player.playCollection(songs, startIndex: 0),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Play'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('daily_mix_shuffle'),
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
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const ValueKey('daily_mix_save'),
                      onPressed: songs.isEmpty || _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.playlist_add_rounded),
                      label: const Text('Save as playlist'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (dailyMix?.isBuilding ?? false)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (songs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Column(
                  children: [
                    Icon(
                      Icons.wb_sunny_outlined,
                      size: 44,
                      color: glass.subtleText,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      dailyMix?.error ?? 'No Daily Mix yet',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: glass.subtleText),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Make today\'s mix'),
                    ),
                  ],
                ),
              )
            else
              AuroraGlassCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (var i = 0; i < songs.length; i++)
                      SongTile(
                        song: songs[i],
                        onTap: () =>
                            player.playCollection(songs, startIndex: i),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
