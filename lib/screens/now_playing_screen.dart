import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/audio_visualizer_service.dart';
import '../services/lyrics_romanizer.dart';
import '../services/lyrics_service.dart';
import '../services/sleep_timer.dart';
import '../theme/dwani_theme.dart';
import '../widgets/animated_cover_artwork.dart';
import '../widgets/artwork_image.dart';
import '../widgets/background_album_art.dart';
import '../widgets/marquee_text.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/song_tile.dart';
import 'detail_screens.dart';
import 'karaoke_screen.dart';
import 'listen_together_screen.dart';
import 'live_radio_screen.dart' show LiveBadge;

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  bool _showLyrics = false;
  double? _draggingValueMs;
  final ScrollController _lyricsScrollController = ScrollController();
  int _lastActiveLyricIdx = -1;
  String? _lastLyricsVideoId;

  // Interactive gesture state
  double _dismissDragY = 0;
  bool _isDraggingDismiss = false;
  double _artDragDx = 0;
  bool _isDraggingArt = false;
  double _artVerticalDragDy = 0;
  Offset? _lastDoubleTapLocal;
  String? _gestureFeedbackLabel;
  IconData? _gestureFeedbackIcon;
  Color? _gestureFeedbackColor;
  Timer? _gestureFeedbackTimer;
  StreamSubscription<SongItem?>? _shakeSub;

  @override
  void initState() {
    super.initState();
    _shakeSub = context.read<DwaniPlayerProvider>().onShakeSkipped.listen((_) {
      if (!mounted) return;
      _showGestureFeedback(
        icon: Icons.vibration_rounded,
        label: 'Shake • Next Track',
      );
    });
  }

  @override
  void dispose() {
    _shakeSub?.cancel();
    _gestureFeedbackTimer?.cancel();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  void _showGestureFeedback({
    required IconData icon,
    required String label,
    Color? color,
  }) {
    _gestureFeedbackTimer?.cancel();
    setState(() {
      _gestureFeedbackIcon = icon;
      _gestureFeedbackLabel = label;
      _gestureFeedbackColor = color;
    });
    _gestureFeedbackTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() {
          _gestureFeedbackIcon = null;
          _gestureFeedbackLabel = null;
          _gestureFeedbackColor = null;
        });
      }
    });
  }

  void _handleDismissDragUpdate(double deltaY) {
    if (deltaY <= 0 && _dismissDragY <= 0) return;
    setState(() {
      _isDraggingDismiss = true;
      _dismissDragY = (_dismissDragY + deltaY).clamp(0.0, 320.0);
    });
  }

  void _handleDismissDragEnd(double velocityY) {
    final shouldPop = _dismissDragY > 110 || velocityY > 520;
    if (shouldPop) {
      HapticFeedback.lightImpact();
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _isDraggingDismiss = false;
      _dismissDragY = 0;
    });
  }

  String _formatDuration(Duration d) {
    final totalSecs = d.inSeconds.clamp(0, 86400);
    final mins = totalSecs ~/ 60;
    final secs = totalSecs % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  /// Replaces the seekbar for live radio: LIVE badge, listening
  /// time, and a stop control that restores the previous queue.
  Widget _buildLiveRow(DwaniPlayerProvider player) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 2),
      child: Row(
        children: [
          const LiveBadge(),
          const SizedBox(width: 10),
          Expanded(
            child: Selector<DwaniPlayerProvider, Duration>(
              selector: (_, p) => p.position,
              builder: (_, pos, _) => Text(
                pos > Duration.zero
                    ? 'On air · listening ${_formatDuration(pos)}'
                    : 'On air · live stream, no seeking',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () async {
              await player.stopLiveRadio();
              if (mounted && player.currentSong == null) {
                Navigator.of(context).maybePop();
              }
            },
            icon: const Icon(Icons.stop_circle_outlined, size: 18),
            label: const Text('Stop radio'),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }

  bool _isWindowsWide(BuildContext context) =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.windows &&
      MediaQuery.sizeOf(context).width >= 820;

  @override
  Widget build(BuildContext context) {
    final song = context.select<DwaniPlayerProvider, SongItem?>((p) => p.currentSong);
    final isPlaying = context.select<DwaniPlayerProvider, bool>((p) => p.isPlaying);
    final isLoading = context.select<DwaniPlayerProvider, bool>((p) => p.isLoading);
    final dominantColor =
        context.select<DwaniPlayerProvider, Color>((p) => p.dominantColor);
    final shuffle = context.select<DwaniPlayerProvider, bool>((p) => p.shuffle);
    final repeatMode =
        context.select<DwaniPlayerProvider, DwaniRepeatMode>((p) => p.repeatMode);
    final errorMessage =
        context.select<DwaniPlayerProvider, String?>((p) => p.errorMessage);
    final sleepRemaining =
        context.select<DwaniPlayerProvider, Duration?>((p) => p.sleepRemaining);
    final sleepTimerMode = context
        .select<DwaniPlayerProvider, SleepTimerMode>((p) => p.sleepTimerMode);
    final isSleepFading =
        context.select<DwaniPlayerProvider, bool>((p) => p.isSleepFading);
    final djSessionLabel = context.select<DwaniPlayerProvider, String?>(
      (p) => p.isDjActive ? 'AI DJ · ${p.djSession!.label}' : null,
    );
    final sleepLabel = isSleepFading
        ? 'Sleep fading out…'
        : sleepTimerMode == SleepTimerMode.endOfTrack
            ? 'Sleep after this song'
            : sleepRemaining != null
                ? 'Sleep in ${_formatDuration(sleepRemaining)}'
                : null;
    final queueLength =
        context.select<DwaniPlayerProvider, int>((p) => p.queue.length);
    final hasNext = context.select<DwaniPlayerProvider, bool>((p) => p.hasNext);
    final playerTheme =
        context.select<DwaniSettingsProvider, DwaniPlayerThemeMode>(
      (s) => s.playerTheme,
    );
    final fullCoverArtEnabled =
        context.select<DwaniSettingsProvider, bool>(
      (s) => s.fullCoverArtEnabled,
    );
    final canvasFullCoverEnabled =
        context.select<DwaniSettingsProvider, bool>(
      (s) => s.canvasFullCoverEnabled,
    );
    final animatedCoverArtEnabled =
        context.select<DwaniSettingsProvider, bool>(
      (s) => s.animatedCoverArtEnabled,
    );
    final backgroundArtEnabled =
        context.select<DwaniSettingsProvider, bool>(
      (s) => s.backgroundAlbumArtEnabled,
    );
    final backgroundArtBlur =
        context.select<DwaniSettingsProvider, double>(
      (s) => s.backgroundAlbumArtBlur,
    );
    final animatedCover =
        context.select<DwaniPlayerProvider, AnimatedCoverArt?>(
      (p) => p.animatedCoverArt,
    );
    final hasAnimatedCover =
        animatedCoverArtEnabled && animatedCover != null;
    final effectiveFullCoverArt =
        fullCoverArtEnabled || (canvasFullCoverEnabled && hasAnimatedCover);
    final settings = context.read<DwaniSettingsProvider>();
    final player = context.read<DwaniPlayerProvider>();
    final library = context.watch<DwaniLibraryProvider>();

    if (song == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Nothing playing right now.')),
      );
    }

    final isLiked = library.isLiked(song.videoId);
    final isCyberHud = playerTheme == DwaniPlayerThemeMode.cyberHud;
    final isWide = _isWindowsWide(context);

    final bgTop = isCyberHud
        ? Color.lerp(const Color(0xFF060C18), dominantColor, 0.22)!
        : Color.lerp(const Color(0xFF0A0B18), dominantColor, 0.34)!;
    final bgBottom =
        isCyberHud ? const Color(0xFF04070E) : const Color(0xFF060710);
    final dismissOpacity = (1.0 - (_dismissDragY / 440.0)).clamp(0.62, 1.0);

    return Scaffold(
      backgroundColor: bgBottom,
      body: AnimatedContainer(
        duration: _isDraggingDismiss
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _dismissDragY, 0),
        child: AnimatedOpacity(
          duration: _isDraggingDismiss
              ? Duration.zero
              : const Duration(milliseconds: 200),
          opacity: dismissOpacity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Base ambient gradient + subtle neon aura
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isCyberHud
                        ? [bgTop, const Color(0xFF060A15), bgBottom]
                        : [bgTop, const Color(0xFF0B0D1C), bgBottom],
                  ),
                ),
              ),
              // Subtle ambient cyan/violet glow
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.0, -0.32),
                      radius: 0.95,
                      colors: isCyberHud
                          ? [
                              const Color(0xFF42E8FF).withValues(alpha: 0.09),
                              const Color(0xFFFF3B9A).withValues(alpha: 0.07),
                              Colors.transparent,
                            ]
                          : [
                              const Color(0xFF4CE8FF).withValues(alpha: 0.10),
                              const Color(0xFF9F5BFF).withValues(alpha: 0.08),
                              Colors.transparent,
                            ],
                    ),
                  ),
                ),
              ),
              if (backgroundArtEnabled &&
                  !(effectiveFullCoverArt && !isWide))
                Positioned.fill(
                  child: BackgroundAlbumArt(
                    song: song,
                    blurSigma: backgroundArtBlur,
                    scrimColor: bgBottom,
                    scrimOpacity: _showLyrics ? 0.72 : 0.52,
                  ),
                ),
              if (effectiveFullCoverArt && !isWide)
                Positioned.fill(
                  child: _buildFullCoverBackdrop(
                    song: song,
                    isPlaying: isPlaying,
                    isCyberHud: isCyberHud,
                    dimmedForLyrics: _showLyrics,
                  ),
                ),
              if (isCyberHud && !(effectiveFullCoverArt && !isWide))
                const IgnorePointer(
                  child: CustomPaint(painter: _CyberHudBackdropPainter()),
                ),
              if (isCyberHud)
                _buildCyberHudPlayer(
                  context: context,
                  song: song,
                  isPlaying: isPlaying,
                  isLoading: isLoading,
                  dominantColor: dominantColor,
                  shuffle: shuffle,
                  repeatMode: repeatMode,
                  errorMessage: errorMessage,
                  sleepLabel: sleepLabel,
                  djLabel: djSessionLabel,
                  queueLength: queueLength,
                  hasNext: hasNext,
                  isLiked: isLiked,
                  fullCoverArtEnabled: effectiveFullCoverArt,
                  player: player,
                  library: library,
                  settings: settings,
                )
              else
                _buildAuroraGlassPlayer(
                  context: context,
                  song: song,
                  isPlaying: isPlaying,
                  isLoading: isLoading,
                  dominantColor: dominantColor,
                  shuffle: shuffle,
                  repeatMode: repeatMode,
                  errorMessage: errorMessage,
                  sleepLabel: sleepLabel,
                  djLabel: djSessionLabel,
                  queueLength: queueLength,
                  hasNext: hasNext,
                  isLiked: isLiked,
                  fullCoverArtEnabled: effectiveFullCoverArt,
                  player: player,
                  library: library,
                  settings: settings,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAuroraGlassPlayer({
    required BuildContext context,
    required SongItem song,
    required bool isPlaying,
    required bool isLoading,
    required Color dominantColor,
    required bool shuffle,
    required DwaniRepeatMode repeatMode,
    required String? errorMessage,
    required String? sleepLabel,
    required String? djLabel,
    required int queueLength,
    required bool hasNext,
    required bool isLiked,
    required bool fullCoverArtEnabled,
    required DwaniPlayerProvider player,
    required DwaniLibraryProvider library,
    required DwaniSettingsProvider settings,
  }) {
    final isWide = _isWindowsWide(context);
    final leftColumn = _buildAuroraLeftColumn(
      context: context,
      song: song,
      isPlaying: isPlaying,
      isLoading: isLoading,
      dominantColor: dominantColor,
      shuffle: shuffle,
      repeatMode: repeatMode,
      errorMessage: errorMessage,
      queueLength: queueLength,
      hasNext: hasNext,
      isLiked: isLiked,
      fullCoverArtEnabled: fullCoverArtEnabled,
      player: player,
      library: library,
      isWidePanel: isWide,
    );

    final topBar = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (d) => _handleDismissDragUpdate(d.delta.dy),
      onVerticalDragEnd: (d) => _handleDismissDragEnd(d.primaryVelocity ?? 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Row(
          children: [
            _GlassSquareButton(
              tooltip: 'Close',
              icon: Icons.keyboard_arrow_down_rounded,
              iconSize: 24,
              onPressed: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'NOW PLAYING',
                    style: TextStyle(
                      fontSize: 12,
                      letterSpacing: 1.8,
                      fontWeight: FontWeight.w800,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                  if (djLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        djLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFFFFC94D),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (sleepLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        sleepLabel,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF5CEBFF),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (isWide) ...[
              _GlassSquareButton(
                tooltip: 'Player Theme',
                icon: Icons.palette_outlined,
                iconSize: 20,
                onPressed: () => showPlayerThemePickerSheet(context, settings),
              ),
              const SizedBox(width: 8),
            ],
            _GlassSquareButton(
              tooltip: 'More Options',
              icon: Icons.more_horiz_rounded,
              iconSize: 22,
              onPressed: () => _showNowPlayingMenu(
                context,
                song,
                player,
                queueLength,
              ),
            ),
          ],
        ),
      ),
    );

    if (fullCoverArtEnabled && !isWide) {
      return SafeArea(
        child: Column(
          children: [
            topBar,
            Expanded(child: leftColumn),
          ],
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.09),
                Colors.white.withValues(alpha: 0.03),
              ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: 34,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(31),
            child: Column(
              children: [
                topBar,
                if (!isWide)
                  Expanded(child: leftColumn)
                else
                  Expanded(
                    child: Column(
                      children: [
                        Divider(
                          height: 1,
                          color: Colors.white.withValues(alpha: 0.10),
                        ),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: fullCoverArtEnabled
                                    ? Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          Positioned.fill(
                                            child: _buildFullCoverBackdrop(
                                              song: song,
                                              isPlaying: isPlaying,
                                              isCyberHud: false,
                                              dimmedForLyrics: false,
                                            ),
                                          ),
                                          leftColumn,
                                        ],
                                      )
                                    : leftColumn,
                              ),
                              Container(
                                width: 1,
                                margin: fullCoverArtEnabled
                                    ? EdgeInsets.zero
                                    : const EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                              Expanded(
                                flex: 6,
                                child: _buildWindowsRightSidePanel(
                                  context: context,
                                  song: song,
                                  player: player,
                                  queueLength: queueLength,
                                  isCyberHud: false,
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
        ),
      ),
    );
  }

  Widget _buildAuroraLeftColumn({
    required BuildContext context,
    required SongItem song,
    required bool isPlaying,
    required bool isLoading,
    required Color dominantColor,
    required bool shuffle,
    required DwaniRepeatMode repeatMode,
    required String? errorMessage,
    required int queueLength,
    required bool hasNext,
    required bool isLiked,
    required bool fullCoverArtEnabled,
    required DwaniPlayerProvider player,
    required DwaniLibraryProvider library,
    required bool isWidePanel,
  }) {
    return Column(
      children: [
        // Artwork OR Synced Lyrics View (on wide Windows, lyrics live on the right side)
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            child: (!isWidePanel && _showLyrics)
                ? _buildLyricsView(player)
                : (fullCoverArtEnabled
                    ? _buildFullCoverShowcase(
                        song: song,
                        player: player,
                        library: library,
                        isLiked: isLiked,
                        isCyberHud: false,
                      )
                    : _buildArtworkView(
                        song,
                        isPlaying,
                        dominantColor,
                        player,
                        library,
                        isLiked,
                      )),
          ),
        ),

        // Centered Song Metadata flanked by Add-to-Playlist & Like
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Add to playlist',
                icon: Icon(
                  Icons.playlist_add_rounded,
                  color: Colors.white.withValues(alpha: 0.85),
                  size: 24,
                ),
                onPressed: player.isLiveRadio
                    ? null
                    : () => showAddToPlaylistDialog(context, song),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 340),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (currentChild, previousChildren) {
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        ...previousChildren,
                        ?currentChild,
                      ],
                    );
                  },
                  transitionBuilder: (child, anim) {
                    final slide = Tween<Offset>(
                      begin: const Offset(0, 0.22),
                      end: Offset.zero,
                    ).animate(anim);
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: slide,
                        child: child,
                      ),
                    );
                  },
                  child: Column(
                    key: ValueKey('meta_${song.videoId}_${song.title}'),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: MarqueeText(
                          text: song.title,
                          velocity: 36,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      GestureDetector(
                        onTap: () {
                          final artist = song.artists.firstWhere(
                            (a) => a.browseId != null,
                            orElse: () => ArtistRef(name: song.artistText),
                          );
                          if (artist.browseId != null) {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ArtistDetailScreen(
                                  browseId: artist.browseId!,
                                  artistName: artist.name,
                                ),
                              ),
                            );
                          }
                        },
                        child: SizedBox(
                          width: double.infinity,
                          child: MarqueeText(
                            text: song.artistText,
                            velocity: 30,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.68),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: isLiked ? 'Unlike' : 'Like',
                icon: Icon(
                  isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isLiked
                      ? DwaniColors.favorite
                      : Colors.white.withValues(alpha: 0.85),
                  size: 24,
                ),
                onPressed: player.isLiveRadio
                    ? null
                    : () => library.toggleLike(song),
              ),
            ],
          ),
        ),

        // Error retry banner if stream failed
        if (errorMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.orangeAccent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orangeAccent,
                    size: 17,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      errorMessage,
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: player.retryCurrent,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),

        // Neon Cyan-to-Magenta Beat-Synced Waveform Visualizer
        if (context.select<DwaniSettingsProvider, bool>(
              (s) => s.visualizerEnabled,
            ) &&
            (isWidePanel || !_showLyrics))
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 2),
            child: _NeonPulseWaveform(
              isPlaying: isPlaying,
              trackId: song.videoId,
              audioSessionId: player.androidAudioSessionId,
            ),
          ),

        // Inline Live Lyric Preview (synced only)
        if (!_showLyrics && !player.isLiveRadio)
          _buildInlineLyricsStrip(song),

        // Seekbar + Elapsed / Remaining Time (LIVE row for radio)
        if (player.isLiveRadio)
          _buildLiveRow(player)
        else
          Selector<DwaniPlayerProvider, ({Duration pos, Duration dur})>(
          selector: (_, p) => (pos: p.position, dur: p.duration),
          builder: (context, timing, _) {
            final totalMs = timing.dur.inMilliseconds > 0
                ? timing.dur.inMilliseconds.toDouble()
                : ((song.durationSeconds ?? 180) * 1000).toDouble();
            final currentMs = (_draggingValueMs ??
                    timing.pos.inMilliseconds.toDouble())
                .clamp(0.0, totalMs);
            final remainingMs = (totalMs - currentMs).clamp(0.0, totalMs);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Column(
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      activeTrackColor: const Color(0xFF66EAFF),
                      inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                      thumbColor: const Color(0xFF8EF1FF),
                      overlayColor:
                          const Color(0xFF66EAFF).withValues(alpha: 0.22),
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 13,
                      ),
                    ),
                    child: Slider(
                      value: currentMs,
                      min: 0,
                      max: totalMs <= 0 ? 1 : totalMs,
                      onChanged: (val) =>
                          setState(() => _draggingValueMs = val),
                      onChangeEnd: (val) async {
                        await player.seekTo(
                          Duration(milliseconds: val.round()),
                        );
                        if (mounted) {
                          setState(() => _draggingValueMs = null);
                        }
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatDuration(
                            Duration(milliseconds: currentMs.round()),
                          ),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          '-${_formatDuration(Duration(milliseconds: remainingMs.round()))}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),

        // Main Transport Controls with Neon Frosted Play Ring
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Shuffle',
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: 22,
                  color: shuffle
                      ? const Color(0xFF66EAFF)
                      : Colors.white.withValues(alpha: 0.72),
                ),
                onPressed: player.isLiveRadio ? null : player.toggleShuffle,
              ),
              IconButton(
                tooltip: 'Previous',
                icon: const Icon(
                  Icons.skip_previous_rounded,
                  color: Colors.white,
                  size: 32,
                ),
                onPressed: player.isLiveRadio ? null : player.skipPrevious,
              ),
              Container(
                width: 64,
                height: 64,
                padding: const EdgeInsets.all(2.3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF4EE8FF),
                      Color(0xFF8C73FF),
                      Color(0xFFE950FF),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF4EE8FF).withValues(alpha: 0.34),
                      blurRadius: 18,
                      offset: const Offset(-4, -3),
                    ),
                    BoxShadow(
                      color: const Color(0xFFE950FF).withValues(alpha: 0.32),
                      blurRadius: 18,
                      offset: const Offset(4, 4),
                    ),
                  ],
                ),
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF17182B).withValues(alpha: 0.88),
                  ),
                  child: isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(19),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.8,
                            color: Colors.white,
                          ),
                        )
                      : IconButton(
                          icon: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 34,
                          ),
                          onPressed: player.togglePlayPause,
                        ),
                ),
              ),
              IconButton(
                tooltip: 'Next',
                icon: Icon(
                  Icons.skip_next_rounded,
                  color: hasNext
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.36),
                  size: 32,
                ),
                onPressed: hasNext ? player.skipNext : null,
              ),
              IconButton(
                tooltip: 'Repeat',
                icon: Icon(
                  repeatMode == DwaniRepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 22,
                  color: repeatMode != DwaniRepeatMode.off
                      ? const Color(0xFF66EAFF)
                      : Colors.white.withValues(alpha: 0.72),
                ),
                onPressed: player.isLiveRadio ? null : player.cycleRepeatMode,
              ),
            ],
          ),
        ),

        // Bottom Utility Bar (Queue, Volume Pill, Lyrics)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
          child: Row(
            children: [
              _GlassSquareButton(
                tooltip: 'Queue ($queueLength)',
                icon: Icons.queue_music_rounded,
                iconSize: 20,
                isActive: isWidePanel && !_showLyrics,
                onPressed: isWidePanel
                    ? () => setState(() => _showLyrics = false)
                    : () => _showQueueSheet(context, player),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Selector<DwaniPlayerProvider, double>(
                  selector: (_, p) => p.volume,
                  builder: (context, volume, _) {
                    return Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: Colors.white.withValues(alpha: 0.06),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            volume <= 0.01
                                ? Icons.volume_off_rounded
                                : Icons.volume_down_rounded,
                            size: 18,
                            color: Colors.white.withValues(alpha: 0.68),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2.5,
                                activeTrackColor:
                                    Colors.white.withValues(alpha: 0.85),
                                inactiveTrackColor:
                                    Colors.white.withValues(alpha: 0.18),
                                thumbColor: Colors.white,
                                overlayColor:
                                    Colors.white.withValues(alpha: 0.15),
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 5,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 11,
                                ),
                              ),
                              child: Slider(
                                value: volume,
                                min: 0.0,
                                max: 1.0,
                                onChanged: (v) => player.setVolume(v),
                              ),
                            ),
                          ),
                          Icon(
                            Icons.volume_up_rounded,
                            size: 18,
                            color: Colors.white.withValues(alpha: 0.68),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 14),
              _GlassSquareButton(
                tooltip: 'Lyrics',
                icon: Icons.lyrics_rounded,
                iconSize: 20,
                isActive: _showLyrics,
                onPressed: () => setState(() {
                  _showLyrics = !_showLyrics;
                  if (_showLyrics) {
                    _lastActiveLyricIdx = -1;
                  }
                }),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCyberHudPlayer({
    required BuildContext context,
    required SongItem song,
    required bool isPlaying,
    required bool isLoading,
    required Color dominantColor,
    required bool shuffle,
    required DwaniRepeatMode repeatMode,
    required String? errorMessage,
    required String? sleepLabel,
    required String? djLabel,
    required int queueLength,
    required bool hasNext,
    required bool isLiked,
    required bool fullCoverArtEnabled,
    required DwaniPlayerProvider player,
    required DwaniLibraryProvider library,
    required DwaniSettingsProvider settings,
  }) {
    final streamSub = djLabel != null
        ? '// ${djLabel.toUpperCase()}${sleepLabel != null ? ' • ${sleepLabel.toUpperCase()}' : ''}'
        : sleepLabel != null
            ? '// AUDIO_STREAM_01 • ${sleepLabel.toUpperCase()}'
        : '// AUDIO_STREAM_01';

    final isCompact = MediaQuery.sizeOf(context).height < 640;
    final isWide = _isWindowsWide(context);
    final leftColumn = _buildCyberLeftColumn(
      context: context,
      song: song,
      isPlaying: isPlaying,
      isLoading: isLoading,
      dominantColor: dominantColor,
      shuffle: shuffle,
      repeatMode: repeatMode,
      errorMessage: errorMessage,
      hasNext: hasNext,
      isLiked: isLiked,
      isCompact: isCompact,
      fullCoverArtEnabled: fullCoverArtEnabled,
      player: player,
      library: library,
      isWidePanel: isWide,
    );

    return SafeArea(
      child: Column(
        children: [
          // Cyber HUD Header (supports swipe down to dismiss)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (d) =>
                _handleDismissDragUpdate(d.delta.dy),
            onVerticalDragEnd: (d) =>
                _handleDismissDragEnd(d.primaryVelocity ?? 0),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                isCompact ? 4 : 10,
                12,
                isCompact ? 2 : 6,
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: Color(0xFF56ECFF),
                      size: 20,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'NOW PLAYING',
                          style: TextStyle(
                            fontSize: isCompact ? 13 : 14,
                            letterSpacing: 2.3,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF6CF0FF),
                            shadows: [
                              Shadow(
                                color: const Color(0xFF42E8FF)
                                    .withValues(alpha: 0.55),
                                blurRadius: 12,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          streamSub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: isCompact ? 9.5 : 10.5,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF8CA8C0)
                                .withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Player Theme',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.palette_outlined,
                      color: Color(0xFF56ECFF),
                      size: 20,
                    ),
                    onPressed: () =>
                        showPlayerThemePickerSheet(context, settings),
                  ),
                  IconButton(
                    tooltip: 'More Options',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.format_list_bulleted_rounded,
                      color: Color(0xFF56ECFF),
                      size: 22,
                    ),
                    onPressed: () => _showNowPlayingMenu(
                      context,
                      song,
                      player,
                      queueLength,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!isWide)
            Expanded(child: leftColumn)
          else
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: fullCoverArtEnabled
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Positioned.fill(
                                    child: _buildFullCoverBackdrop(
                                      song: song,
                                      isPlaying: isPlaying,
                                      isCyberHud: true,
                                      dimmedForLyrics: false,
                                    ),
                                  ),
                                  leftColumn,
                                ],
                              ),
                            )
                          : leftColumn,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 6,
                      child: _buildWindowsRightSidePanel(
                        context: context,
                        song: song,
                        player: player,
                        queueLength: queueLength,
                        isCyberHud: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCyberLeftColumn({
    required BuildContext context,
    required SongItem song,
    required bool isPlaying,
    required bool isLoading,
    required Color dominantColor,
    required bool shuffle,
    required DwaniRepeatMode repeatMode,
    required String? errorMessage,
    required bool hasNext,
    required bool isLiked,
    required bool isCompact,
    required bool fullCoverArtEnabled,
    required DwaniPlayerProvider player,
    required DwaniLibraryProvider library,
    required bool isWidePanel,
  }) {
    return Column(
      children: [
        // Orbital Artwork HUD OR Synced Lyrics View (on wide Windows, lyrics live on the right side)
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            child: (!isWidePanel && _showLyrics)
                ? _buildLyricsView(player)
                : (fullCoverArtEnabled
                    ? _buildFullCoverShowcase(
                        song: song,
                        player: player,
                        library: library,
                        isLiked: isLiked,
                        isCyberHud: true,
                      )
                    : _buildCyberArtworkView(
                        song: song,
                        isPlaying: isPlaying,
                        dominantColor: dominantColor,
                        player: player,
                        library: library,
                        isLiked: isLiked,
                      )),
          ),
        ),

        // Cyber HUD Metadata Row: Neon Heart | Title + Magenta Artist | +
        Padding(
          padding: EdgeInsets.fromLTRB(
            14,
            isCompact ? 2 : 6,
            14,
            isCompact ? 0 : 2,
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: isLiked ? 'Unlike' : 'Like',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isLiked
                      ? const Color(0xFFFF3B9A)
                      : const Color(0xFFFF48A5).withValues(alpha: 0.92),
                  size: isCompact ? 22 : 25,
                  shadows: [
                    Shadow(
                      color: const Color(0xFFFF3B9A).withValues(alpha: 0.55),
                      blurRadius: 12,
                    ),
                  ],
                ),
                onPressed: player.isLiveRadio
                    ? null
                    : () => library.toggleLike(song),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 340),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (currentChild, previousChildren) {
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        ...previousChildren,
                        ?currentChild,
                      ],
                    );
                  },
                  transitionBuilder: (child, anim) {
                    final slide = Tween<Offset>(
                      begin: const Offset(0, 0.22),
                      end: Offset.zero,
                    ).animate(anim);
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: slide,
                        child: child,
                      ),
                    );
                  },
                  child: Column(
                    key: ValueKey('cyber_meta_${song.videoId}_${song.title}'),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: MarqueeText(
                          text: song.title,
                          velocity: 36,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: const Color(0xFFBDF7FF),
                            fontSize: isCompact ? 16.5 : 19.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            shadows: [
                              Shadow(
                                color: const Color(0xFF42E8FF)
                                    .withValues(alpha: 0.55),
                                blurRadius: 12,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      GestureDetector(
                        onTap: () {
                          final artist = song.artists.firstWhere(
                            (a) => a.browseId != null,
                            orElse: () => ArtistRef(name: song.artistText),
                          );
                          if (artist.browseId != null) {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ArtistDetailScreen(
                                  browseId: artist.browseId!,
                                  artistName: artist.name,
                                ),
                              ),
                            );
                          }
                        },
                        child: SizedBox(
                          width: double.infinity,
                          child: MarqueeText(
                            text: song.artistText,
                            velocity: 30,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFFF46A2),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Add to playlist',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.add_rounded,
                  color: const Color(0xFF66EEFF),
                  size: isCompact ? 24 : 27,
                  shadows: [
                    Shadow(
                      color: const Color(0xFF42E8FF).withValues(alpha: 0.55),
                      blurRadius: 10,
                    ),
                  ],
                ),
                onPressed: player.isLiveRadio
                    ? null
                    : () => showAddToPlaylistDialog(context, song),
              ),
            ],
          ),
        ),

        if (errorMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFFF3B9A).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFFF3B9A).withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orangeAccent,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      errorMessage,
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: player.retryCurrent,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),

        // Inline live synced lyric strip (only shows if synced lyrics exist)
        if (!_showLyrics && !player.isLiveRadio)
          _buildInlineLyricsStrip(song),

        // Technical dB Spectrum Analyzer
        if (context.select<DwaniSettingsProvider, bool>(
              (s) => s.visualizerEnabled,
            ) &&
            (isWidePanel || !_showLyrics))
          Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              isCompact ? 4 : 8,
              18,
              isCompact ? 4 : 8,
            ),
            child: _CyberHudSpectrumAnalyzer(
              isPlaying: isPlaying,
              trackId: song.videoId,
              audioSessionId: player.androidAudioSessionId,
              height: isCompact ? 54 : (isWidePanel ? 70 : 84),
            ),
          ),

        // Chamfered Cyber Transport Console
        Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            isCompact ? 2 : 4,
            18,
            isCompact ? 4 : 8,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Shuffle',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: isCompact ? 20 : 22,
                  color: shuffle
                      ? const Color(0xFF56ECFF)
                      : Colors.white.withValues(alpha: 0.52),
                ),
                onPressed: player.isLiveRadio ? null : player.toggleShuffle,
              ),
              _CyberChamferButton(
                tooltip: 'Previous',
                icon: Icons.fast_rewind_rounded,
                width: isCompact ? 50 : 60,
                height: isCompact ? 34 : 40,
                onPressed: player.isLiveRadio ? null : player.skipPrevious,
              ),
              // Dual-ring glowing Play / Pause console orb
              Container(
                width: isCompact ? 54 : 64,
                height: isCompact ? 54 : 64,
                padding: const EdgeInsets.all(2.4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFFF3B9A),
                      Color(0xFFE135A8),
                      Color(0xFF42E8FF),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFF3B9A).withValues(alpha: 0.45),
                      blurRadius: 18,
                      spreadRadius: 1,
                    ),
                    BoxShadow(
                      color: const Color(0xFF42E8FF).withValues(alpha: 0.28),
                      blurRadius: 14,
                    ),
                  ],
                ),
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF0A101E),
                    border: Border.all(
                      color: const Color(0xFF42E8FF).withValues(alpha: 0.72),
                      width: 1.4,
                    ),
                  ),
                  child: isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Color(0xFF66EEFF),
                          ),
                        )
                      : IconButton(
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: const Color(0xFF7AF2FF),
                            size: isCompact ? 30 : 34,
                            shadows: [
                              Shadow(
                                color: const Color(0xFF42E8FF)
                                    .withValues(alpha: 0.65),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          onPressed: player.togglePlayPause,
                        ),
                ),
              ),
              _CyberChamferButton(
                tooltip: 'Next',
                icon: Icons.fast_forward_rounded,
                width: isCompact ? 50 : 60,
                height: isCompact ? 34 : 40,
                onPressed: hasNext ? player.skipNext : null,
              ),
              IconButton(
                tooltip: 'Repeat',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  repeatMode == DwaniRepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: isCompact ? 20 : 22,
                  color: repeatMode != DwaniRepeatMode.off
                      ? const Color(0xFF56ECFF)
                      : Colors.white.withValues(alpha: 0.52),
                ),
                onPressed: player.isLiveRadio ? null : player.cycleRepeatMode,
              ),
            ],
          ),
        ),

        // Waveform Scrubber Bar with Elapsed / Total Time
        // (LIVE row for radio: no scrubbing a live stream)
        if (player.isLiveRadio)
          _buildLiveRow(player)
        else
          Selector<DwaniPlayerProvider, ({Duration pos, Duration dur})>(
          selector: (_, p) => (pos: p.position, dur: p.duration),
          builder: (context, timing, _) {
            final totalMs = timing.dur.inMilliseconds > 0
                ? timing.dur.inMilliseconds.toDouble()
                : ((song.durationSeconds ?? 180) * 1000).toDouble();
            final currentMs = (_draggingValueMs ??
                    timing.pos.inMilliseconds.toDouble())
                .clamp(0.0, totalMs);
            final progress =
                totalMs > 0 ? (currentMs / totalMs).clamp(0.0, 1.0) : 0.0;

            return Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                isCompact ? 0 : 2,
                18,
                isCompact ? 4 : 6,
              ),
              child: Row(
                children: [
                  Text(
                    _formatDuration(Duration(milliseconds: currentMs.round())),
                    style: const TextStyle(
                      color: Color(0xFF8EF1FF),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CyberWaveformScrubber(
                      progress: progress,
                      seed: song.videoId.hashCode,
                      onScrubStartOrUpdate: (ratio) {
                        setState(() {
                          _draggingValueMs = ratio * totalMs;
                        });
                      },
                      onScrubEnd: (ratio) async {
                        final targetMs = (ratio * totalMs).round();
                        await player.seekTo(Duration(milliseconds: targetMs));
                        if (mounted) {
                          setState(() => _draggingValueMs = null);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _formatDuration(Duration(milliseconds: totalMs.round())),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.62),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            );
          },
        ),

        if (isWidePanel)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: Selector<DwaniPlayerProvider, double>(
              selector: (_, p) => p.volume,
              builder: (context, volume, _) {
                return Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: const Color(0xFF0A1424).withValues(alpha: 0.78),
                    border: Border.all(
                      color: const Color(0xFF42E8FF).withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        volume <= 0.01
                            ? Icons.volume_off_rounded
                            : Icons.volume_down_rounded,
                        size: 16,
                        color: const Color(0xFF66EEFF),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.2,
                            activeTrackColor: const Color(0xFF42E8FF),
                            inactiveTrackColor:
                                Colors.white.withValues(alpha: 0.16),
                            thumbColor: const Color(0xFFFF3B9A),
                            overlayColor:
                                const Color(0xFF42E8FF).withValues(alpha: 0.18),
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 4.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 10,
                            ),
                          ),
                          child: Slider(
                            value: volume,
                            min: 0.0,
                            max: 1.0,
                            onChanged: (v) => player.setVolume(v),
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.volume_up_rounded,
                        size: 16,
                        color: Color(0xFF66EEFF),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

        // Bottom HUD Footer: LYRICS // EQUALIZER // QUEUE
        Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            0,
            18,
            isCompact ? 6 : (isWidePanel ? 4 : 12),
          ),
          child: _CyberFooterBar(
            showLyrics: _showLyrics,
            onToggleLyrics: () => setState(() {
              _showLyrics = isWidePanel ? true : !_showLyrics;
              if (_showLyrics) {
                _lastActiveLyricIdx = -1;
              }
            }),
            onOpenEqualizer: () async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              final result = await player.openSystemEqualizer();
              if (!context.mounted) return;
              if (!result.opened) {
                messenger?.showSnackBar(
                  const SnackBar(
                    content: Text('No system equalizer app found on this device.'),
                  ),
                );
              } else if (!result.isSystemEq) {
                messenger?.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Opened device Sound Settings (no dedicated EQ panel).',
                    ),
                  ),
                );
              }
            },
            onOpenQueue: isWidePanel
                ? () => setState(() => _showLyrics = false)
                : () => _showQueueSheet(context, player),
          ),
        ),
      ],
    );
  }

  Widget _buildWindowsRightSidePanel({
    required BuildContext context,
    required SongItem song,
    required DwaniPlayerProvider player,
    required int queueLength,
    required bool isCyberHud,
  }) {
    final containerDecoration = isCyberHud
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: const Color(0xFF070E1C).withValues(alpha: 0.72),
            border: Border.all(
              color: const Color(0xFF42E8FF).withValues(alpha: 0.32),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF42E8FF).withValues(alpha: 0.08),
                blurRadius: 18,
              ),
            ],
          )
        : BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: Colors.white.withValues(alpha: 0.04),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.10),
            ),
          );

    return Container(
      key: const ValueKey('windows_now_playing_right_side'),
      margin: isCyberHud
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(14, 14, 16, 14),
      decoration: containerDecoration,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(isCyberHud ? 19 : 21),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Row(
                children: [
                  _buildRightTabButton(
                    label: isCyberHud
                        ? 'UP NEXT ($queueLength)'
                        : 'Up Next ($queueLength)',
                    icon: Icons.queue_music_rounded,
                    selected: !_showLyrics,
                    isCyberHud: isCyberHud,
                    onTap: () => setState(() => _showLyrics = false),
                  ),
                  const SizedBox(width: 8),
                  _buildRightTabButton(
                    label: isCyberHud ? 'LYRICS' : 'Lyrics',
                    icon: Icons.lyrics_rounded,
                    selected: _showLyrics,
                    isCyberHud: isCyberHud,
                    onTap: () => setState(() {
                      _showLyrics = true;
                      _lastActiveLyricIdx = -1;
                    }),
                  ),
                  const Spacer(),
                  if (!_showLyrics)
                    Tooltip(
                      message: 'Start Radio',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            player.startRadio(song);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Started radio based on ${song.title}',
                                ),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: (isCyberHud
                                      ? const Color(0xFF42E8FF)
                                      : Colors.white)
                                  .withValues(alpha: 0.08),
                              border: Border.all(
                                color: (isCyberHud
                                        ? const Color(0xFF42E8FF)
                                        : Colors.white)
                                    .withValues(alpha: 0.22),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.radio_rounded,
                                  size: 15,
                                  color: isCyberHud
                                      ? const Color(0xFF66EEFF)
                                      : Colors.white.withValues(alpha: 0.88),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Radio',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: isCyberHud
                                        ? const Color(0xFFBDF7FF)
                                        : Colors.white.withValues(alpha: 0.88),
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
            Divider(
              height: 1,
              color: (isCyberHud ? const Color(0xFF42E8FF) : Colors.white)
                  .withValues(alpha: isCyberHud ? 0.22 : 0.10),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                child: _showLyrics
                    ? _buildLyricsView(player)
                    : _buildWindowsQueuePanel(
                        context: context,
                        song: song,
                        isCyberHud: isCyberHud,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightTabButton({
    required String label,
    required IconData icon,
    required bool selected,
    required bool isCyberHud,
    required VoidCallback onTap,
  }) {
    final accent = isCyberHud
        ? const Color(0xFF42E8FF)
        : const Color(0xFF66EAFF);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: selected
                ? accent.withValues(alpha: isCyberHud ? 0.18 : 0.16)
                : Colors.white.withValues(alpha: 0.04),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.72)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected
                    ? accent
                    : Colors.white.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  letterSpacing: isCyberHud ? 0.9 : 0.2,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected
                      ? (isCyberHud ? const Color(0xFFBDF7FF) : Colors.white)
                      : Colors.white.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWindowsQueuePanel({
    required BuildContext context,
    required SongItem song,
    required bool isCyberHud,
  }) {
    final accent = isCyberHud
        ? const Color(0xFF42E8FF)
        : const Color(0xFF66EAFF);

    return Consumer<DwaniPlayerProvider>(
      key: const ValueKey('windows_queue_panel'),
      builder: (context, p, _) {
        if (p.queue.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.queue_music_outlined,
                    size: 44,
                    color: Colors.white.withValues(alpha: 0.42),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Queue is empty',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => p.startRadio(song),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accent,
                      side: BorderSide(color: accent.withValues(alpha: 0.55)),
                    ),
                    icon: const Icon(Icons.radio_rounded, size: 17),
                    label: const Text('Start Radio'),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(10, 8, 10, 4),
              child: QueueAutoPlayRow(compact: true),
            ),
            Expanded(
              child: ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
          buildDefaultDragHandles: false,
          itemCount: p.queue.length,
          onReorderItem: p.reorderQueue,
          proxyDecorator: (child, index, animation) {
            return Material(
              color: Colors.transparent,
              elevation: 6,
              borderRadius: BorderRadius.circular(14),
              child: child,
            );
          },
          itemBuilder: (context, idx) {
            final s = p.queue[idx];
            final isCurr = idx == p.currentIndex;
            final durLabel = s.durationSeconds != null
                ? _formatDuration(Duration(seconds: s.durationSeconds!))
                : null;

            return Padding(
              key: ValueKey('win_queue_${s.videoId}_$idx'),
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => p.playCollection(p.queue, startIndex: idx),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: isCurr
                          ? accent.withValues(alpha: isCyberHud ? 0.16 : 0.14)
                          : Colors.white.withValues(alpha: 0.03),
                      border: Border.all(
                        color: isCurr
                            ? accent.withValues(alpha: 0.58)
                            : Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 24,
                          child: Center(
                            child: isCurr
                                ? Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 18,
                                    color: accent,
                                  )
                                : Text(
                                    '${idx + 1}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white
                                          .withValues(alpha: 0.48),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ArtworkImage(
                          url: s.thumbnailUrl,
                          size: 44,
                          borderRadius: 9,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      s.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isCurr
                                            ? accent
                                            : Colors.white
                                                .withValues(alpha: 0.94),
                                        fontSize: 13.5,
                                        fontWeight: isCurr
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (!isCurr &&
                                      p.isAutoplayQueueItem(s)) ...[
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.all_inclusive_rounded,
                                      size: 14,
                                      color:
                                          accent.withValues(alpha: 0.85),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                s.artistText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.58),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (durLabel != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            durLabel,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.52),
                              fontSize: 11.5,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                        if (!isCurr)
                          IconButton(
                            tooltip: 'Remove from queue',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.close_rounded,
                              size: 17,
                              color: Colors.white.withValues(alpha: 0.56),
                            ),
                            onPressed: () => p.removeFromQueue(idx),
                          )
                        else
                          const SizedBox(width: 8),
                        ReorderableDragStartListener(
                          index: idx,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              Icons.drag_handle_rounded,
                              size: 18,
                              color: Colors.white.withValues(alpha: 0.45),
                            ),
                          ),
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
          ],
        );
      },
    );
  }

  Widget _buildInlineLyricsStrip(SongItem song) {
    final lyrics =
        context.select<DwaniPlayerProvider, LyricsResult?>((p) => p.lyrics);
    final scriptMode = context.select<DwaniSettingsProvider, LyricsScriptMode>(
      (s) => s.lyricsScriptMode,
    );
    if (lyrics == null || !lyrics.hasSynced) {
      return const SizedBox.shrink();
    }

    return Selector<DwaniPlayerProvider, ({Duration pos, Duration dur})>(
      selector: (_, p) => (pos: p.position, dur: p.duration),
      builder: (context, timing, _) {
        final posMs = timing.pos.inMilliseconds;
        final totalMs = timing.dur.inMilliseconds > 0
            ? timing.dur.inMilliseconds
            : (song.durationSeconds ?? 180) * 1000;

        final cue = lyrics.resolveCueAt(
          posMs,
          totalMs: totalMs,
          leadMs: 180,
        );
        if (cue == null) {
          return const SizedBox.shrink();
        }

        final displayIdx = cue.displayIndex;
        final line = lyrics.syncedLines[displayIdx];
        final rawProgress = cue.progress;
        final switchKey = cue.isInstrumental
            ? ValueKey(
                'inline_lyric_${song.videoId}_${cue.isWaitingForWords ? 'wait' : 'inst'}_${cue.activeIndex}_${cue.segmentStartMs}',
              )
            : ValueKey('inline_lyric_${song.videoId}_$displayIdx');

        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 20, 0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              _showLyrics = true;
              _lastActiveLyricIdx = -1;
            }),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 0.7,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        layoutBuilder: (currentChild, previousChildren) {
                          return Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              ...previousChildren,
                              ?currentChild,
                            ],
                          );
                        },
                        transitionBuilder: (child, anim) {
                          final slide = Tween<Offset>(
                            begin: const Offset(0, 0.35),
                            end: Offset.zero,
                          ).animate(anim);
                          return FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: slide,
                              child: child,
                            ),
                          );
                        },
                        child: TweenAnimationBuilder<double>(
                          key: switchKey,
                          tween: Tween<double>(end: rawProgress),
                          duration: const Duration(milliseconds: 200),
                          builder: (context, progress, _) {
                            final stopA = (progress - 0.06).clamp(0.0, 1.0);
                            final stopB = (progress + 0.06).clamp(0.0, 1.0);
                            return ShaderMask(
                              blendMode: BlendMode.srcIn,
                              shaderCallback: (bounds) => LinearGradient(
                                stops: [stopA, stopB],
                                colors: [
                                  Colors.white,
                                  Colors.white.withValues(alpha: 0.45),
                                ],
                              ).createShader(bounds),
                              child: cue.isInstrumental
                                  ? Row(
                                      key: ValueKey(
                                        cue.isWaitingForWords
                                            ? 'inline_lyric_waiting_for_words'
                                            : 'inline_lyric_instrumental',
                                      ),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.music_note_rounded,
                                          color: Colors.white,
                                          size: 17,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            cue.isWaitingForWords
                                                ? 'Waiting for words'
                                                : 'Instrumental',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w700,
                                              fontStyle: FontStyle.italic,
                                              letterSpacing: 0.3,
                                              height: 1.3,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        _InstrumentalDots(
                                          posMs: posMs,
                                        ),
                                      ],
                                    )
                                  : Text(
                                      scriptMode == LyricsScriptMode.original
                                          ? line.text
                                          : LyricsRomanizer.romanize(line.text),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        height: 1.3,
                                      ),
                                    ),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white.withValues(alpha: 0.55),
                      size: 20,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCyberArtworkView({
    required SongItem song,
    required bool isPlaying,
    required Color dominantColor,
    required DwaniPlayerProvider player,
    required DwaniLibraryProvider library,
    required bool isLiked,
  }) {
    return LayoutBuilder(
      key: const ValueKey('cyber_artwork'),
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth - 20
            : MediaQuery.of(context).size.width - 24;
        final maxH = constraints.maxHeight.isFinite
            ? constraints.maxHeight - 4
            : maxW;
        final ringSize = math.min(maxW, maxH).clamp(150.0, 304.0);
        final artSize = (ringSize * 0.64).clamp(96.0, 198.0);
        final showTelemetry = ringSize >= 210;
        final boxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : ringSize;

        return _wrapArtworkGestures(
          song: song,
          player: player,
          library: library,
          isLiked: isLiked,
          boxW: boxW,
          constraints: constraints,
          child: SizedBox(
            width: ringSize + (showTelemetry ? 36 : 12),
            height: ringSize,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Concentric Cyan/Pink Orbital HUD + Tick Ring + Micro Readouts
                Positioned.fill(
                  child: ValueListenableBuilder<VisualizerFrame>(
                    valueListenable: AudioVisualizerService.instance.frame,
                    builder: (context, frame, _) {
                      final visualizerOn = context
                          .select<DwaniSettingsProvider, bool>(
                            (s) => s.visualizerEnabled,
                          );
                      return CustomPaint(
                        painter: _CyberOrbitalHudPainter(
                          beat: isPlaying && visualizerOn ? frame.beat : 0.0,
                          isPlaying: isPlaying,
                          showTelemetry: showTelemetry,
                          specLabel: 'AUDIO_FREQ // 44.1 kHz // HI-RES',
                        ),
                      );
                    },
                  ),
                ),
                // Circular Artwork centered inside the orbital ring
                AnimatedScale(
                  scale: isPlaying ? 1.0 : 0.96,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 360),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) {
                      return FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.94, end: 1.0)
                              .animate(anim),
                          child: child,
                        ),
                      );
                    },
                    child: Container(
                      key: ValueKey('cyber_art_${song.videoId}'),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF4CE8FF)
                              .withValues(alpha: 0.65),
                          width: 1.3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF42E8FF)
                                .withValues(alpha: isPlaying ? 0.25 : 0.12),
                            blurRadius: 22,
                          ),
                          BoxShadow(
                            color: const Color(0xFFFF3B9A)
                                .withValues(alpha: isPlaying ? 0.20 : 0.10),
                            blurRadius: 22,
                          ),
                        ],
                      ),
                      child: ArtworkImage(
                        url: song.highResThumbnail,
                        previewUrl: song.thumbnailUrl,
                        fallbackUrls: song.thumbnailFallbacks,
                        size: artSize,
                        circular: true,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ),
                ),
                // Bottom-center overlapping elapsed/total time capsule
                Positioned(
                  bottom: (ringSize - artSize) * 0.20,
                  child: Selector<DwaniPlayerProvider,
                      ({Duration pos, Duration dur})>(
                    selector: (_, p) => (pos: p.position, dur: p.duration),
                    builder: (context, timing, _) {
                      final totalDur = timing.dur > Duration.zero
                          ? timing.dur
                          : Duration(seconds: song.durationSeconds ?? 180);
                      final elapsed =
                          _draggingValueMs != null
                              ? Duration(
                                  milliseconds: _draggingValueMs!.round(),
                                )
                              : timing.pos;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: const Color(0xFF071322)
                              .withValues(alpha: 0.92),
                          border: Border.all(
                            color: const Color(0xFF4EE8FF)
                                .withValues(alpha: 0.65),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF42E8FF)
                                  .withValues(alpha: 0.25),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: Text(
                          '${_formatDuration(elapsed)} / ${_formatDuration(totalDur)}',
                          style: const TextStyle(
                            color: Color(0xFFA8F6FF),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            fontFeatures: [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _wrapArtworkGestures({
    required Widget child,
    required SongItem song,
    required DwaniPlayerProvider player,
    required DwaniLibraryProvider library,
    required bool isLiked,
    required double boxW,
    required BoxConstraints constraints,
  }) {
    final hasFiniteW = constraints.maxWidth.isFinite;
    final hasFiniteH = constraints.maxHeight.isFinite;
    final dragOpacity = (1.0 - (_artDragDx.abs() / 300.0)).clamp(0.55, 1.0);
    final dragAngle = (_artDragDx / 1100.0).clamp(-0.08, 0.08);
    final showSwipeHint = _artDragDx.abs() > 22;

    return GestureDetector(
      key: const ValueKey('artwork_gesture_area'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        player.togglePlayPause();
      },
      onDoubleTapDown: (details) =>
          _lastDoubleTapLocal = details.localPosition,
      onDoubleTap: () {
        // Live radio: no seek/like gestures on the artwork.
        if (player.isLiveRadio) return;
        final tapX = _lastDoubleTapLocal?.dx ?? (boxW / 2);
        final ratio = (tapX / boxW).clamp(0.0, 1.0);

        if (ratio < 0.33) {
          final nextPos = player.position - const Duration(seconds: 10);
          final target = nextPos < Duration.zero ? Duration.zero : nextPos;
          player.seekTo(target);
          HapticFeedback.selectionClick();
          _showGestureFeedback(
            icon: Icons.replay_10_rounded,
            label: '-10s',
          );
        } else if (ratio > 0.67) {
          final maxDur = player.duration > Duration.zero
              ? player.duration
              : Duration(seconds: song.durationSeconds ?? 180);
          final nextPos = player.position + const Duration(seconds: 10);
          final target = nextPos > maxDur ? maxDur : nextPos;
          player.seekTo(target);
          HapticFeedback.selectionClick();
          _showGestureFeedback(
            icon: Icons.forward_10_rounded,
            label: '+10s',
          );
        } else {
          library.toggleLike(song);
          final nowLiked = !isLiked;
          HapticFeedback.mediumImpact();
          _showGestureFeedback(
            icon: nowLiked
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            label: nowLiked ? 'Liked' : 'Removed',
            color: nowLiked ? DwaniColors.favorite : Colors.white,
          );
        }
      },
      onHorizontalDragStart: (_) {
        setState(() => _isDraggingArt = true);
      },
      onHorizontalDragUpdate: (details) {
        setState(() {
          _artDragDx = (_artDragDx + details.delta.dx).clamp(-180.0, 180.0);
        });
      },
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        final dx = _artDragDx;
        setState(() {
          _isDraggingArt = false;
          _artDragDx = 0;
        });
        if ((dx < -72 || vx < -420) && player.hasNext) {
          HapticFeedback.mediumImpact();
          player.skipNext();
        } else if (dx > 72 || vx > 420) {
          HapticFeedback.mediumImpact();
          player.skipPrevious();
        }
      },
      onHorizontalDragCancel: () {
        setState(() {
          _isDraggingArt = false;
          _artDragDx = 0;
        });
      },
      onVerticalDragUpdate: (details) {
        if (details.delta.dy > 0 || _dismissDragY > 0) {
          _artVerticalDragDy = 0;
          _handleDismissDragUpdate(details.delta.dy);
        } else {
          _artVerticalDragDy += details.delta.dy;
        }
      },
      onVerticalDragEnd: (details) {
        final vy = details.primaryVelocity ?? 0;
        final upDy = _artVerticalDragDy;
        _artVerticalDragDy = 0;
        if (_dismissDragY > 0 || vy > 520) {
          _handleDismissDragEnd(vy);
          return;
        }
        if (upDy < -65 || vy < -450) {
          HapticFeedback.selectionClick();
          setState(() {
            _showLyrics = true;
            _lastActiveLyricIdx = -1;
          });
        }
      },
      onVerticalDragCancel: () {
        _artVerticalDragDy = 0;
        if (_dismissDragY > 0) {
          _handleDismissDragEnd(0);
        }
      },
      child: SizedBox(
        width: hasFiniteW ? constraints.maxWidth : null,
        height: hasFiniteH ? constraints.maxHeight : null,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (showSwipeHint)
              Positioned(
                left: _artDragDx > 0 ? 18 : null,
                right: _artDragDx < 0 ? 18 : null,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _artDragDx < 0
                        ? Icons.skip_next_rounded
                        : Icons.skip_previous_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
            AnimatedContainer(
              duration: _isDraggingArt
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(_artDragDx, 0, 0)
                ..rotateZ(dragAngle),
              transformAlignment: Alignment.center,
              child: AnimatedOpacity(
                duration: _isDraggingArt
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                opacity: dragOpacity,
                child: child,
              ),
            ),
            if (_gestureFeedbackIcon != null && _gestureFeedbackLabel != null)
              IgnorePointer(
                child: Container(
                  key: const ValueKey('gesture_feedback_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _gestureFeedbackIcon,
                        color: _gestureFeedbackColor ?? Colors.white,
                        size: 26,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _gestureFeedbackLabel!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFullCoverBackdrop({
    required SongItem song,
    required bool isPlaying,
    required bool isCyberHud,
    required bool dimmedForLyrics,
  }) {
    final baseColor =
        isCyberHud ? const Color(0xFF04070E) : const Color(0xFF060710);
    return LayoutBuilder(
      key: ValueKey('full_cover_backdrop_${song.videoId}'),
      builder: (context, constraints) {
        final screenSize = MediaQuery.sizeOf(context);
        final w = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : screenSize.width;
        final h = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : screenSize.height;
        final animatedCover = context
            .select<DwaniPlayerProvider, AnimatedCoverArt?>(
          (p) => p.animatedCoverArt,
        );
        final animatedEnabled = context.select<DwaniSettingsProvider, bool>(
          (s) => s.animatedCoverArtEnabled,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedCoverArtwork(
              song: song,
              animatedCover: animatedCover,
              enabled: animatedEnabled,
              isPlaying: isPlaying,
              size: math.max(w, h),
              width: w,
              height: h,
              borderRadius: 0,
              showMotionBadge: false,
              filterQuality: FilterQuality.high,
            ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.18, 0.48, 0.72, 1.0],
                    colors: [
                      baseColor.withValues(alpha: dimmedForLyrics ? 0.76 : 0.46),
                      baseColor.withValues(alpha: dimmedForLyrics ? 0.68 : 0.08),
                      baseColor.withValues(alpha: dimmedForLyrics ? 0.68 : 0.14),
                      baseColor.withValues(alpha: dimmedForLyrics ? 0.84 : 0.72),
                      baseColor.withValues(alpha: 0.94),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFullCoverShowcase({
    required SongItem song,
    required DwaniPlayerProvider player,
    required DwaniLibraryProvider library,
    required bool isLiked,
    required bool isCyberHud,
  }) {
    return LayoutBuilder(
      key: ValueKey(isCyberHud ? 'cyber_full_artwork' : 'full_artwork'),
      builder: (context, constraints) {
        final boxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        return _wrapArtworkGestures(
          song: song,
          player: player,
          library: library,
          isLiked: isLiked,
          boxW: boxW,
          constraints: constraints,
          child: const SizedBox.shrink(),
        );
      },
    );
  }

  Widget _buildArtworkView(
    SongItem song,
    bool isPlaying,
    Color dominantColor,
    DwaniPlayerProvider player,
    DwaniLibraryProvider library,
    bool isLiked,
  ) {
    return LayoutBuilder(
      key: const ValueKey('artwork'),
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth - 44
            : MediaQuery.of(context).size.width - 68;
        final maxH = constraints.maxHeight.isFinite
            ? constraints.maxHeight - 8
            : maxW;
        final artSize = (math.min(maxW, maxH) - 24).clamp(96.0, 290.0);
        final hasFiniteW = constraints.maxWidth.isFinite;
        final boxW = hasFiniteW ? constraints.maxWidth : artSize;

        return _wrapArtworkGestures(
          song: song,
          player: player,
          library: library,
          isLiked: isLiked,
          boxW: boxW,
          constraints: constraints,
          child: AnimatedScale(
            scale: isPlaying ? 1.0 : 0.95,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 360),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) {
                return FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
                    child: child,
                  ),
                );
              },
              child: Container(
                key: ValueKey('art_${song.videoId}'),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: 0.16),
                      Colors.white.withValues(alpha: 0.06),
                    ],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.24),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF4EE8FF)
                          .withValues(alpha: isPlaying ? 0.28 : 0.14),
                      blurRadius: isPlaying ? 34 : 20,
                      offset: const Offset(-6, -4),
                    ),
                    BoxShadow(
                      color: const Color(0xFFB550FF)
                          .withValues(alpha: isPlaying ? 0.26 : 0.14),
                      blurRadius: isPlaying ? 34 : 20,
                      offset: const Offset(6, 10),
                    ),
                    BoxShadow(
                      color: dominantColor
                          .withValues(alpha: isPlaying ? 0.30 : 0.16),
                      blurRadius: 28,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: ArtworkImage(
                  url: song.highResThumbnail,
                  previewUrl: song.thumbnailUrl,
                  fallbackUrls: song.thumbnailFallbacks,
                  size: artSize,
                  borderRadius: 20,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLyricsView(DwaniPlayerProvider player) {
    final isLoadingLyrics =
        context.select<DwaniPlayerProvider, bool>((p) => p.isLoadingLyrics);
    final lyrics =
        context.select<DwaniPlayerProvider, LyricsResult?>((p) => p.lyrics);
    final currentId =
        context.select<DwaniPlayerProvider, String?>((p) => p.currentSong?.videoId);
    final activeProvider = context.select<DwaniPlayerProvider, LyricsProviderType>(
      (p) => p.activeLyricsProvider,
    );
    final effectiveProvider = activeProvider.supportsSynced
        ? activeProvider
        : LyricsProviderType.auto;
    final scriptMode = context.select<DwaniSettingsProvider, LyricsScriptMode>(
      (s) => s.lyricsScriptMode,
    );
    final hasMalayalam = lyrics != null &&
        (lyrics.syncedLines.any(
              (l) => LyricsRomanizer.containsMalayalam(l.text),
            ) ||
            LyricsRomanizer.containsMalayalam(lyrics.plainLyrics ?? ''));

    Widget body;
    if (isLoadingLyrics) {
      body = const Center(
        key: ValueKey('lyrics_loading'),
        child: CircularProgressIndicator(color: DwaniColors.seed),
      );
    } else if (lyrics == null || !lyrics.hasAny) {
      body = Center(
        key: const ValueKey('lyrics_empty'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lyrics_outlined,
                  size: 48, color: Colors.white.withValues(alpha: 0.4)),
              const SizedBox(height: 12),
              Text(
                'Lyrics not available for this track',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _showLyricsProviderSheet(context, player),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                ),
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('Try Another Provider'),
              ),
            ],
          ),
        ),
      );
    } else if (!lyrics.hasSynced) {
      // Plain (unsynced) lyrics fallback.
      final plainLines = (lyrics.plainLyrics ?? '').split('\n');
      body = ListView.builder(
        key: const ValueKey('lyrics_plain'),
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18),
        itemCount: plainLines.length + 1,
        itemBuilder: (context, idx) {
          if (idx == plainLines.length) {
            final credit = (lyrics.attribution?.isNotEmpty == true)
                ? lyrics.attribution!
                : 'Credit: ${lyrics.source}';
            return Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 10),
              child: Text(
                credit,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.42),
                ),
              ),
            );
          }
          final line = plainLines[idx];
          if (line.trim().isEmpty) return const SizedBox(height: 14);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: _lyricTextColumn(
              line,
              scriptMode,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Colors.white.withValues(alpha: 0.88),
            ),
          );
        },
      );
    } else {
      if (_lastLyricsVideoId != currentId) {
        _lastLyricsVideoId = currentId;
        _lastActiveLyricIdx = -1;
      }

      body = Selector<DwaniPlayerProvider, ({Duration pos, Duration dur})>(
        selector: (_, p) => (pos: p.position, dur: p.duration),
        builder: (context, timing, _) {
          final posMs = timing.pos.inMilliseconds;
          final totalMs = timing.dur.inMilliseconds;
          final cue = lyrics.resolveCueAt(
            posMs,
            totalMs: totalMs,
            leadMs: 250,
          );
          final activeIdx = cue?.activeIndex ?? -1;
          final isInstrumentalNow = cue?.isInstrumental ?? false;

          if (activeIdx != _lastActiveLyricIdx && activeIdx >= 0) {
            _lastActiveLyricIdx = activeIdx;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (_lyricsScrollController.hasClients) {
                final target = (activeIdx * (scriptMode == LyricsScriptMode.both ? 88.0 : 56.0) - 110.0).clamp(
                  0.0,
                  _lyricsScrollController.position.maxScrollExtent,
                );
                _lyricsScrollController.animateTo(
                  target,
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOut,
                );
              }
            });
          }

          return ListView.builder(
            key: const ValueKey('lyrics_synced'),
            controller: _lyricsScrollController,
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18),
            itemCount: lyrics.syncedLines.length + 1,
            itemBuilder: (context, idx) {
              if (idx == lyrics.syncedLines.length) {
                final credit = (lyrics.attribution?.isNotEmpty == true)
                    ? lyrics.attribution!
                    : 'Credit: ${lyrics.source}';
                return Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 10),
                  child: Text(
                    credit,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.42),
                    ),
                  ),
                );
              }
              final line = lyrics.syncedLines[idx];
              final isActive = idx == activeIdx &&
                  (!isInstrumentalNow || line.isInstrumental);
              final isIntroMarker = line.isInstrumental &&
                  !lyrics.syncedLines.take(idx).any((l) => !l.isInstrumental);
              final displayText = line.isInstrumental
                  ? (isIntroMarker ? '♪ Waiting for words' : '♪ Instrumental')
                  : line.text;
              if (!isActive) {
                return GestureDetector(
                  onTap: () => player.seekTo(Duration(milliseconds: line.timeMs)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: line.isInstrumental
                        ? Text(
                            displayText,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              fontStyle: FontStyle.italic,
                              color: Colors.white.withValues(alpha: 0.36),
                              height: 1.35,
                            ),
                          )
                        : _lyricTextColumn(
                            displayText,
                            scriptMode,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: Colors.white.withValues(alpha: 0.36),
                          ),
                  ),
                );
              }

              final startMs = line.timeMs;
              final endMs = line.endTimeMs ??
                  ((idx + 1 < lyrics.syncedLines.length)
                      ? lyrics.syncedLines[idx + 1].timeMs
                      : (totalMs > startMs ? totalMs : startMs + 4000));
              final lineDur = (endMs - startMs).clamp(600, 9000);
              final rawProgress =
                  ((posMs - startMs) / lineDur).clamp(0.0, 1.0);

              return GestureDetector(
                onTap: () => player.seekTo(Duration(milliseconds: line.timeMs)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: rawProgress),
                    duration: const Duration(milliseconds: 200),
                    builder: (context, progress, _) {
                      final stopA = (progress - 0.08).clamp(0.0, 1.0);
                      final stopB = (progress + 0.08).clamp(0.0, 1.0);
                      return ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (bounds) => LinearGradient(
                          stops: [stopA, stopB],
                          colors: [
                            Colors.white,
                            Colors.white.withValues(alpha: 0.52),
                          ],
                        ).createShader(bounds),
                        child: line.isInstrumental
                            ? Text(
                                displayText,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  fontStyle: FontStyle.italic,
                                  color: Colors.white,
                                  height: 1.35,
                                ),
                              )
                            : _lyricTextColumn(
                                displayText,
                                scriptMode,
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                      );
                    },
                  ),
                ),
              );
            },
          );
        },
      );
    }

    final statusLabel = isLoadingLyrics
        ? 'Searching ${effectiveProvider.label}...'
        : lyrics != null && lyrics.hasSynced
            ? '${lyrics.source} • Synced'
            : lyrics != null && lyrics.hasAny
                ? '${lyrics.source} • Plain'
                : effectiveProvider.label;

    return Column(
      key: const ValueKey('lyrics_container'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 6, 20, 4),
          child: Row(
            children: [
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    statusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (!isLoadingLyrics && lyrics != null && lyrics.hasSynced)
                Selector<DwaniPlayerProvider, ({Duration pos, Duration dur})>(
                  selector: (_, p) => (pos: p.position, dur: p.duration),
                  builder: (context, timing, _) {
                    final cue = lyrics.resolveCueAt(
                      timing.pos.inMilliseconds,
                      totalMs: timing.dur.inMilliseconds,
                      leadMs: 250,
                    );
                    if (cue == null || !cue.isInstrumental) {
                      return const SizedBox.shrink();
                    }
                    return Container(
                      margin: const EdgeInsets.only(left: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4EE8FF).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF66EAFF).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.music_note_rounded,
                            size: 12,
                            color: Color(0xFF8EF1FF),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            cue.isWaitingForWords
                                ? 'Waiting for words'
                                : 'Instrumental',
                            style: const TextStyle(
                              color: Color(0xFF8EF1FF),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              const Spacer(),
              TextButton.icon(
                key: const ValueKey('open_karaoke'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const KaraokeScreen(),
                  ),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: DwaniColors.seed,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.mic_rounded, size: 17),
                label: const Text(
                  'Karaoke',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton.icon(
                onPressed: () => _showLyricsProviderSheet(context, player),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white.withValues(alpha: 0.9),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                label: const Text(
                  'Provider',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        if (hasMalayalam && !isLoadingLyrics)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 2, 20, 6),
            child: Row(
              children: [
                for (final mode in LyricsScriptMode.values) ...[
                  _LyricsScriptChip(
                    key: ValueKey('lyrics_script_${mode.name}'),
                    label: mode.label,
                    selected: scriptMode == mode,
                    onTap: () => context
                        .read<DwaniSettingsProvider>()
                        .setLyricsScriptMode(mode),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        Expanded(child: body),
      ],
    );
  }

  /// One lyric line rendered per [LyricsScriptMode]: original,
  /// romanized (Manglish), or original with Manglish underneath.
  Widget _lyricTextColumn(
    String text,
    LyricsScriptMode mode, {
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
  }) {
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: 1.35,
    );
    if (mode == LyricsScriptMode.original ||
        !LyricsRomanizer.containsMalayalam(text)) {
      return Text(text, style: style);
    }
    final romanized = LyricsRomanizer.romanize(text);
    if (mode == LyricsScriptMode.romanized) {
      return Text(romanized, style: style);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: style),
        Text(
          romanized,
          style: style.copyWith(
            fontSize: fontSize * 0.72,
            fontWeight: FontWeight.w600,
            color: color.withValues(alpha: color.a * 0.75),
          ),
        ),
      ],
    );
  }

  void _showLyricsProviderSheet(
    BuildContext context,
    DwaniPlayerProvider player,
  ) {
    final current = player.activeLyricsProvider.supportsSynced
        ? player.activeLyricsProvider
        : LyricsProviderType.auto;
    final syncedProviders =
        LyricsProviderType.values.where((p) => p.supportsSynced).toList();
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
                  'Synced Lyrics Provider',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  'Switch synced lyrics source for this track\nCredit: lrc.red, BiniLyrics, BetterLyrics, LyricsPlus, SimpMusic, Unison, Megalobiz, KuGou & LRCLIB',
                ),
              ),
              ...syncedProviders.map((p) {
                final selected = p == current;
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
                  onTap: () {
                    Navigator.pop(ctx);
                    _lastActiveLyricIdx = -1;
                    player.reloadLyrics(provider: p);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _showQueueSheet(BuildContext context, DwaniPlayerProvider player) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollController) =>
              QueueSheetContent(scrollController: scrollController),
        );
      },
    );
  }

  void _showSleepTimerSheet(BuildContext context, DwaniPlayerProvider player) {
    final options = [
      const Duration(minutes: 10),
      const Duration(minutes: 20),
      const Duration(minutes: 30),
      const Duration(minutes: 45),
      const Duration(minutes: 60),
    ];
    final settings = context.read<DwaniSettingsProvider>();

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ListTile(
                  title: Text('Sleep Timer',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                ...options.map(
                  (dur) => ListTile(
                    leading: const Icon(Icons.timer_outlined),
                    title: Text('${dur.inMinutes} minutes'),
                    trailing:
                        player.sleepTimerMode == SleepTimerMode.duration &&
                                player.sleepTimerDuration == dur
                            ? const Icon(Icons.check_rounded)
                            : null,
                    onTap: () {
                      player.setSleepTimer(dur);
                      Navigator.pop(ctx);
                    },
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.bedtime_outlined),
                  title: const Text('End of song'),
                  subtitle: const Text(
                    'Stops when this song finishes. Skipping cancels it.',
                  ),
                  trailing: player.stopAfterCurrentSong
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () {
                    player.setSleepTimerEndOfTrack();
                    Navigator.pop(ctx);
                  },
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'Fade out',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final seconds
                          in SleepTimerLogic.fadeChoiceSeconds)
                        ChoiceChip(
                          label: Text(seconds == 0 ? 'Off' : '${seconds}s'),
                          selected: settings.sleepFadeSeconds == seconds,
                          onSelected: (_) async {
                            await settings.setSleepFadeSeconds(seconds);
                            setSheetState(() {});
                          },
                        ),
                    ],
                  ),
                ),
                if (player.sleepTimerMode != SleepTimerMode.off)
                  ListTile(
                    leading: const Icon(Icons.cancel_outlined,
                        color: Colors.redAccent),
                    title: const Text('Turn off timer',
                        style: TextStyle(color: Colors.redAccent)),
                    onTap: () {
                      player.setSleepTimer(null);
                      Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showNowPlayingMenu(
    BuildContext context,
    SongItem song,
    DwaniPlayerProvider player,
    int queueLength,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.radio_rounded),
                title: const Text('Start Radio'),
                onTap: () {
                  Navigator.pop(ctx);
                  player.startRadio(song);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Started radio based on ${song.title}'),
                    ),
                  );
                },
              ),
              if (player.isDjActive) ...[
                ListTile(
                  leading: const Icon(Icons.thumb_up_alt_outlined),
                  title: const Text('AI DJ: More like this'),
                  subtitle: Text('More ${song.artistText} in this session'),
                  onTap: () {
                    Navigator.pop(ctx);
                    player.djMoreLikeThis();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('DJ will play more like this'),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.thumb_down_alt_outlined),
                  title: const Text('AI DJ: Less like this'),
                  subtitle: Text('Less ${song.artistText} in this session'),
                  onTap: () {
                    Navigator.pop(ctx);
                    player.djLessLikeThis();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('DJ will play less like this'),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.stop_circle_outlined),
                  title: const Text('End AI DJ session'),
                  onTap: () {
                    Navigator.pop(ctx);
                    player.endAiDj();
                  },
                ),
              ],
              if (!player.isLiveRadio)
                ListTile(
                  leading: const Icon(Icons.group_rounded),
                  title: const Text('Listen Together'),
                  subtitle: const Text(
                    'Share this queue with a code or QR',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ListenTogetherScreen(),
                      ),
                    );
                  },
                ),
              ListTile(
                leading: const Icon(Icons.queue_music_rounded),
                title: Text('Queue ($queueLength)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showQueueSheet(context, player);
                },
              ),
              ListTile(
                leading: const Icon(Icons.bedtime_outlined),
                title: const Text('Sleep Timer'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showSleepTimerSheet(context, player);
                },
              ),
              Consumer<DwaniSettingsProvider>(
                builder: (ctx, settings, _) => SwitchListTile(
                  secondary: const Icon(Icons.graphic_eq_rounded),
                  title: const Text('Visualizer'),
                  subtitle: const Text(
                    'Beat-synced waveform in Now Playing',
                  ),
                  value: settings.visualizerEnabled,
                  onChanged: (val) => settings.setVisualizerEnabled(val),
                ),
              ),
              if (player.settings.normalizeVolumeEnabled &&
                  player.currentLoudnessDb != null)
                ListTile(
                  leading: const Icon(Icons.graphic_eq_rounded),
                  title: const Text('Normalize Volume'),
                  subtitle: Text(
                    player.normalizationGainDb.abs() < 0.05
                        ? 'This song is already at the target level'
                        : 'Adjusted ${player.normalizationGainDb > 0 ? '+' : ''}'
                            '${player.normalizationGainDb.toStringAsFixed(1)} dB '
                            'to match other songs',
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.more_horiz_rounded),
                title: const Text('Song Options'),
                onTap: () {
                  Navigator.pop(ctx);
                  showSongActionsSheet(context, song);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassSquareButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isActive;

  const _GlassSquareButton({
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onPressed,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: isActive
                  ? const Color(0xFF4EE8FF).withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.07),
              border: Border.all(
                color: isActive
                    ? const Color(0xFF66EAFF).withValues(alpha: 0.65)
                    : Colors.white.withValues(alpha: 0.14),
              ),
            ),
            child: Icon(
              icon,
              size: iconSize,
              color: isActive
                  ? const Color(0xFF66EAFF)
                  : Colors.white.withValues(alpha: 0.88),
            ),
          ),
        ),
      ),
    );
  }
}

