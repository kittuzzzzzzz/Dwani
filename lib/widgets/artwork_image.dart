import 'dart:async';

import 'package:material_ui/material_ui.dart';

class ArtworkImage extends StatefulWidget {
  final String url;
  final String? previewUrl;
  final List<String> fallbackUrls;
  final double size;
  final double borderRadius;
  final bool circular;
  final IconData fallbackIcon;
  final FilterQuality filterQuality;

  const ArtworkImage({
    super.key,
    required this.url,
    this.previewUrl,
    this.fallbackUrls = const [],
    this.size = 56,
    this.borderRadius = 10,
    this.circular = false,
    this.fallbackIcon = Icons.music_note_rounded,
    this.filterQuality = FilterQuality.high,
  });

  static final Map<String, String> _resolvedUrlCache = {};

  static String? resolvedUrlFor(String primaryUrl) {
    if (primaryUrl.isEmpty) return null;
    return _resolvedUrlCache[primaryUrl];
  }

  static int targetCacheWidth(double size, double dpr) {
    return (size * dpr).round().clamp(120, 960);
  }

  static void cacheResolvedUrl(String primaryUrl, String resolvedUrl) {
    if (primaryUrl.isEmpty || resolvedUrl.isEmpty) return;
    if (_resolvedUrlCache.length > 300) {
      _resolvedUrlCache.clear();
    }
    _resolvedUrlCache[primaryUrl] = resolvedUrl;
  }

  static Future<String?> precacheBestCandidate({
    required String primaryUrl,
    required List<String> candidates,
    required int cacheWidth,
  }) async {
    final seen = <String>{};
    final ordered = <String>[];
    final cached = _resolvedUrlCache[primaryUrl];
    if (cached != null && cached.isNotEmpty && seen.add(cached)) {
      ordered.add(cached);
    }
    for (final c in candidates) {
      if (c.isNotEmpty && seen.add(c)) {
        ordered.add(c);
      }
    }

    for (final url in ordered) {
      final ok = await _resolveImageUrl(url, cacheWidth: cacheWidth);
      if (ok) {
        cacheResolvedUrl(primaryUrl, url);
        return url;
      }
    }
    return null;
  }

  static Future<bool> _resolveImageUrl(
    String url, {
    int? cacheWidth,
  }) {
    final completer = Completer<bool>();
    final ImageProvider provider = cacheWidth != null
        ? ResizeImage(NetworkImage(url), width: cacheWidth)
        : NetworkImage(url);
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (image, syncCall) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(true);
      },
      onError: (error, stackTrace) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(false);
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () {
        stream.removeListener(listener);
        return false;
      },
    );
  }

  @override
  State<ArtworkImage> createState() => _ArtworkImageState();
}

class _ArtworkImageState extends State<ArtworkImage> {
  int _candidateIndex = 0;
  bool _allFailed = false;

  List<String> get _candidates {
    final seen = <String>{};
    final out = <String>[];
    for (final u in [widget.url, ...widget.fallbackUrls]) {
      if (u.isNotEmpty && seen.add(u)) {
        out.add(u);
      }
    }
    return out;
  }

  int _initialIndexForCandidates(List<String> candidates) {
    final cached = ArtworkImage._resolvedUrlCache[widget.url];
    if (cached != null) {
      final idx = candidates.indexOf(cached);
      if (idx >= 0) return idx;
    }
    return 0;
  }

  @override
  void initState() {
    super.initState();
    final candidates = _candidates;
    _candidateIndex = _initialIndexForCandidates(candidates);
  }

  @override
  void didUpdateWidget(covariant ArtworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.fallbackUrls.length != widget.fallbackUrls.length) {
      final candidates = _candidates;
      _candidateIndex = _initialIndexForCandidates(candidates);
      _allFailed = false;
    }
  }

  void _advanceFallback(String failedUrl) {
    if (!mounted) return;
    final candidates = _candidates;
    if (_candidateIndex < candidates.length &&
        candidates[_candidateIndex] == failedUrl) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_candidateIndex + 1 < candidates.length) {
          setState(() => _candidateIndex++);
        } else {
          setState(() => _allFailed = true);
        }
      });
    }
  }

  Widget _buildPlaceholder(ThemeData theme) {
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        shape: widget.circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius:
            widget.circular ? null : BorderRadius.circular(widget.borderRadius),
      ),
      child: Icon(
        widget.fallbackIcon,
        size: widget.size * 0.42,
        color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final placeholder = _buildPlaceholder(theme);
    final candidates = _candidates;

    if (candidates.isEmpty ||
        _allFailed ||
        _candidateIndex >= candidates.length) {
      if (widget.previewUrl != null && widget.previewUrl!.isNotEmpty) {
        final previewImg = Image.network(
          widget.previewUrl!,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => placeholder,
        );
        return widget.circular
            ? ClipOval(child: previewImg)
            : ClipRRect(
                borderRadius: BorderRadius.circular(widget.borderRadius),
                child: previewImg,
              );
      }
      return placeholder;
    }

    final activeUrl = candidates[_candidateIndex];
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final targetPx = ArtworkImage.targetCacheWidth(widget.size, dpr);

    final hasPreview = widget.previewUrl != null &&
        widget.previewUrl!.isNotEmpty &&
        widget.previewUrl != activeUrl;

    final baseLayer = hasPreview
        ? Image.network(
            widget.previewUrl!,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => placeholder,
          )
        : placeholder;

    final foregroundLayer = Image.network(
      activeUrl,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      filterQuality: widget.filterQuality,
      isAntiAlias: true,
      gaplessPlayback: true,
      cacheWidth: targetPx,
      errorBuilder: (_, _, _) {
        _advanceFallback(activeUrl);
        return const SizedBox.shrink();
      },
      frameBuilder: (_, child, frame, wasSync) {
        if (frame != null && widget.url.isNotEmpty) {
          ArtworkImage.cacheResolvedUrl(widget.url, activeUrl);
        }
        if (wasSync) return child;
        return AnimatedOpacity(
          opacity: frame != null ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: child,
        );
      },
    );

    final layered = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          baseLayer,
          foregroundLayer,
        ],
      ),
    );

    if (widget.circular) {
      return ClipOval(child: layered);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: layered,
    );
  }
}
