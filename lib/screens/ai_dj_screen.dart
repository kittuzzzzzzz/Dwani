import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/ai_dj.dart';
import '../theme/dwani_theme.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/offline_banner.dart';
import '../widgets/song_tile.dart';
import 'now_playing_screen.dart';

IconData djMoodIcon(DjMood mood) => switch (mood) {
      DjMood.chill => Icons.spa_rounded,
      DjMood.happy => Icons.sentiment_very_satisfied_rounded,
      DjMood.sad => Icons.heart_broken_rounded,
      DjMood.romantic => Icons.favorite_rounded,
      DjMood.energy => Icons.bolt_rounded,
      DjMood.focus => Icons.center_focus_strong_rounded,
      DjMood.devotional => Icons.self_improvement_rounded,
      DjMood.oldClassics => Icons.album_rounded,
      DjMood.rainyDay => Icons.umbrella_rounded,
      DjMood.party => Icons.celebration_rounded,
    };

/// AI DJ mood radio: pick a mood or describe one, and Dwani builds a
/// continuous queue on-device from YouTube Music + JioSaavn search,
/// radio seeds, and your own taste. No cloud AI involved.
class AiDjScreen extends StatefulWidget {
  const AiDjScreen({super.key});

  @override
  State<AiDjScreen> createState() => _AiDjScreenState();
}

class _AiDjScreenState extends State<AiDjScreen> {
  final _promptController = TextEditingController();
  DjMood? _selectedMood;

  @override
  void initState() {
    super.initState();
    _selectedMood = AiDjLogic.suggestedMoodForHour(DateTime.now().hour);
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _start({String? prompt, DjMood? mood}) async {
    final player = context.read<DwaniPlayerProvider>();
    final ok = await player.startAiDj(
      prompt: prompt ?? _promptController.text,
      mood: mood ?? _selectedMood,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const NowPlayingScreen()),
      );
    } else if (player.djError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(player.djError!)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final player = context.watch<DwaniPlayerProvider>();
    final offline = maybeWatchSmartDownloads(context)?.isOffline ?? false;
    final session = player.djSession;
    final suggested = AiDjLogic.suggestedMoodForHour(DateTime.now().hour);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'AI DJ',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
          children: [
            const OfflineBanner(),
            Text(
              'Tell the DJ your mood',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : null,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Built on your phone from YouTube Music, JioSaavn and '
              'your taste — no cloud AI, just your music.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: glass.subtleText,
              ),
            ),
            const SizedBox(height: 16),
            if (session != null && session.active)
              _ActiveSessionCard(
                player: player,
                offline: offline,
              ),
            AuroraGlassCard(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _promptController,
                      textInputAction: TextInputAction.go,
                      onSubmitted: (_) => _start(),
                      decoration: const InputDecoration(
                        hintText:
                            'rainy evening Malayalam oldies…',
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: player.djBuilding ? null : () => _start(),
                    icon: player.djBuilding
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.play_arrow_rounded),
                    label: Text(player.djBuilding ? 'Mixing…' : 'Start DJ'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final example in const [
                  'rainy evening Malayalam oldies',
                  'workout energy',
                  'devotional morning',
                  '90s hits',
                  'sad love songs',
                  'travel vibes',
                ])
                  ActionChip(
                    label: Text(example),
                    onPressed: player.djBuilding
                        ? null
                        : () {
                            _promptController.text = example;
                            _start(prompt: example, mood: null);
                          },
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Text(
                  'Moods',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : null,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '★ favourite · suggested for now highlighted',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: glass.subtleText,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.35,
              ),
              itemCount: DjMood.values.length,
              itemBuilder: (context, i) {
                final mood = DjMood.values[i];
                final selected = _selectedMood == mood;
                final isFavourite =
                    player.djFavouriteMoods.contains(mood.name);
                return AuroraGlassCard(
                  padding: EdgeInsets.zero,
                  accentBorderColor: selected
                      ? glass.accentPrimary.withValues(alpha: 0.75)
                      : mood == suggested
                          ? glass.accentSecondary.withValues(alpha: 0.45)
                          : null,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: player.djBuilding
                        ? null
                        : () {
                            setState(() => _selectedMood = mood);
                            _start(prompt: '', mood: mood);
                          },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                      child: Row(
                        children: [
                          Icon(
                            djMoodIcon(mood),
                            color: glass.accentPrimary,
                            size: 26,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  mood.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                    color: isDark ? Colors.white : null,
                                  ),
                                ),
                                Text(
                                  mood == suggested
                                      ? 'Suggested now'
                                      : mood.tagline,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: glass.subtleText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: isFavourite
                                ? 'Remove favourite'
                                : 'Favourite mood',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            icon: Icon(
                              isFavourite
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              color: isFavourite
                                  ? const Color(0xFFFFC94D)
                                  : glass.subtleText,
                            ),
                            onPressed: () =>
                                player.toggleDjFavouriteMood(mood),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            if (player.djRecentSessions.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'Recent DJ sessions',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : null,
                ),
              ),
              const SizedBox(height: 8),
              AuroraGlassCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (final record in player.djRecentSessions)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          DjMood.fromKey(record.moodKey) != null
                              ? djMoodIcon(DjMood.fromKey(record.moodKey)!)
                              : Icons.graphic_eq_rounded,
                          color: glass.accentPrimary,
                        ),
                        title: Text(
                          record.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.play_arrow_rounded),
                        onTap: player.djBuilding
                            ? null
                            : () => _start(
                                  prompt: record.prompt,
                                  mood: DjMood.fromKey(record.moodKey),
                                ),
                      ),
                  ],
                ),
              ),
            ],
            if (offline) ...[
              const SizedBox(height: 16),
              Text(
                'Offline: the DJ plays from your downloads, matched '
                'to the mood where possible.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: glass.subtleText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActiveSessionCard extends StatelessWidget {
  final DwaniPlayerProvider player;
  final bool offline;

  const _ActiveSessionCard({required this.player, required this.offline});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final session = player.djSession!;
    final queue = player.queue;
    final upcoming = queue.skip(player.currentIndex + 1).take(8).toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AuroraGlassCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        accentBorderColor: glass.accentPrimary.withValues(alpha: 0.55),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.graphic_eq_rounded, color: glass.accentPrimary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI DJ · ${session.label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : null,
                        ),
                      ),
                      Text(
                        offline && !player.djOfflineMoodMatched
                            ? 'Offline · no mood matches in downloads, '
                                'playing your favourites'
                            : player.djFetchingMore
                                ? 'Finding more songs…'
                                : '${queue.length - player.currentIndex - 1} '
                                    'songs queued · keeps going',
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
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const NowPlayingScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Now Playing'),
                ),
                OutlinedButton.icon(
                  onPressed: player.djBuilding
                      ? null
                      : () async {
                          final ok = await player.regenerateAiDj();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Fresh DJ picks queued'
                                    : player.djError ??
                                        'Could not refresh picks',
                              ),
                            ),
                          );
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh picks'),
                ),
                OutlinedButton.icon(
                  onPressed: player.endAiDj,
                  icon: const Icon(Icons.stop_rounded, size: 18),
                  label: const Text('End session'),
                ),
              ],
            ),
            if (upcoming.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Up next',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : null,
                ),
              ),
              for (var i = 0; i < upcoming.length; i++)
                SongTile(
                  song: upcoming[i],
                  onTap: () {
                    // Jump within the DJ queue without ending the session.
                    final index = player.currentIndex + 1 + i;
                    player.jumpToQueueIndex(index);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }
}