class _NeonPulseWaveform extends StatefulWidget {
  final bool isPlaying;
  final String trackId;
  final int? audioSessionId;

  const _NeonPulseWaveform({
    required this.isPlaying,
    required this.trackId,
    required this.audioSessionId,
  });

  @override
  State<_NeonPulseWaveform> createState() => _NeonPulseWaveformState();
}

class _NeonPulseWaveformState extends State<_NeonPulseWaveform>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final AudioVisualizerService _visualizer = AudioVisualizerService.instance;

  late List<double> _displayBands;
  double _displayBeat = 0.0;

  @override
  void initState() {
    super.initState();
    _displayBands = List<double>.filled(VisualizerFrame.bandCount, 0.08);
    _ticker = createTicker(_onTick);
    _visualizer.frame.addListener(_onFrameUpdated);
    if (widget.isPlaying) {
      unawaited(
        _visualizer.start(
          audioSessionId: widget.audioSessionId,
          requestPermissionIfNeeded: true,
        ),
      );
      _ticker.start();
    }
  }

  void _onFrameUpdated() {
    if (!mounted) return;
    if (!_ticker.isActive) {
      final f = _visualizer.frame.value;
      if (f.level > 0.01 || f.beat > 0.01) {
        _ticker.start();
      }
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final player = context.read<DwaniPlayerProvider>();
    _visualizer.updateFallbackIfNeeded(
      isPlaying: widget.isPlaying,
      position: player.position,
      trackId: widget.trackId,
    );

    final target = widget.isPlaying
        ? _visualizer.frame.value
        : VisualizerFrame.idle;

    var maxDelta = 0.0;
    for (int i = 0; i < VisualizerFrame.bandCount; i++) {
      final t = i < target.bands.length ? target.bands[i] : 0.08;
      final curr = _displayBands[i];
      final rate = t > curr ? 0.48 : 0.22;
      final next = curr + (t - curr) * rate;
      final delta = (next - t).abs();
      if (delta > maxDelta) maxDelta = delta;
      _displayBands[i] = next;
    }

    final beatRate = target.beat > _displayBeat ? 0.55 : 0.24;
    _displayBeat = _displayBeat + (target.beat - _displayBeat) * beatRate;

    if (!widget.isPlaying && maxDelta < 0.004 && _displayBeat < 0.005) {
      for (int i = 0; i < _displayBands.length; i++) {
        _displayBands[i] = 0.08;
      }
      _displayBeat = 0.0;
      _ticker.stop();
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant _NeonPulseWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.audioSessionId != oldWidget.audioSessionId &&
        widget.isPlaying) {
      unawaited(_visualizer.updateSessionId(widget.audioSessionId));
    }
    if (widget.isPlaying && !oldWidget.isPlaying) {
      unawaited(
        _visualizer.start(
          audioSessionId: widget.audioSessionId,
          requestPermissionIfNeeded: true,
        ),
      );
      if (!_ticker.isActive) _ticker.start();
    } else if (!widget.isPlaying && oldWidget.isPlaying) {
      unawaited(_visualizer.stop());
      if (!_ticker.isActive) _ticker.start();
    }
  }

  @override
  void dispose() {
    _visualizer.frame.removeListener(_onFrameUpdated);
    _ticker.dispose();
    unawaited(_visualizer.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _visualizer.needsPermission,
      builder: (context, needsPerm, _) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (needsPerm) {
              unawaited(
                _visualizer.requestPermissionAndStart(
                  audioSessionId: widget.audioSessionId,
                ),
              );
            }
          },
          child: SizedBox(
            key: const ValueKey('neon_pulse_waveform'),
            height: 50,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _NeonWaveformPainter(
                      bands: List<double>.of(_displayBands, growable: false),
                      beat: _displayBeat,
                      isPlaying: widget.isPlaying,
                    ),
                  ),
                ),
                if (needsPerm)
                  const Text(
                    'Tap to allow visualizer permission',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NeonWaveformPainter extends CustomPainter {
  final List<double> bands;
  final double beat;
  final bool isPlaying;

  const _NeonWaveformPainter({
    required this.bands,
    required this.beat,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final count = bands.length;
    if (count == 0 || size.width <= 0 || size.height <= 0) return;

    final spacing = size.width / count;
    final barWidth = (spacing * 0.44).clamp(2.4, 4.2);
    final midY = size.height / 2;
    final maxHalfH = size.height * 0.46;

    final glowPaint = Paint()
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        4.5 + beat * 5.0,
      );
    final barPaint = Paint();
    final center = (count - 1) / 2.0;

    for (int i = 0; i < count; i++) {
      // Map bass-heavy FFT bins to the center so kicks punch in the middle,
      // while mids and highs radiate symmetrically to the outer bars.
      final distFromCenter = (i - center).abs();
      final bandIdx = ((distFromCenter * 2.0) + (i < center ? 0 : 1))
          .round()
          .clamp(0, count - 1);
      final energy = bands[bandIdx];

      final centerBias = 1.0 - (distFromCenter / (count / 2)) * 0.36;
      final beatPunch =
          beat * (1.0 - (distFromCenter / (count / 2)) * 0.65) * 0.32;
      final amp = (energy * 0.85 + beatPunch).clamp(0.08, 1.0);
      final h = (amp * centerBias * maxHalfH).clamp(2.4, maxHalfH);

      final cx = (i + 0.5) * spacing;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, midY),
          width: barWidth,
          height: h * 2,
        ),
        Radius.circular(barWidth / 2),
      );

      final alpha = (0.55 + energy * 0.45) * (0.72 + centerBias * 0.28);
      final clampedAlpha = alpha.clamp(0.28, 1.0);

      final shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF4BEBFF).withValues(alpha: clampedAlpha),
          const Color(0xFF936BFF).withValues(alpha: clampedAlpha),
          const Color(0xFFEC4DFF).withValues(alpha: clampedAlpha),
        ],
      ).createShader(rect.outerRect);

      glowPaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF4BEBFF)
              .withValues(alpha: (0.26 + beat * 0.30) * centerBias),
          const Color(0xFFEC4DFF)
              .withValues(alpha: (0.24 + beat * 0.28) * centerBias),
        ],
      ).createShader(rect.outerRect);
      barPaint.shader = shader;

      if (amp > 0.22 || beat > 0.18) {
        canvas.drawRRect(rect, glowPaint);
      }
      canvas.drawRRect(rect, barPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _NeonWaveformPainter oldDelegate) {
    if (oldDelegate.beat != beat || oldDelegate.isPlaying != isPlaying) {
      return true;
    }
    if (oldDelegate.bands.length != bands.length) return true;
    for (int i = 0; i < bands.length; i++) {
      if ((oldDelegate.bands[i] - bands[i]).abs() > 0.002) return true;
    }
    return false;
  }
}

