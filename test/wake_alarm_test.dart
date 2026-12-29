import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/providers/live_radio_provider.dart';
import 'package:dwani_music/providers/wake_alarm_provider.dart';
import 'package:dwani_music/screens/detail_screens.dart';
import 'package:dwani_music/screens/wake_alarm_screen.dart';
import 'package:dwani_music/services/ai_dj.dart';
import 'package:dwani_music/services/live_radio.dart';
import 'package:dwani_music/services/loudness_normalization.dart';
import 'package:dwani_music/services/wake_alarm.dart';

class _FakePlatform extends WakeAlarmPlatform {
  WakeAlarmConfig? scheduledConfig;
  int cancelCalls = 0;
  final List<int> snoozeCalls = [];
  final List<int> acknowledgeCalls = [];
  WakeAlarmPendingEvent? pending;

  @override
  Future<WakeAlarmPlatformStatus> schedule(WakeAlarmConfig config) async {
    scheduledConfig = config;
    return const WakeAlarmPlatformStatus(
      supported: true,
      exactAlarmGranted: true,
      notificationGranted: true,
      fullScreenIntentGranted: true,
      scheduledExact: true,
    );
  }

  @override
  Future<void> cancel() async => cancelCalls++;

  @override
  Future<void> snooze(int minutes) async => snoozeCalls.add(minutes);

  @override
  Future<void> acknowledge(int triggerAtMs) async =>
      acknowledgeCalls.add(triggerAtMs);

  @override
  Future<WakeAlarmPendingEvent?> consumePending() async {
    final event = pending;
    pending = null;
    return event;
  }

  @override
  Future<WakeAlarmPlatformStatus> status() async =>
      const WakeAlarmPlatformStatus(
        supported: true,
        exactAlarmGranted: true,
        notificationGranted: true,
        fullScreenIntentGranted: true,
        scheduledExact: true,
      );

  @override
  Future<bool> requestNotificationPermission() async => true;
}

