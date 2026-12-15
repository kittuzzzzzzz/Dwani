import 'package:material_ui/material_ui.dart';

import '../theme/dwani_theme.dart';

/// Full-screen aurora / cyber HUD backdrop driven by [DwaniGlassTheme].
class AuroraBackground extends StatelessWidget {
  final Widget child;

  const AuroraBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);

    if (!glass.isDark) {
      return Container(
        color: theme.scaffoldBackgroundColor,
        child: child,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: glass.backgroundGradient,
            ),
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.78, -0.78),
                radius: 0.95,
                colors: [
                  glass.topRightGlow.withValues(alpha: glass.topRightGlowAlpha),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.86, -0.52),
                radius: 0.88,
                colors: [
                  glass.topLeftGlow.withValues(alpha: glass.topLeftGlowAlpha),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.55, 0.86),
                radius: 0.90,
                colors: [
                  glass.bottomGlow.withValues(alpha: glass.bottomGlowAlpha),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        if (glass.isCyber)
          IgnorePointer(
            child: CustomPaint(
              painter: _CyberAppBackdropPainter(
                cyan: glass.accentPrimary,
                magenta: glass.accentSecondary,
              ),
            ),
          ),
        child,
      ],
    );
  }
}

class _CyberAppBackdropPainter extends CustomPainter {
  final Color cyan;
  final Color magenta;

  const _CyberAppBackdropPainter({
    required this.cyan,
    required this.magenta,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final topCyanPaint = Paint()
      ..color = cyan.withValues(alpha: 0.24)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    final dimLinePaint = Paint()
      ..color = cyan.withValues(alpha: 0.11)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    // Subtle top HUD perimeter frame corners
    final topY = size.height * 0.018;
    const inset = 14.0;
    const arm = 22.0;

    final leftTop = Path()
      ..moveTo(inset, topY + arm)
      ..lineTo(inset, topY + 6)
      ..lineTo(inset + 6, topY)
      ..lineTo(inset + arm + 18, topY);
    canvas.drawPath(leftTop, topCyanPaint);

    final rightTop = Path()
      ..moveTo(size.width - inset, topY + arm)
      ..lineTo(size.width - inset, topY + 6)
      ..lineTo(size.width - inset - 6, topY)
      ..lineTo(size.width - inset - arm - 18, topY);
    canvas.drawPath(rightTop, topCyanPaint);

    // Thin center telemetry rule near top
    canvas.drawLine(
      Offset(size.width * 0.26, topY),
      Offset(size.width * 0.74, topY),
      dimLinePaint,
    );

    // Subtle diagonal cyber slashes near top right
    final slashPaint = Paint()
      ..color = magenta.withValues(alpha: 0.20)
      ..strokeWidth = 1.3;
    for (int i = 0; i < 4; i++) {
      final sx = size.width - inset - 50 - i * 7.0;
      canvas.drawLine(
        Offset(sx, topY + 4),
        Offset(sx - 4, topY + 9),
        slashPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CyberAppBackdropPainter oldDelegate) =>
      oldDelegate.cyan != cyan || oldDelegate.magenta != magenta;
}

/// Frosted aurora / cyber glass container driven by [DwaniGlassTheme].
class AuroraGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? accentBorderColor;
  final VoidCallback? onTap;

  const AuroraGlassCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = 18,
    this.accentBorderColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final borderColor = accentBorderColor ?? glass.glassBorder;
    final isCyber = glass.isCyber;
    final cyberGlowColor = accentBorderColor ?? glass.accentPrimary;

    final inner = Container(
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: glass.isDark
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [glass.glassTopTint, glass.glassBottomTint],
              )
            : null,
        color: glass.isDark ? null : theme.cardColor,
        border: Border.all(
          color: borderColor,
          width: isCyber ? 1.15 : 1.0,
        ),
        boxShadow: glass.isDark
            ? (isCyber
                ? [
                    BoxShadow(
                      color: cyberGlowColor.withValues(alpha: 0.14),
                      blurRadius: 15,
                      offset: const Offset(0, 2),
                    ),
                    BoxShadow(
                      color: glass.accentSecondary.withValues(alpha: 0.08),
                      blurRadius: 18,
                      offset: const Offset(2, 6),
                    ),
                  ]
                : [
                    BoxShadow(
                      color: glass.accentPrimary.withValues(alpha: 0.045),
                      blurRadius: 16,
                      offset: const Offset(-2, -2),
                    ),
                    BoxShadow(
                      color: glass.accentSecondary.withValues(alpha: 0.065),
                      blurRadius: 18,
                      offset: const Offset(2, 6),
                    ),
                  ])
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: onTap != null
            ? InkWell(
                borderRadius: BorderRadius.circular(borderRadius),
                onTap: onTap,
                child: child,
              )
            : child,
      ),
    );

