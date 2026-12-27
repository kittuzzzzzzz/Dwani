import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/screens/main_shell.dart';
import 'package:dwani_music/services/app_update_service.dart';
import 'package:dwani_music/services/dwani_audio_handler.dart';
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
  await Future.wait([
    settings.load(),
    library.load(),
    auth.load(),
    jioSaavn.load(),
    spotify.load(),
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
    ),
  );
}

class DwaniApp extends StatelessWidget {
  final DwaniSettingsProvider settings;
  final DwaniLibraryProvider library;
  final DwaniAuthProvider? auth;
  final DwaniJioSaavnProvider? jioSaavn;
  final DwaniSpotifyProvider? spotify;

  const DwaniApp({
    super.key,
    required this.settings,
    required this.library,
    this.auth,
    this.jioSaavn,
    this.spotify,
  });

  @override
  Widget build(BuildContext context) {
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
        ChangeNotifierProvider(
          create: (_) => DwaniPlayerProvider(
            library: library,
            settings: settings,
          ),
        ),
      ],
      child: Consumer<DwaniSettingsProvider>(
        builder: (context, settingsProvider, _) {
          return MaterialApp(
            title: 'Dwani',
            debugShowCheckedModeBanner: false,
            theme: DwaniTheme.buildTheme(settingsProvider.themeMode),
            home: const MainShell(),
          );
        },
      ),
    );
  }
}
