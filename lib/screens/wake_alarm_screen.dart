import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../providers/live_radio_provider.dart';
import '../providers/wake_alarm_provider.dart';
import '../services/ai_dj.dart';
import '../services/live_radio.dart';
import '../services/wake_alarm.dart';

/// Wake-up alarm settings: time, repeat days, source (playlist /
/// liked / downloads / AI DJ mood / radio station), fade-in, snooze,
/// next-alarm display and the platform permission state.
class WakeAlarmScreen extends StatelessWidget {
  const WakeAlarmScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final alarm = context.watch<DwaniWakeAlarmProvider>();
    final config = alarm.config;
    final theme = Theme.of(context);

    Future<void> update(WakeAlarmConfig next) => alarm.updateConfig(next);

    return Scaffold(
      appBar: AppBar(title: const Text('Wake-up Alarm')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          if (config.enabled && alarm.nextAlarmLabel != null)
            Card(
              color: theme.colorScheme.primaryContainer,
              child: ListTile(
                leading: const Icon(Icons.alarm_rounded),
                title: Text(
                  'Next alarm: ${alarm.nextAlarmLabel}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${config.sourceLabel} · '
                  '${WakeAlarmLogic.repeatDaysLabel(config.repeatDays)}'
                  '${_exactnessNote(alarm)}',
                ),
              ),
            ),
          if (alarm.snoozedUntil != null)
            Card(
              child: ListTile(
                leading: const Icon(Icons.snooze_rounded),
                title: Text(
                  'Snoozed until '
                  '${WakeAlarmLogic.formatTime(alarm.snoozedUntil!.hour, alarm.snoozedUntil!.minute)}',
                ),
              ),
            ),
          SwitchListTile(
            title: const Text('Wake-up alarm'),
            subtitle: Text(
              config.enabled
                  ? 'On · ${WakeAlarmLogic.formatTime(config.hour, config.minute)} · ${WakeAlarmLogic.repeatDaysLabel(config.repeatDays)}'
                  : 'Off',
            ),
            value: config.enabled,
            onChanged: (value) =>
                unawaited(update(config.copyWith(enabled: value))),
          ),
          ListTile(
            leading: const Icon(Icons.schedule_rounded),
            title: const Text('Alarm time'),
            trailing: Text(
              WakeAlarmLogic.formatTime(config.hour, config.minute),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            onTap: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(
                  hour: config.hour,
                  minute: config.minute,
                ),
              );
              if (picked != null) {
                await update(
                  config.copyWith(hour: picked.hour, minute: picked.minute),
                );
              }
            },
          ),
          const SizedBox(height: 8),
          Text('Repeat', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            config.isRepeating
                ? WakeAlarmLogic.repeatDaysLabel(config.repeatDays)
                : 'Once — rings at the next ${WakeAlarmLogic.formatTime(config.hour, config.minute)}, then turns off',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (var day = 1; day <= 7; day++)
                FilterChip(
                  label: Text(WakeAlarmLogic.dayShortNames[day - 1]),
                  selected: config.repeatDays.contains(day),
                  onSelected: (selected) {
                    final days = {...config.repeatDays};
                    if (selected) {
                      days.add(day);
                    } else {
                      days.remove(day);
                    }
                    unawaited(update(config.copyWith(repeatDays: days)));
                  },
                ),
            ],
          ),
          const Divider(height: 32),
          Text('Wake up to', style: theme.textTheme.titleSmall),
          for (final type in WakeAlarmSourceType.values)
            ListTile(
              leading: Icon(
                config.sourceType == type
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: config.sourceType == type
                    ? theme.colorScheme.primary
                    : null,
              ),
              title: Text(type.label),
              subtitle: config.sourceType == type
                  ? Text(config.sourceLabel)
                  : null,
              onTap: () => unawaited(_selectSource(context, alarm, type)),
            ),
          const Divider(height: 32),
          Text('Fade-in volume', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            config.fadeInMinutes == 0
                ? 'Starts at full volume'
                : 'Ramps from silence to your volume over ${config.fadeInMinutes} min',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final minutes in WakeAlarmLogic.fadeInChoicesMinutes)
                ChoiceChip(
                  label: Text(minutes == 0 ? 'Off' : '$minutes min'),
                  selected: config.fadeInMinutes == minutes,
                  onSelected: (_) => unawaited(
                    update(config.copyWith(fadeInMinutes: minutes)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Snooze', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final minutes in WakeAlarmLogic.snoozeChoicesMinutes)
                ChoiceChip(
                  label: Text('$minutes min'),
                  selected: config.snoozeMinutes == minutes,
                  onSelected: (_) => unawaited(
                    update(config.copyWith(snoozeMinutes: minutes)),
                  ),
                ),
            ],
          ),
          const Divider(height: 32),
          _PlatformCard(alarm: alarm),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Preview alarm now'),
            onPressed: () => unawaited(alarm.testRing()),
          ),
          const SizedBox(height: 8),
          Text(
            'Preview rings immediately with your source and fade-in; '
            'it does not change the schedule. Your current queue is '
            'saved and restored when you snooze or dismiss, and an '
            'armed sleep timer still applies.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  String _exactnessNote(DwaniWakeAlarmProvider alarm) {
    final status = alarm.platformStatus;
    if (!alarm.platform.isAndroid) return '';
    if (status.scheduledExact == true) return ' · exact';
    if (status.exactAlarmGranted == false) {
      return ' · may ring a few minutes late (exact-alarm permission off)';
    }
    return '';
  }

