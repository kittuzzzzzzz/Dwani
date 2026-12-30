import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../models/music_models.dart';

/// Blurred, darkened album-art backdrop for the current track.
///
/// Performance notes: the artwork is decoded once at a small fixed
/// width (blur hides the low resolution), the blur is a single
/// [ImageFiltered] layer wrapped in a [RepaintBoundary], and track
/// changes crossfade via [AnimatedSwitcher] — nothing rebuilds per
/// frame or per playback tick. When the track has no artwork (or it
/// fails to load) this renders nothing, so the theme gradient
/// underneath shows through unchanged. Live-radio station art works
/// the same way, since stations carry a thumbnail URL too.
class BackgroundAlbumArt extends StatelessWidget {
  const BackgroundAlbumArt({
    super.key,
    required this.song,
    this.blurSigma = defaultBlurSigma,
    this.scrimColor = const Color(0xFF060710),
    this.scrimOpacity = 0.55,
    this.borderRadius = 0,
  });

  final SongItem? song;

  /// Gaussian blur strength. 0 shows the art sharp (still darkened).
  final double blurSigma;

  /// Colour of the readability scrim painted over the art.
  final Color scrimColor;

  /// Base scrim strength, 0..1. The gradient gets stronger towards
  /// the bottom where controls usually sit.
  final double scrimOpacity;

  final double borderRadius;

  static const double defaultBlurSigma = 28;
  static const double minBlurSigma = 0;
  static const double maxBlurSigma = 60;

  /// Decode width for the backdrop. Small on purpose: heavy blur
  /// makes extra pixels invisible, and a 360px decode is cheap to
  /// cache and blur on low-end GPUs.
  static const int decodeWidth = 360;

  static double clampBlur(double value) => value.isFinite
      ? value.clamp(minBlurSigma, maxBlurSigma)
      : defaultBlurSigma;

  @override
  Widget build(BuildContext context) {
    final current = song;
    final sigma = clampBlur(blurSigma);
    final opacity = scrimOpacity.clamp(0.0, 1.0);

    return IgnorePointer(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          child: current == null || current.thumbnailUrl.isEmpty
              ? const SizedBox.expand(key: ValueKey('bg_art_none'))
              : _BlurredArtLayer(
                  key: ValueKey(
                    'bg_art_${current.videoId}_${current.thumbnailUrl}',
                  ),
                  song: current,
                  blurSigma: sigma,
                  scrimColor: scrimColor,
                  scrimOpacity: opacity,
                ),
        ),
      ),
    );
  }
}

class _BlurredArtLayer extends StatefulWidget {
  const _BlurredArtLayer({
    super.key,
    required this.song,
    required this.blurSigma,
    required this.scrimColor,
    required this.scrimOpacity,
  });

  final SongItem song;
  final double blurSigma;
  final Color scrimColor;
  final double scrimOpacity;

  @override
  State<_BlurredArtLayer> createState() => _BlurredArtLayerState();
}

class _BlurredArtLayerState extends State<_BlurredArtLayer> {
  int _candidateIndex = 0;
  bool _allFailed = false;

  List<String> get _candidates {
    final seen = <String>{};
    return [
      for (final url in [
        widget.song.thumbnailUrl,
        widget.song.highResThumbnail,
        ...widget.song.thumbnailFallbacks,
      ])
        if (url.isNotEmpty && seen.add(url)) url,
    ];
  }

  void _advance(String failedUrl) {
    if (!mounted) return;
    final candidates = _candidates;
    if (_candidateIndex >= candidates.length ||
        candidates[_candidateIndex] != failedUrl) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        if (_candidateIndex + 1 < candidates.length) {
          _candidateIndex++;
        } else {
          _allFailed = true;
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _candidates;
    if (_allFailed || candidates.isEmpty) {
      return const SizedBox.expand();
    }
    final url = candidates[_candidateIndex.clamp(0, candidates.length - 1)];
    final sigma = widget.blurSigma;
    final scrim = widget.scrimColor;
    final opacity = widget.scrimOpacity;

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Scale past the edges so the blur does not fade to
          // transparent at the borders.
          Transform.scale(
            scale: 1.25,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: sigma,
                sigmaY: sigma,
                tileMode: TileMode.clamp,
              ),
              child: Image(
                image: ResizeImage(
                  NetworkImage(url),
                  width: BackgroundAlbumArt.decodeWidth,
                ),
                fit: BoxFit.cover,
                filterQuality: FilterQuality.low,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, wasSync) {
                  if (wasSync || frame != null) return child;
                  return const SizedBox.expand();
                },
                errorBuilder: (context, error, stackTrace) {
                  _advance(url);
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  scrim.withValues(alpha: (opacity * 0.75).clamp(0.0, 1.0)),
                  scrim.withValues(alpha: opacity),
                  scrim.withValues(alpha: (opacity + 0.28).clamp(0.0, 1.0)),
                ],
                stops: const [0.0, 0.55, 1.0],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
