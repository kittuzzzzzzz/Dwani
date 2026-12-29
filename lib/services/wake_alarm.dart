import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ai_dj.dart';
import 'live_radio.dart';

/// What the wake-up alarm plays when it fires.
enum WakeAlarmSourceType {
  playlist('Playlist'),
  liked('Liked Songs'),
  downloads('Downloads'),
  aiDjMood('AI DJ mood'),
  radioStation('Radio station');

  final String label;
  const WakeAlarmSourceType(this.label);

  static WakeAlarmSourceType fromKey(String? key) {
    for (final t in values) {
      if (t.name == key) return t;
    }
    return WakeAlarmSourceType.liked;
  }
}

/// Persisted wake-up alarm configuration (single alarm, like a bedside
/// clock — repeat days cover the weekly pattern).
///
/// [repeatDays] uses Dart weekday numbers (1 = Monday … 7 = Sunday).
/// An empty set means a one-time alarm at the next occurrence of the
/// time; it disables itself after firing.
class WakeAlarmConfig {
  final bool enabled;
  final int hour; // 0..23 local
  final int minute; // 0..59
  final Set<int> repeatDays;
  final WakeAlarmSourceType sourceType;

  /// Local playlist id/name when [sourceType] is playlist. The name is
  /// cached so the UI can label the source even before the library
  /// loads; playback always resolves by id.
  final String? playlistId;
  final String? playlistName;

  /// [DjMood.name] when [sourceType] is aiDjMood.
  final String? moodKey;

  /// Serialized [RadioStation] when [sourceType] is radioStation, so
  /// the station can play even if it is no longer a favorite/recent.
  final Map<String, dynamic>? stationJson;
  final String? stationName;

  /// Minutes over which playback volume ramps from silence to the
  /// user's volume. 0 = full volume immediately.
  final int fadeInMinutes;

  /// Default snooze length offered first in the ringing UI (5 or 10).
  final int snoozeMinutes;

  const WakeAlarmConfig({
    this.enabled = false,
    this.hour = 7,
    this.minute = 0,
    this.repeatDays = const {},
    this.sourceType = WakeAlarmSourceType.liked,
    this.playlistId,
    this.playlistName,
    this.moodKey,
    this.stationJson,
    this.stationName,
    this.fadeInMinutes = 5,
    this.snoozeMinutes = 5,
  });

  bool get isRepeating => repeatDays.isNotEmpty;

  DjMood? get mood => DjMood.fromKey(moodKey);

  RadioStation? get station {
    final json = stationJson;
    if (json == null) return null;
    try {
      final station = RadioStation.fromJson(json);
      return station.streamUrls.isEmpty ? null : station;
    } catch (_) {
      return null;
    }
  }

  /// Human label for the chosen source, e.g. "AI DJ · Happy".
  String get sourceLabel => switch (sourceType) {
    WakeAlarmSourceType.playlist =>
      playlistName == null || playlistName!.isEmpty
          ? 'Playlist'
          : 'Playlist · $playlistName',
    WakeAlarmSourceType.liked => 'Liked Songs',
    WakeAlarmSourceType.downloads => 'Downloads',
    WakeAlarmSourceType.aiDjMood => 'AI DJ · ${mood?.label ?? 'Mood'}',
    WakeAlarmSourceType.radioStation =>
      stationName == null || stationName!.isEmpty
          ? 'Radio station'
          : 'Radio · $stationName',
  };