  Future<void> _selectSource(
    BuildContext context,
    DwaniWakeAlarmProvider alarm,
    WakeAlarmSourceType type,
  ) async {
    final config = alarm.config;
    switch (type) {
      case WakeAlarmSourceType.liked:
      case WakeAlarmSourceType.downloads:
        await alarm.updateConfig(config.copyWith(sourceType: type));
      case WakeAlarmSourceType.playlist:
        final library = context.read<DwaniLibraryProvider>();
        if (library.playlists.isEmpty) {
          _showMessage(context, 'Create a playlist first, then pick it here.');
          return;
        }
        final picked = await showDialog<String>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: const Text('Wake up to playlist'),
            children: [
              for (final playlist in library.playlists)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(dialogContext).pop(playlist.id),
                  child: Text(
                    '${playlist.name} · ${playlist.songs.length} songs',
                  ),
                ),
            ],
          ),
        );
        if (picked == null || !context.mounted) return;
        final playlist = library.playlists
            .where((p) => p.id == picked)
            .firstOrNull;
        if (playlist == null) return;
        await alarm.updateConfig(
          config.copyWith(
            sourceType: type,
            playlistId: playlist.id,
            playlistName: playlist.name,
          ),
        );
      case WakeAlarmSourceType.aiDjMood:
        final picked = await showDialog<DjMood>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: const Text('AI DJ mood'),
            children: [
              for (final mood in DjMood.values)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(dialogContext).pop(mood),
                  child: Text('${mood.label} — ${mood.tagline}'),
                ),
            ],
          ),
        );
        if (picked == null) return;
        await alarm.updateConfig(
          config.copyWith(sourceType: type, moodKey: picked.name),
        );
      case WakeAlarmSourceType.radioStation:
        final radio = context.read<DwaniLiveRadioProvider>();
        final seen = <String>{};
        final stations = <RadioStation>[
          for (final station in [
            ...radio.favorites,
            ...radio.recents,
            ...curatedFallbackStations,
          ])
            if (seen.add(station.id)) station,
        ];
        final picked = await showDialog<RadioStation>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: const Text('Radio station'),
            children: [
              for (final station in stations)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(dialogContext).pop(station),
                  child: Text(station.name),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 8, 24, 4),
                child: Text('Favorite a station in Live Radio to add it here.'),
              ),
            ],
          ),
        );
        if (picked == null) return;
        await alarm.updateConfig(
          config.copyWith(
            sourceType: type,
            stationJson: picked.toJson(),
            stationName: picked.name,
          ),
        );
    }
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Permission state + honest per-platform limits.
class _PlatformCard extends StatelessWidget {
  const _PlatformCard({required this.alarm});

