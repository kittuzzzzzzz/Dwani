import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../models/music_models.dart';
import 'artwork_image.dart';

class AnimatedCoverArtwork extends StatefulWidget {
  final SongItem song;
  final AnimatedCoverArt? animatedCover;
  final bool enabled;
  final bool isPlaying;
  final double size;
  final double? width;
  final double? height;
  final double borderRadius;
  final bool circular;
  final FilterQuality filterQuality;
  final bool showMotionBadge;

  @visibleForTesting
  static Widget Function(
    BuildContext context,
    AnimatedCoverArt cover,
    bool isPlaying,
    double size,
  )? debugVideoBuilder;

  const AnimatedCoverArtwork({
    super.key,
    required this.song,
    required this.animatedCover,
    required this.enabled,
    required this.isPlaying,
    required this.size,
    this.width,
    this.height,
    this.borderRadius = 20,
    this.circular = false,
    this.filterQuality = FilterQuality.high,
    this.showMotionBadge = true,
  });

  @override
  State<AnimatedCoverArtwork> createState() => _AnimatedCoverArtworkState();
}

class _AnimatedCoverArtworkState extends State<AnimatedCoverArtwork> {
  VideoPlayerController? _controller;
  String? _activeUrl;
  bool _ready = false;
  bool _failed = false;
  int _initGen = 0;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant AnimatedCoverArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextUrl = _targetVideoUrl();
    if (nextUrl != _activeUrl) {
      _syncController();
    } else if (_controller != null &&
        _ready &&
        oldWidget.isPlaying != widget.isPlaying) {
      _syncPlayPause();
    }
  }

  String? _targetVideoUrl() {
    if (!widget.enabled) return null;
    final url = widget.animatedCover?.videoUrl.trim();
    if (url == null || url.isEmpty) return null;
    return url;
  }

  bool _isLocalFilePath(String url) {
    if (url.startsWith('file://')) return true;
    final uri = Uri.tryParse(url);
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      return false;
    }
    return true;
  }

  Future<void> _syncController() async {
    final targetUrl = _targetVideoUrl();
    if (targetUrl == _activeUrl && _controller != null) {
      return;
    }

    final gen = ++_initGen;
    await _disposeController();
    if (!mounted || gen != _initGen) return;

    _activeUrl = targetUrl;
    _ready = false;
    _failed = false;

    if (targetUrl == null || AnimatedCoverArtwork.debugVideoBuilder != null) {
      if (mounted) setState(() {});
      return;
    }

    try {
      final VideoPlayerController controller;
      if (_isLocalFilePath(targetUrl)) {
        final path = targetUrl.startsWith('file://')
            ? Uri.parse(targetUrl).toFilePath()
            : targetUrl;
        controller = VideoPlayerController.file(
          File(path),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      } else {
        controller = VideoPlayerController.networkUrl(
          Uri.parse(targetUrl),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      }

      _controller = controller;
      await controller.initialize();
      if (!mounted || gen != _initGen || _controller != controller) {
        unawaited(controller.dispose());
        return;
      }

      await controller.setVolume(0.0);
      await controller.setLooping(true);
      if (widget.isPlaying) {
        await controller.play();
      }
      if (!mounted || gen != _initGen) return;
      setState(() {
        _ready = true;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || gen != _initGen) return;
      await _disposeController();
      if (mounted && gen == _initGen) {
        setState(() {
          _ready = false;
          _failed = true;
        });
      }
    }
  }

  void _syncPlayPause() {
    final ctrl = _controller;
    if (ctrl == null || !_ready) return;
    try {
      if (widget.isPlaying) {
        unawaited(ctrl.play());
      } else {
        unawaited(ctrl.pause());
      }
    } catch (_) {}
  }

  Future<void> _disposeController() async {
    final ctrl = _controller;
    _controller = null;
    _ready = false;
    if (ctrl != null) {
      try {
        await ctrl.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _initGen++;
    final ctrl = _controller;
    _controller = null;
    if (ctrl != null) {
      unawaited(ctrl.dispose());
    }
    super.dispose();
  }

  Widget _clipToShape(Widget child) {
    if (widget.circular) {
      return ClipOval(child: child);
    }
    if (widget.borderRadius <= 0) {
      return ClipRect(child: child);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width ?? widget.size;
    final h = widget.height ?? widget.size;
    final still = ArtworkImage(
      url: widget.song.highResThumbnail,
      previewUrl: widget.song.thumbnailUrl,
      fallbackUrls: widget.song.thumbnailFallbacks,
      size: widget.size,
      width: w,
      height: h,
      borderRadius: widget.borderRadius,
      circular: widget.circular,
      filterQuality: widget.filterQuality,
    );

    final cover = widget.animatedCover;
    final debugBuilder = AnimatedCoverArtwork.debugVideoBuilder;
    if (widget.enabled && cover != null && debugBuilder != null) {
      return _clipToShape(
        SizedBox(
          width: w,
          height: h,
          child: Stack(
            fit: StackFit.expand,
            children: [
              still,
              debugBuilder(context, cover, widget.isPlaying, widget.size),
              if (widget.showMotionBadge && !widget.circular)
                _MotionArtBadge(sourceLabel: cover.sourceLabel),
            ],
          ),
        ),
      );
    }

    final ctrl = _controller;
    final showVideo = widget.enabled &&
        cover != null &&
        ctrl != null &&
        _ready &&
        !_failed &&
        ctrl.value.isInitialized;

    if (!showVideo) {
      return still;
    }

    final videoSize = ctrl.value.size;
    final vWidth = videoSize.width > 0 ? videoSize.width : w;
    final vHeight = videoSize.height > 0 ? videoSize.height : h;

    return _clipToShape(
      SizedBox(
        width: w,
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            still,
            AnimatedOpacity(
              opacity: 1.0,
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
              child: FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: vWidth,
                  height: vHeight,
                  child: VideoPlayer(ctrl),
                ),
              ),
            ),
            if (widget.showMotionBadge && !widget.circular)
              _MotionArtBadge(sourceLabel: cover.sourceLabel),
          ],
        ),
      ),
    );
  }
}

class _MotionArtBadge extends StatelessWidget {
  final String sourceLabel;

  const _MotionArtBadge({required this.sourceLabel});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 10,
      bottom: 10,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.48),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.motion_photos_on_rounded,
                size: 12,
                color: Colors.white,
              ),
              const SizedBox(width: 4),
              Text(
                sourceLabel.contains('Canvas') ? 'CANVAS' : 'MOTION',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
