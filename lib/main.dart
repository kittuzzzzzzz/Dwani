import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:dwani_music/providers/daily_mix_provider.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/providers/live_radio_provider.dart';
import 'package:dwani_music/providers/playlist_auto_sync_provider.dart';
import 'package:dwani_music/providers/wake_alarm_provider.dart';
import 'package:dwani_music/screens/main_shell.dart';
import 'package:dwani_music/screens/wake_alarm_screen.dart';
import 'package:dwani_music/services/app_update_service.dart';
import 'package:dwani_music/services/dwani_audio_handler.dart';
import 'package:dwani_music/services/listen_together_lan.dart';
import 'package:dwani_music/services/lossless_module_service.dart';
import 'package:dwani_music/services/ytmusic_service.dart';
import 'package:dwani_music/theme/dwani_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await DwaniAudioHandler.initIfSupported();
  unawaited(YtMusicService.instance.warmUpVisitorData());

  final settings = DwaniSettingsProvider();
  final library = DwaniLibraryProvider();
  final auth = DwaniAuthProvider();
  final jioSaavn = DwaniJioSaavnProvider();
  final spotify = DwaniSpotifyProvider();
  final smartDownloads = DwaniSmartDownloadsProvider(
    settings: settings,
    library: library,
  );
  final liveRadio = DwaniLiveRadioProvider();
  final dailyMix = DwaniDailyMixProvider(
    settings: settings,
    library: library,
    smartDownloads: smartDownloads,
  );
  final player = DwaniPlayerProvider(
    library: library,
    settings: settings,
    smartDownloads: smartDownloads,
  );
  final wakeAlarm = DwaniWakeAlarmProvider(player: player);
  final playlistAutoSync = DwaniPlaylistAutoSyncProvider(
    library: library,
    settings: settings,
    spotify: spotify,
    jioSaavn: jioSaavn,
  );
  await Future.wait([
    settings.load(),
    library.load(),
    auth.load(),
    jioSaavn.load(),
    spotify.load(),
    smartDownloads.load(),
    liveRadio.load(),
    LosslessModuleService.instance.loadConfig(),
    AppUpdateService.instance.loadConfig(),
  ]);

  // After the library/settings/connectivity: Daily Mix generation
  // reads taste + offline state, so it must not race their loads.
  // load() itself only restores prefs; generation is unawaited.
  await dailyMix.load();

  // After the library: a pending alarm firing starts playback from
  // liked/playlists/downloads, which must already be loaded.
  await wakeAlarm.load();

  if (auth.isSignedIn) {
    auth.refreshYtmLibrary(countryCode: settings.countryCode);
  }

  runApp(
    DwaniApp(
      settings: settings,
      library: library,
      auth: auth,
      jioSaavn: jioSaavn,
      spotify: spotify,
      smartDownloads: smartDownloads,
      liveRadio: liveRadio,
      player: player,
      wakeAlarm: wakeAlarm,
      playlistAutoSync: playlistAutoSync,
      dailyMix: dailyMix,
    ),
  );

  // Weekly re-sync of imported playlists: check on launch (slightly
  // delayed so first paint/playback are never blocked). Failures
  // leave playlists untouched and surface in the playlist UI.
  unawaited(
    Future<void>.delayed(const Duration(seconds: 3))
        .then((_) => playlistAutoSync.syncDueOnLaunch()),
  );
}

class DwaniApp extends StatefulWidget {
  final DwaniSettingsProvider settings;
  final DwaniLibraryProvider library;
  final DwaniAuthProvider? auth;
  final DwaniJioSaavnProvider? jioSaavn;
  final DwaniSpotifyProvider? spotify;
  final DwaniSmartDownloadsProvider? smartDownloads;
  final DwaniLiveRadioProvider? liveRadio;
  final DwaniPlayerProvider? player;
  final DwaniWakeAlarmProvider? wakeAlarm;
  final DwaniPlaylistAutoSyncProvider? playlistAutoSync;
  final DwaniDailyMixProvider? dailyMix;