  WakeAlarmConfig copyWith({
    bool? enabled,
    int? hour,
    int? minute,
    Set<int>? repeatDays,
    WakeAlarmSourceType? sourceType,
    String? playlistId,
    String? playlistName,
    String? moodKey,
    Map<String, dynamic>? stationJson,
    String? stationName,
    int? fadeInMinutes,
    int? snoozeMinutes,
  }) {
    return WakeAlarmConfig(
      enabled: enabled ?? this.enabled,
      hour: (hour ?? this.hour).clamp(0, 23),
      minute: (minute ?? this.minute).clamp(0, 59),
      repeatDays: repeatDays ?? this.repeatDays,
      sourceType: sourceType ?? this.sourceType,
      playlistId: playlistId ?? this.playlistId,
      playlistName: playlistName ?? this.playlistName,
      moodKey: moodKey ?? this.moodKey,
      stationJson: stationJson ?? this.stationJson,
      stationName: stationName ?? this.stationName,
      fadeInMinutes: (fadeInMinutes ?? this.fadeInMinutes).clamp(0, 30),
      snoozeMinutes: (snoozeMinutes ?? this.snoozeMinutes) == 10 ? 10 : 5,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'hour': hour,
    'minute': minute,
    'repeatDays': repeatDays.toList()..sort(),
    'sourceType': sourceType.name,
    'playlistId': playlistId,
    'playlistName': playlistName,
    'moodKey': moodKey,
    'stationJson': stationJson,
    'stationName': stationName,
    'fadeInMinutes': fadeInMinutes,
    'snoozeMinutes': snoozeMinutes,
  };

  factory WakeAlarmConfig.fromJson(Map<String, dynamic> json) {
    int intOf(Object? v, int fallback) =>
        v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
    final days = <int>{};
    final rawDays = json['repeatDays'];
    if (rawDays is List) {
      for (final d in rawDays) {
        final day = intOf(d, 0);
        if (day >= 1 && day <= 7) days.add(day);
      }
    }
    final rawStation = json['stationJson'];
    return WakeAlarmConfig(
      enabled: json['enabled'] == true,
      hour: intOf(json['hour'], 7).clamp(0, 23),
      minute: intOf(json['minute'], 0).clamp(0, 59),
      repeatDays: days,
      sourceType: WakeAlarmSourceType.fromKey(json['sourceType'] as String?),
      playlistId: json['playlistId'] as String?,
      playlistName: json['playlistName'] as String?,
      moodKey: json['moodKey'] as String?,
      stationJson: rawStation is Map
          ? rawStation.cast<String, dynamic>()
          : null,
      stationName: json['stationName'] as String?,
      fadeInMinutes: intOf(json['fadeInMinutes'], 5).clamp(0, 30),
      snoozeMinutes: intOf(json['snoozeMinutes'], 5) == 10 ? 10 : 5,
    );
  }

  String encode() => jsonEncode(toJson());

  static WakeAlarmConfig decode(String? raw) {
    if (raw == null || raw.isEmpty) return const WakeAlarmConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return WakeAlarmConfig.fromJson(decoded.cast<String, dynamic>());
      }
    } catch (_) {
      // Corrupt alarm prefs must never break startup; fall back to a
      // disabled default rather than guessing a wake time.
    }
    return const WakeAlarmConfig();
  }
}

/// Pure wake-alarm scheduling / fade decisions, kept separate from the
/// provider and platform code so they can be unit-tested. The Android
/// scheduler mirrors [nextOccurrence] in Kotlin so a repeating alarm
/// can re-arm itself after firing or rebooting without the app opening;
/// keep the two in step.
abstract final class WakeAlarmLogic {
  static const List<int> fadeInChoicesMinutes = [0, 1, 2, 5, 10, 15, 20, 30];
  static const List<int> snoozeChoicesMinutes = [5, 10];
  static const List<String> dayShortNames = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  /// The next time the alarm should fire strictly after [now], or null
  /// when disabled. One-time alarms (no repeat days) fire at the next
  /// occurrence of the time of day, today if it is still ahead.
  static DateTime? nextOccurrence(WakeAlarmConfig config, DateTime now) {
    if (!config.enabled) return null;
    for (var offset = 0; offset <= 8; offset++) {
      final day = DateTime(now.year, now.month, now.day + offset);
      if (config.isRepeating && !config.repeatDays.contains(day.weekday)) {
        continue;
      }
      final candidate = DateTime(
        day.year,
        day.month,
        day.day,
        config.hour,
        config.minute,
      );
      if (candidate.isAfter(now)) return candidate;
    }
    return null;
  }

  /// Gain multiplier (0..1) for the fade-in, [elapsed] into a fade of
  /// [fadeDuration]. Raised-cosine, mirroring the sleep-timer fade-out
  /// curve so the two compose smoothly. A zero fade is full volume.
  static double fadeInGain({
    required Duration elapsed,
    required Duration fadeDuration,
  }) {
    if (fadeDuration <= Duration.zero) return 1.0;
    if (elapsed <= Duration.zero) return 0.0;
    if (elapsed >= fadeDuration) return 1.0;
    final progress = (elapsed.inMilliseconds / fadeDuration.inMilliseconds)
        .clamp(0.0, 1.0);
    return 0.5 * (1.0 - cos(pi * progress));
  }

  static String formatTime(int hour, int minute) {
    final h12 = hour % 12 == 0 ? 12 : hour % 12;
    final mm = minute.toString().padLeft(2, '0');
    return '$h12:$mm ${hour < 12 ? 'AM' : 'PM'}';
  }

