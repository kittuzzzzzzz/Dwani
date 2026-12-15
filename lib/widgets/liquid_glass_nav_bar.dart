import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/dwani_theme.dart';
import 'liquid_glass_surface.dart';

class LiquidGlassNavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const LiquidGlassNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}

class LiquidGlassNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<LiquidGlassNavItem> items;
  final bool liquidGlassActive;

  const LiquidGlassNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.items,
    required this.liquidGlassActive,
  });

  @override
  Widget build(BuildContext context) {
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final isCyber = glass.isCyber;
    final accentColor = glass.accentPrimary;
    final secondaryColor = glass.accentSecondary;
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: isCyber ? 0.56 : 0.72)
        : Colors.black.withValues(alpha: 0.62);

    final cyberFallbackDecoration = isCyber
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF0E182A),
                Color(0xFF060B15),
              ],
            ),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.45),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: accentColor.withValues(alpha: 0.16),
                blurRadius: 16,
              ),
            ],
          )
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: LiquidGlassSurface(
            borderRadius: isCyber ? 26 : 33,
            height: 66,
            liquidGlassActive: liquidGlassActive,
            tintColor: glass.navBarTint,
            fallbackDecoration: cyberFallbackDecoration,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = items.length;
                final slotWidth = constraints.maxWidth / count;
                final pillLeft = slotWidth * selectedIndex + 6;
                final pillWidth = (slotWidth - 12).clamp(48.0, 180.0);

                return Stack(
                  children: [
                    if (isCyber)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _CyberNavDockPainter(
                              cyan: accentColor,
                              magenta: secondaryColor,
                            ),
                          ),
                        ),
                      ),
                    // Animated liquid / cyber HUD indicator lens behind active item
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      left: pillLeft,
                      top: 6,
                      bottom: 6,
                      width: pillWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(isCyber ? 20 : 27),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: isCyber
                                ? [
                                    accentColor.withValues(alpha: 0.16),
                                    secondaryColor.withValues(alpha: 0.10),
                                  ]
                                : (liquidGlassActive
                                    ? [
                                        accentColor.withValues(
                                            alpha: isDark ? 0.24 : 0.20),
                                        secondaryColor.withValues(
                                            alpha: isDark ? 0.14 : 0.10),
                                      ]
                                    : [
                                        accentColor.withValues(
                                            alpha: isDark ? 0.20 : 0.16),
                                        secondaryColor.withValues(
                                            alpha: isDark ? 0.12 : 0.08),
                                      ]),
                          ),
                          border: Border.all(
                            color: isCyber
                                ? accentColor.withValues(alpha: 0.42)
                                : (isDark
                                    ? accentColor.withValues(alpha: 0.36)
                                    : accentColor.withValues(alpha: 0.30)),
                            width: 0.95,
                          ),
                          boxShadow: isDark
                              ? [
                                  BoxShadow(
                                    color: accentColor.withValues(
                                      alpha: isCyber ? 0.22 : 0.16,
                                    ),
                                    blurRadius: 12,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (int i = 0; i < count; i++)
                          Expanded(
                            child: _FloatingNavTab(
                              item: items[i],
                              selected: i == selectedIndex,
                              accentColor: accentColor,
                              inactiveColor: inactiveColor,
                              isCyber: isCyber,
                              onTap: () {
                                if (i != selectedIndex) {
                                  HapticFeedback.selectionClick();
                                }
                                onDestinationSelected(i);
                              },
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _CyberNavDockPainter extends CustomPainter {
  final Color cyan;
  final Color magenta;

  const _CyberNavDockPainter({
    required this.cyan,
    required this.magenta,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Top cyan telemetry edge highlight
    final edgePaint = Paint()
      ..shader = LinearGradient(
        colors: [
          cyan.withValues(alpha: 0.0),
          cyan.withValues(alpha: 0.72),
          magenta.withValues(alpha: 0.45),
          cyan.withValues(alpha: 0.72),
          cyan.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, 2))
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      Offset(28, 1.0),
      Offset(size.width - 28, 1.0),
      edgePaint,
    );

    // Subtle angled HUD corner ticks
    final tickPaint = Paint()
      ..color = cyan.withValues(alpha: 0.45)
      ..strokeWidth = 1.1;
    for (int i = 0; i < 4; i++) {
      final lx = 18.0 + i * 5.0;
      canvas.drawLine(Offset(lx, 3), Offset(lx - 3, 7), tickPaint);
      final rx = size.width - 18.0 - i * 5.0;
      canvas.drawLine(Offset(rx, 3), Offset(rx + 3, 7), tickPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CyberNavDockPainter oldDelegate) =>
      oldDelegate.cyan != cyan || oldDelegate.magenta != magenta;
}

class _FloatingNavTab extends StatelessWidget {
  final LiquidGlassNavItem item;
  final bool selected;
  final Color accentColor;
  final Color inactiveColor;
  final bool isCyber;
  final VoidCallback onTap;

  const _FloatingNavTab({
    required this.item,
    required this.selected,
    required this.accentColor,
    required this.inactiveColor,
    required this.isCyber,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? accentColor : inactiveColor;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: selected ? 1.08 : 1.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: Icon(
                selected ? item.selectedIcon : item.icon,
                color: fg,
                size: isCyber ? 22 : 24,
                shadows: isCyber && selected
                    ? [
                        Shadow(
                          color: accentColor.withValues(alpha: 0.65),
                          blurRadius: 10,
                        ),
                      ]
                    : null,
              ),
            ),
            const SizedBox(height: 2),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                fontSize: isCyber ? 10.5 : 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: fg,
                letterSpacing: isCyber ? 0.6 : 0.1,
              ),
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isCyber) ...[
              const SizedBox(height: 2),
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: selected ? 5 : 0,
                height: 3.5,
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: accentColor.withValues(alpha: 0.75),
                            blurRadius: 6,
                          ),
                        ]
                      : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