const _songA = SongItem(
  videoId: 'a',
  title: 'Song A',
  artists: [ArtistRef(name: 'Singer')],
  thumbnailUrl: '',
  durationSeconds: 180,
);
const _songB = SongItem(
  videoId: 'b',
  title: 'Song B',
  artists: [ArtistRef(name: 'Singer')],
  thumbnailUrl: '',
  durationSeconds: 200,
);

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  // 2026-12-30 is a Wednesday.
  final wedMorning = DateTime(2026, 12, 30, 6, 0);

  group('WakeAlarmLogic.nextOccurrence', () {
    test('disabled alarm has no next occurrence', () {
      expect(
        WakeAlarmLogic.nextOccurrence(
          const WakeAlarmConfig(hour: 7),
          wedMorning,
        ),
        isNull,
      );
    });

    test('one-time alarm fires today when still ahead, else tomorrow', () {
      const config = WakeAlarmConfig(enabled: true, hour: 7, minute: 30);
      expect(
        WakeAlarmLogic.nextOccurrence(config, wedMorning),
        DateTime(2026, 12, 30, 7, 30),
      );
      expect(
        WakeAlarmLogic.nextOccurrence(config, DateTime(2026, 12, 30, 8)),
        DateTime(2026, 12, 31, 7, 30),
      );
      // Exactly at the alarm time counts as already fired.
      expect(
        WakeAlarmLogic.nextOccurrence(config, DateTime(2026, 12, 30, 7, 30)),
        DateTime(2026, 12, 31, 7, 30),
      );
    });

    test('repeat days skip non-matching weekdays and wrap the week', () {
      const weekdays = WakeAlarmConfig(
        enabled: true,
        hour: 7,
        repeatDays: {1, 2, 3, 4, 5},
      );
      // Friday 2027-01-01 after the alarm -> Monday 2027-01-04.
      expect(
        WakeAlarmLogic.nextOccurrence(weekdays, DateTime(2027, 1, 1, 8)),
        DateTime(2027, 1, 4, 7),
      );
      const sundayOnly = WakeAlarmConfig(
        enabled: true,
        hour: 9,
        repeatDays: {7},
      );
      expect(
        WakeAlarmLogic.nextOccurrence(sundayOnly, wedMorning),
        DateTime(2027, 1, 3, 9),
      );
      const wedOnly = WakeAlarmConfig(enabled: true, hour: 7, repeatDays: {3});
      expect(
        WakeAlarmLogic.nextOccurrence(wedOnly, wedMorning),
        DateTime(2026, 12, 30, 7),
      );
      expect(
        WakeAlarmLogic.nextOccurrence(wedOnly, DateTime(2026, 12, 30, 8)),
        DateTime(2027, 1, 6, 7),
      );
    });
  });

  group('WakeAlarmLogic fade + labels', () {
    test('fade-in gain ramps 0 to 1 on a raised cosine', () {
      const total = Duration(minutes: 5);
      expect(
        WakeAlarmLogic.fadeInGain(elapsed: Duration.zero, fadeDuration: total),
        0.0,
      );
      expect(
        WakeAlarmLogic.fadeInGain(
          elapsed: const Duration(seconds: 150),
          fadeDuration: total,
        ),
        closeTo(0.5, 0.001),
      );
      expect(
        WakeAlarmLogic.fadeInGain(elapsed: total, fadeDuration: total),
        1.0,
      );
      expect(
        WakeAlarmLogic.fadeInGain(
          elapsed: const Duration(hours: 1),
          fadeDuration: total,
        ),
        1.0,
      );
      expect(
        WakeAlarmLogic.fadeInGain(
          elapsed: Duration.zero,
          fadeDuration: Duration.zero,
        ),
        1.0,
      );
    });

    test('alarm fade composes with user volume and sleep fade', () {
      expect(
        LoudnessNormalization.composeVolume(
          userVolume: 0.8,
          sleepFadeGain: 0.5,
          normalizationGainDb: 0,
          alarmFadeGain: 0.5,
        ),
        closeTo(0.2, 0.001),
      );
    });

    test('time, repeat and next labels', () {
      expect(WakeAlarmLogic.formatTime(0, 5), '12:05 AM');
      expect(WakeAlarmLogic.formatTime(12, 0), '12:00 PM');
      expect(WakeAlarmLogic.formatTime(18, 30), '6:30 PM');
      expect(WakeAlarmLogic.repeatDaysLabel(const {}), 'Once');
      expect(WakeAlarmLogic.repeatDaysLabel(const {1, 2, 3, 4, 5}), 'Weekdays');
      expect(WakeAlarmLogic.repeatDaysLabel(const {6, 7}), 'Weekends');
      expect(
        WakeAlarmLogic.repeatDaysLabel(const {1, 2, 3, 4, 5, 6, 7}),
        'Every day',
      );
      expect(WakeAlarmLogic.repeatDaysLabel(const {3, 1}), 'Mon · Wed');
      expect(
        WakeAlarmLogic.describeNext(DateTime(2026, 12, 31, 7, 30), wedMorning),
        'Tomorrow · 7:30 AM (in 1 d 1 h)',
      );
      expect(
        WakeAlarmLogic.describeNext(DateTime(2026, 12, 30, 7, 12), wedMorning),
        'Today · 7:12 AM (in 1 h 12 min)',
      );
    });
  });

  group('WakeAlarmConfig', () {
    test('round-trips through JSON including station and mood', () {
      const station = RadioStation(
        uuid: 'u1',
        name: 'Club FM Kochi',
        streamUrl: 'https://example.com/stream.mp3',
      );
      final config = WakeAlarmConfig(
        enabled: true,
        hour: 6,
        minute: 45,
        repeatDays: const {1, 3, 5},
        sourceType: WakeAlarmSourceType.radioStation,
        stationJson: station.toJson(),
        stationName: station.name,
        moodKey: DjMood.happy.name,
        fadeInMinutes: 10,
        snoozeMinutes: 10,
      );
      final decoded = WakeAlarmConfig.decode(config.encode());
      expect(decoded.enabled, isTrue);
      expect(decoded.hour, 6);
      expect(decoded.minute, 45);
      expect(decoded.repeatDays, {1, 3, 5});
      expect(decoded.sourceType, WakeAlarmSourceType.radioStation);
      expect(decoded.station?.name, 'Club FM Kochi');
      expect(decoded.mood, DjMood.happy);
      expect(decoded.fadeInMinutes, 10);
      expect(decoded.snoozeMinutes, 10);
      expect(decoded.sourceLabel, 'Radio · Club FM Kochi');
    });

    test('corrupt or out-of-range values fall back safely', () {
      expect(WakeAlarmConfig.decode('not json').enabled, isFalse);
      expect(WakeAlarmConfig.decode(null).enabled, isFalse);
      final clamped = WakeAlarmConfig.fromJson({
        'enabled': true,
        'hour': 99,
        'minute': -5,
        'repeatDays': [0, 3, 9],
        'fadeInMinutes': 500,
        'snoozeMinutes': 7,
        'sourceType': 'bogus',
      });
      expect(clamped.hour, 23);
      expect(clamped.minute, 0);
      expect(clamped.repeatDays, {3});
      expect(clamped.fadeInMinutes, 30);
      expect(clamped.snoozeMinutes, 5);
      expect(clamped.sourceType, WakeAlarmSourceType.liked);
    });
  });

  group('provider + player', () {
    Future<
      ({
        DwaniSettingsProvider settings,
        DwaniLibraryProvider library,
        DwaniPlayerProvider player,
        DwaniWakeAlarmProvider alarm,
        _FakePlatform platform,
      })
    >
    harness() async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      final player = DwaniPlayerProvider(library: library, settings: settings);
      final platform = _FakePlatform();
      final alarm = DwaniWakeAlarmProvider(player: player, platform: platform);
      alarm.debugNowOverride = () => wedMorning;
      player.debugNowOverride = () => wedMorning;
      addTearDown(alarm.dispose);
      addTearDown(player.dispose);
      return (
        settings: settings,
        library: library,
        player: player,
        alarm: alarm,
        platform: platform,
      );
    }

    test('enabling schedules natively and shows the next alarm', () async {
      final h = await harness();
      await h.alarm.load();
      await h.alarm.updateConfig(
        const WakeAlarmConfig(enabled: true, hour: 7, minute: 30),
      );
      expect(h.platform.scheduledConfig?.hour, 7);
      expect(h.alarm.nextAlarm, DateTime(2026, 12, 30, 7, 30));
      expect(h.alarm.nextAlarmLabel, contains('Today · 7:30 AM'));
      await h.alarm.updateConfig(h.alarm.config.copyWith(enabled: false));
      expect(h.platform.cancelCalls, greaterThan(0));
      expect(h.alarm.nextAlarm, isNull);
    });

    test('config persists across provider instances', () async {
      final h = await harness();
      await h.alarm.load();
      await h.alarm.updateConfig(
        const WakeAlarmConfig(
          enabled: true,
          hour: 5,
          minute: 45,
          repeatDays: {1, 2, 3, 4, 5},
          sourceType: WakeAlarmSourceType.downloads,
          fadeInMinutes: 2,
        ),
      );
      final platform2 = _FakePlatform();
      final alarm2 = DwaniWakeAlarmProvider(
        player: h.player,
        platform: platform2,
      );
      addTearDown(alarm2.dispose);
      await alarm2.load();
      expect(alarm2.config.hour, 5);
      expect(alarm2.config.repeatDays, {1, 2, 3, 4, 5});
      expect(alarm2.config.sourceType, WakeAlarmSourceType.downloads);
      expect(platform2.scheduledConfig?.enabled, isTrue);
    });

    test('firing rings, preserves the queue, dismiss restores it and '
        'spends a one-time alarm', () async {
      final h = await harness();
      await h.alarm.load();
      h.player.debugSetQueue([_songA, _songB], currentIndex: 1);
      await h.alarm.updateConfig(const WakeAlarmConfig(enabled: true, hour: 7));
      final trigger = DateTime(2026, 12, 30, 7).millisecondsSinceEpoch;
      h.platform.onAlarmEvent!(
        WakeAlarmPendingEvent(
          action: 'fire',
          triggerAtMs: trigger,
          firedAtMs: trigger,
        ),
      );
      await pumpEventQueue();
      expect(h.alarm.isRinging, isTrue);
      // No liked/downloads/history: ringing UI still shows with a reason.
      expect(h.alarm.ringingError, isNotNull);
      expect(h.player.isWakeAlarmPlaybackActive, isTrue);
      expect(h.platform.acknowledgeCalls, [trigger]);

      // Duplicate delivery of the same trigger must not re-ring.
      h.platform.onAlarmEvent!(
        WakeAlarmPendingEvent(
          action: 'fire',
          triggerAtMs: trigger,
          firedAtMs: trigger,
        ),
      );
      await pumpEventQueue();
      expect(h.alarm.isRinging, isTrue);

      await h.alarm.dismiss();
      expect(h.alarm.isRinging, isFalse);
      expect(h.player.queue.map((s) => s.videoId), ['a', 'b']);
      expect(h.player.currentIndex, 1);
      expect(h.player.isPlaying, isFalse);
      expect(h.player.isWakeAlarmPlaybackActive, isFalse);
      expect(h.alarm.config.enabled, isFalse);
    });

    test('snooze stops playback, restores queue and re-arms', () async {
      final h = await harness();
      await h.alarm.load();
      h.player.debugSetQueue([_songA], currentIndex: 0);
      await h.alarm.updateConfig(
        const WakeAlarmConfig(
          enabled: true,
          hour: 7,
          repeatDays: {3},
          snoozeMinutes: 10,
        ),
      );
      await h.alarm.testRing();
      expect(h.alarm.isRinging, isTrue);
      await h.alarm.snooze(10);
      expect(h.alarm.isRinging, isFalse);
      expect(h.platform.snoozeCalls, [10]);
      expect(h.alarm.snoozedUntil, wedMorning.add(const Duration(minutes: 10)));
      expect(h.alarm.nextAlarmLabel, contains('Snoozed'));
      expect(h.player.queue.map((s) => s.videoId), ['a']);
      // Repeating alarm stays enabled after snooze.
      expect(h.alarm.config.enabled, isTrue);
    });

    test('preview dismiss does not consume a one-time alarm', () async {
      final h = await harness();
      await h.alarm.load();
      await h.alarm.updateConfig(const WakeAlarmConfig(enabled: true, hour: 7));
      await h.alarm.testRing();
      await h.alarm.dismiss();
      expect(h.alarm.config.enabled, isTrue);
      expect(h.alarm.nextAlarm, DateTime(2026, 12, 30, 7));
    });

    test('alarm start preserves an armed sleep timer', () async {
      final h = await harness();
      await h.alarm.load();
      h.player.setSleepTimerEndOfTrack();
      expect(h.player.stopAfterCurrentSong, isTrue);
      await h.alarm.updateConfig(const WakeAlarmConfig(enabled: true, hour: 7));
      await h.alarm.testRing();
      // Source start would normally cancel end-of-track as a manual
      // action; the alarm must respect the sleep timer instead.
      expect(h.player.stopAfterCurrentSong, isTrue);
      await h.alarm.dismiss();
      expect(h.player.stopAfterCurrentSong, isTrue);
      h.player.setSleepTimer(null);
    });
  });

  group('widgets', () {
    Future<
      ({
        DwaniSettingsProvider settings,
        DwaniLibraryProvider library,
        DwaniPlayerProvider player,
        DwaniWakeAlarmProvider alarm,
        DwaniLiveRadioProvider radio,
        DwaniAuthProvider auth,
      })
    >
    harness(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      final auth = DwaniAuthProvider();
      await settings.load();
      await library.load();
      await auth.load();
      final player = DwaniPlayerProvider(library: library, settings: settings);
      final alarm = DwaniWakeAlarmProvider(
        player: player,
        platform: _FakePlatform(),
      );
      alarm.debugNowOverride = () => wedMorning;
      await alarm.load();
      await alarm.updateConfig(
        const WakeAlarmConfig(
          enabled: true,
          hour: 7,
          minute: 30,
          repeatDays: {1, 2, 3, 4, 5},
        ),
      );
      final radio = DwaniLiveRadioProvider();
      addTearDown(alarm.dispose);
      addTearDown(player.dispose);
      addTearDown(radio.dispose);
      return (
        settings: settings,
        library: library,
        player: player,
        alarm: alarm,
        radio: radio,
        auth: auth,
      );
    }

    Widget wrap(
      ({
        DwaniSettingsProvider settings,
        DwaniLibraryProvider library,
        DwaniPlayerProvider player,
        DwaniWakeAlarmProvider alarm,
        DwaniLiveRadioProvider radio,
        DwaniAuthProvider auth,
      })
      h,
      Widget home,
    ) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: h.settings),
          ChangeNotifierProvider.value(value: h.library),
          ChangeNotifierProvider.value(value: h.auth),
          ChangeNotifierProvider.value(value: h.player),
          ChangeNotifierProvider.value(value: h.alarm),
          ChangeNotifierProvider.value(value: h.radio),
        ],
        child: MaterialApp(home: home),
      );
    }

    testWidgets('alarm screen shows next alarm, repeat, sources, fade, '
        'snooze and platform permissions', (tester) async {
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final h = await harness(tester);
      await tester.pumpWidget(wrap(h, const WakeAlarmScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.textContaining('Next alarm: Today · 7:30 AM'),
        findsOneWidget,
      );
      expect(find.text('Weekdays'), findsWidgets);
      expect(find.text('Wake up to'), findsOneWidget);
      expect(find.text('Liked Songs'), findsWidgets);
      expect(find.text('Fade-in volume'), findsOneWidget);
      expect(find.text('5 min'), findsWidgets);
      expect(find.text('10 min'), findsWidgets);
      // Flutter tests default to Android: exact/full-screen rows show.
      expect(
        find.textContaining('fires even when Spotune is closed'),
        findsOneWidget,
      );
      expect(find.text('Exact alarm time'), findsOneWidget);
      expect(find.text('Full-screen ringing UI'), findsOneWidget);
      expect(find.text('Preview alarm now'), findsOneWidget);
    });

    testWidgets('ringing overlay offers snooze 5/10 and dismiss', (
      tester,
    ) async {
      final h = await harness(tester);
      await tester.pumpWidget(
        wrap(h, const Scaffold(body: WakeAlarmRingingOverlay())),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Dismiss'), findsNothing);
      await h.alarm.testRing();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Snooze 5 min'), findsOneWidget);
      expect(find.text('Snooze 10 min'), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
      await tester.tap(find.text('Dismiss'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(h.alarm.isRinging, isFalse);
      expect(find.text('Dismiss'), findsNothing);
    });

    testWidgets('settings search finds the wake-up alarm entry', (
      tester,
    ) async {
      final h = await harness(tester);
      await tester.pumpWidget(wrap(h, const SettingsScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(find.byType(TextField), 'alarm');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Wake-up Alarm'), findsWidgets);
      expect(find.textContaining('Next: Today'), findsOneWidget);
    });
  });
}
