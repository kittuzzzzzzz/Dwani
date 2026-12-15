import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/main.dart';
import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/screens/detail_screens.dart';
import 'package:dwani_music/screens/home_screen.dart';
import 'package:dwani_music/screens/jiosaavn_screen.dart';
import 'package:dwani_music/screens/library_screen.dart';
import 'package:dwani_music/screens/now_playing_screen.dart';
import 'package:dwani_music/screens/search_screen.dart';
import 'package:dwani_music/screens/spotify_screen.dart';
import 'package:dwani_music/services/audio_visualizer_service.dart';
import 'package:dwani_music/services/background_playback_service.dart';
import 'package:dwani_music/services/crystal_clear_audio_service.dart';
import 'package:dwani_music/services/download_service.dart';
import 'package:dwani_music/services/home_widget_service.dart';
import 'package:dwani_music/services/jiosaavn_service.dart';
import 'package:dwani_music/services/lossless_audio_service.dart';
import 'package:dwani_music/services/lyrics_service.dart';
import 'package:dwani_music/services/shake_to_skip_service.dart';
import 'package:dwani_music/services/spotify_service.dart';
import 'package:dwani_music/services/windows_audio_proxy.dart';
import 'package:dwani_music/services/ytmusic_service.dart';
import 'package:dwani_music/theme/dwani_theme.dart';
import 'package:dwani_music/widgets/aurora_glass.dart';
import 'package:dwani_music/widgets/artwork_image.dart';
import 'package:dwani_music/widgets/crystal_clear_sheet.dart';
import 'package:dwani_music/widgets/liquid_glass_nav_bar.dart';
import 'package:dwani_music/widgets/lossless_audio_sheet.dart';
import 'package:dwani_music/widgets/marquee_text.dart';
import 'package:dwani_music/widgets/mini_player.dart';
import 'package:dwani_music/widgets/section_widgets.dart';
import 'package:dwani_music/widgets/song_tile.dart';

