import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/listening_stats.dart';
import '../services/stats_share.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/stats_share_card.dart';

/// "Your month in music" — listening stats from recorded play events,
/// with all-time top songs/artists from aggregate play counts so the
/// screen has content for existing users too.
class ListeningStatsScreen extends StatefulWidget {
  const ListeningStatsScreen({super.key});

  @override
  State<ListeningStatsScreen> createState() => _ListeningStatsScreenState();
}

class _ListeningStatsScreenState extends State<ListeningStatsScreen> {
  late int _year;
  late int _month;

  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _year = now.year;
    _month = now.month;
  }

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return _year == now.year && _month == now.month;
  }

  void _shiftMonth(int delta) {
    final shifted = DateTime(_year, _month + delta);
    final now = DateTime.now();
    if (shifted.isAfter(DateTime(now.year, now.month))) return;
    setState(() {
      _year = shifted.year;
      _month = shifted.month;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final library = context.watch<DwaniLibraryProvider>();

    final monthEvents =
        ListeningStats.eventsInMonth(library.playEvents, _year, _month);
    final hasAnyData =
        library.playEvents.isNotEmpty || library.totalPlays > 0;
    final topSongsMonth = ListeningStats.topSongs(monthEvents, limit: 5);
    final topArtistsMonth = ListeningStats.topArtists(monthEvents, limit: 5);
    final topSongsAllTime = ListeningStats.topSongsAllTime(
      library.playCounts,
      library.knownSongs,
      limit: 5,
    );
    final topArtistsAllTime = ListeningStats.topArtistsAllTime(
      library.playCounts,
      library.knownSongs,
      limit: 5,
    );
    final byDay = ListeningStats.playsByDay(library.playEvents, _year, _month);
    final byHour = ListeningStats.playsByHour(monthEvents);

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
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: Text(
                'Listening Stats',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: isDark ? Colors.white : null,
                ),
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.share_rounded),
                  tooltip: 'Share stats card',
                  onPressed: () => _shareStatsCard(context, library),
                ),
                const SizedBox(width: 6),
              ],
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              sliver: SliverList.list(
                children: [
                  _monthSelector(context, glass, isDark),
                  const SizedBox(height: 16),
                  if (!hasAnyData)
                    _emptyState(context, glass, isDark)
                  else ...[
                    _summaryGrid(context, glass, isDark, monthEvents),
                    if (monthEvents.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () =>
                              _shareStatsCard(context, library),
                          icon: const Icon(Icons.share_rounded, size: 19),
                          label: Text(
                            'Share my ${_monthNames[_month - 1]} card',
                          ),
                        ),
                      ),
                    ],
                    if (monthEvents.isEmpty) ...[
                      const SizedBox(height: 16),
                      AuroraGlassCard(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'No plays recorded in ${_monthNames[_month - 1]} yet. '
                          'Detailed stats are tracked from when this feature '
                          'arrived — your all-time favourites are below.',
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.7)
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 20),
                      _sectionTitle(context, isDark,
                          'Top songs · ${_monthNames[_month - 1]}'),
                      const SizedBox(height: 8),
                      _songList(context, glass, isDark, topSongsMonth,
                          library.knownSongs),
                      const SizedBox(height: 20),
                      _sectionTitle(context, isDark,
                          'Top artists · ${_monthNames[_month - 1]}'),
                      const SizedBox(height: 8),
                      _artistList(context, glass, isDark, topArtistsMonth),
                      const SizedBox(height: 20),
                      _sectionTitle(context, isDark, 'Plays by day'),
                      const SizedBox(height: 8),
                      AuroraGlassCard(
                        padding: const EdgeInsets.all(16),
                        child: _barChart(
                          values: byDay,
                          color: glass.accentPrimary,
                          labelEvery: 5,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _sectionTitle(context, isDark, 'When you listen'),
                      const SizedBox(height: 8),
                      AuroraGlassCard(
                        padding: const EdgeInsets.all(16),
                        child: _barChart(
                          values: byHour,
                          color: glass.accentSecondary,
                          labelEvery: 6,
                          hourLabels: true,
                        ),
                      ),
                    ],
                    if (topSongsAllTime.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _sectionTitle(context, isDark, 'All-time top songs'),
                      const SizedBox(height: 8),
                      _songList(context, glass, isDark, topSongsAllTime,
                          library.knownSongs),
                    ],
                    if (topArtistsAllTime.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _sectionTitle(context, isDark, 'All-time top artists'),
                      const SizedBox(height: 8),
                      _artistList(context, glass, isDark, topArtistsAllTime),
                    ],
                    const SizedBox(height: 20),
                    Text(
                      'Listening time is estimated from track durations for '
                      'plays recorded since stats tracking began.',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.5)
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _shareStatsCard(
      BuildContext context, DwaniLibraryProvider library) {
    final data =
        StatsShareData.fromEvents(library.playEvents, _year, _month);
    if (!data.hasPlays) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No plays recorded in ${data.monthLabel} yet — play '
            'some songs first, then share your card.',
          ),
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StatsShareSheet(data: data),
    );
  }

  Widget _monthSelector(
      BuildContext context, DwaniGlassTheme glass, bool isDark) {
    return AuroraGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            tooltip: 'Previous month',
            onPressed: () => _shiftMonth(-1),
          ),
          Expanded(
            child: Text(
              '${_monthNames[_month - 1]} $_year',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : null,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            tooltip: 'Next month',
            onPressed: _isCurrentMonth ? null : () => _shiftMonth(1),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(BuildContext context, DwaniGlassTheme glass, bool isDark) {
    final theme = Theme.of(context);
    return AuroraGlassCard(
      padding: const EdgeInsets.all(28),
      child: Column(
        children: [
          Icon(Icons.insights_rounded, size: 44, color: glass.accentPrimary),
          const SizedBox(height: 14),
          Text(
            'Play some songs and your stats will appear here',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : null,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Top songs, top artists, listening time and your daily '
            'habits — all counted automatically.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.65)
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryGrid(BuildContext context, DwaniGlassTheme glass,
      bool isDark, List<PlayEvent> monthEvents) {
    final cards = [
      (
        Icons.play_circle_fill_rounded,
        '${monthEvents.length}',
        'Plays this month',
      ),
      (
        Icons.schedule_rounded,
        ListeningStats.formatListeningTime(
            ListeningStats.totalListeningSeconds(monthEvents)),
        'Listening time',
      ),
      (
        Icons.music_note_rounded,
        '${ListeningStats.uniqueSongs(monthEvents)}',
        'Unique songs',
      ),
      (
        Icons.mic_rounded,
        '${ListeningStats.uniqueArtists(monthEvents)}',
        'Unique artists',
      ),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.9,
      children: [
        for (final (icon, value, label) in cards)
          AuroraGlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: glass.accentPrimary),
                const SizedBox(height: 6),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : null,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.6)
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _sectionTitle(BuildContext context, bool isDark, String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: isDark ? Colors.white : null,
      ),
    );
  }

  Widget _songList(
    BuildContext context,
    DwaniGlassTheme glass,
    bool isDark,
    List<SongStat> songs,
    Map<String, SongItem> knownSongs,
  ) {
    final player = context.read<DwaniPlayerProvider>();
    return AuroraGlassCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < songs.length; i++)
            ListTile(
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: glass.accentPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ArtworkImage(
                    url: songs[i].thumbnailUrl,
                    size: 46,
                    borderRadius: 9,
                  ),
                ],
              ),
              title: Text(
                songs[i].title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 14),
              ),
              subtitle: Text(
                songs[i].artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Text(
                '${songs[i].plays} ${songs[i].plays == 1 ? 'play' : 'plays'}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.65)
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              onTap: () {
                final song = songs[i].song ?? knownSongs[songs[i].videoId];
                if (song != null) {
                  player.playSong(song);
                }
              },
            ),
        ],
      ),
    );
  }

  Widget _artistList(BuildContext context, DwaniGlassTheme glass, bool isDark,
      List<ArtistStat> artists) {
    final maxPlays = artists.isEmpty ? 1 : artists.first.plays;
    return AuroraGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          for (var i = 0; i < artists.length; i++) ...[
            Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '${i + 1}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: glass.accentSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    artists[i].artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                ),
                Text(
                  '${artists[i].plays} ${artists[i].plays == 1 ? 'play' : 'plays'}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.65)
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: maxPlays == 0 ? 0 : artists[i].plays / maxPlays,
                minHeight: 6,
                backgroundColor: glass.accentSecondary.withValues(alpha: 0.15),
                valueColor: AlwaysStoppedAnimation(glass.accentSecondary),
              ),
            ),
            if (i < artists.length - 1) const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }

  Widget _barChart({
    required List<int> values,
    required Color color,
    required int labelEvery,
    bool hourLabels = false,
  }) {
    final maxValue = values.fold(0, math.max);
    return SizedBox(
      height: 110,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (values[i] > 0)
                    Text(
                      '${values[i]}',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  const SizedBox(height: 2),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    height: maxValue == 0
                        ? 3
                        : 3 + 62 * (values[i] / maxValue),
                    decoration: BoxDecoration(
                      color: values[i] == 0
                          ? color.withValues(alpha: 0.18)
                          : color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (i % labelEvery == 0)
                        ? (hourLabels ? '${i}h' : '${i + 1}')
                        : '',
                    style: const TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Preview of the shareable stats card with Share / Save actions.
/// The card is captured from its [RepaintBoundary] at 3x so the PNG
/// stays crisp in chats and stories.
class _StatsShareSheet extends StatefulWidget {
  final StatsShareData data;

  const _StatsShareSheet({required this.data});

  @override
  State<_StatsShareSheet> createState() => _StatsShareSheetState();
}

class _StatsShareSheetState extends State<_StatsShareSheet> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  Future<List<int>?> _capture() async {
    // Make sure the preview has painted before capturing it.
    await WidgetsBinding.instance.endOfFrame;
    return captureBoundaryPng(_cardKey);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _share(BuildContext buttonContext) async {
    if (_busy) return;
    // Capture the share-sheet anchor before any async gap (iPad).
    Rect? origin;
    final box = buttonContext.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      origin = box.localToGlobal(Offset.zero) & box.size;
    }
    setState(() => _busy = true);
    try {
      final png = await _capture();
      if (png == null) {
        _showMessage('Could not render the card — try again.');
        return;
      }
      final result = await shareStatsCardPng(
        png,
        widget.data,
        sharePositionOrigin: origin,
      );
      if (!mounted) return;
      if (result.outcome == StatsShareOutcome.savedFallback) {
        _showMessage(
          'Share sheet unavailable — card saved to '
          '${result.savedPath}',
        );
      } else {
        Navigator.of(context).maybePop();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _capture();
      if (png == null) {
        _showMessage('Could not render the card — try again.');
        return;
      }
      final file = await saveStatsCardPng(png, widget.data);
      _showMessage('Stats card saved to ${file.path}');
    } catch (_) {
      _showMessage('Could not save the card on this device.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Share your ${widget.data.monthLabel}',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: FittedBox(
                fit: BoxFit.contain,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: RepaintBoundary(
                    key: _cardKey,
                    child: StatsShareCard(data: widget.data),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.download_rounded, size: 19),
                    label: const Text('Save image'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Builder(
                    builder: (buttonContext) => FilledButton.icon(
                      onPressed:
                          _busy ? null : () => _share(buttonContext),
                      icon: _busy
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.share_rounded, size: 19),
                      label: const Text('Share'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
