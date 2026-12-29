import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/providers/live_radio_provider.dart';
import 'package:dwani_music/screens/main_shell.dart';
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
    ),
  );
}

class DwaniApp extends StatelessWidget {
  final DwaniSettingsProvider settings;
  final DwaniLibraryProvider library;
  final DwaniAuthProvider? auth;
  final DwaniJioSaavnProvider? jioSaavn;
  final DwaniSpotifyProvider? spotify;
  final DwaniSmartDownloadsProvider? smartDownloads;
  final DwaniLiveRadioProvider? liveRadio;

  const DwaniApp({
    super.key,
    required this.settings,
    required this.library,
    this.auth,
    this.jioSaavn,
    this.spotify,
    this.smartDownloads,
    this.liveRadio,
  });

  @override
  Widget build(BuildContext context) {
    final smart =
        smartDownloads ??
        DwaniSmartDownloadsProvider(settings: settings, library: library);
    if (smartDownloads == null) {
      // Test/preview construction: start connectivity + smart sync.
      unawaited(smart.load());
    }
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: library),
        if (auth != null)
          ChangeNotifierProvider.value(value: auth!)
        else
          ChangeNotifierProvider(create: (_) => DwaniAuthProvider()),
        if (jioSaavn != null)
          ChangeNotifierProvider.value(value: jioSaavn!)
        else
          ChangeNotifierProvider(create: (_) => DwaniJioSaavnProvider()),
        if (spotify != null)
          ChangeNotifierProvider.value(value: spotify!)
        else
          ChangeNotifierProvider(create: (_) => DwaniSpotifyProvider()),
        ChangeNotifierProvider.value(value: smart),
        if (liveRadio != null)
          ChangeNotifierProvider.value(value: liveRadio!)
        else
          ChangeNotifierProvider(create: (_) => DwaniLiveRadioProvider()),
        ChangeNotifierProvider.value(value: ListenTogetherLan.instance),
        ChangeNotifierProvider(
          create: (_) => DwaniPlayerProvider(
            library: library,
            settings: settings,
            smartDownloads: smart,
          ),
        ),
      ],
      child: Consumer<DwaniSettingsProvider>(
        builder: (context, settingsProvider, _) {
          return MaterialApp(
            title: 'Spotune',
            debugShowCheckedModeBanner: false,
            theme: DwaniTheme.buildTheme(settingsProvider.themeMode),
            home: const MainShell(),
          );
        },
      ),
    );
  }
}