  const DwaniApp({
    super.key,
    required this.settings,
    required this.library,
    this.auth,
    this.jioSaavn,
    this.spotify,
    this.smartDownloads,
    this.liveRadio,
    this.player,
    this.wakeAlarm,
    this.playlistAutoSync,
    this.dailyMix,
  });

  @override
  State<DwaniApp> createState() => _DwaniAppState();
}

class _DwaniAppState extends State<DwaniApp> {
  late final DwaniSmartDownloadsProvider _smart;
  late final DwaniPlayerProvider _player;
  late final DwaniWakeAlarmProvider _wakeAlarm;
  late final DwaniDailyMixProvider _dailyMix;
  bool _ownsDailyMix = false;
  bool _ownsPlayer = false;
  bool _ownsWakeAlarm = false;

  @override
  void initState() {
    super.initState();
    _smart =
        widget.smartDownloads ??
        DwaniSmartDownloadsProvider(
          settings: widget.settings,
          library: widget.library,
        );
    if (widget.smartDownloads == null) {
      // Test/preview construction: start connectivity + smart sync.
      unawaited(_smart.load());
    }
    _ownsPlayer = widget.player == null;
    _player =
        widget.player ??
        DwaniPlayerProvider(
          library: widget.library,
          settings: widget.settings,
          smartDownloads: _smart,
        );
    _ownsWakeAlarm = widget.wakeAlarm == null;
    _wakeAlarm = widget.wakeAlarm ?? DwaniWakeAlarmProvider(player: _player);
    if (_ownsWakeAlarm) {
      unawaited(_wakeAlarm.load());
    }
    _ownsDailyMix = widget.dailyMix == null;
    _dailyMix =
        widget.dailyMix ??
        DwaniDailyMixProvider(
          settings: widget.settings,
          library: widget.library,
          smartDownloads: _smart,
        );
    if (_ownsDailyMix) {
      unawaited(_dailyMix.load());
    }
  }

  @override
  void dispose() {
    if (_ownsDailyMix) _dailyMix.dispose();
    if (_ownsWakeAlarm) _wakeAlarm.dispose();
    if (_ownsPlayer) _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final library = widget.library;
    final auth = widget.auth;
    final jioSaavn = widget.jioSaavn;
    final spotify = widget.spotify;
    final liveRadio = widget.liveRadio;
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: library),
        if (auth != null)
          ChangeNotifierProvider.value(value: auth)
        else
          ChangeNotifierProvider(create: (_) => DwaniAuthProvider()),
        if (jioSaavn != null)
          ChangeNotifierProvider.value(value: jioSaavn)
        else
          ChangeNotifierProvider(create: (_) => DwaniJioSaavnProvider()),
        if (spotify != null)
          ChangeNotifierProvider.value(value: spotify)
        else
          ChangeNotifierProvider(create: (_) => DwaniSpotifyProvider()),
        ChangeNotifierProvider.value(value: _smart),
        if (liveRadio != null)
          ChangeNotifierProvider.value(value: liveRadio)
        else
          ChangeNotifierProvider(create: (_) => DwaniLiveRadioProvider()),
        ChangeNotifierProvider.value(value: ListenTogetherLan.instance),
        ChangeNotifierProvider.value(value: _player),
        ChangeNotifierProvider.value(value: _wakeAlarm),
        if (widget.playlistAutoSync != null)
          ChangeNotifierProvider.value(value: widget.playlistAutoSync!),
        ChangeNotifierProvider.value(value: _dailyMix),
      ],
      child: Consumer<DwaniSettingsProvider>(
        builder: (context, settingsProvider, _) {
          return MaterialApp(
            title: 'Spotune',
            debugShowCheckedModeBanner: false,
            theme: DwaniTheme.buildTheme(settingsProvider.themeMode),
            // Ringing UI sits above every route (including Settings)
            // so a firing alarm is always snoozable/dismissable.
            builder: (context, child) => Stack(
              children: [
                child ?? const SizedBox.shrink(),
                const WakeAlarmRingingOverlay(),
              ],
            ),
            home: const MainShell(),
          );
        },
      ),
    );
  }
}