  final DwaniWakeAlarmProvider alarm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = alarm.platformStatus;
    final children = <Widget>[
      Text('How it rings here', style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
    ];

    if (alarm.platform.isAndroid) {
      children.addAll([
        const Text(
          'Android: the alarm fires even when Spotune is closed and '
          'shows full-screen over the lock screen. It reschedules '
          'itself after a reboot.',
        ),
        const SizedBox(height: 8),
        _PermissionRow(
          label: 'Exact alarm time',
          granted: status.exactAlarmGranted,
          grantedText: 'Allowed — rings on time',
          deniedText:
              'Not allowed — the alarm may ring a few minutes late. '
              'Allow "Alarms & reminders" for Spotune.',
          actionLabel: 'Open settings',
          onAction: () => unawaited(alarm.openExactAlarmSettings()),
        ),
        _PermissionRow(
          label: 'Notifications',
          granted: status.notificationGranted,
          grantedText: 'Allowed',
          deniedText:
              'Not allowed — you may not see the alarm if the '
              'full-screen ringing UI cannot show.',
          actionLabel: 'Allow',
          onAction: () => unawaited(alarm.requestNotificationPermission()),
        ),
        _PermissionRow(
          label: 'Full-screen ringing UI',
          granted: status.fullScreenIntentGranted,
          grantedText: 'Allowed',
          deniedText:
              'Not allowed — the alarm arrives as a notification '
              'instead of taking over the lock screen.',
          actionLabel: 'Open settings',
          onAction: () => unawaited(alarm.openFullScreenIntentSettings()),
        ),
      ]);
    } else if (alarm.platform.isIOS) {
      children.addAll([
        const Text(
          'iOS limit: Apple does not let Spotune start music at '
          'alarm time. You get a notification with Snooze/Dismiss; '
          'tap it to open Spotune and the music starts with fade-in.',
        ),
        const SizedBox(height: 8),
        _PermissionRow(
          label: 'Notifications',
          granted: status.notificationGranted,
          grantedText: 'Allowed',
          deniedText: 'Not allowed — the alarm cannot alert you.',
          actionLabel: 'Allow',
          onAction: () => unawaited(alarm.requestNotificationPermission()),
        ),
      ]);
    } else {
      children.add(
        const Text(
          '${kIsWeb ? 'Web' : 'Windows/desktop'} limit: there is no '
          'system alarm here, so the alarm only rings while Spotune '
          'is running. Keep Spotune open overnight, or use the '
          'Android app for a closed-app alarm.',
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.label,
    required this.granted,
    required this.grantedText,
    required this.deniedText,
    required this.actionLabel,
    required this.onAction,
  });

  final String label;
  final bool? granted;
  final String grantedText;
  final String deniedText;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    if (granted == null) return const SizedBox.shrink();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        granted! ? Icons.check_circle_rounded : Icons.error_outline_rounded,
        color: granted! ? Colors.green : Theme.of(context).colorScheme.error,
      ),
      title: Text(label),
      subtitle: Text(granted! ? grantedText : deniedText),
      trailing: granted!
          ? null
          : TextButton(onPressed: onAction, child: Text(actionLabel)),
    );
  }
}

/// Full-screen ringing UI shown over everything while the alarm is
/// ringing, with snooze (5/10 min) and dismiss.
class WakeAlarmRingingOverlay extends StatelessWidget {
  const WakeAlarmRingingOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final alarm = context.watch<DwaniWakeAlarmProvider>();
    if (!alarm.isRinging) return const SizedBox.shrink();
    final player = context.watch<DwaniPlayerProvider>();
    final config = alarm.config;
    final since = alarm.ringingSince ?? DateTime.now();
    final song = player.currentSong;

    return Material(
      color: Colors.black,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1A2340), Color(0xFF000000)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.alarm_rounded, color: Colors.white, size: 56),
                const SizedBox(height: 16),
                Text(
                  WakeAlarmLogic.formatTime(since.hour, since.minute),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 56,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Wake up · ${config.sourceLabel}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 16,
                  ),
                ),
                if (song != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    song.artistText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                    ),
                  ),
                ],
                if (alarm.ringingError != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    alarm.ringingError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.amber),
                  ),
                ],
                const SizedBox(height: 40),
                Row(
                  children: [
                    for (final minutes
                        in WakeAlarmLogic.snoozeChoicesMinutes) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.snooze_rounded),
                          label: Text('Snooze $minutes min'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: minutes == config.snoozeMinutes
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.4),
                              width: minutes == config.snoozeMinutes ? 2 : 1,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          onPressed: () => unawaited(alarm.snooze(minutes)),
                        ),
                      ),
                      if (minutes != WakeAlarmLogic.snoozeChoicesMinutes.last)
                        const SizedBox(width: 12),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.alarm_off_rounded),
                    label: const Text('Dismiss'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      textStyle: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: () => unawaited(alarm.dismiss()),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
