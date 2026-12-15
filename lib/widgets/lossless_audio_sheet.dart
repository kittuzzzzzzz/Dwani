import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/lossless_audio_service.dart';
import '../theme/dwani_theme.dart';

Future<void> showLosslessAudioSheet(BuildContext context) {
  context.read<DwaniSettingsProvider>().refreshOutputCapabilities();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const LosslessAudioSheet(),
  );
}

class LosslessAudioSheet extends StatelessWidget {
  const LosslessAudioSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = context.watch<DwaniSettingsProvider>();
    final player = context.watch<DwaniPlayerProvider>();
    final output = settings.outputCapabilities;
    final specs = player.currentAudioSpecs;
    final direct = settings.losslessDirectMode;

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
                      colors: direct || (specs?.isLossless ?? false)
                          ? [const Color(0xFF00E5FF), DwaniColors.seed]
                          : [
                              theme.colorScheme.surfaceContainerHighest,
                              theme.colorScheme.surfaceContainerHighest,
                            ],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.high_quality_rounded,
                    color: direct || (specs?.isLossless ?? false)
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
                        'Lossless Audio Service',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        direct
                            ? 'Bit-Perfect Direct Path active (DSP bypassed)'
                            : 'Hi-Res stream routing & lossless DAC engine',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: direct
                              ? const Color(0xFF00E5FF)
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Output DAC / Route Card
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
                      Icon(
                        output.deviceType == 'usb_dac'
                            ? Icons.usb_rounded
                            : output.deviceType == 'wired'
                                ? Icons.headphones_rounded
                                : output.deviceType == 'bluetooth'
                                    ? Icons.bluetooth_audio_rounded
                                    : Icons.speaker_rounded,
                        size: 18,
                        color: const Color(0xFF00E5FF),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${output.deviceName} • ${output.formattedMaxSpec}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (output.bitPerfectSupported || output.bitPerfectActive)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF00E5FF).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            output.bitPerfectActive ? 'BIT-PERFECT' : 'USB DAC READY',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF00E5FF),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (specs != null) ...[
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    const SizedBox(height: 8),
                    Text(
                      specs.sourceLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      specs.detailSummary,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: DwaniColors.seed,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Bit-Perfect Direct Mode Switch
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Bit-Perfect Direct Path',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                output.bitPerfectSupported
                    ? 'Routes native sample rate directly to DAC (Android 14+ mixer)'
                    : 'Bypasses EQ & DSP coloration for untouched audio output',
              ),
              value: direct,
              activeThumbColor: const Color(0xFF00E5FF),
              onChanged: (val) => settings.setLosslessDirectMode(
                val,
                sampleRateHz: specs?.sampleRateHz,
              ),
            ),
            const SizedBox(height: 10),

            // Stream Quality Tier
            Text(
              'Streaming Audio Quality',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: AudioQualityTier.values.map((tier) {
                final selected = settings.audioQuality == tier;
                return ChoiceChip(
                  label: Text(tier.label),
                  selected: selected,
                  onSelected: (_) => settings.setAudioQuality(tier),
                );
              }).toList(),
            ),
            const SizedBox(height: 6),
            Text(
              settings.audioQuality.description,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),

            // Play Local Lossless Audio File (FLAC / WAV / ALAC)
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final messenger = ScaffoldMessenger.of(context);
                  final track = await player.playLocalLosslessFile();
                  if (track != null) {
                    navigator.pop();
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          'Playing ${track.specs.shortBadge}: ${track.title}',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.audio_file_rounded),
                label: const Text('Play Local Lossless File (FLAC / WAV / ALAC)'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