void main() {
  testWidgets('Dwani app renders main navigation tabs', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    await tester.pumpWidget(
      DwaniApp(settings: settings, library: library, auth: auth),
    );
    await tester.pump();

    expect(find.textContaining('Good '), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
  });

  test('DwaniLibraryProvider manages likes, playlists, and search history', () async {
    SharedPreferences.setMockInitialValues({});
    final library = DwaniLibraryProvider();
    await library.load();

    const song = SongItem(
      videoId: 'abc123',
      title: 'Test Track',
      artists: [ArtistRef(name: 'Test Artist')],
      thumbnailUrl: '',
    );

    expect(library.isLiked(song.videoId), isFalse);
    await library.toggleLike(song);
    expect(library.isLiked(song.videoId), isTrue);

    final playlist = await library.createPlaylist('Favorites', initialSong: song);
    expect(library.playlists.length, 1);
    expect(library.playlists.first.songs.length, 1);

    await library.removeSongFromPlaylist(playlist.id, song.videoId);
    expect(library.playlists.first.songs, isEmpty);

    await library.deletePlaylist(playlist.id);
    expect(library.playlists, isEmpty);

    await library.addSearchQuery('lo-fi beats');
    expect(library.searchHistory, ['lo-fi beats']);
    await library.clearSearchHistory();
    expect(library.searchHistory, isEmpty);
  });

  test('DwaniPlayerProvider queue reordering and modes work accurately', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const s1 = SongItem(videoId: '1', title: 'One', artists: [], thumbnailUrl: '');
    const s2 = SongItem(videoId: '2', title: 'Two', artists: [], thumbnailUrl: '');
    const s3 = SongItem(videoId: '3', title: 'Three', artists: [], thumbnailUrl: '');

    player.debugSetQueue([s1, s2, s3], currentIndex: 0);
    expect(player.repeatMode, DwaniRepeatMode.off);
    player.cycleRepeatMode();
    expect(player.repeatMode, DwaniRepeatMode.all);
    player.cycleRepeatMode();
    expect(player.repeatMode, DwaniRepeatMode.one);

    expect(player.shuffle, isFalse);
    player.toggleShuffle();
    expect(player.shuffle, isTrue);

    expect(player.queue.map((s) => s.videoId).toList(), ['1', '2', '3']);

    // Simulate onReorderItem(0, 2) -> item at 0 moves to index 2
    player.reorderQueue(0, 2);
    expect(player.queue.map((s) => s.videoId).toList(), ['2', '3', '1']);
    expect(player.currentIndex, 2);

    // removeFromQueue before currentIndex adjusts currentIndex
    player.removeFromQueue(0);
    expect(player.queue.map((s) => s.videoId).toList(), ['3', '1']);
    expect(player.currentIndex, 1);
  });

  test('YtMusicService extracts SAPISID from session cookies', () {
    expect(
      YtMusicService.extractSapisid('SID=foo; SAPISID=abc123/xyz; HSID=bar'),
      'abc123/xyz',
    );
    expect(
      YtMusicService.extractSapisid('__Secure-3PAPISID=sec3p_val; SID=foo'),
      'sec3p_val',
    );
    expect(YtMusicService.extractSapisid('SID=only_sid'), isNull);
  });

  test('LyricsService.parseLrc parses and sorts synced lines', () {
    const lrc = '''
[00:12.50]Second line
[00:05.100]First line
[01:02.05][00:30.00]Repeated chorus
''';
    final lines = LyricsService.parseLrc(lrc);
    expect(lines.length, 4);
    expect(lines[0].text, 'First line');
    expect(lines[0].timeMs, 5100);
    expect(lines[1].text, 'Second line');
    expect(lines[1].timeMs, 12500);
    expect(lines[2].text, 'Repeated chorus');
    expect(lines[2].timeMs, 30000);
    expect(lines[3].timeMs, 62050);
  });

  test('SongItem upgrades thumbnails to high resolution and provides fallbacks', () {
    const gSong = SongItem(
      videoId: 'v1',
      title: 'G Song',
      artists: [ArtistRef(name: 'Artist')],
      thumbnailUrl: 'https://lh3.googleusercontent.com/abc=w544-h544-l90-rj',
    );
    expect(
      gSong.highResThumbnail,
      'https://lh3.googleusercontent.com/abc=w1200-h1200-l95-rj',
    );
    expect(
      gSong.thumbnailFallbacks,
      ['https://lh3.googleusercontent.com/abc=w544-h544-l90-rj'],
    );

    const ggphtSong = SongItem(
      videoId: 'v2',
      title: 'GGPHT Song',
      artists: [ArtistRef(name: 'Artist')],
      thumbnailUrl: 'https://yt3.ggpht.com/xyz=s120-c-k-c0x00ffffff-no-rj',
    );
    expect(
      ggphtSong.highResThumbnail,
      'https://yt3.ggpht.com/xyz=w1200-h1200-l95-rj',
    );

    const ytSong = SongItem(
      videoId: 'abcXYZ',
      title: 'YT Song',
      artists: [ArtistRef(name: 'Artist')],
      thumbnailUrl: 'https://i.ytimg.com/vi/abcXYZ/hqdefault.jpg',
    );
    expect(
      ytSong.highResThumbnail,
      'https://i.ytimg.com/vi/abcXYZ/maxresdefault.jpg',
    );
    expect(ytSong.thumbnailFallbacks, [
      'https://i.ytimg.com/vi/abcXYZ/sddefault.jpg',
      'https://i.ytimg.com/vi/abcXYZ/hqdefault.jpg',
    ]);
  });

  testWidgets('MarqueeText renders static when fitting and animates on overflow',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: MarqueeText(
              text: 'Short',
              style: TextStyle(fontSize: 14),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Short'), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 100,
            child: MarqueeText(
              text: 'A Very Long Song Title That Exceeds Available Width',
              style: TextStyle(fontSize: 18),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.text('A Very Long Song Title That Exceeds Available Width'),
      findsNWidgets(2),
    );
    expect(find.byType(ShaderMask), findsOneWidget);

    // Advance past pauseDuration and across a few animation frames
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 300));

    // Dispose cleanly with zero pending timers
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('NowPlayingScreen animates title/artist and uses high-res artwork',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song1 = SongItem(
      videoId: 'track1',
      title: 'First Enchanting Melody With Extra Long Subtitle For Marquee',
      artists: [ArtistRef(name: 'First Featured Artist Name')],
      thumbnailUrl: 'https://lh3.googleusercontent.com/img1=w544-h544-l90-rj',
      durationSeconds: 210,
    );
    const song2 = SongItem(
      videoId: 'track2',
      title: 'Second Track',
      artists: [ArtistRef(name: 'Second Artist')],
      thumbnailUrl: 'https://i.ytimg.com/vi/track2/hqdefault.jpg',
      durationSeconds: 185,
    );

    player.debugSetQueue([song1, song2], currentIndex: 0);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(
          home: NowPlayingScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('First Enchanting Melody'), findsWidgets);
    expect(find.textContaining('First Featured Artist Name'), findsWidgets);

    expect(find.byKey(const ValueKey('now_playing_fullscreen_bg')), findsNothing);
    expect(find.byKey(const ValueKey('bg_art_track1')), findsNothing);

    final artworkFinder = find.byType(ArtworkImage);
    expect(artworkFinder, findsOneWidget);
    final artWidget1 = tester.widget<ArtworkImage>(artworkFinder);
    expect(
      artWidget1.url,
      'https://lh3.googleusercontent.com/img1=w1200-h1200-l95-rj',
    );
    expect(artWidget1.previewUrl, song1.thumbnailUrl);
    expect(artWidget1.filterQuality, FilterQuality.high);

    // Switch track and advance AnimatedSwitcher transition
    player.debugSetQueue([song1, song2], currentIndex: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));

    expect(find.text('Second Track'), findsWidgets);
    expect(find.text('Second Artist'), findsWidgets);
    expect(find.byKey(const ValueKey('bg_art_track2')), findsNothing);
    final artWidget2 = tester.widget<ArtworkImage>(find.byType(ArtworkImage));
    expect(
      artWidget2.url,
      'https://i.ytimg.com/vi/track2/maxresdefault.jpg',
    );
    expect(artWidget2.previewUrl, song2.thumbnailUrl);
    expect(
      artWidget2.fallbackUrls,
      [
        'https://i.ytimg.com/vi/track2/sddefault.jpg',
        'https://i.ytimg.com/vi/track2/hqdefault.jpg',
      ],
    );

    // Unmount cleanly so MarqueeText timers cancel without leaks
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('ArtworkImage clamps cache width and skips straight to cached fallback',
      (WidgetTester tester) async {
    expect(ArtworkImage.targetCacheWidth(40, 1.0), 120);
    expect(ArtworkImage.targetCacheWidth(350, 3.0), 960);
    expect(ArtworkImage.targetCacheWidth(300, 2.0), 600);

    const primary = 'https://i.ytimg.com/vi/cached1/maxresdefault.jpg';
    const fallback = 'https://i.ytimg.com/vi/cached1/hqdefault.jpg';
    ArtworkImage.cacheResolvedUrl(primary, fallback);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ArtworkImage(
            url: primary,
            previewUrl: fallback,
            fallbackUrls: [
              'https://i.ytimg.com/vi/cached1/sddefault.jpg',
              fallback,
            ],
            size: 280,
          ),
        ),
      ),
    );
    await tester.pump();

    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    final urls = images.map((img) {
      final provider = img.image;
      if (provider is ResizeImage) {
        final inner = provider.imageProvider;
        if (inner is NetworkImage) return inner.url;
      } else if (provider is NetworkImage) {
        return provider.url;
      }
      return '';
    }).toList();

    expect(urls, contains(fallback));
    expect(urls, isNot(contains(primary)));
  });

  test('LosslessAudioService classifies lossless and Hi-Res stream specs', () {
    final flac = LosslessAudioService.buildStreamSpecs(
      mimeType: 'audio/flac',
      sampleRateHz: 96000,
      bitDepth: 24,
      bitrateBps: 2400000,
      isLocal: true,
      bitPerfectActive: true,
    );
    expect(flac.isLossless, isTrue);
    expect(flac.isHiRes, isTrue);
    expect(flac.shortBadge, 'HI-RES FLAC');
    expect(flac.detailSummary, contains('24-bit'));
    expect(flac.detailSummary, contains('96 kHz'));
    expect(flac.detailSummary, contains('Bit-Perfect'));

    final opus = LosslessAudioService.buildStreamSpecs(
      mimeType: 'audio/webm',
      codec: 'opus',
      bitrateBps: 160000,
      sampleRateHz: 48000,
    );
    expect(opus.isLossless, isFalse);
    expect(opus.codecLabel, 'Opus');
    expect(opus.shortBadge, 'HQ');
  });

  test('DwaniSettingsProvider persists Lossless mode and quality tier',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    expect(settings.audioQuality, AudioQualityTier.lossless);
    expect(settings.losslessDirectMode, isFalse);

    await settings.setLosslessDirectMode(true);
    expect(settings.losslessDirectMode, isTrue);

    await settings.setAudioQuality(AudioQualityTier.high);
    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.losslessDirectMode, isTrue);
    expect(reloaded.audioQuality, AudioQualityTier.high);
  });

  testWidgets('LosslessAudioSheet renders output DAC info and quality options',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();
    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(
          home: Scaffold(body: LosslessAudioSheet()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Lossless Audio Service'), findsOneWidget);
    expect(find.text('Bit-Perfect Direct Path'), findsOneWidget);
    expect(find.text('Lossless / Hi-Res'), findsOneWidget);
    expect(find.text('Play Local Lossless File (FLAC / WAV / ALAC)'), findsOneWidget);
  });

  testWidgets('SettingsScreen renders System Equalizer and invokes Android EQ channel',
      (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    int? capturedSessionId;
    var openEqCalls = 0;
    const channel = MethodChannel('com.music.dwani.dwani_music/lossless_audio');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openSystemEq') {
        openEqCalls++;
        final args = call.arguments as Map<Object?, Object?>?;
        capturedSessionId = args?['audioSessionId'] as int?;
        return <String, Object?>{'opened': true, 'isSystemEq': true};
      }
      if (call.method == 'getOutputCapabilities') {
        return <String, Object?>{
          'deviceName': 'Device Speaker',
          'deviceType': 'speaker',
          'maxSampleRateHz': 48000,
          'maxBitDepth': 16,
        };
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();
    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.text('Audio Quality & Equalizer'),
      180,
    );
    expect(find.text('Audio Quality & Equalizer'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('System Equalizer'), 180);
    await tester.ensureVisible(find.text('System Equalizer'));
    await tester.pumpAndSettle();
    expect(find.text('Crystal Clear Audio Service'), findsOneWidget);
    expect(find.text('System Equalizer'), findsOneWidget);

    await tester.tap(find.text('System Equalizer'));
    await tester.pump();

    expect(openEqCalls, 1);
    expect(capturedSessionId, isNull);
  });

  test('CrystalClearAudioService computes balanced gains and respects deMud flag', () {
    final withDeMud = CrystalClearAudioService.computeEffectiveBandGains(
      preset: CrystalClearPreset.pureClarity,
      clarityLevel: 1.0,
      deMudEnabled: true,
    );
    expect(withDeMud.length, 7);
    expect(withDeMud[1], lessThan(0)); // 150 Hz de-mud cut
    expect(withDeMud[5], greaterThan(0)); // 8 kHz clarity lift

    final withoutDeMud = CrystalClearAudioService.computeEffectiveBandGains(
      preset: CrystalClearPreset.pureClarity,
      clarityLevel: 1.0,
      deMudEnabled: false,
    );
    expect(withoutDeMud[0], 0.0);
    expect(withoutDeMud[1], 0.0);
    expect(withoutDeMud[5], withDeMud[5]);
  });

  test('DwaniSettingsProvider persists Crystal Clear Audio Service settings', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    expect(settings.crystalClearEnabled, isTrue);
    expect(settings.crystalClearPreset, CrystalClearPreset.pureClarity);
    expect(settings.crystalClearLevel, closeTo(0.7, 0.01));
    expect(settings.crystalClearDeMud, isTrue);

    await settings.setCrystalClearPreset(CrystalClearPreset.vocalFocus);
    await settings.setCrystalClearLevel(0.9);
    await settings.setCrystalClearDeMud(false);
    await settings.setCrystalClearEnabled(false);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.crystalClearEnabled, isFalse);
    expect(reloaded.crystalClearPreset, CrystalClearPreset.vocalFocus);
    expect(reloaded.crystalClearLevel, closeTo(0.9, 0.01));
    expect(reloaded.crystalClearDeMud, isFalse);
  });

  testWidgets('CrystalClearAudioSheet renders clarity profiles and updates settings',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    await tester.pumpWidget(
      ChangeNotifierProvider<DwaniSettingsProvider>.value(
        value: settings,
        child: const MaterialApp(
          home: Scaffold(body: CrystalClearAudioSheet()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Crystal Clear Audio Service'), findsOneWidget);
    expect(find.text('7-Band Clarity Response'), findsOneWidget);
    expect(find.text('Pure Clarity'), findsOneWidget);
    expect(find.text('Vocal Crystal'), findsOneWidget);

    await tester.tap(find.text('Vocal Crystal'));
    await tester.pump();

    expect(settings.crystalClearPreset, CrystalClearPreset.vocalFocus);
  });

  testWidgets('NowPlayingScreen displays inline live synced lyric strip and opens full lyrics',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'lyric1',
      title: 'Kalyani',
      artists: [ArtistRef(name: 'Shreya Ghoshal')],
      thumbnailUrl: '',
      durationSeconds: 200,
    );
    player.debugSetQueue([song], currentIndex: 0);
    player.debugSetLyrics(
      const LyricsResult(
        syncedLines: [
          LyricLine(timeMs: 1000, text: 'First synced lyric line'),
          LyricLine(timeMs: 8000, text: 'Second synced lyric line'),
        ],
      ),
      position: const Duration(milliseconds: 3500),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: NowPlayingScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));

    expect(find.text('First synced lyric line'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);

    // Advance playback to second lyric line
    player.debugSetLyrics(
      player.lyrics,
      position: const Duration(milliseconds: 9500),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Second synced lyric line'), findsOneWidget);

    // Tapping the inline lyric strip opens the full synced lyrics view
    await tester.tap(find.text('Second synced lyric line'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(find.byKey(const ValueKey('lyrics_synced')), findsOneWidget);
    expect(find.text('First synced lyric line'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('DwaniSettingsProvider persists Liquid Glass setting and respects Android 12+ support',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    expect(settings.liquidGlassEnabled, isTrue);
    expect(settings.liquidGlassSupported, isTrue);
    expect(settings.isLiquidGlassActive, isTrue);

    await settings.setLiquidGlassEnabled(false);
    expect(settings.liquidGlassEnabled, isFalse);
    expect(settings.isLiquidGlassActive, isFalse);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.liquidGlassEnabled, isFalse);

    await reloaded.setLiquidGlassEnabled(true);
    expect(reloaded.isLiquidGlassActive, isTrue);

    // Unsupported on pre-Android 12 devices
    reloaded.debugSetLiquidGlassSupported(false, sdkInt: 30);
    expect(reloaded.liquidGlassSupported, isFalse);
    expect(reloaded.isLiquidGlassActive, isFalse);
  });

  testWidgets('SettingsScreen toggles Liquid Glass on Android 12+ and disables on older Android',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();
    settings.debugSetLiquidGlassSupported(true, sdkInt: 34);

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    await tester.scrollUntilVisible(find.text('Liquid Glass'), 200);
    await tester.pumpAndSettle();

    expect(find.text('Liquid Glass'), findsOneWidget);
    expect(
      find.text(
        'Real refracting glass on the floating nav bar and mini player. Android 12+ only; uses more GPU.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Liquid Glass'));
    await tester.pump();
    expect(settings.liquidGlassEnabled, isFalse);

    // Verify disabled state when Android < 12
    settings.debugSetLiquidGlassSupported(false, sdkInt: 29);
    await tester.pump();
    await tester.tap(find.text('Liquid Glass'));
    await tester.pump();
    expect(find.text('Liquid Glass requires Android 12 or higher.'), findsOneWidget);
  });

  testWidgets('LiquidGlassNavBar switches tabs and reflects liquidGlassActive',
      (WidgetTester tester) async {
    int selected = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: StatefulBuilder(
              builder: (context, setState) {
                return LiquidGlassNavBar(
                  selectedIndex: selected,
                  liquidGlassActive: true,
                  items: const [
                    LiquidGlassNavItem(
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home_rounded,
                      label: 'Home',
                    ),
                    LiquidGlassNavItem(
                      icon: Icons.search_rounded,
                      selectedIcon: Icons.search_rounded,
                      label: 'Search',
                    ),
                    LiquidGlassNavItem(
                      icon: Icons.library_music_outlined,
                      selectedIcon: Icons.library_music_rounded,
                      label: 'Library',
                    ),
                  ],
                  onDestinationSelected: (idx) => setState(() => selected = idx),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(BackdropFilter), findsOneWidget);
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(selected, 1);

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(selected, 2);
  });

  testWidgets('MiniPlayer uses Liquid Glass when enabled and omits BackdropFilter when disabled',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();
    settings.debugSetLiquidGlassSupported(true, sdkInt: 34);

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'mini1',
      title: 'Kalyani',
      artists: [ArtistRef(name: 'Shreya Ghoshal')],
      thumbnailUrl: '',
      durationSeconds: 200,
    );
    player.debugSetQueue([song], currentIndex: 0);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(
          home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer())),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Kalyani'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);

    await settings.setLiquidGlassEnabled(false);
    await tester.pump();

    expect(find.byType(BackdropFilter), findsNothing);
  });

  test('neutralizeFragmentedMp4Edts patches edts to free only on fragmented MP4', () {
    Uint8List buildBox(String type, List<int> payload) {
      final out = Uint8List(8 + payload.length);
      ByteData.sublistView(out).setUint32(0, out.length);
      out.setRange(4, 8, ascii.encode(type));
      out.setRange(8, out.length, payload);
      return out;
    }

    final ftyp = buildBox('ftyp', [0, 0, 0, 0]);
    final edts = buildBox('edts', [0, 0, 0, 0, 0, 0, 0, 1]);
    final trak = buildBox('trak', edts);
    final mvex = buildBox('mvex', [0, 0, 0, 0]);

    // Fragmented MP4: has mvex -> edts should become free
    final fragMoov = buildBox('moov', [...mvex, ...trak]);
    final fragMp4 = Uint8List.fromList([...ftyp, ...fragMoov]);
    neutralizeFragmentedMp4Edts(fragMp4, 0);
    expect(ascii.decode(fragMp4), isNot(contains('edts')));
    expect(ascii.decode(fragMp4), contains('free'));

    // Non-fragmented MP4: no mvex -> edts should remain intact
    final progMoov = buildBox('moov', trak);
    final progMp4 = Uint8List.fromList([...ftyp, ...progMoov]);
    neutralizeFragmentedMp4Edts(progMp4, 0);
    expect(ascii.decode(progMp4), contains('edts'));

    // Non-zero offset should not modify buffer
    final nonZero = Uint8List.fromList([...ftyp, ...fragMoov]);
    neutralizeFragmentedMp4Edts(nonZero, 1024);
    expect(ascii.decode(nonZero), contains('edts'));
  });

  test('WindowsAudioProxy forwards headers, handles ranges, and patches edts', () async {
    HttpOverrides.global = null;
    Uint8List buildBox(String type, List<int> payload) {
      final out = Uint8List(8 + payload.length);
      ByteData.sublistView(out).setUint32(0, out.length);
      out.setRange(4, 8, ascii.encode(type));
      out.setRange(8, out.length, payload);
      return out;
    }

    final ftyp = buildBox('ftyp', [0, 0, 0, 0]);
    final edts = buildBox('edts', [0, 0, 0, 0, 0, 0, 0, 1]);
    final trak = buildBox('trak', edts);
    final mvex = buildBox('mvex', [0, 0, 0, 0]);
    final moov = buildBox('moov', [...mvex, ...trak]);
    final mdat = buildBox('mdat', List<int>.filled(64, 0xAA));
    final payload = Uint8List.fromList([...ftyp, ...moov, ...mdat]);

    String? receivedUa;
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((req) async {
      receivedUa = req.headers.value('user-agent');
      final range = req.headers.value('range');
      final match = range != null
          ? RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)
          : null;
      final start = match != null ? int.parse(match.group(1)!) : 0;
      final end = (match != null && match.group(2)!.isNotEmpty)
          ? int.parse(match.group(2)!).clamp(start, payload.length - 1)
          : payload.length - 1;
      final slice = payload.sublist(start, end + 1);
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(
        'Content-Range',
        'bytes $start-$end/${payload.length}',
      );
      req.response.contentLength = slice.length;
      req.response.add(slice);
      await req.response.close();
    });

    final proxiedUrl = await WindowsAudioProxy.instance.registerStream(
      AudioStreamInfo(
        url: 'http://127.0.0.1:${upstream.port}/stream',
        headers: const {'User-Agent': 'TestYtmClient/1.0'},
        mimeType: 'audio/mp4',
      ),
    );
    addTearDown(WindowsAudioProxy.instance.dispose);
    expect(proxiedUrl, endsWith('.m4a'));

    final client = HttpClient();
    addTearDown(client.close);

    final req = await client.getUrl(Uri.parse(proxiedUrl));
    req.headers.set('Range', 'bytes=0-');
    final resp = await req.close();
    final bytes = await resp.fold<List<int>>([], (a, b) => a..addAll(b));

    expect(receivedUa, 'TestYtmClient/1.0');
    expect(bytes.length, payload.length);
    expect(latin1.decode(bytes), isNot(contains('edts')));
    expect(latin1.decode(bytes), contains('free'));
  });

  test('DwaniPlayerProvider ignores stale/duplicate fallback completion events',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    const apGlobal = MethodChannel('xyz.luan/audioplayers.global');
    const apMain = MethodChannel('xyz.luan/audioplayers');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(apGlobal, (_) async => null);
    messenger.setMockMethodCallHandler(apMain, (_) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(apGlobal, null);
      messenger.setMockMethodCallHandler(apMain, null);
    });

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);

    const s1 = SongItem(videoId: 's1', title: 'One', artists: [], thumbnailUrl: '');
    const s2 = SongItem(videoId: 's2', title: 'Two', artists: [], thumbnailUrl: '');
    const s3 = SongItem(videoId: 's3', title: 'Three', artists: [], thumbnailUrl: '');

    player.debugSetQueue([s1, s2, s3], currentIndex: 0);

    // While loading, completion must be ignored (no auto-skip).
    player.debugSimulateFallbackComplete(isLoading: true);
    expect(player.currentIndex, 0);

    // When ready, completion advances once to track 2 (index 1).
    player.debugSimulateFallbackComplete(isLoading: false);
    expect(player.currentIndex, 1);

    // A duplicate completion while track 2 is loading must NOT skip to track 3.
    player.debugSimulateFallbackComplete();
    expect(player.currentIndex, 1);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    player.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  testWidgets('NowPlayingScreen supports swipe skip, double-tap seek/like, swipe up lyrics, and swipe down dismiss',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const s1 = SongItem(
      videoId: 'g1',
      title: 'Track One',
      artists: [ArtistRef(name: 'Artist One')],
      thumbnailUrl: '',
      durationSeconds: 180,
    );
    const s2 = SongItem(
      videoId: 'g2',
      title: 'Track Two',
      artists: [ArtistRef(name: 'Artist Two')],
      thumbnailUrl: '',
      durationSeconds: 200,
    );
    player.debugSetQueue([s1, s2], currentIndex: 0);
    player.debugSetLyrics(
      const LyricsResult(
        syncedLines: [
          LyricLine(timeMs: 1000, text: 'Line one'),
          LyricLine(timeMs: 5000, text: 'Line two'),
        ],
        source: 'LRCLIB',
      ),
      position: const Duration(seconds: 30),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const NowPlayingScreen()),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final artArea = find.byKey(const ValueKey('artwork_gesture_area'));
    expect(artArea, findsOneWidget);

    final rect = tester.getRect(artArea);

    // Double-tap center -> toggle like
    await tester.tapAt(rect.center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(rect.center);
    await tester.pump();
    expect(library.isLiked('g1'), isTrue);
    expect(find.text('Liked'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 750));

    // Double-tap right -> +10s seek
    final rightTap = Offset(rect.left + rect.width * 0.85, rect.center.dy);
    await tester.tapAt(rightTap);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(rightTap);
    await tester.pump();
    expect(find.text('+10s'), findsOneWidget);
    expect(player.position.inSeconds, 40);
    await tester.pump(const Duration(milliseconds: 750));

    // Double-tap left -> -10s seek
    final leftTap = Offset(rect.left + rect.width * 0.15, rect.center.dy);
    await tester.tapAt(leftTap);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(leftTap);
    await tester.pump();
    expect(find.text('-10s'), findsOneWidget);
    expect(player.position.inSeconds, 30);
    await tester.pump(const Duration(milliseconds: 750));

    // Swipe up on artwork -> open lyrics
    await tester.fling(artArea, const Offset(0, -180), 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('lyrics_synced')), findsOneWidget);

    // Toggle back to artwork before swipe-skip test
    await tester.tap(find.byIcon(Icons.lyrics_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(artArea, findsOneWidget);

    // Horizontal swipe left -> skip next
    await tester.fling(artArea, const Offset(-220, 0), 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(player.currentIndex, 1);
    expect(find.text('Track Two'), findsWidgets);

    // Horizontal swipe right -> skip previous
    await tester.fling(artArea, const Offset(220, 0), 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(player.currentIndex, 0);
    expect(find.text('Track One'), findsWidgets);

    // Swipe down on top header -> dismiss NowPlayingScreen
    await tester.fling(find.text('NOW PLAYING'), const Offset(0, 220), 900);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.text('Open'), findsOneWidget);

    // Drain any in-flight 10s lyrics fetch timers started during skip gestures.
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('MiniPlayer swipe up opens NowPlayingScreen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'm1',
      title: 'Swipe Mini',
      artists: [ArtistRef(name: 'Artist')],
      thumbnailUrl: '',
      durationSeconds: 180,
    );
    player.debugSetQueue([song], currentIndex: 0);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.fling(find.byType(MiniPlayer), const Offset(0, -120), 700);
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('DwaniSettingsProvider persists backgroundPlayEnabled setting', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    expect(settings.backgroundPlayEnabled, isTrue);
    await settings.setBackgroundPlayEnabled(false);
    expect(settings.backgroundPlayEnabled, isFalse);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.backgroundPlayEnabled, isFalse);
  });

  test('BackgroundPlaybackService routes native media commands and syncs Windows state',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final calls = <MethodCall>[];
    const channel = MethodChannel('com.music.dwani.dwani_music/background_audio');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final events = <String>[];
    final bg = BackgroundPlaybackService.instance;
    bg.onPlayRequested = () async => events.add('play');
    bg.onPauseRequested = () async => events.add('pause');
    bg.onTogglePlayPauseRequested = () async => events.add('toggle');
    bg.onSkipNextRequested = () async => events.add('next');
    bg.onSkipPreviousRequested = () async => events.add('prev');
    bg.onStopRequested = () async => events.add('stop');

    await bg.setBackgroundPlayEnabled(true);
    await bg.syncNowPlaying(
      song: const SongItem(
        videoId: 'w1',
        title: 'Skyfall',
        artists: [ArtistRef(name: 'Adele')],
        thumbnailUrl: '',
      ),
      isPlaying: true,
      hasNext: true,
      hasPrevious: false,
    );

    expect(calls.map((c) => c.method), ['setBackgroundPlayEnabled', 'updateNowPlaying']);
    final nowPlayingArgs = calls[1].arguments as Map<Object?, Object?>;
    expect(nowPlayingArgs['title'], 'Skyfall');
    expect(nowPlayingArgs['artist'], 'Adele');
    expect(nowPlayingArgs['isPlaying'], isTrue);

    await bg.debugHandleMediaCommand('play');
    await bg.debugHandleMediaCommand('pause');
    await bg.debugHandleMediaCommand('togglePlayPause');
    await bg.debugHandleMediaCommand('next');
    await bg.debugHandleMediaCommand('previous');
    await bg.debugHandleMediaCommand('stop');

    expect(events, ['play', 'pause', 'toggle', 'next', 'prev', 'stop']);
  });

  testWidgets('SettingsScreen renders and toggles Background Playback',
      (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();
    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Playback & Background'), findsOneWidget);
    expect(find.text('Background Playback'), findsOneWidget);
    expect(settings.backgroundPlayEnabled, isTrue);

    await tester.tap(find.text('Background Playback'));
    await tester.pump();
    expect(settings.backgroundPlayEnabled, isFalse);
  });

  test('ShakeToSkipService detects double-peak shake and enforces sensitivity & cooldown',
      () async {
    final shake = ShakeToSkipService.instance;
    shake.debugResetState();
    addTearDown(() {
      shake.onShakeTriggered = null;
      shake.debugResetState();
    });

    int triggers = 0;
    shake.onShakeTriggered = () async {
      triggers++;
    };
    await shake.configure(enabled: true, sensitivity: ShakeSensitivity.medium);

    final t0 = DateTime(2026, 1, 1, 12, 0, 0);
    // Single bump above threshold (2.15g = ~21.1 m/s^2) must NOT trigger.
    expect(await shake.processAccelerationSample(24, 0, 0, now: t0), isFalse);
    expect(triggers, 0);

    // Second peak too soon (< 70ms) ignored.
    expect(
      await shake.processAccelerationSample(
        24,
        0,
        0,
        now: t0.add(const Duration(milliseconds: 30)),
      ),
      isFalse,
    );

    // Second peak at 140ms triggers shake!
    expect(
      await shake.processAccelerationSample(
        24,
        0,
        0,
        now: t0.add(const Duration(milliseconds: 140)),
      ),
      isTrue,
    );
    expect(triggers, 1);

    // Within 1200ms cooldown -> ignored.
    expect(
      await shake.processAccelerationSample(
        24,
        0,
        0,
        now: t0.add(const Duration(milliseconds: 500)),
      ),
      isFalse,
    );
    expect(
      await shake.processAccelerationSample(
        24,
        0,
        0,
        now: t0.add(const Duration(milliseconds: 700)),
      ),
      isFalse,
    );
    expect(triggers, 1);

    // Low sensitivity rejects moderate shake (2.2g), high sensitivity accepts it (1.9g).
    await shake.configure(enabled: true, sensitivity: ShakeSensitivity.low);
    final t1 = t0.add(const Duration(seconds: 2));
    expect(await shake.processAccelerationSample(22, 0, 0, now: t1), isFalse);
    expect(
      await shake.processAccelerationSample(
        22,
        0,
        0,
        now: t1.add(const Duration(milliseconds: 150)),
      ),
      isFalse,
    );

    await shake.configure(enabled: true, sensitivity: ShakeSensitivity.high);
    final t2 = t0.add(const Duration(seconds: 4));
    expect(await shake.processAccelerationSample(19, 0, 0, now: t2), isFalse);
    expect(
      await shake.processAccelerationSample(
        19,
        0,
        0,
        now: t2.add(const Duration(milliseconds: 150)),
      ),
      isTrue,
    );
    expect(triggers, 2);
  });

  test('DwaniSettingsProvider persists shakeToSkipEnabled and shakeSensitivity',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    expect(settings.shakeToSkipEnabled, isTrue);
    expect(settings.shakeSensitivity, ShakeSensitivity.medium);

    await settings.setShakeToSkipEnabled(false);
    await settings.setShakeSensitivity(ShakeSensitivity.low);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.shakeToSkipEnabled, isFalse);
    expect(reloaded.shakeSensitivity, ShakeSensitivity.low);
  });

  testWidgets('NowPlayingScreen skips track on shake and SettingsScreen controls sensitivity',
      (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const s1 = SongItem(
      videoId: 'sh1',
      title: 'Before Shake',
      artists: [ArtistRef(name: 'Artist One')],
      thumbnailUrl: '',
      durationSeconds: 180,
    );
    const s2 = SongItem(
      videoId: 'sh2',
      title: 'After Shake',
      artists: [ArtistRef(name: 'Artist Two')],
      thumbnailUrl: '',
      durationSeconds: 200,
    );
    player.debugSetQueue([s1, s2], currentIndex: 0);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: NowPlayingScreen()),
      ),
    );
    await tester.pump();

    ShakeToSkipService.instance.debugResetState();
    await ShakeToSkipService.instance.debugSimulateShake(
      now: DateTime(2026, 1, 1, 12, 0, 0),
    );
    await tester.pump();

    expect(player.currentIndex, 1);
    expect(find.text('After Shake'), findsWidgets);
    expect(find.text('Shake • Next Track'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(seconds: 11));

    // Verify SettingsScreen renders Shake to Change Track and sensitivity selector
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    await tester.scrollUntilVisible(find.text('Shake to Change Track'), 120);
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(find.text('Shake to Change Track'), findsOneWidget);
    expect(find.text('Low'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);

    await tester.tap(find.text('High'));
    await tester.pump();
    expect(settings.shakeSensitivity, ShakeSensitivity.high);

    await tester.ensureVisible(find.text('Shake to Change Track'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shake to Change Track'));
    await tester.pump();
    expect(settings.shakeToSkipEnabled, isFalse);
  });

  test('DwaniPlayerProvider auto-recovers when stream playback fails', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final prevPrepTimeout = AudioPlayer.preparationTimeout;
    AudioPlayer.preparationTimeout = const Duration(milliseconds: 50);
    addTearDown(() {
      AudioPlayer.preparationTimeout = prevPrepTimeout;
      debugDefaultTargetPlatformOverride = null;
    });

    const apGlobal = MethodChannel('xyz.luan/audioplayers.global');
    const apMain = MethodChannel('xyz.luan/audioplayers');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const failUrls = <String>{
      'https://example.com/bad-fresh.m4a',
      'https://example.com/stale-cached.m4a',
      'https://example.com/bad-2.m4a',
    };
    messenger.setMockMethodCallHandler(apGlobal, (_) async => null);
    messenger.setMockMethodCallHandler(apMain, (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      final playerId = args?['playerId'] as String?;
      if (call.method == 'setSourceUrl') {
        final url = args?['url'] as String? ?? '';
        if (failUrls.contains(url)) {
          throw PlatformException(code: '403', message: 'HTTP 403 Forbidden');
        }
        if (playerId != null) {
          Future<void>.microtask(() {
            messenger.handlePlatformMessage(
              'xyz.luan/audioplayers/events/$playerId',
              const StandardMethodCodec().encodeSuccessEnvelope(
                <String, Object?>{'event': 'audio.onPrepared', 'value': true},
              ),
              (_) {},
            );
          });
        }
      } else if (call.method == 'getCurrentPosition' ||
          call.method == 'getDuration') {
        return 0;
      }
      return null;
    });
    // Register messenger cleanup BEFORE player.dispose (addTearDown runs LIFO).
    addTearDown(() {
      messenger.setMockMethodCallHandler(apGlobal, null);
      messenger.setMockMethodCallHandler(apMain, null);
    });

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);

    const kalyani = SongItem(
      videoId: 'zAiIgYOH4Ys',
      title: 'KALYANI (Remix)',
      artists: [ArtistRef(name: 'ARJN')],
      thumbnailUrl: '',
    );

    // 1. Fresh client URL fails -> excludes failed clientTag and retries with forceRefresh=true.
    final calls1 = <({bool forceRefresh, Set<String> excludeClients})>[];
    player.debugStreamResolver = (
      vid, {
      required quality,
      required forceRefresh,
      required excludeClients,
    }) async {
      calls1.add((forceRefresh: forceRefresh, excludeClients: excludeClients));
      if (!forceRefresh) {
        return const AudioStreamInfo(
          url: 'https://example.com/bad-fresh.m4a',
          headers: {},
          mimeType: 'audio/mp4',
          clientTag: 'ANDROID_SDKLESS',
          fromCache: false,
        );
      }
      return const AudioStreamInfo(
        url: 'https://example.com/good-fallback.m4a',
        headers: {},
        mimeType: 'audio/mp4',
        clientTag: 'VISIONOS',
        fromCache: false,
      );
    };

    await player.playSong(kalyani, autoFetchRadio: false);
    expect(calls1.length, 2);
    expect(calls1[0].forceRefresh, isFalse);
    expect(calls1[0].excludeClients, isEmpty);
    expect(calls1[1].forceRefresh, isTrue);
    expect(calls1[1].excludeClients, {'ANDROID_SDKLESS'});
    expect(player.errorMessage, isNull);
    expect(player.isLoading, isFalse);

    // 2. Cached URL fails -> forceRefresh=true WITHOUT excluding its clientTag.
    final calls2 = <({bool forceRefresh, Set<String> excludeClients})>[];
    player.debugStreamResolver = (
      vid, {
      required quality,
      required forceRefresh,
      required excludeClients,
    }) async {
      calls2.add((forceRefresh: forceRefresh, excludeClients: excludeClients));
      if (!forceRefresh) {
        return const AudioStreamInfo(
          url: 'https://example.com/stale-cached.m4a',
          headers: {},
          mimeType: 'audio/mp4',
          clientTag: 'ANDROID_SDKLESS',
          fromCache: true,
        );
      }
      return const AudioStreamInfo(
        url: 'https://example.com/good-refreshed.m4a',
        headers: {},
        mimeType: 'audio/mp4',
        clientTag: 'ANDROID_SDKLESS',
        fromCache: false,
      );
    };

    await player.retryCurrent();
    expect(calls2.length, 2);
    expect(calls2[1].forceRefresh, isTrue);
    expect(calls2[1].excludeClients, isEmpty);
    expect(player.errorMessage, isNull);

    // 3. Recovery attempt also fails -> stops after 1 retry and surfaces error message.
    var calls3 = 0;
    player.debugStreamResolver = (
      vid, {
      required quality,
      required forceRefresh,
      required excludeClients,
    }) async {
      calls3++;
      return const AudioStreamInfo(
        url: 'https://example.com/bad-2.m4a',
        headers: {},
        mimeType: 'audio/mp4',
        clientTag: 'VISIONOS',
      );
    };

    await player.retryCurrent();
    expect(calls3, 2);
    expect(player.errorMessage, 'Unable to stream "KALYANI (Remix)". Tap retry or skip.');
    expect(player.isLoading, isFalse);

    // 4. Multi-client recovery accumulates failed clients across hops until a working client is found.
    final multiExcludeHistory = <Set<String>>[];
    player.debugStreamResolver = (
      vid, {
      required quality,
      required forceRefresh,
      required excludeClients,
    }) async {
      multiExcludeHistory.add(Set<String>.from(excludeClients));
      if (!excludeClients.contains('ANDROID_VR')) {
        return const AudioStreamInfo(
          url: 'https://example.com/bad-fresh.m4a',
          headers: {},
          mimeType: 'audio/mp4',
          clientTag: 'ANDROID_VR',
        );
      }
      if (!excludeClients.contains('VISIONOS')) {
        return const AudioStreamInfo(
          url: 'https://example.com/bad-2.m4a',
          headers: {},
          mimeType: 'audio/mp4',
          clientTag: 'VISIONOS',
        );
      }
      return const AudioStreamInfo(
        url: 'https://example.com/good-third-hop.m4a',
        headers: {},
        mimeType: 'audio/mp4',
        clientTag: 'ANDROID_SDKLESS',
      );
    };

    await player.retryCurrent();
    expect(multiExcludeHistory, [
      <String>{},
      {'ANDROID_VR'},
      {'ANDROID_VR', 'VISIONOS'},
    ]);
    expect(player.errorMessage, isNull);
    expect(player.isLoading, isFalse);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    player.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  test('AudioStreamInfo copyWith preserves metadata and tracks fromCache', () {
    const base = AudioStreamInfo(
      url: 'https://example.com/a.m4a',
      headers: {'User-Agent': 'UA'},
      mimeType: 'audio/mp4',
      bitrateBps: 128000,
      sampleRateHz: 48000,
      channels: 2,
      codec: 'mp4a.40.2',
      clientTag: 'ANDROID_SDKLESS',
    );
    expect(base.fromCache, isFalse);
    final cached = base.copyWith(fromCache: true);
    expect(cached.fromCache, isTrue);
    expect(cached.url, base.url);
    expect(cached.headers, base.headers);
    expect(cached.clientTag, 'ANDROID_SDKLESS');
  });

  test('DwaniSpotifyProvider bridges native Spotify SDK channel, persists config, and plays in Dwani',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    const channel = MethodChannel('com.music.dwani.dwani_music/spotify_sdk');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final recordedCalls = <MethodCall>[];
    bool connectedState = false;

    messenger.setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call);
      switch (call.method) {
        case 'isSpotifyInstalled':
          return <String, dynamic>{
            'installed': true,
            'packageName': 'com.spotify.music',
          };
        case 'isConnected':
          return connectedState;
        case 'authorize':
          return <String, dynamic>{
            'accessToken': 'test-spotify-token',
            'expiresIn': 3600,
          };
        case 'connect':
          connectedState = true;
          return <String, dynamic>{'connected': true};
        case 'disconnect':
          connectedState = false;
          return true;
        case 'getUserCapabilities':
          return <String, dynamic>{'canPlayOnDemand': true};
        case 'getPlayerState':
          return <String, dynamic>{
            'trackName': 'Midnight City',
            'trackUri': 'spotify:track:123',
            'artistName': 'M83',
            'albumName': 'Hurry Up',
            'durationMs': 243000,
            'positionMs': 12000,
            'isPaused': false,
            'isShuffling': false,
            'repeatMode': 'off',
          };
        case 'getRecommendedItems':
          return <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'rec1',
              'uri': 'spotify:playlist:rec1',
              'title': 'Daily Mix 1',
              'subtitle': 'M83, Kavinsky',
              'playable': true,
              'hasChildren': true,
            },
          ];
        case 'playUri':
        case 'pause':
        case 'resume':
        case 'skipNext':
        case 'seekTo':
          return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    SharedPreferences.setMockInitialValues({});
    final spotify = DwaniSpotifyProvider();
    addTearDown(spotify.dispose);
    await spotify.load();

    expect(spotify.isSpotifyInstalled, isTrue);
    expect(spotify.hasClientId, isFalse);

    await spotify.saveConfig(clientId: 'client_id_abc123');
    expect(spotify.hasClientId, isTrue);
    expect(spotify.redirectUri, SpotifyService.defaultRedirectUri);

    final reloaded = DwaniSpotifyProvider();
    addTearDown(reloaded.dispose);
    await reloaded.load();
    expect(reloaded.clientId, 'client_id_abc123');

    final connected = await spotify.connectAppRemote();
    expect(connected, isTrue);
    expect(spotify.isConnected, isTrue);
    expect(spotify.canPlayOnDemand, isTrue);
    expect(spotify.playerState?.trackName, 'Midnight City');
    expect(spotify.recommendedItems.length, 1);
    expect(spotify.recommendedItems.first.title, 'Daily Mix 1');

    // Toggle play/pause should call pause when playing
    await spotify.togglePlayPause();
    await spotify.skipNext();
    await spotify.seekTo(const Duration(seconds: 45));
    expect(
      recordedCalls.map((c) => c.method),
      containsAll(['connect', 'getPlayerState', 'pause', 'skipNext', 'seekTo']),
    );

    // Simulate native player state push callback
    await SpotifyService.instance.debugHandleMethodCall(
      const MethodCall('onPlayerStateChanged', <String, dynamic>{
        'trackName': 'Starlight',
        'trackUri': 'spotify:track:999',
        'artistName': 'Muse',
        'durationMs': 240000,
        'positionMs': 5000,
        'isPaused': true,
      }),
    );
    expect(spotify.playerState?.trackName, 'Starlight');
    expect(spotify.playerState?.isPaused, isTrue);

    await spotify.disconnectAppRemote();
    expect(spotify.isConnected, isFalse);
  });

  test('DwaniSpotifyProvider.playTrackInDwani resolves Spotify track into DwaniPlayerProvider',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final prevPrepTimeout = AudioPlayer.preparationTimeout;
    AudioPlayer.preparationTimeout = const Duration(milliseconds: 50);
    addTearDown(() {
      AudioPlayer.preparationTimeout = prevPrepTimeout;
      debugDefaultTargetPlatformOverride = null;
    });

    const apGlobal = MethodChannel('xyz.luan/audioplayers.global');
    const apMain = MethodChannel('xyz.luan/audioplayers');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(apGlobal, (_) async => null);
    messenger.setMockMethodCallHandler(apMain, (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      final playerId = args?['playerId'] as String?;
      if (call.method == 'setSourceUrl' && playerId != null) {
        Future<void>.microtask(() {
          messenger.handlePlatformMessage(
            'xyz.luan/audioplayers/events/$playerId',
            const StandardMethodCodec().encodeSuccessEnvelope(
              <String, Object?>{'event': 'audio.onPrepared', 'value': true},
            ),
            (_) {},
          );
        });
      } else if (call.method == 'getCurrentPosition' ||
          call.method == 'getDuration') {
        return 0;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(apGlobal, null);
      messenger.setMockMethodCallHandler(apMain, null);
    });

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final spotify = DwaniSpotifyProvider();
    await settings.load();
    await library.load();
    await spotify.load();
    addTearDown(spotify.dispose);

    final dwaniPlayer = DwaniPlayerProvider(library: library, settings: settings);
    dwaniPlayer.debugStreamResolver = (
      vid, {
      required quality,
      required forceRefresh,
      required excludeClients,
    }) async =>
        const AudioStreamInfo(
          url: 'https://example.com/audio.m4a',
          headers: {},
          mimeType: 'audio/mp4',
        );

    spotify.debugDwaniSearcher = (_) async => const [
          SongItem(
            videoId: 'yt_starlight',
            title: 'Starlight',
            artists: [ArtistRef(name: 'Muse')],
            thumbnailUrl: '',
          ),
        ];

    final played = await spotify.playTrackInDwani(
      const SpotifyTrackItem(
        id: '999',
        uri: 'spotify:track:999',
        title: 'Starlight',
        artists: 'Muse',
      ),
      dwaniPlayer,
    );
    expect(played?.videoId, 'yt_starlight');
    expect(dwaniPlayer.currentSong?.title, 'Starlight');

    await Future<void>.delayed(const Duration(milliseconds: 50));
    dwaniPlayer.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  testWidgets('LibraryScreen opens SpotifyScreen and saves Spotify Client ID',
      (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    const channel = MethodChannel('com.music.dwani.dwani_music/spotify_sdk');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isSpotifyInstalled') {
        return <String, dynamic>{'installed': false};
      }
      if (call.method == 'isConnected') return false;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    final spotify = DwaniSpotifyProvider();
    await settings.load();
    await library.load();
    await auth.load();
    await spotify.load();
    addTearDown(spotify.dispose);

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniSpotifyProvider>.value(value: spotify),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: LibraryScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Spotify'), findsOneWidget);
    await tester.tap(find.text('Spotify'));
    await tester.pumpAndSettle();

    expect(find.byType(SpotifyScreen), findsOneWidget);
    expect(find.text('Spotify SDK'), findsOneWidget);
    expect(find.text('Spotify Developer Credentials'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'my_client_id_42');
    await tester.tap(find.text('Save Credentials'));
    await tester.pump();

    expect(spotify.clientId, 'my_client_id_42');
    expect(find.text('Spotify Developer Credentials'), findsNothing);
  });

  testWidgets('HomePlaylistsSection renders playlists, mixes, and creates new playlist',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(
          home: Scaffold(body: HomePlaylistsSection()),
        ),
      ),
    );
    await tester.pump();

    // Empty state offers Create Playlist card and + New button
    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('Create Playlist'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);

    // Create a playlist via the + New button dialog
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Road Trip');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(library.playlists.length, 1);
    expect(find.text('Road Trip'), findsOneWidget);
    expect(find.text('0 tracks'), findsOneWidget);

    // Like a song and save a remote playlist -> Liked Songs, Replay Mix, and saved playlist appear
    const song = SongItem(
      videoId: 'pl_song_1',
      title: 'Ocean Eyes',
      artists: [ArtistRef(name: 'Billie Eilish')],
      thumbnailUrl: '',
    );
    await library.toggleLike(song);
    await library.toggleSaveCollection(
      const HomeCardItem(
        type: HomeCardType.playlist,
        title: 'Late Night Vibes',
        subtitle: '50 tracks',
        thumbnailUrl: '',
        browseId: 'VLPL_late_night',
      ),
    );
    await tester.pump();

    expect(find.text('Liked Songs'), findsOneWidget);
    expect(find.text('Replay Mix'), findsOneWidget);
    expect(find.text('Late Night Vibes'), findsOneWidget);

    // Tapping local playlist opens CollectionDetailScreen
    await tester.tap(find.text('Road Trip'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDetailScreen), findsOneWidget);
    expect(find.text('Road Trip'), findsOneWidget);
  });

  testWidgets('HomeScreen displays Playlists section at top of feed',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();
    await library.createPlaylist('Chill Beats');

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('Chill Beats'), findsOneWidget);
  });

  test('JioSaavnService parses responses, selects quality, and persists baseUrl',
      () async {
    SharedPreferences.setMockInitialValues({});
    final saavn = JioSaavnService.instance;
    await saavn.setBaseUrl(null);
    expect(saavn.baseUrl, JioSaavnService.defaultBaseUrl);

    expect(JioSaavnService.isSaavnSongId('saavn:abc123'), isTrue);
    expect(JioSaavnService.isSaavnSongId('saavn:album:alb1'), isFalse);
    expect(JioSaavnService.isSaavnBrowseId('saavn:album:alb1'), isTrue);
    expect(JioSaavnService.isSaavnBrowseId('saavn:playlist:pl1'), isTrue);
    expect(JioSaavnService.isSaavnBrowseId('saavn:artist:ar1'), isTrue);
    expect(JioSaavnService.rawSongId('saavn:abc123'), 'abc123');
    expect(
      JioSaavnService.decodeHtmlEntities('Love &amp; &quot;Peace&#039;s&quot;'),
      'Love & "Peace\'s"',
    );
    expect(
      JioSaavnService.normalizeBaseUrl('my-saavn.example.com/'),
      'https://my-saavn.example.com',
    );

    saavn.debugClient = MockClient((req) async {
      final path = req.url.path;
      if (path == '/api/search/songs') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'results': [
                {
                  'id': 'js_song_1',
                  'name': 'Tum Hi Ho &amp; More',
                  'duration': 262,
                  'playCount': 1500000,
                  'album': {'id': 'alb_1', 'name': 'Aashiqui 2'},
                  'artists': {
                    'primary': [
                      {'id': 'art_1', 'name': 'Arijit Singh'},
                    ],
                  },
                  'image': [
                    {
                      'quality': '150x150',
                      'url': 'https://img.example/150.jpg',
                    },
                    {
                      'quality': '500x500',
                      'url': 'https://img.example/500.jpg',
                    },
                  ],
                  'downloadUrl': [
                    {
                      'quality': '96kbps',
                      'url': 'https://aac.example/song_96.mp4',
                    },
                    {
                      'quality': '160kbps',
                      'url': 'https://aac.example/song_160.mp4',
                    },
                    {
                      'quality': '320kbps',
                      'url': 'https://aac.example/song_320.mp4',
                    },
                  ],
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      } else if (path == '/api/songs/js_song_1') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                'id': 'js_song_1',
                'downloadUrl': [
                  {
                    'quality': '160kbps',
                    'url': 'https://aac.example/fresh_160.mp4',
                  },
                  {
                    'quality': '320kbps',
                    'url': 'https://aac.example/fresh_320.mp4',
                  },
                ],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      } else if (path == '/api/albums') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'id': 'alb_1',
              'name': 'Aashiqui 2',
              'year': '2013',
              'image': [
                {'quality': '500x500', 'url': 'https://img.example/alb.jpg'},
              ],
              'songs': [
                {
                  'id': 'js_song_1',
                  'name': 'Tum Hi Ho',
                  'duration': 262,
                  'artists': {
                    'primary': [
                      {'id': 'art_1', 'name': 'Arijit Singh'},
                    ],
                  },
                  'image': [],
                  'downloadUrl': [],
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      } else if (path == '/api/artists') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'id': 'art_1',
              'name': 'Arijit Singh',
              'followerCount': 2400000,
              'image': [
                {'quality': '500x500', 'url': 'https://img.example/art.jpg'},
              ],
              'topSongs': [],
              'topAlbums': [],
              'singles': [],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    });
    addTearDown(() async {
      saavn.debugClient = null;
      await saavn.setBaseUrl(null);
    });

    await saavn.setBaseUrl('https://custom.saavn.local/');
    expect(saavn.baseUrl, 'https://custom.saavn.local');
    expect(saavn.isUsingCustomServer, isTrue);

    final reloaded = JioSaavnService.instance;
    await reloaded.loadConfig();
    expect(reloaded.baseUrl, 'https://custom.saavn.local');

    final songs = await saavn.searchSongs('Tum Hi Ho');
    expect(songs.length, 1);
    expect(songs.first.videoId, 'saavn:js_song_1');
    expect(songs.first.title, 'Tum Hi Ho & More');
    expect(songs.first.artistText, 'Arijit Singh');
    expect(songs.first.artists.first.browseId, 'saavn:artist:art_1');
    expect(songs.first.album?.browseId, 'saavn:album:alb_1');
    expect(songs.first.thumbnailUrl, 'https://img.example/500.jpg');
    expect(songs.first.views, '1.5M plays');

    // Uses cached downloadUrls and picks quality tier accurately
    final hi = await saavn.getAudioStreamInfo(
      'saavn:js_song_1',
      quality: AudioQualityTier.lossless,
    );
    expect(hi.url, 'https://aac.example/song_320.mp4');
    expect(hi.bitrateBps, 320000);
    expect(hi.clientTag, 'JIOSAAVN');

    final std = await saavn.getAudioStreamInfo(
      'saavn:js_song_1',
      quality: AudioQualityTier.standard,
    );
    expect(std.url, 'https://aac.example/song_160.mp4');
    expect(std.bitrateBps, 160000);

    // Force refresh hits /api/songs/{id}
    final refreshed = await saavn.getAudioStreamInfo(
      'saavn:js_song_1',
      forceRefresh: true,
    );
    expect(refreshed.url, 'https://aac.example/fresh_320.mp4');

    // Browse album and artist
    final album = await saavn.getBrowseDetail('saavn:album:alb_1');
    expect(album.title, 'Aashiqui 2');
    expect(album.isAlbum, isTrue);
    expect(album.tracks.length, 1);

    final artist = await saavn.getArtistDetail('saavn:artist:art_1');
    expect(artist.name, 'Arijit Singh');
    expect(artist.thumbnailUrl, 'https://img.example/art.jpg');
  });

  testWidgets('LibraryScreen and SearchScreen integrate JioSaavn source and screen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await JioSaavnService.instance.setBaseUrl(null);

    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    // 1. SearchScreen has YouTube Music / JioSaavn / Both source chips
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: SearchScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('YouTube Music'), findsOneWidget);
    expect(find.text('JioSaavn'), findsOneWidget);
    expect(find.text('Both'), findsOneWidget);

    await tester.tap(find.text('JioSaavn'));
    await tester.pump();
    expect(
      find.text('Search JioSaavn songs, albums, artists...'),
      findsOneWidget,
    );

    // 2. LibraryScreen displays JioSaavn card and opens JioSaavnScreen
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: LibraryScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('JioSaavn'), findsOneWidget);
    await tester.tap(find.text('JioSaavn'));
    await tester.pumpAndSettle();

    expect(find.byType(JioSaavnScreen), findsOneWidget);
    expect(find.text('JioSaavn API Endpoint'), findsOneWidget);
  });

  test('LyricsService supports LRCLIB, KuGou, YouTube Music, JioSaavn, Lyrics.ovh, and Auto synced preference',
      () async {
    final lyrics = LyricsService.instance;
    lyrics.clearCache();

    lyrics.debugClient = MockClient((req) async {
      final host = req.url.host;
      final path = req.url.path;

      if (host == 'lrclib.net') {
        // LRCLIB returns only plain lyrics for this test track, so Auto should prefer KuGou synced!
        if (path == '/api/get' && req.url.queryParameters['track_name'] == 'Hello') {
          return http.Response(
            jsonEncode({'plainLyrics': 'Plain hello from LRCLIB'}),
            200,
          );
        }
        return http.Response('[]', 404);
      }

      if (host == 'krcs.kugou.com') {
        return http.Response(
          jsonEncode({
            'candidates': [
              {'id': 'kg1', 'accesskey': 'ak1', 'duration': 295000},
            ],
          }),
          200,
        );
      }
      if (host == 'lyrics.kugou.com') {
        final lrc = '[00:01.00]Hello from KuGou\n[00:05.50]Second line';
        return http.Response(
          jsonEncode({'content': base64Encode(utf8.encode(lrc))}),
          200,
        );
      }

      if (host == 'music.youtube.com' && path.endsWith('/next')) {
        return http.Response(
          jsonEncode({
            'contents': {
              'singleColumnMusicWatchNextResultsRenderer': {
                'tabbedRenderer': {
                  'watchNextTabbedResultsRenderer': {
                    'tabs': [
                      {
                        'tabRenderer': {
                          'title': 'Lyrics',
                          'endpoint': {
                            'browseEndpoint': {'browseId': 'MPLYt_test123'},
                          },
                        },
                      },
                    ],
                  },
                },
              },
            },
          }),
          200,
        );
      }
      if (host == 'music.youtube.com' && path.endsWith('/browse')) {
        return http.Response(
          jsonEncode({
            'contents': {
              'sectionListRenderer': {
                'contents': [
                  {
                    'musicDescriptionShelfRenderer': {
                      'description': {
                        'runs': [
                          {'text': 'YTM line one\nYTM line two'},
                        ],
                      },
                      'footer': {
                        'runs': [
                          {'text': 'Source: Musixmatch'},
                        ],
                      },
                    },
                  },
                ],
              },
            },
          }),
          200,
        );
      }

      if (host == 'www.jiosaavn.com') {
        return http.Response(
          jsonEncode({
            'lyrics': 'Tum Hi Ho&amp;More<br>Ab Tum Hi Ho',
          }),
          200,
        );
      }

      if (host == 'api.lyrics.ovh') {
        return http.Response(
          jsonEncode({'lyrics': 'Lyrics ovh line 1\r\nLyrics ovh line 2'}),
          200,
        );
      }

      return http.Response('{}', 404);
    });

    addTearDown(() {
      lyrics.debugClient = null;
      lyrics.clearCache();
    });

    const ytSong = SongItem(
      videoId: 'YQHsXMglC9A',
      title: 'Hello',
      artists: [ArtistRef(name: 'Adele')],
      thumbnailUrl: '',
      durationSeconds: 295,
    );
    const saavnSong = SongItem(
      videoId: 'saavn:aRZbUYD7',
      title: 'Tum Hi Ho',
      artists: [ArtistRef(name: 'Arijit Singh')],
      thumbnailUrl: '',
      durationSeconds: 262,
    );

    // 1. Auto prefers KuGou synced over LRCLIB plain
    final autoRes = await lyrics.getLyrics(ytSong);
    expect(autoRes, isNotNull);
    expect(autoRes!.source, 'KuGou');
    expect(autoRes.hasSynced, isTrue);
    expect(autoRes.syncedLines.first.text, 'Hello from KuGou');

    // 2. Explicit LRCLIB
    final lrcRes = await lyrics.getLyrics(
      ytSong,
      provider: LyricsProviderType.lrclib,
    );
    expect(lrcRes?.source, 'LRCLIB');
    expect(lrcRes?.plainLyrics, 'Plain hello from LRCLIB');

    // 3. Explicit YouTube Music
    final ytmRes = await lyrics.getLyrics(
      ytSong,
      provider: LyricsProviderType.youtubeMusic,
    );
    expect(ytmRes?.source, 'YouTube Music (Musixmatch)');
    expect(ytmRes?.plainLyrics, 'YTM line one\nYTM line two');

    // 4. Explicit JioSaavn (converts <br> and HTML entities)
    final saavnRes = await lyrics.getLyrics(
      saavnSong,
      provider: LyricsProviderType.jiosaavn,
    );
    expect(saavnRes?.source, 'JioSaavn');
    expect(saavnRes?.plainLyrics, 'Tum Hi Ho&More\nAb Tum Hi Ho');

    // 5. Explicit Lyrics.ovh
    final ovhRes = await lyrics.getLyrics(
      ytSong,
      provider: LyricsProviderType.lyricsOvh,
    );
    expect(ovhRes?.source, 'Lyrics.ovh');
    expect(ovhRes?.plainLyrics, 'Lyrics ovh line 1\nLyrics ovh line 2');
  });

  test('DwaniSettingsProvider persists lyricsProvider selection', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();
    expect(settings.lyricsProvider, LyricsProviderType.auto);

    await settings.setLyricsProvider(LyricsProviderType.kugou);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.lyricsProvider, LyricsProviderType.kugou);
  });

  testWidgets('NowPlayingScreen shows synced lyrics only and switches synced providers; SettingsScreen configures default',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final lyricsSvc = LyricsService.instance;
    lyricsSvc.clearCache();
    lyricsSvc.debugClient = MockClient((req) async {
      if (req.url.host == 'lrclib.net') {
        return http.Response(
          jsonEncode({
            'syncedLyrics': '[00:01.00]Switched LRCLIB Synced Line',
            'plainLyrics': 'Plain LRCLIB fallback',
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    addTearDown(() {
      lyricsSvc.debugClient = null;
      lyricsSvc.clearCache();
    });

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'saavn:lyric_song_1',
      title: 'Test Track',
      artists: [ArtistRef(name: 'Test Artist')],
      thumbnailUrl: '',
      durationSeconds: 180,
    );
    player.debugSetQueue([song], currentIndex: 0);
    // Plain-only lyrics must not render in NowPlayingScreen inline strip or full view
    player.debugSetLyrics(
      const LyricsResult(
        plainLyrics: 'Unsynced plain lyric line',
        source: 'JioSaavn',
      ),
      position: const Duration(milliseconds: 1200),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: NowPlayingScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Unsynced plain lyric line'), findsNothing);

    // Open full lyrics view -> shows synced unavailable empty state
    await tester.tap(find.byIcon(Icons.lyrics_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lyrics_empty')), findsOneWidget);
    expect(
      find.text('Synced lyrics not available for this track'),
      findsOneWidget,
    );
    expect(find.text('Unsynced plain lyric line'), findsNothing);

    // Set synced KuGou lyrics and verify synced rendering
    player.debugSetLyrics(
      const LyricsResult(
        syncedLines: [LyricLine(timeMs: 1000, text: 'Synced KuGou Line')],
        source: 'KuGou',
      ),
      position: const Duration(milliseconds: 1200),
    );
    await tester.pumpAndSettle();

    expect(find.text('KuGou • Synced'), findsOneWidget);
    expect(find.text('Synced KuGou Line'), findsOneWidget);
    expect(find.text('Provider'), findsOneWidget);

    // Switch provider -> sheet only offers synced-capable providers
    await tester.tap(find.text('Provider'));
    await tester.pumpAndSettle();
    expect(
      find.text('Switch synced lyrics source for this track'),
      findsOneWidget,
    );
    expect(find.text('JioSaavn'), findsNothing);
    expect(find.text('Lyrics.ovh'), findsNothing);

    await tester.tap(find.text('LRCLIB'));
    await tester.pumpAndSettle();

    expect(find.text('LRCLIB • Synced'), findsOneWidget);
    expect(find.text('Switched LRCLIB Synced Line'), findsOneWidget);

    // Verify SettingsScreen Lyrics Provider tile updates default
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    await tester.scrollUntilVisible(find.text('Lyrics Provider'), 160);
    await tester.ensureVisible(find.text('Lyrics Provider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lyrics Provider'));
    await tester.pumpAndSettle();

    expect(find.text('Default Lyrics Provider'), findsOneWidget);
    await tester.tap(find.text('KuGou'));
    await tester.pumpAndSettle();
    expect(settings.lyricsProvider, LyricsProviderType.kugou);
  });

  test('DownloadService downloads, persists, removes, and DwaniPlayerProvider plays offline file first',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final prevPrepTimeout = AudioPlayer.preparationTimeout;
    AudioPlayer.preparationTimeout = const Duration(milliseconds: 50);

    final tempDir = await Directory.systemTemp.createTemp('dwani_dl_test_');
    final dlService = DownloadService.instance;
    await dlService.clearAllDownloads();

    dlService.debugDirectoryProvider = () async => tempDir;
    dlService.debugStreamResolver = (song, quality) async => const AudioStreamInfo(
          url: 'https://cdn.example/offline_song.m4a',
          headers: {},
          mimeType: 'audio/mp4',
          bitrateBps: 256000,
          sampleRateHz: 44100,
          channels: 2,
          codec: 'mp4a.40.2',
        );
    dlService.debugClient = MockClient.streaming((req, body) async {
      final bytes = Uint8List.fromList(List<int>.filled(4096, 7));
      return http.StreamedResponse(
        Stream<List<int>>.fromIterable([bytes]),
        200,
        contentLength: bytes.length,
      );
    });

    const apGlobal = MethodChannel('xyz.luan/audioplayers.global');
    const apMain = MethodChannel('xyz.luan/audioplayers');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? playedSourcePath;
    messenger.setMockMethodCallHandler(apGlobal, (_) async => null);
    messenger.setMockMethodCallHandler(apMain, (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      final playerId = args?['playerId'] as String?;
      if (call.method == 'setSourceUrl') {
        playedSourcePath = args?['url'] as String?;
        if (playerId != null) {
          Future<void>.microtask(() {
            messenger.handlePlatformMessage(
              'xyz.luan/audioplayers/events/$playerId',
              const StandardMethodCodec().encodeSuccessEnvelope(
                <String, Object?>{'event': 'audio.onPrepared', 'value': true},
              ),
              (_) {},
            );
          });
        }
      } else if (call.method == 'getCurrentPosition' ||
          call.method == 'getDuration') {
        return 0;
      }
      return null;
    });

    addTearDown(() async {
      await dlService.clearAllDownloads();
      dlService.debugDirectoryProvider = null;
      dlService.debugStreamResolver = null;
      dlService.debugClient = null;
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
      messenger.setMockMethodCallHandler(apGlobal, null);
      messenger.setMockMethodCallHandler(apMain, null);
      AudioPlayer.preparationTimeout = prevPrepTimeout;
      debugDefaultTargetPlatformOverride = null;
    });

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    const song = SongItem(
      videoId: 'dl_track_1',
      title: 'Offline Anthem',
      artists: [ArtistRef(name: 'Dwani Artist')],
      thumbnailUrl: '',
      durationSeconds: 190,
    );

    final entry = await library.downloadSong(song);
    expect(File(entry.filePath).existsSync(), isTrue);
    expect(entry.fileSizeBytes, 4096);
    expect(library.isDownloaded(song.videoId), isTrue);
    expect(library.downloadedSongs.length, 1);

    // Reload from SharedPreferences and verify file persistence.
    await dlService.load();
    expect(dlService.isDownloaded(song.videoId), isTrue);

    // Playback must use local downloaded file without invoking network resolver.
    final player = DwaniPlayerProvider(library: library, settings: settings);
    var networkResolverCalled = false;
    player.debugStreamResolver = (
      vid, {
      required quality,
      required forceRefresh,
      required excludeClients,
    }) async {
      networkResolverCalled = true;
      throw StateError('Should not resolve remote stream when offline file exists');
    };

    await player.playSong(song, autoFetchRadio: false);
    expect(networkResolverCalled, isFalse);
    expect(playedSourcePath, entry.filePath);
    expect(player.currentAudioSpecs?.bitrateKbps, 256);

    // Remove download deletes disk file and clears library state.
    await library.removeDownload(song.videoId);
    expect(library.isDownloaded(song.videoId), isFalse);
    expect(library.downloadedSongs, isEmpty);
    expect(File(entry.filePath).existsSync(), isFalse);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    player.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  testWidgets('Song actions sheet downloads and removes track, and LibraryScreen opens Downloads',
      (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final tempDir = Directory.systemTemp.createTempSync('dwani_dl_ui_');
    final dlService = DownloadService.instance;
    await dlService.clearAllDownloads();

    dlService.debugDirectoryProvider = () async => tempDir;
    dlService.debugStreamResolver = (song, quality) async => const AudioStreamInfo(
          url: 'https://cdn.example/punchiri.m4a',
          headers: {},
          mimeType: 'audio/mp4',
          bitrateBps: 192000,
        );
    dlService.debugClient = MockClient.streaming((req, body) async {
      final bytes = Uint8List.fromList(List<int>.filled(2048, 3));
      return http.StreamedResponse(
        Stream<List<int>>.fromIterable([bytes]),
        200,
        contentLength: bytes.length,
      );
    });

    addTearDown(() {
      dlService.debugDirectoryProvider = null;
      dlService.debugStreamResolver = null;
      dlService.debugClient = null;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'punchiri_1',
      title: 'Punchiri',
      artists: [ArtistRef(name: 'Eechuu, Suhas, Chris Wayne')],
      thumbnailUrl: '',
      durationSeconds: 210,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SongTile(song: song, onTap: () {}),
          ),
        ),
      ),
    );
    await tester.pump();

    // Open song actions bottom sheet
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Download'), findsOneWidget);
    await tester.tap(find.text('Download'));
    await tester.pump();
    for (var i = 0; i < 40 && library.isDownloading(song.videoId); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(library.isDownloading(song.videoId), isFalse);
    await tester.pumpAndSettle();

    expect(library.isDownloaded(song.videoId), isTrue);
    expect(find.byIcon(Icons.download_done_rounded), findsOneWidget);

    // Re-open actions sheet -> shows Downloaded & Tap to remove
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Downloaded'), findsOneWidget);
    expect(find.text('2 KB • Tap to remove'), findsOneWidget);

    // Dismiss sheet before switching widget tree
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Verify LibraryScreen shows Downloads card and navigates to Downloads screen
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: LibraryScreen()),
      ),
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.text('Downloads'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('1 offline track • 2 KB'), findsOneWidget);

    await tester.tap(find.text('Downloads'));
    await tester.pumpAndSettle();

    expect(find.byType(CollectionDetailScreen), findsOneWidget);
    expect(find.text('Punchiri'), findsOneWidget);

    // Remove from Downloads via actions sheet inside CollectionDetailScreen
    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Downloaded'));
    await tester.pump();
    for (var i = 0;
        i < 40 && find.text('No tracks found.').evaluate().isEmpty;
        i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(library.isDownloaded(song.videoId), isFalse);
    expect(library.downloadedSongs, isEmpty);
    expect(find.text('No tracks found.'), findsOneWidget);
    await dlService.clearAllDownloads();
  });

  test('WindowsAudioProxy streams payloads larger than initial chunk continuously',
      () async {
    HttpOverrides.global = null;
    final payload = Uint8List.fromList(
      List<int>.generate(600 * 1024, (i) => i & 0xFF),
    );
    var upstreamRequests = 0;

    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((req) async {
      upstreamRequests++;
      final range = req.headers.value('range');
      final match = range != null
          ? RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)
          : null;
      final start = match != null ? int.parse(match.group(1)!) : 0;
      final end = (match != null && match.group(2)!.isNotEmpty)
          ? int.parse(match.group(2)!).clamp(start, payload.length - 1)
          : payload.length - 1;
      final slice = payload.sublist(start, end + 1);
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(
        'Content-Range',
        'bytes $start-$end/${payload.length}',
      );
      req.response.contentLength = slice.length;
      req.response.add(slice);
      await req.response.close();
    });

    final proxiedUrl = await WindowsAudioProxy.instance.registerStream(
      AudioStreamInfo(
        url: 'http://127.0.0.1:${upstream.port}/large.m4a',
        headers: const {'User-Agent': 'TestYtmClient/1.0'},
        mimeType: 'audio/mp4',
      ),
    );
    addTearDown(WindowsAudioProxy.instance.dispose);

    final client = HttpClient();
    addTearDown(client.close);
    final req = await client.getUrl(Uri.parse(proxiedUrl));
    final resp = await req.close();
    final bytes = await resp.fold<List<int>>([], (a, b) => a..addAll(b));

    expect(bytes.length, payload.length);
    expect(bytes, equals(payload));
    // Initial 256 KB prefetch + 1 continuous upstream stream for the remaining bytes
    expect(upstreamRequests, 2);
  });

  testWidgets('NowPlayingScreen renders neon pulse waveform, volume pill, remaining time, and options menu',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await settings.setPlayerTheme(DwaniPlayerThemeMode.auroraGlass);
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'neon1',
      title: 'NEON PULSE',
      artists: [ArtistRef(name: 'Astral Drift')],
      thumbnailUrl: '',
      durationSeconds: 232,
    );
    player.debugSetQueue([song], currentIndex: 0);
    player.debugSetLyrics(
      null,
      position: const Duration(seconds: 134), // 2:14 elapsed, -1:38 remaining
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: NowPlayingScreen()),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('neon_pulse_waveform')), findsOneWidget);
    expect(find.text('2:14'), findsOneWidget);
    expect(find.text('-1:38'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

    await player.setVolume(0.45);
    await tester.pump();
    expect(player.volume, closeTo(0.45, 0.01));

    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Start Radio'), findsOneWidget);
    expect(find.text('Sleep Timer'), findsOneWidget);
    expect(find.text('Song Options'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('HomeScreen renders aurora glass greeting, mood pills, 2-column Quick Picks, Recently Played, and Top Mixes',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    await library.recordPlay(
      const SongItem(
        videoId: 'hist1',
        title: 'Echoes of You',
        artists: [ArtistRef(name: 'Astral Drift')],
        thumbnailUrl: '',
      ),
    );

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const feed = HomeFeedData(
      sections: [
        HomeSection(
          title: 'Quick Picks',
          isQuickPicks: true,
          songs: [
            SongItem(
              videoId: 'qp1',
              title: 'Midnight Drift',
              artists: [ArtistRef(name: 'Astral Drift')],
              thumbnailUrl: '',
            ),
            SongItem(
              videoId: 'qp2',
              title: 'Neon Pulse',
              artists: [ArtistRef(name: 'Astral Drift')],
              thumbnailUrl: '',
            ),
            SongItem(
              videoId: 'qp3',
              title: 'Astral Wave',
              artists: [ArtistRef(name: 'Wave Artist')],
              thumbnailUrl: '',
            ),
            SongItem(
              videoId: 'qp4',
              title: 'Quiet Storm',
              artists: [ArtistRef(name: 'Storm Artist')],
              thumbnailUrl: '',
            ),
            SongItem(
              videoId: 'qp5',
              title: 'Hyperdrive',
              artists: [ArtistRef(name: 'Drive Artist')],
              thumbnailUrl: '',
            ),
            SongItem(
              videoId: 'qp6',
              title: 'Velvet Echo',
              artists: [ArtistRef(name: 'Echo Artist')],
              thumbnailUrl: '',
            ),
          ],
        ),
      ],
      featuredPlaylists: [
        HomeCardItem(
          type: HomeCardType.playlist,
          title: 'Daily Mix 1',
          subtitle: 'Curated for you',
          thumbnailUrl: '',
          browseId: 'VL_daily_1',
        ),
      ],
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: const HomeScreen(debugInitialFeed: feed),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Good '), findsOneWidget);
    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Relax'), findsOneWidget);

    expect(find.text('Quick Picks'), findsOneWidget);
    expect(find.text('Midnight Drift'), findsOneWidget);
    expect(find.text('Neon Pulse'), findsOneWidget);
    expect(find.text('Velvet Echo'), findsOneWidget);

    final outerScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Recently Played'),
      180,
      scrollable: outerScrollable,
    );
    expect(find.text('Recently Played'), findsOneWidget);
    expect(find.text('Echoes of You'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Top Mixes for You'),
      180,
      scrollable: outerScrollable,
    );
    expect(find.text('Top Mixes for You'), findsOneWidget);
    expect(find.text('Daily Mix 1'), findsOneWidget);

    // Switching mood chip updates playlist heading
    await tester.scrollUntilVisible(
      find.text('Relax'),
      -180,
      scrollable: outerScrollable,
    );
    await tester.tap(find.text('Relax'));
    await tester.pumpAndSettle();
    expect(find.text('Recently Played'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Relax Playlists'),
      180,
      scrollable: outerScrollable,
    );
    expect(find.text('Relax Playlists'), findsOneWidget);
  });

  test('AudioVisualizerService processes native FFT frames and position-locked beat fallback',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final vis = AudioVisualizerService.instance;
    const visChannel = MethodChannel('com.music.dwani.dwani_music/visualizer');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(visChannel, (call) async {
      if (call.method == 'hasPermission') return true;
      if (call.method == 'start') {
        return <String, Object?>{'active': true, 'needsPermission': false};
      }
      if (call.method == 'stop') return true;
      return null;
    });
    addTearDown(() async {
      await vis.stop();
      messenger.setMockMethodCallHandler(visChannel, null);
    });

    await vis.start(audioSessionId: 42);

    // Simulate a native FFT frame from Android/Windows audio capture
    final rawBands = List<double>.generate(
      VisualizerFrame.bandCount,
      (i) => i < 4 ? 0.92 : 0.25,
    );
    await messenger.handlePlatformMessage(
      'com.music.dwani.dwani_music/visualizer',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('onVisualizerFrame', <String, Object?>{
          'bands': rawBands,
          'beat': 0.88,
          'level': 0.52,
        }),
      ),
      (_) {},
    );

    expect(vis.frame.value.isLiveAudio, isTrue);
    expect(vis.frame.value.beat, closeTo(0.88, 0.001));
    expect(vis.frame.value.level, closeTo(0.52, 0.001));
    expect(vis.frame.value.bands.length, VisualizerFrame.bandCount);
    expect(vis.frame.value.bands.first, closeTo(0.92, 0.001));

    // Stop resets to idle and fallback reacts to playback position when playing
    await vis.stop();
    expect(vis.frame.value.beat, 0.0);

    vis.updateFallbackIfNeeded(
      isPlaying: true,
      position: Duration.zero,
      trackId: 'beat_track_1',
    );
    expect(vis.frame.value.isLiveAudio, isFalse);
    expect(vis.frame.value.beat, greaterThan(0.5));

    vis.updateFallbackIfNeeded(
      isPlaying: false,
      position: const Duration(seconds: 1),
      trackId: 'beat_track_1',
    );
    expect(vis.frame.value.beat, 0.0);
    expect(vis.frame.value.level, 0.0);
  });

  testWidgets('SettingsScreen renders dark glassmorphism style, search filter, and Theme picker',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);
    expect(find.text('Dwani'), findsOneWidget);

    // Search filters sections inline
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Theme');
    await tester.pumpAndSettle();
    expect(find.text('Preferences & Appearance'), findsOneWidget);
    expect(find.text('Playback & Background'), findsNothing);

    // Tap Theme row (via its cyan value label) -> opens Appearance Theme picker sheet
    expect(settings.themeMode, DwaniThemeMode.cyberPulse);
    await tester.tap(find.text('Cyber Pulse'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance Theme'), findsOneWidget);
    expect(find.text('Dark Glassmorphism'), findsOneWidget);
    expect(find.text('Midnight Violet'), findsOneWidget);
    expect(find.text('Emerald Aurora'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('AMOLED Black'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('AMOLED Black'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, DwaniThemeMode.amoled);

    // Switch again to Midnight Violet
    await tester.tap(find.text('AMOLED Black'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Midnight Violet'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, DwaniThemeMode.midnightViolet);

    // Switch to Crimson Velvet
    await tester.tap(find.text('Midnight Violet'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Crimson Velvet'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Crimson Velvet'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, DwaniThemeMode.crimsonGlass);

    // Clear search and scroll to footer
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Dwani v1.0.0'), 220);
    expect(find.text('Dwani v1.0.0'), findsOneWidget);
  });

  testWidgets('All UI screens render dark aurora glassmorphism containers under DwaniTheme.dark',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    // SearchScreen
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: DwaniTheme.buildTheme(DwaniThemeMode.dark),
          home: const SearchScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AuroraBackground), findsOneWidget);
    expect(find.byType(AuroraGlassCard), findsWidgets);
    expect(find.byType(AuroraGlassPill), findsNWidgets(3));

    // LibraryScreen
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: DwaniTheme.buildTheme(DwaniThemeMode.dark),
          home: const LibraryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AuroraBackground), findsOneWidget);
    expect(find.byType(AuroraGlassCard), findsWidgets);
    expect(find.byType(AuroraGlassIconButton), findsNWidgets(2));

    // CollectionDetailScreen
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: DwaniTheme.buildTheme(DwaniThemeMode.dark),
          home: CollectionDetailScreen.local(
            title: 'Aurora Mix',
            subtitle: '1 track',
            songs: const [
              SongItem(
                videoId: 'vid_aurora_1',
                title: 'Neon Pulse',
                artists: [ArtistRef(name: 'Astral Drift')],
                thumbnailUrl: '',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AuroraBackground), findsOneWidget);
    expect(find.text('Aurora Mix'), findsOneWidget);
    expect(find.text('Play All'), findsOneWidget);
    expect(find.text('Shuffle'), findsOneWidget);
  });

  testWidgets('DwaniTheme registers DwaniGlassTheme presets for every DwaniThemeMode',
      (WidgetTester tester) async {
    for (final mode in DwaniThemeMode.values) {
      final theme = DwaniTheme.buildTheme(mode);
      final glass = theme.extension<DwaniGlassTheme>();
      expect(glass, isNotNull);
      expect(glass!.mode, mode);
      expect(glass.isDark, mode != DwaniThemeMode.light);
      expect(glass.isAmoled, mode == DwaniThemeMode.amoled);
      expect(glass.activePillGradient.length, greaterThanOrEqualTo(2));
      expect(glass.progressGradient.length, greaterThanOrEqualTo(2));
    }

    // Verify lerp interpolates smoothly between presets
    final lerped = DwaniGlassTheme.darkGlassmorphism
        .lerp(DwaniGlassTheme.midnightViolet, 0.5);
    expect(lerped.backgroundGradient.length, 3);

    DwaniGlassTheme? resolved;
    await tester.pumpWidget(
      MaterialApp(
        theme: DwaniTheme.buildTheme(DwaniThemeMode.emeraldGlass),
        home: Builder(
          builder: (context) {
            resolved = DwaniGlassTheme.of(context);
            return const AuroraBackground(
              child: SizedBox.expand(),
            );
          },
        ),
      ),
    );
    expect(resolved, isNotNull);
    expect(resolved!.mode, DwaniThemeMode.emeraldGlass);
    expect(resolved!.accentPrimary, DwaniGlassTheme.emeraldGlass.accentPrimary);
  });

  test('HomeWidgetService syncs themed playback state, throttles progress ticks, and routes widget actions',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    const channel = MethodChannel('com.music.dwani.dwani_music/app_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'isPinSupported') return true;
      if (call.method == 'requestPinWidget') return true;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final hw = HomeWidgetService.instance;
    hw.debugResetSyncState();

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const s1 = SongItem(
      videoId: 'hw_1',
      title: 'Midnight Drift',
      artists: [ArtistRef(name: 'Astral Drift')],
      thumbnailUrl: 'https://lh3.googleusercontent.com/art=w544-h544-l90-rj',
      durationSeconds: 200,
    );
    const s2 = SongItem(
      videoId: 'hw_2',
      title: 'Neon Pulse',
      artists: [ArtistRef(name: 'Astral Drift')],
      thumbnailUrl: '',
      durationSeconds: 180,
    );

    calls.clear();
    hw.debugResetSyncState();

    // 1. Initial sync pushes full track + theme colors
    await hw.syncNowPlaying(
      song: s1,
      isPlaying: true,
      isLiked: false,
      position: const Duration(seconds: 10),
      duration: const Duration(seconds: 200),
      themeMode: DwaniThemeMode.midnightViolet,
    );
    expect(calls.length, 1);
    final args1 = calls.first.arguments as Map<Object?, Object?>;
    expect(args1['title'], 'Midnight Drift');
    expect(args1['artist'], 'Astral Drift');
    expect(args1['isPlaying'], isTrue);
    expect(args1['isLiked'], isFalse);
    expect(args1['themeMode'], 'midnightViolet');
    expect(
      args1['accentPrimaryColor'],
      DwaniGlassTheme.midnightViolet.accentPrimary.toARGB32(),
    );

    // 2. Progress-only update within 5s is throttled
    await hw.syncNowPlaying(
      song: s1,
      isPlaying: true,
      isLiked: false,
      position: const Duration(seconds: 11),
      duration: const Duration(seconds: 200),
      themeMode: DwaniThemeMode.midnightViolet,
    );
    expect(calls.length, 1);

    // 3. Like change pushes immediately
    await hw.syncNowPlaying(
      song: s1,
      isPlaying: true,
      isLiked: true,
      position: const Duration(seconds: 11),
      duration: const Duration(seconds: 200),
      themeMode: DwaniThemeMode.midnightViolet,
    );
    expect(calls.length, 2);
    expect((calls[1].arguments as Map<Object?, Object?>)['isLiked'], isTrue);

    // 4. Widget action callbacks toggle like and skip queue tracks on DwaniPlayerProvider
    player.debugSetQueue([s1, s2], currentIndex: 0);
    expect(library.isLiked('hw_1'), isFalse);
    await hw.debugHandleWidgetAction('toggleLike');
    expect(library.isLiked('hw_1'), isTrue);

    await hw.debugHandleWidgetAction('next');
    expect(player.currentIndex, 1);
    await hw.debugHandleWidgetAction('previous');
    expect(player.currentIndex, 0);

    // 5. Pinning helpers call platform channel cleanly
    expect(await hw.isPinSupported(), isTrue);
    expect(await hw.requestPinWidget(DwaniAppWidgetKind.player), isTrue);
    expect(
      calls.last.arguments,
      {'widgetType': 'player'},
    );

    await testerDrainCleanup();
  });

  testWidgets('SettingsScreen displays Home Screen Widgets sheet and pins widgets on Android',
      (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    const channel = MethodChannel('com.music.dwani.dwani_music/app_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final pinnedKinds = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isPinSupported') return true;
      if (call.method == 'requestPinWidget') {
        final args = call.arguments as Map<Object?, Object?>;
        pinnedKinds.add(args['widgetType'] as String);
        return true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: DwaniTheme.buildTheme(DwaniThemeMode.dark),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Home Screen Widgets'), 160);
    await tester.ensureVisible(find.text('Home Screen Widgets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home Screen Widgets'));
    await tester.pumpAndSettle();

    expect(find.text('Dwani Now Playing'), findsOneWidget);
    expect(find.text('Dwani Mini Bar'), findsOneWidget);
    expect(find.text('Add to Home'), findsNWidgets(2));

    await tester.tap(find.text('Add to Home').first);
    await tester.pumpAndSettle();

    expect(pinnedKinds, ['player']);
  });

  test('DwaniSettingsProvider persists DwaniPlayerThemeMode across reloads',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    expect(settings.playerTheme, DwaniPlayerThemeMode.auroraGlass);

    await settings.setPlayerTheme(DwaniPlayerThemeMode.cyberHud);
    expect(settings.playerTheme, DwaniPlayerThemeMode.cyberHud);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.playerTheme, DwaniPlayerThemeMode.cyberHud);

    await reloaded.setPlayerTheme(DwaniPlayerThemeMode.auroraGlass);
    final reloaded2 = DwaniSettingsProvider();
    await reloaded2.load();
    expect(reloaded2.playerTheme, DwaniPlayerThemeMode.auroraGlass);
  });

  testWidgets('NowPlayingScreen renders Cyber HUD theme and switches Player Theme live',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await settings.setPlayerTheme(DwaniPlayerThemeMode.cyberHud);
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'cyber1',
      title: 'NEON OVERDRIVE',
      artists: [ArtistRef(name: 'CYBER_PULSE')],
      thumbnailUrl: '',
      durationSeconds: 238,
    );
    player.debugSetQueue([song], currentIndex: 0);
    player.debugSetLyrics(
      null,
      position: const Duration(seconds: 102), // 1:42 / 3:58
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: NowPlayingScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('NOW PLAYING'), findsOneWidget);
    expect(find.text('// AUDIO_STREAM_01'), findsOneWidget);
    expect(find.text('1:42 / 3:58'), findsOneWidget);
    expect(find.byKey(const ValueKey('cyber_hud_spectrum')), findsOneWidget);
    expect(find.text('LYRICS'), findsOneWidget);
    expect(find.text('EQUALIZER'), findsOneWidget);
    expect(find.text('QUEUE'), findsOneWidget);

    // Switch to Aurora Glass directly from the Cyber HUD header palette button
    await tester.tap(find.byIcon(Icons.palette_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Player Theme'), findsOneWidget);
    expect(find.text('Cyber HUD'), findsOneWidget);
    expect(find.text('Aurora Glass'), findsOneWidget);

    await tester.tap(find.text('Aurora Glass'));
    await tester.pumpAndSettle();

    expect(settings.playerTheme, DwaniPlayerThemeMode.auroraGlass);
    expect(find.byKey(const ValueKey('neon_pulse_waveform')), findsOneWidget);
    expect(find.byKey(const ValueKey('cyber_hud_spectrum')), findsNothing);

    // Switch back to Cyber HUD via options menu
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Player Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cyber HUD'));
    await tester.pumpAndSettle();

    expect(settings.playerTheme, DwaniPlayerThemeMode.cyberHud);
    expect(find.byKey(const ValueKey('cyber_hud_spectrum')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('SettingsScreen allows switching Player Theme between Cyber HUD and Aurora Glass',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: DwaniTheme.buildTheme(DwaniThemeMode.dark),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Player Theme'), 160);
    await tester.ensureVisible(find.text('Player Theme'));
    await tester.pumpAndSettle();
    expect(find.text('Aurora Glass'), findsOneWidget);

    await tester.tap(find.text('Player Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cyber HUD'));
    await tester.pumpAndSettle();

    expect(settings.playerTheme, DwaniPlayerThemeMode.cyberHud);
    expect(find.text('Cyber HUD'), findsOneWidget);
  });

  testWidgets('Cyber Pulse theme styles HomeScreen, MiniPlayer, and LiquidGlassNavBar with cyan & magenta HUD',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    await settings.load();
    await library.load();
    await auth.load();

    expect(settings.themeMode, DwaniThemeMode.cyberPulse);

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'cyber_track_1',
      title: 'Neon Overdrive',
      artists: [ArtistRef(name: 'Cyber Pulse')],
      thumbnailUrl: '',
      durationSeconds: 238,
    );
    player.debugSetQueue([song], currentIndex: 0);

    const feed = HomeFeedData(
      sections: [
        HomeSection(
          title: 'For You',
          subtitle: 'CYBER_PULSE',
          cards: [
            HomeCardItem(
              type: HomeCardType.playlist,
              title: 'Matrix Rhythm',
              subtitle: 'Cyber Core',
              thumbnailUrl: '',
              browseId: 'VL_cyber_1',
            ),
          ],
        ),
      ],
    );

    int navIndex = 0;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: DwaniTheme.buildTheme(DwaniThemeMode.cyberPulse),
          home: Scaffold(
            body: Column(
              children: [
                const Expanded(child: HomeScreen(debugInitialFeed: feed)),
                const MiniPlayer(),
                LiquidGlassNavBar(
                  selectedIndex: navIndex,
                  onDestinationSelected: (i) => navIndex = i,
                  liquidGlassActive: false,
                  items: const [
                    LiquidGlassNavItem(
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home_rounded,
                      label: 'Home',
                    ),
                    LiquidGlassNavItem(
                      icon: Icons.search_outlined,
                      selectedIcon: Icons.search_rounded,
                      label: 'Search',
                    ),
                    LiquidGlassNavItem(
                      icon: Icons.library_music_outlined,
                      selectedIcon: Icons.library_music_rounded,
                      label: 'Library',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final cyberGlass = DwaniGlassTheme.forMode(DwaniThemeMode.cyberPulse);
    expect(cyberGlass.isCyber, isTrue);
    expect(cyberGlass.isDark, isTrue);

    expect(find.textContaining('Good '), findsOneWidget);
    expect(find.text('For You'), findsOneWidget);
    expect(find.text(' // CYBER_PULSE'), findsOneWidget);
    expect(find.text('Matrix Rhythm'), findsOneWidget);
    expect(find.text('Neon Overdrive'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
  });

  test(
    'YtMusicService skips 403-on-unranged-GET and 1 MiB-capped streams and selects working VISIONOS stream',
    () async {
      final clientOrder = <String>[];
      final mockClient = MockClient((request) async {
        final url = request.url.toString();
        if (url.contains('/youtubei/v1/visitor_id')) {
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'Cgvisitor_test_123456'},
            }),
            200,
          );
        }
        if (url.contains('/youtubei/v1/player')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final clientName =
              body['context']['client']['clientName'] as String;
          clientOrder.add(clientName);
          if (clientName == 'VISIONOS') {
            expect(body['context']['client']['clientVersion'], '1.02');
            expect(request.headers['X-YouTube-Client-Name'], '101');
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'streamingData': {
                  'adaptiveFormats': [
                    {
                      'itag': 140,
                      'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                      'bitrate': 130000,
                      'audioSampleRate': '44100',
                      'audioChannels': 2,
                      'contentLength': '2500000',
                      'url': 'https://cdn.example.com/visionos-good.m4a',
                    },
                  ],
                },
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 130000,
                    'contentLength': '2500000',
                    'url': 'https://cdn.example.com/capped-403.m4a',
                  },
                ],
              },
            }),
            200,
          );
        }
        if (url == 'https://cdn.example.com/capped-403.m4a') {
          final range = request.headers['Range'];
          if (range == null) {
            return http.Response('', 403);
          }
          if (range == 'bytes=0-1023') {
            return http.Response.bytes(List<int>.filled(16, 1), 206);
          }
          return http.Response('', 403);
        }
        if (url == 'https://cdn.example.com/visionos-good.m4a') {
          final range = request.headers['Range'];
          if (range == null) {
            return http.Response.bytes(List<int>.filled(32, 7), 200);
          }
          if (range == 'bytes=1100000-1101023') {
            return http.Response.bytes(List<int>.filled(32, 8), 206);
          }
          return http.Response('', 403);
        }
        return http.Response('Not found', 404);
      });

      final ytm = YtMusicService.forTesting(client: mockClient);
      addTearDown(ytm.dispose);

      // 1. Default resolution picks VISIONOS first and passes unranged + >1MiB probe.
      final info = await ytm.getAudioStreamInfo('vid_vision_ok');
      expect(clientOrder, ['VISIONOS']);
      expect(info.clientTag, 'VISIONOS');
      expect(info.url, 'https://cdn.example.com/visionos-good.m4a');

      // 2. When VISIONOS is excluded, broken client returning 403 on unranged GET is rejected.
      await expectLater(
        () => ytm.getAudioStreamInfo(
          'vid_broken',
          forceRefresh: true,
          excludeClients: {'VISIONOS', 'YT_EXPLODE_ANDROID', 'YT_EXPLODE_TV', 'YT_EXPLODE_SAFARI'},
        ),
        throwsException,
      );
    },
  );

  test(
    'YtMusicService falls back to sw.js_data visitorData and audio-only HLS playlist',
    () async {
      final mockClient = MockClient((request) async {
        final url = request.url.toString();
        if (url.contains('/youtubei/v1/visitor_id')) {
          return http.Response('err', 500);
        }
        if (url == 'https://www.youtube.com/sw.js_data') {
          return http.Response(')]}\'\n[["CgfallbackVisitorData123"]]', 200);
        }
        if (url.contains('/youtubei/v1/player')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(
            body['context']['client']['visitorData'],
            'CgfallbackVisitorData123',
          );
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'hlsManifestUrl': 'https://cdn.example.com/master.m3u8',
              },
            }),
            200,
          );
        }
        if (url == 'https://cdn.example.com/master.m3u8') {
          return http.Response(
            '#EXTM3U\n'
            '#EXT-X-MEDIA:URI="https://cdn.example.com/audio_233.m3u8",TYPE=AUDIO,GROUP-ID="233",DEFAULT=YES\n'
            '#EXT-X-MEDIA:URI="https://cdn.example.com/audio_234.m3u8",TYPE=AUDIO,GROUP-ID="234",DEFAULT=YES\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=800000,AUDIO="234"\n'
            'https://cdn.example.com/video_360.m3u8\n',
            200,
          );
        }
        if (url == 'https://cdn.example.com/audio_234.m3u8') {
          return http.Response('#EXTM3U\n#EXTINF:5.0,\nhttps://cdn.example.com/seg0.ts\n', 200);
        }
        return http.Response('Not found', 404);
      });

      final ytm = YtMusicService.forTesting(client: mockClient);
      addTearDown(ytm.dispose);

      final info = await ytm.getAudioStreamInfo('vid_hls_only');
      expect(info.clientTag, 'VISIONOS');
      expect(info.mimeType, 'application/x-mpegURL');
      expect(info.url, 'https://cdn.example.com/audio_234.m3u8');
    },
  );

  test(
    'DownloadService downloads chunked 206 Partial Content streams completely',
    () async {
      SharedPreferences.setMockInitialValues({});
      final tempDir =
          await Directory.systemTemp.createTemp('dwani_dl_chunked_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final payload = Uint8List.fromList(
        List<int>.generate(700 * 1024, (i) => (i * 7) & 0xFF),
      );
      var rangeRequests = 0;

      final dlService = DownloadService.instance;
      await dlService.load();
      dlService.debugDirectoryProvider = () async => tempDir;
      dlService.debugClient = MockClient((req) async {
        rangeRequests++;
        final range = req.headers['Range'] ?? '';
        final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
        final start = m != null ? int.parse(m.group(1)!) : 0;
        final end = m != null
            ? int.parse(m.group(2)!).clamp(start, payload.length - 1)
            : payload.length - 1;
        final slice = payload.sublist(start, end + 1);
        return http.Response.bytes(
          slice,
          206,
          headers: {
            'content-range': 'bytes $start-$end/${payload.length}',
            'content-length': '${slice.length}',
          },
        );
      });
      dlService.debugStreamResolver = (song, quality) async =>
          const AudioStreamInfo(
            url: 'https://cdn.example.com/chunked.m4a',
            headers: {'User-Agent': 'TestAgent'},
            mimeType: 'audio/mp4',
            bitrateBps: 128000,
          );
      addTearDown(() async {
        dlService.debugDirectoryProvider = null;
        dlService.debugClient = null;
        dlService.debugStreamResolver = null;
        await dlService.clearAllDownloads();
      });

      const song = SongItem(
        videoId: 'chunk_test_1',
        title: 'Chunked Song',
        artists: [ArtistRef(name: 'Test Artist')],
        thumbnailUrl: '',
      );
      final downloaded = await dlService.downloadSong(song);
      final saved = await File(downloaded.filePath).readAsBytes();
      expect(rangeRequests, 2);
      expect(saved.length, payload.length);
      expect(saved, equals(payload));
    },
  );
}

Future<void> testerDrainCleanup() async {
  await Future<void>.delayed(const Duration(milliseconds: 20));
}
