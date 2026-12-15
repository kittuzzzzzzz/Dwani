import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/dwani_theme.dart';

class LiquidGlassSurface extends StatefulWidget {
  final double borderRadius;
  final bool liquidGlassActive;
  final double refraction;
  final Color? tintColor;
  final double? tintOpacity;
  final BoxDecoration? fallbackDecoration;
  final double? height;
  final Widget child;

  const LiquidGlassSurface({
    super.key,
    required this.borderRadius,
    required this.liquidGlassActive,
    this.refraction = 1.0,
    this.tintColor,
    this.tintOpacity,
    this.fallbackDecoration,
    this.height,
    required this.child,
  });

  @override
  State<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

class _LiquidGlassSurfaceState extends State<LiquidGlassSurface> {
  static ui.FragmentProgram? _cachedProgram;
  static bool _loadAttempted = false;

  final GlobalKey _surfaceKey = GlobalKey();
  ui.FragmentShader? _shader;
  Rect _pxRect = const Rect.fromLTWH(0, 0, 720, 132);

  @override
  void initState() {
    super.initState();
    _ensureShaderLoaded();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureRect());
  }

  @override
  void didUpdateWidget(covariant LiquidGlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.liquidGlassActive && _cachedProgram == null) {
      _ensureShaderLoaded();
    }
    if (oldWidget.liquidGlassActive != widget.liquidGlassActive ||
        oldWidget.borderRadius != widget.borderRadius ||
        oldWidget.height != widget.height) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureRect());
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  Future<void> _ensureShaderLoaded() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    if (_cachedProgram != null || _loadAttempted) return;
    _loadAttempted = true;
    try {
      final program =
          await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
      _cachedProgram = program;
      if (mounted) setState(() {});
    } catch (_) {
      // Fall back gracefully if shader asset isn't available in test environments.
    }
  }

  void _measureRect() {
    if (!mounted) return;
    final ctx = _surfaceKey.currentContext;
    if (ctx == null) return;
    final renderObj = ctx.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) return;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(ctx) ?? 2.0;
    final origin = renderObj.localToGlobal(Offset.zero);
    final size = renderObj.size;
    final nextRect = Rect.fromLTWH(
      origin.dx * dpr,
      origin.dy * dpr,
      size.width * dpr,
      size.height * dpr,
    );
    if ((nextRect.left - _pxRect.left).abs() > 1.0 ||
        (nextRect.top - _pxRect.top).abs() > 1.0 ||
        (nextRect.width - _pxRect.width).abs() > 1.0 ||
        (nextRect.height - _pxRect.height).abs() > 1.0) {
      setState(() => _pxRect = nextRect);
    }
  }

  ui.ImageFilter? _buildGlassFilter({
    required DwaniGlassTheme glass,
    required double dpr,
  }) {
    if (!widget.liquidGlassActive) return null;

    if (ui.ImageFilter.isShaderFilterSupported && _cachedProgram != null) {
      final shader = _shader ??= _cachedProgram!.fragmentShader();
      final baseTint = widget.tintColor ?? glass.navBarTint;
      final tintAlpha = widget.tintOpacity ??
          (glass.isDark ? (glass.isAmoled ? 0.42 : 0.36) : 0.48);

      // Uniform layout matches shaders/liquid_glass.frag
      shader.setFloat(2, _pxRect.left);
      shader.setFloat(3, _pxRect.top);
      shader.setFloat(4, _pxRect.width);
      shader.setFloat(5, _pxRect.height);
      shader.setFloat(6, widget.borderRadius * dpr);
      shader.setFloat(7, widget.refraction);
      shader.setFloat(8, glass.isDark ? 1.0 : 0.0);
      shader.setFloat(9, baseTint.r);
      shader.setFloat(10, baseTint.g);
      shader.setFloat(11, baseTint.b);
      shader.setFloat(12, tintAlpha);

      return ui.ImageFilter.shader(
        shader,
        filterQuality: FilterQuality.high,
      );
    }

    return ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18);
  }

  @override
  Widget build(BuildContext context) {
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final isAmoled = glass.isAmoled;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;

    final glassFilter = _buildGlassFilter(
      glass: glass,
      dpr: dpr,
    );

    final isCyber = glass.isCyber;
    final decoration = widget.liquidGlassActive
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            color: isDark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.white.withValues(alpha: 0.14),
            border: Border.all(
              color: isCyber
                  ? glass.accentPrimary.withValues(alpha: 0.52)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.24)
                      : Colors.white.withValues(alpha: 0.75)),
              width: isCyber ? 1.25 : 1.15,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
              if (isCyber)
                BoxShadow(
                  color: glass.accentPrimary.withValues(alpha: 0.18),
                  blurRadius: 16,
                ),
            ],
          )
        : (widget.fallbackDecoration ??
            BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              gradient: isDark && !isAmoled
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isCyber
                          ? [
                              glass.glassTopTint,
                              glass.glassBottomTint,
                            ]
                          : [
                              Color.lerp(glass.navBarTint,
                                      glass.accentSecondary, 0.10)!
                                  .withValues(alpha: 0.92),
                              glass.backgroundGradient.first
                                  .withValues(alpha: 0.94),
                            ],
                    )
                  : null,
              color: isDark && !isAmoled
                  ? null
                  : (isDark
                      ? glass.sheetBackground.withValues(alpha: 0.94)
                      : Colors.white.withValues(alpha: 0.96)),
              border: Border.all(
                color: glass.glassBorder,
                width: isCyber ? 1.2 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
                  blurRadius: 18,
                  offset: const Offset(0, 10),
                ),
                if (isCyber)
                  BoxShadow(
                    color: glass.accentPrimary.withValues(alpha: 0.16),
                    blurRadius: 14,
                  ),
              ],
            ));

    final inner = Container(
      key: _surfaceKey,
      height: widget.height,
      decoration: decoration,
      child: widget.child,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: glassFilter != null
          ? BackdropFilter(
              filter: glassFilter,
              child: inner,
            )
          : inner,
    );
  }
}
