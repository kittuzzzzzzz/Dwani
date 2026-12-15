import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/crystal_clear_audio_service.dart';
import '../theme/dwani_theme.dart';

Future<void> showCrystalClearAudioSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const CrystalClearAudioSheet(),
  );
}

class CrystalClearAudioSheet extends StatelessWidget {
  const CrystalClearAudioSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = context.watch<DwaniSettingsProvider>();
    final enabled = settings.crystalClearEnabled;
    final preset = settings.crystalClearPreset;
    final clarityLevel = settings.crystalClearLevel;
    final deMud = settings.crystalClearDeMud;
    final status = settings.crystalClearStatus;
    final bypassedByBitPerfect = settings.losslessDirectMode;

    final effectiveGains = CrystalClearAudioService.computeEffectiveBandGains(
      preset: preset,
      clarityLevel: clarityLevel,
      deMudEnabled: deMud,
    );

    const accent = Color(0xFF4ADE80);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: enabled && !bypassedByBitPerfect
                          ? [accent, const Color(0xFF00E5FF)]
                          : [
                              theme.colorScheme.surfaceContainerHighest,
                              theme.colorScheme.surfaceContainerHighest,
                            ],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    color: enabled && !bypassedByBitPerfect
                        ? Colors.black
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Crystal Clear Audio Service',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        bypassedByBitPerfect
                            ? 'Paused while Bit-Perfect Direct Path is active'
                            : enabled
                                ? status.engineName
                                : 'Bypassed — untouched audio output',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: bypassedByBitPerfect
                              ? Colors.amberAccent
                              : (enabled && status.active)
                                  ? accent
                                  : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: enabled,
                  activeThumbColor: accent,
                  onChanged: (val) => settings.setCrystalClearEnabled(val),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 7-Band Acoustic Clarity Curve Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: theme.brightness == Brightness.dark
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white.withValues(alpha: 0.08),
                          Colors.white.withValues(alpha: 0.03),
                        ],
                      )
                    : null,
                color:
                    theme.brightness == Brightness.dark ? null : theme.cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: theme.brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: 0.14)
                      : theme.colorScheme.outline.withValues(alpha: 0.14),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '7-Band Clarity Response',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (enabled && status.limiterActive && !bypassedByBitPerfect)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'ANTI-CLIP LIMITER',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(
                      CrystalClearAudioService.bandFrequenciesHz.length,
                      (idx) {
                        final hz =
                            CrystalClearAudioService.bandFrequenciesHz[idx];
                        final db = enabled ? effectiveGains[idx] : 0.0;
                        final label = hz >= 1000
                            ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}k'
                            : '$hz';
                        final normalized = ((db + 6.0) / 12.0).clamp(0.08, 1.0);
                        return Column(
                          children: [
                            Text(
                              '${db >= 0 ? '+' : ''}${db.toStringAsFixed(1)}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: enabled
                                    ? (db < 0
                                        ? Colors.orangeAccent
                                        : accent)
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              width: 14,
                              height: 54,
                              alignment: Alignment.bottomCenter,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: FractionallySizedBox(
                                heightFactor: normalized,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: enabled
                                        ? (db < 0
                                            ? Colors.orangeAccent
                                            : accent)
                                        : theme.colorScheme.onSurfaceVariant
                                            .withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              label,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Preset Selection
            Text(
              'Clarity Profile',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: CrystalClearPreset.values.map((p) {
                return ChoiceChip(
                  label: Text(p.label),
                  selected: preset == p,
                  onSelected: enabled
                      ? (_) => settings.setCrystalClearPreset(p)
                      : null,
                );
              }).toList(),
            ),
            const SizedBox(height: 6),
            Text(
              preset.description,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),

            // Clarity Intensity Slider
            Row(
              children: [
                Text(
                  'Clarity Boost',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  '${(clarityLevel * 100).round()}%',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: DwaniColors.seed,
                  ),
                ),
              ],
            ),
            Slider(
              value: clarityLevel,
              min: 0.0,
              max: 1.0,
              divisions: 10,
              activeColor: accent,
              onChanged: enabled
                  ? (val) => settings.setCrystalClearLevel(val)
                  : null,
            ),

            // De-Mud & Limiter Switch
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'De-Mud & Anti-Clipping Limiter',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Cuts 150 Hz mud and caps peaks at -0.8 dB to prevent distortion',
              ),
              value: deMud,
              activeThumbColor: accent,
              onChanged:
                  enabled ? (val) => settings.setCrystalClearDeMud(val) : null,
            ),
          ],
        ),
      ),
    );
  }
}