// ==================== PLAYER THEME PICKER SHEET ====================

Future<void> showPlayerThemePickerSheet(
  BuildContext context,
  DwaniSettingsProvider settings,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final glass = DwaniGlassTheme.of(ctx);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  'Player Theme',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: Text(
                  'Choose how the full Now Playing screen looks and visualizes beats.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.65)
                        : Colors.black.withValues(alpha: 0.65),
                  ),
                ),
              ),
              ...DwaniPlayerThemeMode.values.map((mode) {
                final selected = settings.playerTheme == mode;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () {
                        settings.setPlayerTheme(mode);
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: selected
                              ? glass.accentPrimary.withValues(alpha: 0.12)
                              : (isDark
                                    ? Colors.white.withValues(alpha: 0.05)
                                    : Colors.black.withValues(alpha: 0.04)),
                          border: Border.all(
                            color: selected
                                ? glass.accentPrimary
                                : (isDark
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : Colors.black.withValues(alpha: 0.10)),
                            width: selected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            _PlayerThemeMiniPreview(mode: mode),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        mode.label,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (selected) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            color: glass.accentPrimary
                                                .withValues(alpha: 0.2),
                                          ),
                                          child: Text(
                                            'Active',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: glass.accentPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    mode.description,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? Colors.white
                                              .withValues(alpha: 0.68)
                                          : Colors.black
                                              .withValues(alpha: 0.65),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: selected
                                  ? glass.accentPrimary
                                  : (isDark
                                        ? Colors.white.withValues(alpha: 0.35)
                                        : Colors.black
                                            .withValues(alpha: 0.30)),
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
      );
    },
  );
}

