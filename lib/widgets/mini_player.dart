import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../screens/live_radio_screen.dart' show LiveBadge;
import '../screens/now_playing_screen.dart';
import '../theme/dwani_theme.dart';
import 'artwork_image.dart';
import 'background_album_art.dart';
import 'liquid_glass_surface.dart';

DwaniLibraryProvider? _maybeWatchLibrary(BuildContext context) {
  try {
    return context.watch<DwaniLibraryProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  void _openNowPlaying(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => const NowPlayingScreen(),
        transitionsBuilder: (_, anim, _, child) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
            ),
            child: child,
          );
        },
      ),
    );
  }

  Widget _buildProgressTrack({
    required DwaniGlassTheme glass,
    required Color dominantColor,
    required bool isCyber,
  }) {
    return Selector<DwaniPlayerProvider, ({Duration pos, Duration dur, bool live})>(
      selector: (_, p) =>
          (pos: p.position, dur: p.duration, live: p.isLiveRadio),
      builder: (_, timing, _) {
        final totalMs = timing.dur.inMilliseconds;
        final posMs = timing.pos.inMilliseconds;
        // Live radio has no seekable progress: show a full rail.
        final progress = timing.live
            ? 1.0
            : totalMs > 0
                ? (posMs / totalMs).clamp(0.0, 1.0)
                : 0.0;
        final grad = glass.progressGradient;

        if (!isCyber) {
          return SizedBox(
            height: 2.5,
            width: double.infinity,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(color: glass.dividerColor),
                ),
                FractionallySizedBox(
                  widthFactor: progress,
                  alignment: Alignment.centerLeft,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          grad.first,
                          if (grad.length > 2) grad[1],
                          dominantColor == DwaniColors.seed
                              ? grad.last
                              : dominantColor,
                        ],
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          );
        }

        // Cyber HUD top edge progress rail with glowing cyan dot
        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final dotX = (maxW * progress).clamp(4.0, (maxW - 4.0).clamp(4.0, maxW));
            return SizedBox(
              height: 6,
              width: double.infinity,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 2,
                    height: 2.2,
                    child: ColoredBox(color: glass.dividerColor),
                  ),
                  Positioned(
                    left: 0,
                    top: 1.8,
                    height: 2.6,
                    width: maxW * progress,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: grad),
                      ),
                    ),
                  ),
                  if (progress > 0.0)
                    Positioned(
                      left: dotX - 4,
                      top: -1,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: glass.accentPrimary,
                          boxShadow: [
                            BoxShadow(
                              color: glass.accentPrimary.withValues(alpha: 0.85),
                              blurRadius: 8,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = context.select<DwaniPlayerProvider, SongItem?>(
      (p) => p.currentSong,
    );
    if (song == null) return const SizedBox.shrink();

    final isPlaying = context.select<DwaniPlayerProvider, bool>(
      (p) => p.isPlaying,
    );
    final isLoading = context.select<DwaniPlayerProvider, bool>(
      (p) => p.isLoading,
    );
    final hasNext = context.select<DwaniPlayerProvider, bool>(
      (p) => p.hasNext,
    );
    final isLive = context.select<DwaniPlayerProvider, bool>(
      (p) => p.isLiveRadio,
    );
    final dominantColor = context.select<DwaniPlayerProvider, Color>(
      (p) => p.dominantColor,
    );
    final errorMessage = context.select<DwaniPlayerProvider, String?>(
      (p) => p.errorMessage,
    );
    final liquidGlassActive = context.select<DwaniSettingsProvider, bool>(
      (s) => s.isLiquidGlassActive,
    );
    final backgroundArtEnabled = context.select<DwaniSettingsProvider, bool>(
      (s) => s.backgroundAlbumArtEnabled,
    );
    final backgroundArtBlur = context.select<DwaniSettingsProvider, double>(
      (s) => s.backgroundAlbumArtBlur,
    );
    final player = context.read<DwaniPlayerProvider>();
    final library = _maybeWatchLibrary(context);
    final isLiked = library?.isLiked(song.videoId) ?? false;

    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isLight = !glass.isDark;
    final isCyber = glass.isCyber;
    final glassTint = isLight
        ? Color.lerp(Colors.white, dominantColor, 0.14)!
        : (isCyber
            ? const Color(0xFF0A1120)
            : Color.lerp(glass.sheetBackground, dominantColor, 0.24)!);

    final fallbackDecoration = isCyber
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF0D172B),
                Color(0xFF070B16),
              ],
            ),
            border: Border.all(
              color: glass.accentPrimary.withValues(alpha: 0.56),
              width: 1.25,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
              BoxShadow(
                color: glass.accentPrimary.withValues(alpha: 0.16),
                blurRadius: 14,
                offset: const Offset(-2, -1),
              ),
              BoxShadow(
                color: glass.accentSecondary.withValues(alpha: 0.18),
                blurRadius: 16,
                offset: const Offset(2, 3),
              ),
            ],
          )
        : BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isLight
                  ? [
                      Color.lerp(Colors.white, dominantColor, 0.14)!,
                      Color.lerp(Colors.white, dominantColor, 0.06)!,
                    ]
                  : [
                      Color.lerp(glass.navBarTint, dominantColor, 0.24)!,
                      Color.lerp(
                          glass.backgroundGradient.first, dominantColor, 0.14)!,
                    ],
            ),
            border: Border.all(
              color: isLight
                  ? dominantColor.withValues(alpha: 0.28)
                  : glass.glassBorder,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
              if (!isLight)
                BoxShadow(
                  color: glass.accentPrimary.withValues(alpha: 0.08),
                  blurRadius: 14,
                  offset: const Offset(-2, 0),
                ),
            ],
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: GestureDetector(
        onTap: () => _openNowPlaying(context),
        onVerticalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -240) {
            _openNowPlaying(context);
          }
        },
        onHorizontalDragEnd: (details) {
          if (isLive) return;
          final v = details.primaryVelocity ?? 0;
          if (v < -300) {
            player.skipNext();
          } else if (v > 300) {
            player.skipPrevious();
          }
        },
        child: LiquidGlassSurface(
          borderRadius: 20,
          liquidGlassActive: liquidGlassActive,
          refraction: 0.88,
          tintColor: glassTint,
          tintOpacity: isLight ? 0.44 : 0.34,
          fallbackDecoration: fallbackDecoration,
          child: Stack(
            children: [
              if (backgroundArtEnabled)
                Positioned.fill(
                  child: BackgroundAlbumArt(
                    song: song,
                    blurSigma: backgroundArtBlur,
                    scrimColor:
                        isLight ? Colors.white : const Color(0xFF060710),
                    scrimOpacity: isLight ? 0.72 : 0.62,
                    borderRadius: 20,
                  ),
                ),
              Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isCyber)
                _buildProgressTrack(
                  glass: glass,
                  dominantColor: dominantColor,
                  isCyber: true,
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  10,
                  isCyber ? 5 : 8,
                  isCyber ? 8 : 10,
                  8,
                ),
                child: Row(
                  children: [
                    Container(
                      decoration: isCyber
                          ? BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color:
                                    glass.accentPrimary.withValues(alpha: 0.42),
                                width: 1.0,
                              ),
                            )
                          : null,
                      child: ArtworkImage(
                        url: song.thumbnailUrl,
                        size: 46,
                        borderRadius: 11,
                      ),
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
                                  song.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: isCyber ? Colors.white : null,
                                  ),
                                ),
                              ),
                              if (isLive) ...[
                                const SizedBox(width: 8),
                                const LiveBadge(),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            errorMessage ?? song.artistText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: errorMessage != null
                                  ? Colors.orangeAccent
                                  : (isCyber
                                      ? glass.subtleText
                                      : theme.colorScheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isLoading)
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: glass.accentPrimary,
                          ),
                        ),
                      )
                    else if (isCyber)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: player.togglePlayPause,
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF0A1120),
                                border: Border.all(
                                  color: glass.accentSecondary,
                                  width: 1.6,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: glass.accentSecondary
                                        .withValues(alpha: 0.42),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                              child: Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 22,
                                color: glass.accentPrimary,
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      IconButton(
                        icon: Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 28,
                        ),
                        onPressed: player.togglePlayPause,
                      ),
                    if (!isLive)
                      IconButton(
                        icon: Icon(
                          Icons.skip_next_rounded,
                          size: 26,
                          color: isCyber
                              ? (hasNext
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.35))
                              : null,
                        ),
                        onPressed: hasNext ? player.skipNext : null,
                      ),
                    if (isCyber && library != null && !isLive)
                      IconButton(
                        icon: Icon(
                          isLiked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 21,
                          color: glass.accentSecondary,
                        ),
                        onPressed: () => library.toggleLike(song),
                      ),
                  ],
                ),
              ),
              if (!isCyber)
                _buildProgressTrack(
                  glass: glass,
                  dominantColor: dominantColor,
                  isCyber: false,
                ),
            ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
