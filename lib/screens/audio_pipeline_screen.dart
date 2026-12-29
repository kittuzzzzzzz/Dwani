import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/audio_pipeline.dart';
import '../services/loudness_normalization.dart';
import '../theme/dwani_theme.dart';
import '../widgets/aurora_glass.dart';

/// Settings -> Audio Pipeline: the whole signal chain in order, with
/// live controls for every stage that is real on this platform.
class AudioPipelineScreen extends StatelessWidget {
  const AudioPipelineScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final settings = context.watch<DwaniSettingsProvider>();
    final player = context.watch<DwaniPlayerProvider>();
    final androidEffects = AudioPipelineEffects.instance.isAndroidEffectsSupported;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Audio Pipeline'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Reset pipeline to defaults',
            icon: const Icon(Icons.restart_alt_rounded),
            onPressed: () async {
              await settings.resetAudioPipeline();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Audio pipeline reset to defaults'),
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          children: [
            Text(
              'Every song flows through these stages, top to bottom.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isDark ? Colors.white70 : null,
              ),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < audioPipelineStages.length; i++) ...[
              _StageCard(
                stage: audioPipelineStages[i],
                settings: settings,
                player: player,
                androidEffects: androidEffects,
              ),
              if (i < audioPipelineStages.length - 1)
                Center(
                  child: Icon(
                    Icons.arrow_downward_rounded,
                    size: 18,
                    color: glass.accentPrimary.withValues(alpha: 0.7),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  final AudioPipelineStage stage;
  final DwaniSettingsProvider settings;
  final DwaniPlayerProvider player;
  final bool androidEffects;

  const _StageCard({
    required this.stage,
    required this.settings,
    required this.player,
    required this.androidEffects,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final supported =
        stage.isSupported(defaultTargetPlatform, isWeb: kIsWeb);

    return AuroraGlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_iconFor(stage.id),
                  color: supported
                      ? glass.accentPrimary
                      : theme.disabledColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  stage.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : null,
                  ),
                ),
              ),
              _trailing(context, supported),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            supported ? stage.description : stage.unsupportedNote,
            style: theme.textTheme.bodySmall?.copyWith(
              color: isDark ? Colors.white60 : null,
            ),
          ),
          ..._controls(context, supported),
        ],
      ),
    );
  }

  IconData _iconFor(AudioPipelineStageId id) => switch (id) {
        AudioPipelineStageId.source => Icons.library_music_rounded,
        AudioPipelineStageId.normalization => Icons.balance_rounded,
        AudioPipelineStageId.equalizer => Icons.equalizer_rounded,
        AudioPipelineStageId.spatial => Icons.surround_sound_rounded,
        AudioPipelineStageId.loudnessEnhancer => Icons.volume_up_rounded,
        AudioPipelineStageId.crossfade => Icons.swap_horiz_rounded,
        AudioPipelineStageId.sleepFade => Icons.bedtime_rounded,
        AudioPipelineStageId.output => Icons.headphones_rounded,
      };

  Widget _trailing(BuildContext context, bool supported) {
    if (!supported) {
      return const Chip(
        label: Text('Unavailable'),
        visualDensity: VisualDensity.compact,
      );
    }
    final glass = DwaniGlassTheme.of(context);
    Switch toggle(bool value, ValueChanged<bool> onChanged) => Switch(
          value: value,
          activeThumbColor: Colors.white,
          activeTrackColor: glass.accentPrimary,
          onChanged: onChanged,
        );
    return switch (stage.id) {
      AudioPipelineStageId.normalization =>
        toggle(settings.normalizeVolumeEnabled,
            settings.setNormalizeVolumeEnabled),
      AudioPipelineStageId.equalizer =>
        toggle(settings.equalizerEnabled, settings.setEqualizerEnabled),
      AudioPipelineStageId.spatial =>
        toggle(settings.spatialEnabled, settings.setSpatialEnabled),
      AudioPipelineStageId.loudnessEnhancer => toggle(
          settings.loudnessEnhancerEnabled,
          settings.setLoudnessEnhancerEnabled),
      AudioPipelineStageId.crossfade => toggle(
          settings.automixEnabled, settings.setAutomixEnabled),
      _ => const SizedBox.shrink(),
    };
  }

  List<Widget> _controls(BuildContext context, bool supported) {
    if (!supported) return const [];
    final theme = Theme.of(context);
    switch (stage.id) {
      case AudioPipelineStageId.source:
        final song = player.currentSong;
        return [
          const SizedBox(height: 8),
          Text(
            song == null
                ? 'Nothing playing right now'
                : 'Now playing: ${song.title}',
            style: theme.textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ];
      case AudioPipelineStageId.normalization:
        final gain = player.normalizationGainDb;
        final loudness = player.currentLoudnessDb;
        return [
          const SizedBox(height: 10),
          Text(
            !settings.normalizeVolumeEnabled
                ? 'Off — songs play at original loudness'
                : loudness == null
                    ? 'Waiting for track loudness data'
                    : 'Current track: ${gain >= 0 ? '+' : ''}'
                        '${gain.toStringAsFixed(1)} dB applied',
            style: theme.textTheme.bodySmall,
          ),
          if (settings.normalizeVolumeEnabled) ...[
            const SizedBox(height: 10),
            SegmentedButton<LoudnessTarget>(
              segments: LoudnessTarget.values
                  .map((t) => ButtonSegment(value: t, label: Text(t.label)))
                  .toList(),
              selected: {settings.loudnessTarget},
              onSelectionChanged: (sel) =>
                  settings.setLoudnessTarget(sel.first),
            ),
          ],
        ];
      case AudioPipelineStageId.equalizer:
        final gains = settings.audioPipeline.effectiveCanonicalGainsDb;
        return [
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: EqPreset.values
                .map(
                  (preset) => ChoiceChip(
                    label: Text(preset.label),
                    visualDensity: VisualDensity.compact,
                    selected: settings.eqPreset == preset,
                    onSelected: (_) => settings.setEqPreset(preset),
                  ),
                )
                .toList(),
          ),
          if (settings.eqPreset == EqPreset.wide) ...[
            const SizedBox(height: 6),
            Text(
              'Wide is an EQ curve that feels broader — lifted lows '
              'and air, softer mids. For real spatial widening use '
              'the Spatial / 3D Audio stage below.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (settings.eqPreset == EqPreset.vocalReduce) ...[
            const SizedBox(height: 6),
            Text(
              'Karaoke vocal reduction is EQ-based: it cuts the vocal '
              'mids so the lead voice drops back. It is not true vocal '
              'removal — the voice stays audible in the mix.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 6),
          for (var i = 0; i < EqPreset.canonicalFrequencies.length; i++)
            Row(
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    _freqLabel(EqPreset.canonicalFrequencies[i]),
                    style: theme.textTheme.labelSmall,
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: gains[i].clamp(-12, 12),
                    min: -12,
                    max: 12,
                    divisions: 24,
                    label: '${gains[i].toStringAsFixed(0)} dB',
                    onChanged: (v) => settings.setCustomEqGain(i, v),
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${gains[i] >= 0 ? '+' : ''}${gains[i].toStringAsFixed(0)} dB',
                    style: theme.textTheme.labelSmall,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
        ];
      case AudioPipelineStageId.loudnessEnhancer:
        return [
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: settings.loudnessEnhancerGainDb,
                  min: 0,
                  max: 10,
                  divisions: 20,
                  label:
                      '+${settings.loudnessEnhancerGainDb.toStringAsFixed(1)} dB',
                  onChanged: settings.setLoudnessEnhancerGainDb,
                ),
              ),
              SizedBox(
                width: 52,
                child: Text(
                  '+${settings.loudnessEnhancerGainDb.toStringAsFixed(1)} dB',
                  style: theme.textTheme.labelSmall,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          Text(
            'Boost can distort at high volume — start low.',
            style: theme.textTheme.bodySmall,
          ),
        ];
      case AudioPipelineStageId.crossfade:
        return [
          const SizedBox(height: 8),
          Text(
            settings.automixEnabled
                ? 'Automix on — adaptive DJ-style blends'
                : settings.crossfadeDurationSeconds == 0
                    ? 'Off — tracks play back to back'
                    : 'Crossfade ${settings.crossfadeDurationSeconds}s between songs',
            style: theme.textTheme.bodySmall,
          ),
          Slider(
            value: settings.crossfadeDurationSeconds.toDouble(),
            min: 0,
            max: 12,
            divisions: 12,
            label: settings.crossfadeDurationSeconds == 0
                ? 'Off'
                : '${settings.crossfadeDurationSeconds}s',
            onChanged: (v) =>
                settings.setCrossfadeDurationSeconds(v.round()),
          ),
        ];
      case AudioPipelineStageId.sleepFade:
        return [
          const SizedBox(height: 8),
          Text(
            settings.sleepFadeSeconds == 0
                ? 'Off — sleep timer stops abruptly'
                : 'Fades out over the last ${settings.sleepFadeSeconds}s',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [0, 10, 30, 60]
                .map(
                  (seconds) => ChoiceChip(
                    label: Text(seconds == 0 ? 'Off' : '${seconds}s'),
                    visualDensity: VisualDensity.compact,
                    selected: settings.sleepFadeSeconds == seconds,
                    onSelected: (_) => settings.setSleepFadeSeconds(seconds),
                  ),
                )
                .toList(),
          ),
        ];
      case AudioPipelineStageId.output:
        return [
          const SizedBox(height: 8),
          Text(
            'Volume ${(player.volume * 100).round()}%',
            style: theme.textTheme.bodySmall,
          ),
        ];
      case AudioPipelineStageId.spatial:
        return [
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: settings.spatialStrengthPercent,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: '${settings.spatialStrengthPercent.round()}%',
                  onChanged: settings.setSpatialStrengthPercent,
                ),
              ),
              SizedBox(
                width: 52,
                child: Text(
                  '${settings.spatialStrengthPercent.round()}%',
                  style: theme.textTheme.labelSmall,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          ValueListenableBuilder<SpatialAudioStatus>(
            valueListenable: AudioPipelineEffects.instance.spatialStatus,
            builder: (context, status, _) {
              final text = switch (status) {
                SpatialAudioStatus.off =>
                  'Off — stereo plays as mixed. Strength applies '
                      'when you turn it on.',
                SpatialAudioStatus.pending =>
                  'On — attaches to the player session when a song '
                      'starts.',
                SpatialAudioStatus.active =>
                  'Active on the current player session. Works best '
                      'on headphones.',
                SpatialAudioStatus.unavailable =>
                  'This device or output does not support the '
                      'Virtualizer, so spatial is not applied. Try '
                      'headphones, or the Wide EQ preset.',
              };
              return Text(text, style: theme.textTheme.bodySmall);
            },
          ),
        ];
    }
  }

  String _freqLabel(double hz) =>
      hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)}k' : '${hz.round()}';
}
