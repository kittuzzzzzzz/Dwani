import 'dart:async';

import 'package:material_ui/material_ui.dart';

class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final double velocity;
  final double gap;
  final Duration pauseDuration;
  final TextAlign textAlign;

  const MarqueeText({
    super.key,
    required this.text,
    required this.style,
    this.velocity = 36.0,
    this.gap = 52.0,
    this.pauseDuration = const Duration(milliseconds: 1400),
    this.textAlign = TextAlign.start,
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _pauseTimer;
  double _textWidth = 0;
  double _maxWidth = 0;
  bool _needsScroll = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && _needsScroll) {
      _pauseTimer?.cancel();
      _pauseTimer = Timer(widget.pauseDuration, () {
        if (!mounted || !_needsScroll) return;
        _controller.forward(from: 0);
      });
    }
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.velocity != widget.velocity ||
        oldWidget.gap != widget.gap) {
      _resetAndMeasure();
    }
  }

  @override
  void dispose() {
    _pauseTimer?.cancel();
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  void _resetAndMeasure() {
    _pauseTimer?.cancel();
    _controller.stop();
    _controller.value = 0;
    _needsScroll = false;
    _textWidth = 0;
    _maxWidth = 0;
  }

  void _scheduleAnimationIfNeeded(double textWidth, double maxWidth) {
    final shouldScroll = textWidth > maxWidth + 2.0;
    if (_needsScroll == shouldScroll &&
        (_textWidth - textWidth).abs() < 0.5 &&
        (_maxWidth - maxWidth).abs() < 0.5) {
      return;
    }

    _textWidth = textWidth;
    _maxWidth = maxWidth;
    _needsScroll = shouldScroll;

    _pauseTimer?.cancel();
    _controller.stop();
    _controller.value = 0;

    if (!shouldScroll) return;

    final distance = textWidth + widget.gap;
    final durationMs =
        ((distance / widget.velocity) * 1000).round().clamp(1200, 30000);
    _controller.duration = Duration(milliseconds: durationMs);

    _pauseTimer = Timer(widget.pauseDuration, () {
      if (!mounted || !_needsScroll) return;
      _controller.forward(from: 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: dir,
          textScaler: textScale,
        )..layout();

        final textWidth = painter.width;
        final textHeight = painter.height;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _scheduleAnimationIfNeeded(textWidth, maxWidth);
          }
        });

        if (textWidth <= maxWidth + 2.0) {
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: widget.textAlign,
            style: widget.style,
          );
        }

        final totalShift = textWidth + widget.gap;
        return ShaderMask(
          shaderCallback: (bounds) {
            return const LinearGradient(
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: [0.0, 0.04, 0.94, 1.0],
            ).createShader(bounds);
          },
          blendMode: BlendMode.dstIn,
          child: ClipRect(
            child: SizedBox(
              width: maxWidth,
              height: textHeight,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (_, child) {
                  final dx = -_controller.value * totalShift;
                  return Transform.translate(
                    offset: Offset(dx, 0),
                    child: child,
                  );
                },
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: 0,
                  maxWidth: double.infinity,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.text,
                        maxLines: 1,
                        softWrap: false,
                        style: widget.style,
                      ),
                      SizedBox(width: widget.gap),
                      Text(
                        widget.text,
                        maxLines: 1,
                        softWrap: false,
                        style: widget.style,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