  static String repeatDaysLabel(Set<int> repeatDays) {
    if (repeatDays.isEmpty) return 'Once';
    if (repeatDays.length == 7) return 'Every day';
    if (repeatDays.length == 5 &&
        repeatDays.containsAll(const [1, 2, 3, 4, 5])) {
      return 'Weekdays';
    }
    if (repeatDays.length == 2 && repeatDays.containsAll(const [6, 7])) {
      return 'Weekends';
    }
    final sorted = repeatDays.toList()..sort();
    return sorted.map((d) => dayShortNames[d - 1]).join(' · ');
  }

  /// "Tomorrow · 6:30 AM (in 7 h 12 min)" style next-alarm label.
  static String describeNext(DateTime next, DateTime now) {
    final time = formatTime(next.hour, next.minute);
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(next.year, next.month, next.day);
    final dayDiff = day.difference(today).inDays;
    final dayLabel = switch (dayDiff) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => dayShortNames[next.weekday - 1],
    };
    final diff = next.difference(now);
    final String inLabel;
    if (diff.inMinutes < 1) {
      inLabel = 'in under a minute';
    } else if (diff.inHours < 1) {
      inLabel = 'in ${diff.inMinutes} min';
    } else if (diff.inDays < 1) {
      final mins = diff.inMinutes % 60;
      inLabel = mins == 0
          ? 'in ${diff.inHours} h'
          : 'in ${diff.inHours} h $mins min';
    } else {
      final hours = diff.inHours % 24;
      inLabel = hours == 0
          ? 'in ${diff.inDays} d'
          : 'in ${diff.inDays} d $hours h';
    }
    return '$dayLabel · $time ($inLabel)';
  }
}

/// What the native side can actually do on this device. Null fields
/// mean "not applicable on this platform" (e.g. exact-alarm permission
/// only exists on Android 12+).
class WakeAlarmPlatformStatus {
  /// A native scheduler exists (Android AlarmManager / iOS local
  /// notifications). False on Windows/desktop, where the alarm only
  /// fires while Spotune is running.
  final bool supported;
  final bool? exactAlarmGranted;
  final bool? notificationGranted;
  final bool? fullScreenIntentGranted;

  /// Whether the currently armed native alarm is exact (Android).
  final bool? scheduledExact;
  final int? sdkInt;

  const WakeAlarmPlatformStatus({
    this.supported = false,
    this.exactAlarmGranted,
    this.notificationGranted,
    this.fullScreenIntentGranted,
    this.scheduledExact,
    this.sdkInt,
  });

  factory WakeAlarmPlatformStatus.fromMap(Map<dynamic, dynamic> map) {
    bool? boolOf(String key) => map[key] is bool ? map[key] as bool : null;
    return WakeAlarmPlatformStatus(
      supported: map['supported'] == true,
      exactAlarmGranted: boolOf('exactAlarmGranted'),
      notificationGranted: boolOf('notificationGranted'),
      fullScreenIntentGranted: boolOf('fullScreenIntentGranted'),
      scheduledExact: boolOf('scheduledExact'),
      sdkInt: map['sdkInt'] is num ? (map['sdkInt'] as num).toInt() : null,
    );
  }
}

/// A native alarm firing that the Dart side has not handled yet —
/// e.g. the alarm fired while the app was closed and the user opened
/// Spotune from the notification, or snoozed/dismissed from the
/// notification actions before opening the app.
class WakeAlarmPendingEvent {
  /// 'fire' | 'snooze' | 'dismiss'
  final String action;
  final int triggerAtMs;
  final int firedAtMs;
  final int snoozeMinutes;

  /// Absolute snooze trigger when snoozed from the notification, so
  /// opening the app later does not push the snooze out again.
  final int snoozeUntilMs;

  const WakeAlarmPendingEvent({
    required this.action,
    required this.triggerAtMs,
    required this.firedAtMs,
    this.snoozeMinutes = 5,
    this.snoozeUntilMs = 0,
  });

  factory WakeAlarmPendingEvent.fromMap(Map<dynamic, dynamic> map) {
    int intOf(String key) => map[key] is num ? (map[key] as num).toInt() : 0;
    return WakeAlarmPendingEvent(
      action: map['action'] as String? ?? 'fire',
      triggerAtMs: intOf('triggerAtMs'),
      firedAtMs: intOf('firedAtMs'),
      snoozeMinutes: intOf('snoozeMinutes') == 10 ? 10 : 5,
      snoozeUntilMs: intOf('snoozeUntilMs'),
    );
  }
}