class _PlayerThemeMiniPreview extends StatelessWidget {
  final DwaniPlayerThemeMode mode;

  const _PlayerThemeMiniPreview({required this.mode});

  @override
  Widget build(BuildContext context) {
    final isCyber = mode == DwaniPlayerThemeMode.cyberHud;
    return Container(
      width: 54,
      height: 76,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isCyber
              ? const [Color(0xFF060E1C), Color(0xFF04070E)]
              : const [Color(0xFF17203A), Color(0xFF0B0E1D)],
        ),
        border: Border.all(
          color: isCyber
              ? const Color(0xFF42E8FF).withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.24),
        ),
      ),
      child: isCyber
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const SweepGradient(
                      colors: [
                        Color(0xFF42E8FF),
                        Color(0xFFFF3B9A),
                        Color(0xFF42E8FF),
                      ],
                    ),
                  ),
                  padding: const EdgeInsets.all(2.2),
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF0A1426),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    6,
                    (i) => Container(
                      width: 2.5,
                      height: (i.isEven ? 9.0 : 5.0) + (i == 2 ? 4 : 0),
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(1.5),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFFFF3B9A), Color(0xFF42E8FF)],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFFF3B9A),
                      width: 1.5,
                    ),
                  ),
                ),
              ],
            )
          : Container(
              margin: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                color: Colors.white.withValues(alpha: 0.08),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.18),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF4EE8FF), Color(0xFFB550FF)],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: 28,
                    height: 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF4EE8FF), Color(0xFFE950FF)],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF5CEBFF),
                        width: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