    if (margin != null) {
      return Padding(padding: margin!, child: inner);
    }
    return inner;
  }
}

/// Circular 38x38 frosted glass icon button driven by [DwaniGlassTheme].
class AuroraGlassIconButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onPressed;
  final Color? iconColor;
  final Color? borderColor;

  const AuroraGlassIconButton({
    super.key,
    required this.icon,
    this.iconSize = 20,
    required this.tooltip,
    required this.onPressed,
    this.iconColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isCyber = glass.isCyber;
    final effectiveBorder = borderColor ??
        (isCyber
            ? glass.accentPrimary.withValues(alpha: 0.62)
            : glass.glassControlBorder);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onPressed,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: glass.isDark ? glass.glassControlFill : theme.cardColor,
              border: Border.all(
                color: effectiveBorder,
                width: isCyber ? 1.2 : 1.0,
              ),
              boxShadow: isCyber
                  ? [
                      BoxShadow(
                        color: (borderColor ?? glass.accentPrimary)
                            .withValues(alpha: 0.22),
                        blurRadius: 10,
                      ),
                    ]
                  : null,
            ),
            child: Icon(
              icon,
              size: iconSize,
              color: iconColor ??
                  (glass.isDark
                      ? (isCyber
                          ? glass.accentPrimary
                          : Colors.white.withValues(alpha: 0.90))
                      : theme.colorScheme.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}

/// Glowing glass / cyber neon pill chip driven by [DwaniGlassTheme].
class AuroraGlassPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final List<Color>? selectedGradient;
  final Color? selectedGlowColor;
  final Color? inactiveBorderColor;

  const AuroraGlassPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.selectedGradient,
    this.selectedGlowColor,
    this.inactiveBorderColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isCyber = glass.isCyber;
    final gradColors = selectedGradient ?? glass.activePillGradient;
    final glowColor = selectedGlowColor ?? gradColors.first;
    final idleBorder = inactiveBorderColor ?? glass.glassControlBorder;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: selected
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: gradColors,
                )
              : null,
          color: selected
              ? null
              : (glass.isDark ? glass.glassControlFill : theme.cardColor),
          border: Border.all(
            color: selected
                ? Colors.white.withValues(alpha: isCyber ? 0.62 : 0.42)
                : idleBorder,
            width: isCyber ? 1.2 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: glowColor.withValues(alpha: isCyber ? 0.36 : 0.28),
                    blurRadius: isCyber ? 16 : 14,
                    offset: const Offset(-2, 2),
                  ),
                  BoxShadow(
                    color:
                        gradColors.last.withValues(alpha: isCyber ? 0.32 : 0.24),
                    blurRadius: isCyber ? 16 : 14,
                    offset: const Offset(2, 2),
                  ),
                ]
              : (isCyber
                  ? [
                      BoxShadow(
                        color: idleBorder.withValues(alpha: 0.16),
                        blurRadius: 10,
                      ),
                    ]
                  : null),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: isCyber ? 12.6 : 13,
              fontWeight: selected
                  ? FontWeight.w700
                  : (isCyber ? FontWeight.w600 : FontWeight.w500),
              letterSpacing: isCyber ? 0.25 : 0.0,
              color: selected
                  ? Colors.white
                  : (glass.isDark
                      ? Colors.white.withValues(alpha: isCyber ? 0.92 : 0.84)
                      : theme.colorScheme.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}

/// Search/text input container styled via [DwaniGlassTheme].
BoxDecoration auroraGlassInputDecoration(
  BuildContext context, {
  double borderRadius = 16,
  Color? borderColor,
}) {
  final theme = Theme.of(context);
  final glass = DwaniGlassTheme.of(context);
  return BoxDecoration(
    borderRadius: BorderRadius.circular(borderRadius),
    color: glass.isDark ? glass.glassControlFill : theme.cardColor,
    border: Border.all(
      color: borderColor ?? glass.glassControlBorder,
      width: glass.isCyber ? 1.15 : 1.0,
    ),
    boxShadow: glass.isCyber
        ? [
            BoxShadow(
              color: (borderColor ?? glass.accentPrimary)
                  .withValues(alpha: 0.14),
              blurRadius: 12,
            ),
          ]
        : null,
  );
}