/// Method-channel bridge to the native schedulers.
///
/// Android: AlarmManager exact alarm (SCHEDULE_EXACT_ALARM, inexact
/// fallback) + full-screen-intent notification + boot receiver, all
/// in `WakeAlarm.kt`. The native side persists the schedule spec so
/// it can re-arm repeats and snoozes without Dart.
/// iOS: UNUserNotificationCenter calendar notifications only — iOS
/// does not let a third-party app start music at alarm time, so the
/// notification wakes the user and playback starts when they open
/// Spotune. The UI labels this honestly.
/// Windows/other: no native scheduler; the provider's in-app timer
/// fires only while Spotune is running.
class WakeAlarmPlatform {
  WakeAlarmPlatform({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('com.music.dwani.dwani_music/wake_alarm');

  final MethodChannel _channel;

  /// Set by the provider; called when the native side delivers a
  /// firing to the already-running app.
  void Function(WakeAlarmPendingEvent event)? onAlarmEvent;

  bool get _isNativePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  void attach() {
    if (!_isNativePlatform) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onAlarmEvent' && call.arguments is Map) {
        onAlarmEvent?.call(
          WakeAlarmPendingEvent.fromMap(call.arguments as Map),
        );
      }
      return null;
    });
  }

  void detach() {
    if (!_isNativePlatform) return;
    _channel.setMethodCallHandler(null);
  }

  Future<WakeAlarmPlatformStatus> status() async {
    if (!_isNativePlatform) return const WakeAlarmPlatformStatus();
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>('status');
      if (map == null) return const WakeAlarmPlatformStatus();
      return WakeAlarmPlatformStatus.fromMap(map);
    } catch (_) {
      return const WakeAlarmPlatformStatus();
    }
  }

  /// Arms (or re-arms) the native alarm from [config]. The native
  /// side computes the next occurrence itself so boot/repeat handling
  /// matches even if Dart's clock view differs.
  Future<WakeAlarmPlatformStatus> schedule(WakeAlarmConfig config) async {
    if (!_isNativePlatform) return const WakeAlarmPlatformStatus();
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>('schedule', {
        'enabled': config.enabled,
        'hour': config.hour,
        'minute': config.minute,
        'repeatDays': config.repeatDays.toList(),
        'snoozeMinutes': config.snoozeMinutes,
        // Used by iOS for the one-time calendar trigger; Android
        // computes occurrences natively from the spec.
        'nextTriggerAtMs':
            WakeAlarmLogic.nextOccurrence(
              config,
              DateTime.now(),
            )?.millisecondsSinceEpoch ??
            0,
        'title': 'Wake up',
        'body':
            '${WakeAlarmLogic.formatTime(config.hour, config.minute)} · ${config.sourceLabel}',
      });
      if (map == null) return const WakeAlarmPlatformStatus();
      return WakeAlarmPlatformStatus.fromMap(map);
    } catch (_) {
      return const WakeAlarmPlatformStatus();
    }
  }

  Future<void> cancel() async {
    if (!_isNativePlatform) return;
    try {
      await _channel.invokeMethod<void>('cancel');
    } catch (_) {}
  }

  /// Schedules a one-off snooze trigger [minutes] from now, keeping
  /// the repeating schedule intact for after the snooze fires.
  Future<void> snooze(int minutes) async {
    if (!_isNativePlatform) return;
    try {
      await _channel.invokeMethod<void>('snooze', {'minutes': minutes});
    } catch (_) {}
  }

  /// Tells the native side Dart already handled the firing for
  /// [triggerAtMs] (in-app timer beat a delayed inexact alarm), so it
  /// must not post a late notification for the same trigger.
  Future<void> acknowledge(int triggerAtMs) async {
    if (!_isNativePlatform) return;
    try {
      await _channel.invokeMethod<void>('acknowledge', {
        'triggerAtMs': triggerAtMs,
      });
    } catch (_) {}
  }

  /// Returns and clears any unhandled native firing/action.
  Future<WakeAlarmPendingEvent?> consumePending() async {
    if (!_isNativePlatform) return null;
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>(
        'consumePending',
      );
      if (map == null || map.isEmpty) return null;
      return WakeAlarmPendingEvent.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  Future<bool> requestNotificationPermission() async {
    if (!_isNativePlatform) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openExactAlarmSettings() =>
      _openSettings('openExactAlarmSettings');

  Future<bool> openNotificationSettings() =>
      _openSettings('openNotificationSettings');

  Future<bool> openFullScreenIntentSettings() =>
      _openSettings('openFullScreenIntentSettings');

  Future<bool> _openSettings(String method) async {
    if (!_isNativePlatform) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } catch (_) {
      return false;
    }
  }
}
