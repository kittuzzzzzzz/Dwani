import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/wake_alarm.dart';
import 'dwani_provider.dart';

/// Owns the wake-up alarm: persisted config, native scheduling,
/// in-app backup timer, ringing/snooze/dismiss state.
///
/// Scheduling is belt-and-braces:
/// - Android: native AlarmManager exact alarm (inexact fallback when
///   the exact-alarm permission is denied) fires a full-screen
///   notification even when Spotune is closed; the native side also
///   re-arms repeats/snoozes and reschedules after reboot.
/// - iOS: a local notification fires; music starts when the user
///   opens Spotune (iOS does not allow third-party apps to start
///   playback at alarm time — the UI says so).
/// - Windows/desktop: no native scheduler; the in-app timer fires
///   only while Spotune is running (also labelled in the UI).
/// - Everywhere: an in-app timer for the same trigger covers the
///   app-already-open case (and a delayed inexact Android alarm).
///   Firings are de-duplicated by trigger timestamp.
class DwaniWakeAlarmProvider extends ChangeNotifier
    with WidgetsBindingObserver {
  DwaniWakeAlarmProvider({required this.player, WakeAlarmPlatform? platform})
    : platform = platform ?? WakeAlarmPlatform() {
    this.platform.onAlarmEvent = _handleNativeEvent;
    this.platform.attach();
    WidgetsBinding.instance.addObserver(this);
  }

  final DwaniPlayerProvider player;
  final WakeAlarmPlatform platform;

  static const _keyConfig = 'dwani_wake_alarm_config';

  WakeAlarmConfig _config = const WakeAlarmConfig();
  WakeAlarmPlatformStatus _status = const WakeAlarmPlatformStatus();
  bool _loaded = false;
  bool _disposed = false;

  bool _isRinging = false;
  bool _ringingIsTest = false;
  DateTime? _ringingSince;
  String? _ringingError;
  DateTime? _snoozedUntil;
  Timer? _inAppTimer;
  int _lastHandledTriggerMs = 0;

  /// Test clock override, mirroring the player provider's.
  @visibleForTesting
  DateTime Function()? debugNowOverride;

  DateTime _now() => debugNowOverride?.call() ?? DateTime.now();

  WakeAlarmConfig get config => _config;
  WakeAlarmPlatformStatus get platformStatus => _status;
  bool get isRinging => _isRinging;
  DateTime? get ringingSince => _ringingSince;

  /// Why alarm playback could not start, when it couldn't. The
  /// ringing UI still shows so the alarm is never silent-by-accident
  /// without explanation.
  String? get ringingError => _ringingError;
  DateTime? get snoozedUntil => _snoozedUntil;

  /// Next scheduled firing (snooze wins while snoozed), for display.
  DateTime? get nextAlarm {
    final snoozed = _snoozedUntil;
    if (snoozed != null && snoozed.isAfter(_now())) return snoozed;
    return WakeAlarmLogic.nextOccurrence(_config, _now());
  }

  String? get nextAlarmLabel {
    final next = nextAlarm;
    if (next == null) return null;
    final label = WakeAlarmLogic.describeNext(next, _now());
    return _snoozedUntil != null && _snoozedUntil!.isAfter(_now())
        ? 'Snoozed · $label'
        : label;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _config = WakeAlarmConfig.decode(prefs.getString(_keyConfig));
    } catch (_) {
      // Corrupt prefs: stay with the disabled default.
    }
    notifyListeners();
    // A firing that happened while the app was closed (or a
    // snooze/dismiss tapped on the notification) is handled before
    // re-arming, so we never schedule over a pending ring.
    final pending = await platform.consumePending();
    if (pending != null) {
      await _handlePending(pending);
    }
    await _reschedule();
    await refreshStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_loaded) return;
    // Returning from system settings (exact alarm / notifications /
    // full-screen intent) or from the alarm notification: refresh
    // permission state and pick up any pending firing.
    unawaited(() async {
      final pending = await platform.consumePending();
      if (pending != null) await _handlePending(pending);
      await refreshStatus();
      // Exact-alarm permission may have just been granted: re-arm so
      // the native alarm upgrades from inexact to exact.
      if (_config.enabled && !_isRinging) await _reschedule();
    }());
  }

  Future<void> refreshStatus() async {
    _status = await platform.status();
    notifyListeners();
  }

  /// Persists [config] and re-arms native + in-app scheduling.
  /// Enabling also requests the notification permission (Android 13+ /
  /// iOS) because the alarm notification is the wake-up surface when
  /// the app is closed.
  Future<void> updateConfig(WakeAlarmConfig config) async {
    final wasEnabled = _config.enabled;
    _config = config;
    _snoozedUntil = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyConfig, config.encode());
    } catch (_) {}
    if (config.enabled && !wasEnabled) {
      await platform.requestNotificationPermission();
    }
    await _reschedule();
    await refreshStatus();
  }

  Future<void> _reschedule() async {
    _inAppTimer?.cancel();
    _inAppTimer = null;
    if (!_config.enabled) {
      await platform.cancel();
      notifyListeners();
      return;
    }
    _status = await platform.schedule(_config);
    final next = WakeAlarmLogic.nextOccurrence(_config, _now());
    if (next != null) _armInAppTimer(next);
    notifyListeners();
  }

  void _armInAppTimer(DateTime trigger) {
    _inAppTimer?.cancel();
    final delay = trigger.difference(_now());
    if (delay <= Duration.zero) return;
    _inAppTimer = Timer(delay, () {
      unawaited(_handleFire(trigger.millisecondsSinceEpoch));
    });
  }

  void _handleNativeEvent(WakeAlarmPendingEvent event) {
    unawaited(_handlePending(event));
  }

  Future<void> _handlePending(WakeAlarmPendingEvent event) async {
    switch (event.action) {
      case 'snooze':
        // Snoozed from the notification before the app opened; the
        // native side already armed the snooze trigger.
        if (_isRinging) {
          await snooze(event.snoozeMinutes, fromNotification: true);
        } else {
          final until = event.snoozeUntilMs > 0
              ? DateTime.fromMillisecondsSinceEpoch(event.snoozeUntilMs)
              : _now().add(Duration(minutes: event.snoozeMinutes));
          _snoozedUntil = until;
          if (until.isAfter(_now())) _armInAppTimer(until);
          notifyListeners();
        }
      case 'dismiss':
        if (_isRinging) {
          await dismiss(fromNotification: true);
        } else {
          _snoozedUntil = null;
          if (!_config.isRepeating && _config.enabled) {
            await updateConfig(_config.copyWith(enabled: false));
          } else {
            await _reschedule();
          }
        }
      default: // 'fire'
        await _handleFire(event.triggerAtMs);
    }
  }

  Future<void> _handleFire(int triggerAtMs) async {
    if (_disposed) return;
    // De-dupe native vs in-app timer for the same trigger, and ignore
    // stale firings (e.g. a notification tapped hours later still
    // rings — that is the user asking — but a duplicate delivery of
    // an already-dismissed trigger must not).
    if (triggerAtMs != 0 && triggerAtMs == _lastHandledTriggerMs) return;
    if (triggerAtMs != 0) _lastHandledTriggerMs = triggerAtMs;
    if (_isRinging) return;
    _isRinging = true;
    _ringingIsTest = false;
    _ringingSince = _now();
    _ringingError = null;
    _snoozedUntil = null;
    _inAppTimer?.cancel();
    _inAppTimer = null;
    notifyListeners();
    if (triggerAtMs != 0) {
      // If the in-app timer beat a delayed inexact native alarm, stop
      // the native side posting a late duplicate notification.
      unawaited(platform.acknowledge(triggerAtMs));
    }
    _ringingError = await player.startWakeAlarmPlayback(_config);
    notifyListeners();
    // Re-arm the next repeat now (the native side does this too; this
    // keeps the in-app timer and next-alarm display correct). A
    // one-time alarm stays enabled until dismissed/snoozed so the
    // ringing state survives, but must not be rescheduled — its next
    // occurrence would be tomorrow.
    if (_config.isRepeating) {
      final next = WakeAlarmLogic.nextOccurrence(_config, _now());
      if (next != null) _armInAppTimer(next);
      unawaited(platform.schedule(_config));
    }
  }

  /// Preview/test: ring now without touching the schedule.
  Future<void> testRing() async {
    if (_isRinging) return;
    _isRinging = true;
    _ringingIsTest = true;
    _ringingSince = _now();
    _ringingError = null;
    notifyListeners();
    _ringingError = await player.startWakeAlarmPlayback(_config);
    notifyListeners();
  }

  Future<void> snooze(int minutes, {bool fromNotification = false}) async {
    if (!_isRinging && !fromNotification) return;
    _isRinging = false;
    _ringingIsTest = false;
    _ringingSince = null;
    _ringingError = null;
    _snoozedUntil = _now().add(Duration(minutes: minutes));
    notifyListeners();
    await player.stopWakeAlarmPlayback();
    if (!fromNotification) {
      await platform.snooze(minutes);
    }
    _armInAppTimer(_snoozedUntil!);
    notifyListeners();
  }

  Future<void> dismiss({bool fromNotification = false}) async {
    if (!_isRinging && !fromNotification) return;
    final wasTest = _ringingIsTest;
    _isRinging = false;
    _ringingIsTest = false;
    _ringingSince = null;
    _ringingError = null;
    _snoozedUntil = null;
    notifyListeners();
    await player.stopWakeAlarmPlayback();
    if (wasTest) {
      // A preview must not consume a one-time alarm.
      await _reschedule();
    } else if (!_config.isRepeating && _config.enabled) {
      // One-time alarm is spent.
      await updateConfig(_config.copyWith(enabled: false));
    } else {
      await _reschedule();
    }
  }

  // ---- Permission helpers for the UI ----

  Future<void> requestNotificationPermission() async {
    await platform.requestNotificationPermission();
    await refreshStatus();
    if (_config.enabled) await _reschedule();
  }

  Future<void> openExactAlarmSettings() async {
    await platform.openExactAlarmSettings();
  }

  Future<void> openNotificationSettings() async {
    await platform.openNotificationSettings();
  }

  Future<void> openFullScreenIntentSettings() async {
    await platform.openFullScreenIntentSettings();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    platform.onAlarmEvent = null;
    platform.detach();
    _inAppTimer?.cancel();
    super.dispose();
  }
}