// ==================== CYBER HUD THEME WIDGETS & PAINTERS ====================

class _CyberHudBackdropPainter extends CustomPainter {
  const _CyberHudBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final cyanPaint = Paint()
      ..color = const Color(0xFF42E8FF).withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final topY = 10.0;
    final sidePad = 14.0;
    // Top angled HUD frame brackets
    final leftBracket = Path()
      ..moveTo(sidePad, topY + 12)
      ..lineTo(sidePad, topY)
      ..lineTo(size.width * 0.28, topY)
      ..lineTo(size.width * 0.31, topY + 6);
    canvas.drawPath(leftBracket, cyanPaint);

    final rightBracket = Path()
      ..moveTo(size.width - sidePad, topY + 12)
      ..lineTo(size.width - sidePad, topY)
      ..lineTo(size.width * 0.72, topY)
      ..lineTo(size.width * 0.69, topY + 6);
    canvas.drawPath(rightBracket, cyanPaint);

    // Subtle side vertical hairline ticks
    final tickPaint = Paint()
      ..color = const Color(0xFF42E8FF).withValues(alpha: 0.14)
      ..strokeWidth = 1.0;
    for (int i = 0; i < 6; i++) {
      final y = size.height * 0.25 + i * 10.0;
      canvas.drawLine(Offset(6, y), Offset(10, y), tickPaint);
      canvas.drawLine(
        Offset(size.width - 10, y),
        Offset(size.width - 6, y),
        tickPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CyberOrbitalHudPainter extends CustomPainter {
  final double beat;
  final bool isPlaying;
  final bool showTelemetry;
  final String specLabel;

  const _CyberOrbitalHudPainter({
    required this.beat,
    required this.isPlaying,
    required this.showTelemetry,
    required this.specLabel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) / 2;
    if (maxR <= 20) return;

    final pulse = isPlaying ? beat * 2.5 : 0.0;
    final innerTickR = maxR * 0.72;
    final arcR = maxR * 0.80 + pulse * 0.35;
    final outerTickR = maxR * 0.89;
    final outerHairlineR = maxR * 0.96;

    const cyan = Color(0xFF42E8FF);
    const pink = Color(0xFFFF3B9A);

    // 1. Faint outer technical hairline ring
    canvas.drawCircle(
      center,
      outerHairlineR,
      Paint()
        ..color = cyan.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    // 2. Inner radial tick marks (cyan on left/bottom, pink on top-right)
    final innerTicks = 72;
    for (int i = 0; i < innerTicks; i++) {
      final angle = -math.pi / 2 + (i / innerTicks) * math.pi * 2;
      final isPinkZone = angle > -math.pi * 0.45 && angle < math.pi * 0.42;
      final isMajor = i % 6 == 0;
      final len = isMajor ? maxR * 0.055 : maxR * 0.032;
      final p1 = Offset(
        center.dx + math.cos(angle) * innerTickR,
        center.dy + math.sin(angle) * innerTickR,
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * (innerTickR + len),
        center.dy + math.sin(angle) * (innerTickR + len),
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = (isPinkZone ? pink : cyan)
              .withValues(alpha: isMajor ? 0.85 : 0.42)
          ..strokeWidth = isMajor ? 1.4 : 0.9,
      );
    }

    // 3. Outer subtle tick ring segment
    final outerTicks = 64;
    for (int i = 0; i < outerTicks; i++) {
      if (i % 16 == 0 || i % 16 == 1) continue;
      final angle = -math.pi / 2 + (i / outerTicks) * math.pi * 2;
      final isPinkZone = angle > -math.pi * 0.35 && angle < math.pi * 0.35;
      final p1 = Offset(
        center.dx + math.cos(angle) * outerTickR,
        center.dy + math.sin(angle) * outerTickR,
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * (outerTickR + maxR * 0.035),
        center.dy + math.sin(angle) * (outerTickR + maxR * 0.035),
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = (isPinkZone ? pink : cyan).withValues(alpha: 0.35)
          ..strokeWidth = 1.0,
      );
    }

    // 4. Dual glowing orbital arcs (Cyan left/bottom + Pink top-right)
    final arcRect = Rect.fromCircle(center: center, radius: arcR);
    final cyanStart = math.pi * 0.62;
    final cyanSweep = math.pi * 0.82;
    final pinkStart = -math.pi * 0.48;
    final pinkSweep = math.pi * 0.96;

    // Glow strokes
    canvas.drawArc(
      arcRect,
      cyanStart,
      cyanSweep,
      false,
      Paint()
        ..color = cyan.withValues(alpha: 0.45 + beat * 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawArc(
      arcRect,
      cyanStart,
      cyanSweep,
      false,
      Paint()
        ..color = cyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawArc(
      arcRect,
      pinkStart,
      pinkSweep,
      false,
      Paint()
        ..color = pink.withValues(alpha: 0.45 + beat * 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawArc(
      arcRect,
      pinkStart,
      pinkSweep,
      false,
      Paint()
        ..color = pink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    // 5. Glowing orb nodes on the cyan orbital arc ends
    for (final nodeAngle in [cyanStart, cyanStart + cyanSweep]) {
      final nodePos = Offset(
        center.dx + math.cos(nodeAngle) * arcR,
        center.dy + math.sin(nodeAngle) * arcR,
      );
      canvas.drawCircle(
        nodePos,
        6.5 + beat * 2.0,
        Paint()
          ..color = cyan.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(nodePos, 3.6, Paint()..color = const Color(0xFFB5FAFF));
    }

    // 6. Left/Right reticle pointers + perimeter telemetry readouts
    if (showTelemetry) {
      // Top-left mini kHz bar readout
      final miniLeftX = center.dx - maxR * 1.06;
      final miniTopY = center.dy - maxR * 0.82;
      for (int b = 0; b < 8; b++) {
        final bh = (4.0 + ((b * 7) % 9)).toDouble();
        canvas.drawRect(
          Rect.fromLTWH(miniLeftX + b * 3.5, miniTopY + 12 - bh, 2.0, bh),
          Paint()..color = cyan.withValues(alpha: 0.65),
        );
      }
      _drawHudText(
        canvas,
        '251 kHz',
        Offset(miniLeftX, miniTopY + 15),
        cyan.withValues(alpha: 0.72),
        8.0,
      );

      // Bottom-right angled callout + spec readout
      final callStart = Offset(
        center.dx + math.cos(math.pi * 0.24) * outerHairlineR,
        center.dy + math.sin(math.pi * 0.24) * outerHairlineR,
      );
      final callMid = Offset(callStart.dx + 14, callStart.dy + 12);
      final callEnd = Offset(callMid.dx + 22, callMid.dy);
      final callPath = Path()
        ..moveTo(callStart.dx, callStart.dy)
        ..lineTo(callMid.dx, callMid.dy)
        ..lineTo(callEnd.dx, callEnd.dy);
      canvas.drawPath(
        callPath,
        Paint()
          ..color = cyan.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9,
      );

      _drawHudText(
        canvas,
        specLabel,
        Offset(center.dx + maxR * 0.04, center.dy + maxR * 0.98),
        const Color(0xFF9AC5DC).withValues(alpha: 0.82),
        7.5,
      );
    }
  }

  void _drawHudText(
    Canvas canvas,
    String text,
    Offset offset,
    Color color,
    double fontSize,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _CyberOrbitalHudPainter oldDelegate) {
    return (oldDelegate.beat - beat).abs() > 0.015 ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.showTelemetry != showTelemetry ||
        oldDelegate.specLabel != specLabel;
  }
}

class _CyberHudSpectrumAnalyzer extends StatefulWidget {
  final bool isPlaying;
  final String trackId;
  final int? audioSessionId;
  final double height;

  const _CyberHudSpectrumAnalyzer({
    required this.isPlaying,
    required this.trackId,
    required this.audioSessionId,
    required this.height,
  });

  @override
  State<_CyberHudSpectrumAnalyzer> createState() =>
      _CyberHudSpectrumAnalyzerState();
}

class _CyberHudSpectrumAnalyzerState extends State<_CyberHudSpectrumAnalyzer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final AudioVisualizerService _visualizer = AudioVisualizerService.instance;

  late List<double> _displayBands;
  double _displayBeat = 0.0;

  @override
  void initState() {
    super.initState();
    _displayBands = List<double>.filled(VisualizerFrame.bandCount, 0.12);
    _ticker = createTicker(_onTick);
    _visualizer.frame.addListener(_onFrameUpdated);
    if (widget.isPlaying) {
      unawaited(
        _visualizer.start(
          audioSessionId: widget.audioSessionId,
          requestPermissionIfNeeded: true,
        ),
      );
      _ticker.start();
    }
  }

  void _onFrameUpdated() {
    if (!mounted) return;
    if (!_ticker.isActive) {
      final f = _visualizer.frame.value;
      if (f.level > 0.01 || f.beat > 0.01) {
        _ticker.start();
      }
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final player = context.read<DwaniPlayerProvider>();
    _visualizer.updateFallbackIfNeeded(
      isPlaying: widget.isPlaying,
      position: player.position,
      trackId: widget.trackId,
    );

    final target = widget.isPlaying
        ? _visualizer.frame.value
        : VisualizerFrame.idle;

    var maxDelta = 0.0;
    for (int i = 0; i < VisualizerFrame.bandCount; i++) {
      final t = i < target.bands.length ? target.bands[i] : 0.12;
      final curr = _displayBands[i];
      final rate = t > curr ? 0.50 : 0.24;
      final next = curr + (t - curr) * rate;
      final delta = (next - t).abs();
      if (delta > maxDelta) maxDelta = delta;
      _displayBands[i] = next;
    }

    final beatRate = target.beat > _displayBeat ? 0.55 : 0.24;
    _displayBeat = _displayBeat + (target.beat - _displayBeat) * beatRate;

    if (!widget.isPlaying && maxDelta < 0.004 && _displayBeat < 0.005) {
      for (int i = 0; i < _displayBands.length; i++) {
        _displayBands[i] = 0.12;
      }
      _displayBeat = 0.0;
      _ticker.stop();
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant _CyberHudSpectrumAnalyzer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.audioSessionId != oldWidget.audioSessionId &&
        widget.isPlaying) {
      unawaited(_visualizer.updateSessionId(widget.audioSessionId));
    }
    if (widget.isPlaying && !oldWidget.isPlaying) {
      unawaited(
        _visualizer.start(
          audioSessionId: widget.audioSessionId,
          requestPermissionIfNeeded: true,
        ),
      );
      if (!_ticker.isActive) _ticker.start();
    } else if (!widget.isPlaying && oldWidget.isPlaying) {
      unawaited(_visualizer.stop());
      if (!_ticker.isActive) _ticker.start();
    }
  }

  @override
  void dispose() {
    _visualizer.frame.removeListener(_onFrameUpdated);
    _ticker.dispose();
    unawaited(_visualizer.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _visualizer.needsPermission,
      builder: (context, needsPerm, _) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (needsPerm) {
              unawaited(
                _visualizer.requestPermissionAndStart(
                  audioSessionId: widget.audioSessionId,
                ),
              );
            }
          },
          child: SizedBox(
            key: const ValueKey('cyber_hud_spectrum'),
            height: widget.height,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _CyberSpectrumPainter(
                      bands: List<double>.of(_displayBands, growable: false),
                      beat: _displayBeat,
                      isPlaying: widget.isPlaying,
                    ),
                  ),
                ),
                if (needsPerm)
                  const Text(
                    'Tap to allow visualizer permission',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CyberSpectrumPainter extends CustomPainter {
  final List<double> bands;
  final double beat;
  final bool isPlaying;

  const _CyberSpectrumPainter({
    required this.bands,
    required this.beat,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 40 || size.height <= 24 || bands.isEmpty) return;

    const cyan = Color(0xFF42E8FF);
    const pink = Color(0xFFFF3B9A);
    final labelWidth = 34.0;
    final bottomRulerH = 10.0;
    final chartW = size.width - labelWidth;
    final chartH = size.height - bottomRulerH;

    // 1. Dashed horizontal & vertical telemetry grid
    final gridPaint = Paint()
      ..color = cyan.withValues(alpha: 0.14)
      ..strokeWidth = 0.8;
    const hRows = 4;
    for (int r = 0; r < hRows; r++) {
      final y = (chartH / (hRows - 0.5)) * r + 4;
      if (y > chartH) continue;
      for (double x = 0; x < chartW; x += 6) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 3, chartW), y),
          gridPaint,
        );
      }
    }
    const vCols = 6;
    for (int c = 1; c < vCols; c++) {
      final x = (chartW / vCols) * c;
      for (double y = 0; y < chartH; y += 6) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 3, chartH)),
          gridPaint,
        );
      }
    }

    // 2. Right-side dB axis labels
    final dbLabels = ['-12 dB', '-6 dB', '0 dB', '-12 dB'];
    for (int r = 0; r < dbLabels.length; r++) {
      final y = (chartH - 10) * (r / (dbLabels.length - 1));
      final tp = TextPainter(
        text: TextSpan(
          text: dbLabels[r],
          style: TextStyle(
            color: const Color(0xFF8AA8C0).withValues(alpha: 0.72),
            fontSize: 8.0,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(chartW + 4, y));
    }

    // 3. Spectrum bars (cyan bottom -> hot pink top)
    final barCount = 34;
    final barStep = chartW / barCount;
    final barWidth = (barStep * 0.52).clamp(2.0, 4.2);
    final cyanPoints = <Offset>[];
    final pinkPoints = <Offset>[];

    for (int i = 0; i < barCount; i++) {
      final bandIdx = ((i / barCount) * bands.length)
          .floor()
          .clamp(0, bands.length - 1);
      final nextIdx = (bandIdx + 1).clamp(0, bands.length - 1);
      final frac = ((i / barCount) * bands.length) - bandIdx;
      final energy = bands[bandIdx] * (1 - frac) + bands[nextIdx] * frac;

      final beatLift = beat * (i < barCount * 0.45 ? 0.25 : 0.14);
      final amp = (energy * 0.88 + beatLift).clamp(0.08, 1.0);
      final barH = (amp * (chartH - 6)).clamp(4.0, chartH - 4);
      final cx = (i + 0.5) * barStep;
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - barWidth / 2, chartH - barH, barWidth, barH),
        const Radius.circular(1.5),
      );

      final barPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            cyan.withValues(alpha: 0.88),
            const Color(0xFF7B6BFF).withValues(alpha: 0.88),
            pink.withValues(alpha: 0.95),
          ],
        ).createShader(barRect.outerRect);
      canvas.drawRRect(barRect, barPaint);

      // Wave curve sample points
      final waveCY = chartH * (0.58 - (amp - 0.35) * 0.48) -
          math.sin(i * 0.65) * chartH * 0.10;
      final wavePY = chartH * (0.55 - (energy - 0.30) * 0.38) +
          math.cos(i * 0.52) * chartH * 0.12;
      if (i % 2 == 0 || i == barCount - 1) {
        cyanPoints.add(Offset(cx, waveCY.clamp(4.0, chartH - 6)));
        pinkPoints.add(Offset(cx, wavePY.clamp(6.0, chartH - 4)));
      }
    }

    // 4. Dual smooth spline wave overlays (Pink + Cyan with glowing nodes)
    _drawSmoothSpline(
      canvas,
      pinkPoints,
      pink.withValues(alpha: 0.78),
      glowAlpha: 0.30,
      drawNodes: false,
    );
    _drawSmoothSpline(
      canvas,
      cyanPoints,
      cyan.withValues(alpha: 0.92),
      glowAlpha: 0.45,
      drawNodes: true,
    );

    // 5. Bottom ruler baseline + ticks
    final basePaint = Paint()
      ..color = cyan.withValues(alpha: 0.38)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(0, chartH + 2),
      Offset(chartW, chartH + 2),
      basePaint,
    );
    for (int t = 0; t <= 24; t++) {
      final tx = (chartW / 24) * t;
      final tickLen = t % 4 == 0 ? 5.0 : 2.5;
      canvas.drawLine(
        Offset(tx, chartH + 2),
        Offset(tx, chartH + 2 + tickLen),
        basePaint,
      );
    }
  }

  void _drawSmoothSpline(
    Canvas canvas,
    List<Offset> pts,
    Color color, {
    required double glowAlpha,
    required bool drawNodes,
  }) {
    if (pts.length < 2) return;
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: glowAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    if (drawNodes) {
      for (int i = 1; i < pts.length - 1; i += 3) {
        final p = pts[i];
        canvas.drawCircle(
          p,
          4.0,
          Paint()
            ..color = color.withValues(alpha: 0.45)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        canvas.drawCircle(
          p,
          2.0,
          Paint()..color = const Color(0xFFD5FCFF),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CyberSpectrumPainter oldDelegate) {
    if (oldDelegate.beat != beat || oldDelegate.isPlaying != isPlaying) {
      return true;
    }
    if (oldDelegate.bands.length != bands.length) return true;
    for (int i = 0; i < bands.length; i++) {
      if ((oldDelegate.bands[i] - bands[i]).abs() > 0.002) return true;
    }
    return false;
  }
}

class _CyberChamferButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final double width;
  final double height;
  final VoidCallback? onPressed;

  const _CyberChamferButton({
    required this.tooltip,
    required this.icon,
    required this.width,
    required this.height,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final color = enabled
        ? const Color(0xFF56ECFF)
        : const Color(0xFF56ECFF).withValues(alpha: 0.30);

    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onPressed,
        child: CustomPaint(
          painter: _CyberChamferPainter(color: color, enabled: enabled),
          child: SizedBox(
            width: width,
            height: height,
            child: Icon(
              icon,
              color: color,
              size: height * 0.60,
            ),
          ),
        ),
      ),
    );
  }
}

class _CyberChamferPainter extends CustomPainter {
  final Color color;
  final bool enabled;

  const _CyberChamferPainter({
    required this.color,
    required this.enabled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const cut = 8.0;
    final path = Path()
      ..moveTo(cut, 0)
      ..lineTo(size.width - cut, 0)
      ..lineTo(size.width, cut)
      ..lineTo(size.width, size.height - cut)
      ..lineTo(size.width - cut, size.height)
      ..lineTo(cut, size.height)
      ..lineTo(0, size.height - cut)
      ..lineTo(0, cut)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF0A1424).withValues(alpha: enabled ? 0.85 : 0.4)
        ..style = PaintingStyle.fill,
    );
    if (enabled) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: enabled ? 0.85 : 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant _CyberChamferPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.enabled != enabled;
}

class _CyberWaveformScrubber extends StatelessWidget {
  final double progress;
  final int seed;
  final ValueChanged<double> onScrubStartOrUpdate;
  final ValueChanged<double> onScrubEnd;

  const _CyberWaveformScrubber({
    required this.progress,
    required this.seed,
    required this.onScrubStartOrUpdate,
    required this.onScrubEnd,
  });

  double _ratioFromDx(double dx, double width) {
    if (width <= 0) return 0.0;
    return (dx / width).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) =>
              onScrubEnd(_ratioFromDx(d.localPosition.dx, width)),
          onHorizontalDragStart: (d) =>
              onScrubStartOrUpdate(_ratioFromDx(d.localPosition.dx, width)),
          onHorizontalDragUpdate: (d) =>
              onScrubStartOrUpdate(_ratioFromDx(d.localPosition.dx, width)),
          onHorizontalDragEnd: (d) => onScrubEnd(progress),
          child: SizedBox(
            height: 28,
            width: double.infinity,
            child: CustomPaint(
              painter: _CyberWaveformScrubberPainter(
                progress: progress,
                seed: seed,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CyberWaveformScrubberPainter extends CustomPainter {
  final double progress;
  final int seed;

  const _CyberWaveformScrubberPainter({
    required this.progress,
    required this.seed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    const count = 48;
    final spacing = size.width / count;
    final barW = (spacing * 0.48).clamp(1.5, 2.4);
    final midY = size.height / 2;
    final maxHalf = size.height * 0.42;
    final playX = (progress * size.width).clamp(0.0, size.width);

    for (int i = 0; i < count; i++) {
      final cx = (i + 0.5) * spacing;
      final wave = 0.35 +
          0.35 * math.sin(i * 0.42 + (seed % 17)) +
          0.30 * math.cos(i * 0.88 + (seed % 11)).abs();
      final env = math.sin((i / (count - 1)) * math.pi).clamp(0.28, 1.0);
      final h = (wave * env * maxHalf).clamp(2.0, maxHalf);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, midY), width: barW, height: h * 2),
        const Radius.circular(1.0),
      );
      final isActive = cx <= playX;
      Color color;
      if (isActive) {
        final t = (cx / math.max(playX, 1.0)).clamp(0.0, 1.0);
        color = Color.lerp(
          const Color(0xFF42E8FF),
          const Color(0xFFFF3B9A),
          t > 0.72 ? (t - 0.72) / 0.28 : 0.0,
        )!;
      } else {
        color = Colors.white.withValues(alpha: 0.22);
      }
      canvas.drawRRect(rect, Paint()..color = color);
    }

    // Glowing cyan playhead dot
    canvas.drawCircle(
      Offset(playX, midY),
      6.5,
      Paint()
        ..color = const Color(0xFF42E8FF).withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(
      Offset(playX, midY),
      3.5,
      Paint()..color = const Color(0xFFB5FAFF),
    );
  }

  @override
  bool shouldRepaint(covariant _CyberWaveformScrubberPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.seed != seed;
}

class _CyberFooterBar extends StatelessWidget {
  final bool showLyrics;
  final VoidCallback onToggleLyrics;
  final VoidCallback onOpenEqualizer;
  final VoidCallback onOpenQueue;

  const _CyberFooterBar({
    required this.showLyrics,
    required this.onToggleLyrics,
    required this.onOpenEqualizer,
    required this.onOpenQueue,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _CyberFooterBracketPainter(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            InkWell(
              onTap: onToggleLyrics,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lyrics_rounded,
                      size: 13,
                      color: showLyrics
                          ? const Color(0xFF66EEFF)
                          : const Color(0xFF9AC5DC),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'LYRICS',
                      style: TextStyle(
                        fontSize: 10.5,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w700,
                        color: showLyrics
                            ? const Color(0xFF66EEFF)
                            : const Color(0xFF9AC5DC),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Text(
              ' // ',
              style: TextStyle(
                fontSize: 10.5,
                color: const Color(0xFF42E8FF).withValues(alpha: 0.45),
                fontWeight: FontWeight.w700,
              ),
            ),
            InkWell(
              onTap: onOpenEqualizer,
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Text(
                  'EQUALIZER',
                  style: TextStyle(
                    fontSize: 10.5,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF9AC5DC),
                  ),
                ),
              ),
            ),
            Text(
              ' // ',
              style: TextStyle(
                fontSize: 10.5,
                color: const Color(0xFF42E8FF).withValues(alpha: 0.45),
                fontWeight: FontWeight.w700,
              ),
            ),
            InkWell(
              onTap: onOpenQueue,
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Text(
                  'QUEUE',
                  style: TextStyle(
                    fontSize: 10.5,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF9AC5DC),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CyberFooterBracketPainter extends CustomPainter {
  const _CyberFooterBracketPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cyan = Color(0xFF42E8FF);
    final linePaint = Paint()
      ..color = cyan.withValues(alpha: 0.38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // Angled top trapezoid outline & bottom baseline
    final path = Path()
      ..moveTo(14, size.height - 2)
      ..lineTo(24, 2)
      ..lineTo(size.width - 24, 2)
      ..lineTo(size.width - 14, size.height - 2);
    canvas.drawPath(path, linePaint);

    // Hatched corner slashes on left and right
    final hatchPaint = Paint()
      ..color = cyan.withValues(alpha: 0.42)
      ..strokeWidth = 1.2;
    for (int i = 0; i < 4; i++) {
      final lx = 4.0 + i * 4.5;
      canvas.drawLine(Offset(lx, 10), Offset(lx + 4, 4), hatchPaint);
      final rx = size.width - 18.0 + i * 4.5;
      canvas.drawLine(Offset(rx, 4), Offset(rx + 4, 10), hatchPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _InstrumentalDots extends StatelessWidget {
  final int posMs;

  const _InstrumentalDots({required this.posMs});

  @override
  Widget build(BuildContext context) {
    final phase = (posMs / 280.0);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        final wave = 0.5 + 0.5 * math.sin(phase - i * 1.15);
        final size = 4.0 + wave * 2.2;
        final alpha = 0.45 + wave * 0.55;
        return Container(
          width: size,
          height: size,
          margin: EdgeInsets.only(right: i == 2 ? 0 : 3.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: alpha),
          ),
        );
      }),
    );
  }
}



class _LyricsScriptChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LyricsScriptChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? Colors.white.withValues(alpha: 0.92)
              : Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: Colors.white.withValues(alpha: selected ? 0.92 : 0.22),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected
                ? Colors.black87
                : Colors.white.withValues(alpha: 0.85),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
