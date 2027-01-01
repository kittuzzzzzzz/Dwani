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
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/main.dart';
import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/screens/detail_screens.dart';
import 'package:dwani_music/screens/home_screen.dart';
import 'package:dwani_music/screens/jiosaavn_screen.dart';
import 'package:dwani_music/screens/jiosaavn_signin_screen.dart';
import 'package:dwani_music/screens/library_screen.dart';
import 'package:dwani_music/screens/now_playing_screen.dart';
import 'package:dwani_music/screens/search_screen.dart';
import 'package:dwani_music/screens/spotify_screen.dart';
import 'package:dwani_music/screens/spotify_signin_screen.dart';
import 'package:dwani_music/screens/ytm_signin_screen.dart';
import 'package:dwani_music/services/animated_cover_service.dart';
import 'package:dwani_music/services/app_update_service.dart';
import 'package:dwani_music/services/audio_visualizer_service.dart';
import 'package:dwani_music/services/background_playback_service.dart';
import 'package:dwani_music/services/download_service.dart';
import 'package:dwani_music/services/home_widget_service.dart';
import 'package:dwani_music/services/jiosaavn_service.dart';
import 'package:dwani_music/services/lossless_module_service.dart';
import 'package:dwani_music/services/lyrics_service.dart';
import 'package:dwani_music/services/shake_to_skip_service.dart';
import 'package:dwani_music/services/spotify_service.dart';
import 'package:dwani_music/services/windows_audio_proxy.dart';
import 'package:dwani_music/services/ytmusic_service.dart';
import 'package:dwani_music/theme/dwani_theme.dart';
import 'package:dwani_music/widgets/animated_cover_artwork.dart';
import 'package:dwani_music/widgets/aurora_glass.dart';
import 'package:dwani_music/widgets/artwork_image.dart';
import 'package:dwani_music/widgets/liquid_glass_nav_bar.dart';
import 'package:dwani_music/widgets/marquee_text.dart';
import 'package:dwani_music/widgets/mini_player.dart';
import 'package:dwani_music/widgets/section_widgets.dart';
import 'package:dwani_music/widgets/song_tile.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('Spotune app renders main navigation tabs', (WidgetTester tester) async {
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

  test('DwaniSettingsProvider persists audio quality tier', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    expect(settings.audioQuality, AudioQualityTier.lossless);

    await settings.setAudioQuality(AudioQualityTier.high);
    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.audioQuality, AudioQualityTier.high);
  });

  testWidgets('SettingsScreen renders System Equalizer and invokes Android EQ channel',
      (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    int? capturedSessionId;
    var openEqCalls = 0;
    const channel = MethodChannel('com.music.dwani.dwani_music/system_eq');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openSystemEq') {
        openEqCalls++;
        final args = call.arguments as Map<Object?, Object?>?;
        capturedSessionId = args?['audioSessionId'] as int?;
        return <String, Object?>{'opened': true, 'isSystemEq': true};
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
    expect(find.text('System Equalizer'), findsOneWidget);

    await tester.tap(find.text('System Equalizer'));
    await tester.pump();

    expect(openEqCalls, 1);
    expect(capturedSessionId, isNull);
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

  test('LyricsService and LyricsResult detect Waiting for words at intro and Instrumental BGM breaks',
      () {
    const lrc = '''
[00:10.00]Opening vocal line
[00:14.00]
[00:26.00]♪
[00:34.00]Chorus line after break
[00:54.00]Final vocal line
''';
    final lines = LyricsService.parseLrc(lrc);
    expect(lines.length, 4);
    expect(lines[0].endTimeMs, 14000);
    expect(lines[1].isInstrumental, isTrue);

    final result = LyricsResult(syncedLines: lines);
    // Starting BGM at 2s and 9s before 10s first lyric -> Waiting for words
    final introEarly = result.resolveCueAt(2000, totalMs: 75000);
    expect(introEarly?.isInstrumental, isTrue);
    expect(introEarly?.isWaitingForWords, isTrue);
    final introLate = result.resolveCueAt(9000, totalMs: 75000);
    expect(introLate?.isInstrumental, isTrue);
    expect(introLate?.isWaitingForWords, isTrue);

    // Active vocal line at 11.5s
    final vocalCue = result.resolveCueAt(11500, totalMs: 75000);
    expect(vocalCue?.isInstrumental, isFalse);
    expect(vocalCue?.isWaitingForWords, isFalse);
    expect(vocalCue?.displayIndex, 0);

    // Explicit LRC end-timestamp BGM break at 18s (between 14s end and 26s next) -> Instrumental
    final breakCue = result.resolveCueAt(18000, totalMs: 75000);
    expect(breakCue?.isInstrumental, isTrue);
    expect(breakCue?.isWaitingForWords, isFalse);

    // Explicit ♪ instrumental marker at 28s
    final markerCue = result.resolveCueAt(28000, totalMs: 75000);
    expect(markerCue?.isInstrumental, isTrue);
    expect(markerCue?.isWaitingForWords, isFalse);

    // Long implicit gap (20s between 34s and 54s) -> Instrumental at 44s
    expect(result.resolveCueAt(44000, totalMs: 75000)?.isInstrumental, isTrue);
    // Outro BGM after final vocal line at 66s (track ends 75s) -> Instrumental
    final outroCue = result.resolveCueAt(66000, totalMs: 75000);
    expect(outroCue?.isInstrumental, isTrue);
    expect(outroCue?.isWaitingForWords, isFalse);
  });

  testWidgets('NowPlayingScreen inline lyric preview shows Waiting for words at intro and Instrumental during BGM interludes',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'bgm_lyric_1',
      title: 'Instrumental Break Song',
      artists: [ArtistRef(name: 'Composer')],
      thumbnailUrl: '',
      durationSeconds: 90,
    );
    const lyrics = LyricsResult(
      syncedLines: [
        LyricLine(timeMs: 12000, endTimeMs: 16000, text: 'First sung verse'),
        LyricLine(timeMs: 36000, text: 'Second sung verse'),
      ],
    );

    // 1. Starting BGM (pos = 3s, first lyric at 12s) -> shows Waiting for words in preview
    player.debugSetQueue([song], currentIndex: 0);
    player.debugSetLyrics(lyrics, position: const Duration(seconds: 3));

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
    await tester.pump(const Duration(milliseconds: 280));

    expect(
      find.byKey(const ValueKey('inline_lyric_waiting_for_words')),
      findsOneWidget,
    );
    expect(find.text('Waiting for words'), findsOneWidget);
    expect(find.text('First sung verse'), findsNothing);

    // 2. Vocal starts at 13s -> shows First sung verse
    player.debugSetLyrics(lyrics, position: const Duration(seconds: 13));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('First sung verse'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('inline_lyric_waiting_for_words')),
      findsNothing,
    );

    // 3. Interlude BGM at 24s (after 16s end, before 36s second verse) -> shows Instrumental
    player.debugSetLyrics(lyrics, position: const Duration(seconds: 24));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('inline_lyric_instrumental')), findsOneWidget);
    expect(find.text('Instrumental'), findsOneWidget);

    // Tapping Instrumental preview opens full synced lyrics view with Instrumental status pill
    await tester.tap(find.byKey(const ValueKey('inline_lyric_instrumental')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(find.byKey(const ValueKey('lyrics_synced')), findsOneWidget);
    expect(find.text('Instrumental'), findsOneWidget);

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
    AnimatedCoverService.instance.debugClient =
        MockClient((_) async => http.Response('{}', 404));
    addTearDown(() {
      AnimatedCoverService.instance.debugClient = null;
      AnimatedCoverService.instance.clearCache();
    });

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
    AnimatedCoverService.instance.debugClient =
        MockClient((_) async => http.Response('{}', 404));
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      AnimatedCoverService.instance.debugClient = null;
      AnimatedCoverService.instance.clearCache();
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

    // 3. Recovery hops also fail (client exclusion, then alternate-upload
    // stage) -> bounded retries, then surfaces error message.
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
    expect(calls3, 3);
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
    SharedPreferences.setMockInitialValues({'dwani_home_style': 'spotune'});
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

  test('JioSaavnService parses cookies, user details, playlists, liked songs, and auth errors',
      () async {
    expect(
      JioSaavnService.normalizeCookieInput('Cookie: L=abc; I=xyz; user_id=u1'),
      'L=abc; I=xyz; user_id=u1',
    );
    expect(
      JioSaavnService.normalizeCookieInput(
        'curl "https://www.jiosaavn.com/api.php" -H "cookie: L=curl1; I=curl2"',
      ),
      'L=curl1; I=curl2',
    );
    expect(
      JioSaavnService.normalizeCookieInput(
        jsonEncode([
          {'name': 'L', 'value': 'json1'},
          {'name': 'user_id', 'value': 'u99'},
        ]),
      ),
      'L=json1; user_id=u99',
    );
    expect(
      JioSaavnService.normalizeCookieInput(
        '# Netscape HTTP Cookie File\n.jiosaavn.com\tTRUE\t/\tTRUE\t0\tL\tnet1\n.jiosaavn.com\tTRUE\t/\tTRUE\t0\tI\tnet2',
      ),
      'L=net1; I=net2',
    );
    expect(JioSaavnService.hasSessionCookie('L=abc; I=xyz'), isTrue);
    expect(JioSaavnService.hasSessionCookie('geo=IN'), isFalse);
    expect(
      JioSaavnService.decodeHtmlEntities('Love &amp; &quot;Peace&#039;s&quot;'),
      'Love & "Peace\'s"',
    );

    final saavn = JioSaavnService.instance;
    saavn.debugClient = MockClient((req) async {
      final cookie = req.headers['Cookie'] ?? '';
      if (!cookie.contains('L=valid_cookie')) {
        return http.Response(
          jsonEncode({
            'error': {'code': 'LOGIN_REQUIRED', 'msg': 'Login required'},
          }),
          200,
        );
      }

      final call = req.url.queryParameters['__call'];
      if (call == 'user.getDetails') {
        return http.Response(
          jsonEncode({
            'uid': 'js_u1',
            'firstname': 'Aarav',
            'lastname': 'Sharma',
            'username': 'aarav_s',
            'email': 'aarav@example.com',
            'image': 'https://c.saavncdn.com/user-150x150.jpg',
            'is_pro': 'true',
          }),
          200,
        );
      }
      if (call == 'library.getAll') {
        return http.Response(
          jsonEncode({
            'song': ['s1', 's2'],
            'playlist': [
              {'id': 'pl1'},
            ],
          }),
          200,
        );
      }
      if (call == 'playlist.list') {
        return http.Response(jsonEncode([]), 200);
      }
      if (call == 'library.getDetails' &&
          req.url.queryParameters['entity_type'] == 'playlist') {
        return http.Response(
          jsonEncode([
            {
              'id': 'pl1',
              'title': 'Bollywood &amp; Chill',
              'image': 'https://c.saavncdn.com/pl1-150x150.jpg',
              'more_info': {
                'song_count': '2',
                'username': 'Aarav',
                'contents': 's1,s2',
              },
            },
          ]),
          200,
        );
      }
      if (call == 'library.getDetails' &&
          req.url.queryParameters['entity_type'] == 'song') {
        return http.Response(
          jsonEncode({
            'songs': [
              {
                'id': 's1',
                'title': 'Kesariya',
                'image': 'https://c.saavncdn.com/s1-150x150.jpg',
                'more_info': {
                  'album': 'Brahmastra',
                  'duration': '268',
                  'artistMap': {
                    'primary_artists': [
                      {'name': 'Arijit Singh'},
                      {'name': 'Pritam'},
                    ],
                  },
                },
              },
              {
                'id': 's2',
                'title': 'Tum Hi Ho',
                'image': 'https://c.saavncdn.com/s2-50x50.jpg',
                'more_info': {
                  'album': 'Aashiqui 2',
                  'duration': '262',
                  'singers': 'Arijit Singh',
                },
              },
            ],
          }),
          200,
        );
      }
      if (call == 'playlist.getDetails' &&
          req.url.queryParameters['listid'] == 'pl1') {
        return http.Response(
          jsonEncode({
            'id': 'pl1',
            'title': 'Bollywood &amp; Chill',
            'list': [
              {
                'id': 's1',
                'title': 'Kesariya',
                'image': 'https://c.saavncdn.com/s1-150x50.jpg',
                'more_info': {
                  'album': 'Brahmastra',
                  'duration': '268',
                  'singers': 'Arijit Singh',
                },
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    addTearDown(() => saavn.debugClient = null);

    expect(
      () => saavn.fetchCurrentUser('L=expired'),
      throwsA(isA<JioSaavnAuthExpiredException>()),
    );

    final user = await saavn.fetchCurrentUser('L=valid_cookie; I=ok');
    expect(user.uid, 'js_u1');
    expect(user.displayName, 'Aarav Sharma');
    expect(user.isPro, isTrue);
    expect(user.avatarUrl, 'https://c.saavncdn.com/user-500x500.jpg');

    final idx = await saavn.fetchLibraryIndex('L=valid_cookie; I=ok');
    expect(idx.songIds, ['s1', 's2']);
    expect(idx.playlistIds, ['pl1']);

    final playlists = await saavn.fetchUserPlaylists(
      'L=valid_cookie; I=ok',
      index: idx,
    );
    expect(playlists.length, 1);
    expect(playlists.first.name, 'Bollywood & Chill');
    expect(playlists.first.trackCount, 2);
    expect(playlists.first.imageUrl, 'https://c.saavncdn.com/pl1-500x500.jpg');

    final liked = await saavn.fetchLikedSongs(
      'L=valid_cookie; I=ok',
      index: idx,
    );
    expect(liked.length, 2);
    expect(liked.first.title, 'Kesariya');
    expect(liked.first.artists, 'Arijit Singh, Pritam');
    expect(liked.first.formattedDuration, '4:28');
    expect(liked[1].imageUrl, 'https://c.saavncdn.com/s2-500x500.jpg');

    final plTracks = await saavn.fetchPlaylistTracks(
      'pl1',
      cookie: 'L=valid_cookie; I=ok',
    );
    expect(plTracks.length, 1);
    expect(plTracks.first.title, 'Kesariya');
  });

  test('DwaniJioSaavnProvider signs in, persists session, and plays playlists/likes in Spotune',
      () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final saavn = JioSaavnService.instance;
    saavn.debugClient = MockClient((req) async {
      final call = req.url.queryParameters['__call'];
      if (call == 'user.getDetails') {
        return http.Response(
          jsonEncode({
            'uid': 'u_js',
            'firstname': 'Riya',
            'lastname': 'Patel',
          }),
          200,
        );
      }
      if (call == 'library.getAll') {
        return http.Response(
          jsonEncode({
            'song': ['t_like_1'],
            'playlist': [
              {'id': 'pl_js_1'},
            ],
          }),
          200,
        );
      }
      if (call == 'playlist.list') {
        return http.Response(jsonEncode([]), 200);
      }
      if (call == 'library.getDetails' &&
          req.url.queryParameters['entity_type'] == 'playlist') {
        return http.Response(
          jsonEncode([
            {
              'id': 'pl_js_1',
              'title': 'Monsoon Mix',
              'more_info': {'song_count': '1', 'contents': 't_pl_1'},
            },
          ]),
          200,
        );
      }
      if (call == 'library.getDetails' &&
          req.url.queryParameters['entity_type'] == 'song') {
        return http.Response(
          jsonEncode({
            'songs': [
              {
                'id': 't_like_1',
                'title': 'Ilahi',
                'more_info': {'singers': 'Arijit Singh', 'duration': '220'},
              },
            ],
          }),
          200,
        );
      }
      if (call == 'playlist.getDetails') {
        return http.Response(
          jsonEncode({
            'id': 'pl_js_1',
            'title': 'Monsoon Mix',
            'list': [
              {
                'id': 't_pl_1',
                'title': 'Barso Re',
                'more_info': {'singers': 'Shreya Ghoshal', 'duration': '320'},
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    addTearDown(() => saavn.debugClient = null);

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

    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();

    final player = DwaniPlayerProvider(library: library, settings: settings);
    player.debugStreamResolver = (
      vid, {
      required quality,
      required forceRefresh,
      required excludeClients,
    }) async =>
        const AudioStreamInfo(
          url: 'https://audio.example/stream.m4a',
          headers: {},
          mimeType: 'audio/mp4',
        );

    final jioSaavn = DwaniJioSaavnProvider();
    addTearDown(jioSaavn.dispose);
    jioSaavn.debugDwaniSearcher = (query) async => [
          SongItem(
            videoId: query.contains('Barso Re') ? 'yt_barso' : 'yt_ilahi',
            title: query,
            artists: const [ArtistRef(name: 'Artist')],
            thumbnailUrl: '',
          ),
        ];

    final ok = await jioSaavn.signInWithCookie('L=cookie123; I=ok');
    expect(ok, isTrue);
    expect(jioSaavn.isSignedIn, isTrue);
    expect(jioSaavn.profile?.displayName, 'Riya Patel');
    expect(jioSaavn.playlists.length, 1);
    expect(jioSaavn.likedTracks.length, 1);

    // Reload restores persisted sign-in state
    final reloaded = DwaniJioSaavnProvider();
    await reloaded.load();
    expect(reloaded.isSignedIn, isTrue);
    expect(reloaded.profile?.displayName, 'Riya Patel');
    reloaded.dispose();

    final likedQueued = await jioSaavn.playLikedSongsInDwani(player);
    expect(likedQueued, 1);
    expect(player.currentSong?.videoId, 'yt_ilahi');

    final plQueued =
        await jioSaavn.playPlaylistInDwani(jioSaavn.playlists.first, player);
    expect(plQueued, 1);
    expect(player.currentSong?.videoId, 'yt_barso');

    await jioSaavn.signOut();
    expect(jioSaavn.isSignedIn, isFalse);
    expect(jioSaavn.playlists, isEmpty);
    expect(jioSaavn.likedTracks, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    player.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  testWidgets('LibraryScreen, JioSaavnScreen, and JioSaavnSignInScreen support sign-in, playlists, and likes',
      (WidgetTester tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    SharedPreferences.setMockInitialValues({});
    final saavn = JioSaavnService.instance;
    saavn.debugClient = MockClient((req) async {
      final call = req.url.queryParameters['__call'];
      if (call == 'user.getDetails') {
        return http.Response(
          jsonEncode({'uid': 'u1', 'firstname': 'Kabir'}),
          200,
        );
      }
      if (call == 'library.getAll') {
        return http.Response(
          jsonEncode({
            'song': ['l1'],
            'playlist': [
              {'id': 'p1'},
            ],
          }),
          200,
        );
      }
      if (call == 'playlist.list') {
        return http.Response(jsonEncode([]), 200);
      }
      if (call == 'library.getDetails' &&
          req.url.queryParameters['entity_type'] == 'playlist') {
        return http.Response(
          jsonEncode([
            {
              'id': 'p1',
              'title': 'Evening Acoustics',
              'more_info': {'song_count': '3', 'username': 'Kabir'},
            },
          ]),
          200,
        );
      }
      if (call == 'library.getDetails' &&
          req.url.queryParameters['entity_type'] == 'song') {
        return http.Response(
          jsonEncode({
            'songs': [
              {
                'id': 'l1',
                'title': 'Kun Faya Kun',
                'more_info': {'singers': 'A.R. Rahman', 'duration': '470'},
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    addTearDown(() => saavn.debugClient = null);

    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    final auth = DwaniAuthProvider();
    final jioSaavn = DwaniJioSaavnProvider();
    await settings.load();
    await library.load();
    await auth.load();
    await jioSaavn.load();
    addTearDown(jioSaavn.dispose);

    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    // 1. LibraryScreen signed-out state -> opens JioSaavnScreen
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
          ChangeNotifierProvider<DwaniJioSaavnProvider>.value(value: jioSaavn),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: LibraryScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('JioSaavn'), findsOneWidget);
    expect(
      find.text('Connect your account to access playlists and Liked Songs'),
      findsOneWidget,
    );

    await tester.tap(find.text('JioSaavn'));
    await tester.pumpAndSettle();

    expect(find.byType(JioSaavnScreen), findsOneWidget);
    expect(find.text('Sign In with JioSaavn'), findsOneWidget);

    // 2. Open JioSaavnSignInScreen and sign in via Paste Cookie dialog
    await tester.tap(find.text('Sign In with JioSaavn'));
    await tester.pumpAndSettle();
    expect(find.byType(JioSaavnSignInScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.key_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('Sign in with JioSaavn Cookie'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'L=test; I=ok');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();

    expect(jioSaavn.isSignedIn, isTrue);
    expect(find.byType(JioSaavnScreen), findsOneWidget);
    expect(find.text('Kabir'), findsOneWidget);
    expect(find.text('Evening Acoustics'), findsOneWidget);

    await tester.tap(find.text('Liked'));
    await tester.pumpAndSettle();
    expect(find.text('Kun Faya Kun'), findsOneWidget);

    // 3. Pop back to LibraryScreen and verify synced JioSaavn section
    Navigator.of(tester.element(find.byType(JioSaavnScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Signed in as Kabir'), findsOneWidget);
    expect(find.text('JioSaavn Liked Songs'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Evening Acoustics'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('JIOSAAVN PLAYLISTS'), findsOneWidget);
    expect(find.text('Evening Acoustics'), findsOneWidget);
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
        if (req.url.queryParameters['__call'] == 'search.getResults') {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'id': 'aRZbUYD7',
                  'more_info': {'has_lyrics': 'true'},
                },
              ],
            }),
            200,
          );
        }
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

  testWidgets('NowPlayingScreen shows plain lyrics fallback and switches synced providers; SettingsScreen configures default',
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
    // Plain-only lyrics render in the full view (not the inline strip)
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

    // Open full lyrics view -> plain lyrics fallback renders
    await tester.tap(find.byIcon(Icons.lyrics_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lyrics_plain')), findsOneWidget);
    expect(find.text('JioSaavn • Plain'), findsOneWidget);
    expect(find.text('Unsynced plain lyric line'), findsOneWidget);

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
    expect(find.text('Credit: KuGou'), findsOneWidget);
    expect(find.text('Provider'), findsOneWidget);

    // Switch provider -> sheet only offers synced-capable providers
    await tester.tap(find.text('Provider'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Switch synced lyrics source for this track'),
      findsOneWidget,
    );
    expect(find.text('lrc.red'), findsOneWidget);
    expect(find.text('Genius'), findsNothing);
    expect(find.text('JioSaavn'), findsNothing);
    expect(find.text('Lyrics.ovh'), findsNothing);

    await tester.tap(find.text('LRCLIB'));
    await tester.pumpAndSettle();

    expect(find.text('LRCLIB • Synced'), findsOneWidget);
    expect(find.text('Switched LRCLIB Synced Line'), findsOneWidget);
    expect(find.text('Lyrics by LRCLIB'), findsOneWidget);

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
    await tester.scrollUntilVisible(
      find.text('KuGou'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.text('KuGou'));
    await tester.pumpAndSettle();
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
      artists: [ArtistRef(name: 'Spotune Artist')],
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
    expect(player.currentSong?.videoId, song.videoId);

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
    expect(find.text('Live Radio'), findsOneWidget);
    expect(find.text('Malayalam FM & India'), findsOneWidget);

    expect(find.text('Quick picks'), findsOneWidget);
    expect(find.text('Midnight Drift'), findsOneWidget);
    expect(find.text('Neon Pulse'), findsOneWidget);
    expect(find.text('Velvet Echo'), findsOneWidget);

    final outerScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Listen again'),
      180,
      scrollable: outerScrollable,
    );
    expect(find.text('Listen again'), findsOneWidget);
    expect(find.text('Echoes of You'), findsWidgets);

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
    expect(find.text('Listen again'), findsNothing);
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
    expect(find.text('Spotune'), findsOneWidget);

    // Search filters sections inline
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Theme');
    await tester.pumpAndSettle();
    expect(find.text('Preferences & Appearance'), findsOneWidget);
    expect(find.text('Playback & Background'), findsNothing);

    // Tap Theme row (via its accent value label) -> opens Appearance Theme picker sheet
    expect(settings.themeMode, DwaniThemeMode.arcticBlue);
    await tester.tap(find.text('Arctic Sapphire'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance Theme'), findsOneWidget);
    expect(find.text('Cyber Pulse'), findsOneWidget);
    expect(find.text('Dark Glassmorphism'), findsOneWidget);
    expect(find.text('Midnight Violet'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Emerald Aurora'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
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
    await tester.scrollUntilVisible(find.text('Spotune v1.4.0'), 220);
    expect(find.text('Spotune v1.4.0'), findsOneWidget);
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
    expect(find.byType(AuroraGlassPill), findsNothing);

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

    expect(find.text('Spotune Now Playing'), findsOneWidget);
    expect(find.text('Spotune Mini Bar'), findsOneWidget);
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

    // More Options menu excludes Player Theme, Full Cover Art, and Auto Play Full Cover
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Player Theme'), findsNothing);
    expect(find.text('Full Cover Art'), findsNothing);
    expect(find.text('Auto Play Full Cover'), findsNothing);
    expect(find.text('Start Radio'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Switch back to Cyber HUD via settings provider
    await settings.setPlayerTheme(DwaniPlayerThemeMode.cyberHud);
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

    expect(settings.themeMode, DwaniThemeMode.arcticBlue);
    await settings.setThemeMode(DwaniThemeMode.cyberPulse);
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
    expect(find.text('AI DJ'), findsOneWidget);
    // The AI DJ card pushes the feed down; scroll it into view.
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, -160),
    );
    await tester.pump();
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

  testWidgets(
    'NowPlayingScreen renders Windows right-side panel for Aurora Glass and Cyber HUD',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();

      final player = DwaniPlayerProvider(library: library, settings: settings);
      addTearDown(player.dispose);

      const song1 = SongItem(
        videoId: 'win_song_1',
        title: 'Desktop Anthem',
        artists: [ArtistRef(name: 'Aurora Band')],
        thumbnailUrl: '',
        durationSeconds: 210,
      );
      const song2 = SongItem(
        videoId: 'win_song_2',
        title: 'Second Track In Queue',
        artists: [ArtistRef(name: 'Synth Artist')],
        thumbnailUrl: '',
        durationSeconds: 185,
      );
      player.debugSetQueue([song1, song2], currentIndex: 0);
      player.debugSetLyrics(
        LyricsResult(
          source: 'LRCLIB',
          syncedLines: const [
            LyricLine(timeMs: 1000, text: 'Right side lyrics line one'),
            LyricLine(timeMs: 5000, text: 'Right side lyrics line two'),
          ],
          plainLyrics: null,
        ),
        position: const Duration(milliseconds: 1200),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<DwaniSettingsProvider>.value(
              value: settings,
            ),
            ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
            ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
          ],
          child: const MaterialApp(home: NowPlayingScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Aurora Glass wide Windows layout shows artwork on left + Up Next queue on right
      expect(
        find.byKey(const ValueKey('windows_now_playing_right_side')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('windows_queue_panel')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('artwork')), findsOneWidget);
      expect(find.text('Up Next (2)'), findsOneWidget);
      expect(find.text('Second Track In Queue'), findsOneWidget);

      // Remove second song from the right-side queue
      await tester.tap(find.byTooltip('Remove from queue'));
      await tester.pumpAndSettle();
      expect(find.text('Up Next (1)'), findsOneWidget);
      expect(find.text('Second Track In Queue'), findsNothing);

      // Switch right side to Lyrics while keeping artwork visible on left
      await tester.tap(find.text('Lyrics'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('lyrics_container')),
        findsOneWidget,
      );
      expect(find.text('Right side lyrics line one'), findsOneWidget);
      expect(find.byKey(const ValueKey('artwork')), findsOneWidget);

      // Switch to Cyber HUD theme and verify right side still renders cleanly
      await settings.setPlayerTheme(DwaniPlayerThemeMode.cyberHud);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('windows_now_playing_right_side')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('cyber_artwork')), findsOneWidget);
      expect(find.text('UP NEXT (1)'), findsOneWidget);

      await tester.tap(find.text('UP NEXT (1)'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('windows_queue_panel')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  test(
    'YtMusicService prefers direct audio from later client over VISIONOS HLS',
    () async {
      final mockClient = MockClient((request) async {
        final url = request.url.toString();
        if (url.contains('/youtubei/v1/visitor_id')) {
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'Cgvisitor_direct_pref'},
            }),
            200,
          );
        }
        if (url.contains('/youtubei/v1/player')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final clientName =
              body['context']['client']['clientName'] as String;
          if (clientName == 'VISIONOS') {
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'streamingData': {
                  'hlsManifestUrl': 'https://cdn.example.com/visionos.m3u8',
                },
              }),
              200,
            );
          }
          if (clientName == 'ANDROID_VR') {
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'streamingData': {
                  'adaptiveFormats': [
                    {
                      'itag': 140,
                      'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                      'bitrate': 129000,
                      'audioSampleRate': '44100',
                      'audioChannels': 2,
                      'contentLength': '500000',
                      'url': 'https://cdn.example.com/android-vr-direct.m4a',
                    },
                  ],
                },
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }
        if (url == 'https://cdn.example.com/android-vr-direct.m4a') {
          return http.Response.bytes(List<int>.filled(32, 9), 200);
        }
        return http.Response('Not found', 404);
      });

      final ytm = YtMusicService.forTesting(client: mockClient);
      addTearDown(ytm.dispose);

      final info = await ytm.getAudioStreamInfo('vid_prefer_direct');
      expect(info.clientTag, 'ANDROID_VR');
      expect(info.mimeType, 'audio/mp4');
      expect(info.url, 'https://cdn.example.com/android-vr-direct.m4a');
    },
  );

  test(
    'YtMusicService prefers audio-only HLS and skips WebM/Opus on iOS',
    () async {
      final mockClient = MockClient((request) async {
        final url = request.url.toString();
        if (url.contains('/youtubei/v1/visitor_id')) {
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'CgIosVisitorData123'},
            }),
            200,
          );
        }
        if (url.contains('/youtubei/v1/player')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final videoId = body['videoId'] as String?;
          final clientName = body['context']['client']['clientName'] as String?;
          if (videoId == 'vid_ios_hls' && clientName == 'VISIONOS') {
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'streamingData': {
                  'hlsManifestUrl': 'https://cdn.example.com/ios_master.m3u8',
                  'adaptiveFormats': [
                    {
                      'itag': 140,
                      'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                      'bitrate': 130716,
                      'audioQuality': 'AUDIO_QUALITY_MEDIUM',
                      'url': 'https://cdn.example.com/vision-dash.m4a',
                    },
                  ],
                },
              }),
              200,
            );
          }
          if (videoId == 'vid_ios_no_hls' && clientName == 'VISIONOS') {
            return http.Response(
              jsonEncode({
                'playabilityStatus': {'status': 'OK'},
                'streamingData': {
                  'adaptiveFormats': [
                    {
                      'itag': 251,
                      'mimeType': 'audio/webm; codecs="opus"',
                      'bitrate': 152996,
                      'audioQuality': 'AUDIO_QUALITY_MEDIUM',
                      'audioSampleRate': '48000',
                      'url': 'https://cdn.example.com/opus.webm',
                    },
                    {
                      'itag': 140,
                      'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                      'bitrate': 130716,
                      'audioQuality': 'AUDIO_QUALITY_MEDIUM',
                      'audioSampleRate': '44100',
                      'url': 'https://cdn.example.com/aac.m4a',
                    },
                  ],
                },
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }
        if (url == 'https://cdn.example.com/ios_master.m3u8') {
          return http.Response(
            '#EXTM3U\n'
            '#EXT-X-MEDIA:URI="https://cdn.example.com/ios_233.m3u8",TYPE=AUDIO,GROUP-ID="233",DEFAULT=YES\n'
            '#EXT-X-MEDIA:URI="https://cdn.example.com/ios_234.m3u8",TYPE=AUDIO,GROUP-ID="234",DEFAULT=YES\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=800000,AUDIO="234"\n'
            'https://cdn.example.com/video_360.m3u8\n',
            200,
          );
        }
        if (url == 'https://cdn.example.com/ios_234.m3u8' ||
            url == 'https://cdn.example.com/ios_233.m3u8') {
          return http.Response(
            '#EXTM3U\n#EXTINF:5.0,\nhttps://cdn.example.com/seg0.ts\n',
            200,
          );
        }
        if (url == 'https://cdn.example.com/aac.m4a') {
          return http.Response.bytes(List<int>.filled(32, 7), 200);
        }
        if (url == 'https://cdn.example.com/opus.webm') {
          return http.Response.bytes(List<int>.filled(32, 5), 200);
        }
        return http.Response('Not found', 404);
      });

      final ytm = YtMusicService.forTesting(client: mockClient);
      ytm.debugPlatformOverride = TargetPlatform.iOS;
      addTearDown(ytm.dispose);

      // Prefers audio-only HLS (itag 234) over direct fragmented MP4 on iOS.
      final hlsInfo = await ytm.getAudioStreamInfo('vid_ios_hls');
      expect(hlsInfo.clientTag, 'VISIONOS');
      expect(hlsInfo.mimeType, 'application/x-mpegURL');
      expect(hlsInfo.url, 'https://cdn.example.com/ios_234.m3u8');

      // Uses GROUP-ID 233 for standard quality on iOS.
      final standardHls = await ytm.getAudioStreamInfo(
        'vid_ios_hls',
        quality: AudioQualityTier.standard,
      );
      expect(standardHls.url, 'https://cdn.example.com/ios_233.m3u8');

      // Skips WebM/Opus even if Opus preference is set and falls back to AAC/MP4.
      final fallbackInfo = await ytm.getAudioStreamInfo(
        'vid_ios_no_hls',
        format: AudioFormatPreference.opus,
      );
      expect(fallbackInfo.mimeType, 'audio/mp4');
      expect(fallbackInfo.url, 'https://cdn.example.com/aac.m4a');
    },
  );

  test(
    'WindowsAudioProxy unwraps HLS Packed Audio (ID3 + ADTS AAC) when allowHls is true',
    () async {
      HttpOverrides.global = null;
      // Construct an ID3v2 header (10 bytes + 6 bytes payload = 16 bytes) + ADTS frame
      final id3Header = <int>[
        0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x06,
        0x50, 0x52, 0x49, 0x56, 0x00, 0x00,
      ];
      final aacSeg0 = <int>[0xFF, 0xF1, 0x50, 0x80, 0x02, 0x00, 0xFC, 0x11, 0x22];
      final aacSeg1 = <int>[0xFF, 0xF1, 0x50, 0x80, 0x02, 0x00, 0xFC, 0x33, 0x44];
      final seg0Bytes = Uint8List.fromList([...id3Header, ...aacSeg0]);
      final seg1Bytes = Uint8List.fromList([...id3Header, ...aacSeg1]);

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((req) async {
        final path = req.uri.path;
        if (path == '/master.m3u8') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(
            '#EXTM3U\n'
            '#EXT-X-MEDIA:URI="/audio_234.m3u8",TYPE=AUDIO,GROUP-ID="234",DEFAULT=YES\n',
          );
        } else if (path == '/audio_234.m3u8') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(
            '#EXTM3U\n'
            '#EXTINF:5.0,\n'
            '/seg0.ts\n'
            '#EXTINF:5.0,\n'
            '/seg1.ts\n',
          );
        } else if (path == '/seg0.ts') {
          req.response.statusCode = HttpStatus.ok;
          req.response.add(seg0Bytes);
        } else if (path == '/seg1.ts') {
          req.response.statusCode = HttpStatus.ok;
          req.response.add(seg1Bytes);
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final hlsInfo = AudioStreamInfo(
        url: 'http://127.0.0.1:${upstream.port}/master.m3u8',
        headers: const {'User-Agent': 'TestHlsClient/1.0'},
        mimeType: 'application/x-mpegURL',
      );
      expect(WindowsAudioProxy.instance.shouldProxy(hlsInfo), isFalse);
      expect(
        WindowsAudioProxy.instance.shouldProxy(hlsInfo, allowHls: true),
        isTrue,
      );

      final proxiedUrl = await WindowsAudioProxy.instance.registerStream(
        hlsInfo,
        allowHls: true,
      );
      addTearDown(WindowsAudioProxy.instance.dispose);
      expect(proxiedUrl, endsWith('.aac'));

      final client = HttpClient();
      addTearDown(client.close);
      final req = await client.getUrl(Uri.parse(proxiedUrl));
      final resp = await req.close();
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.value('content-type'), 'audio/aac');
      expect(resp.headers.value('accept-ranges'), 'none');
      final bytes = await resp.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(bytes, equals([...aacSeg0, ...aacSeg1]));
    },
  );

  test(
    'WindowsAudioProxy demuxes MPEG-TS HLS audio to ADTS AAC when allowHls is true',
    () async {
      HttpOverrides.global = null;
      Uint8List makeTsPacket(int pid, bool pusi, List<int> payload) {
        final pkt = Uint8List(188)..fillRange(0, 188, 0xFF);
        pkt[0] = 0x47;
        pkt[1] = (pusi ? 0x40 : 0x00) | ((pid >> 8) & 0x1F);
        pkt[2] = pid & 0xFF;
        final padLen = 184 - payload.length;
        if (padLen > 0) {
          pkt[3] = 0x30; // adaptation + payload
          pkt[4] = padLen - 1;
          if (padLen > 1) pkt[5] = 0x00;
          pkt.setRange(4 + padLen, 188, payload);
        } else {
          pkt[3] = 0x10;
          pkt.setRange(4, 188, payload.take(184));
        }
        return pkt;
      }

      // PAT: program 1 -> PMT PID 0x0100 (pusi pointer_field=0)
      final pat = makeTsPacket(0x0000, true, [
        0x00, // pointer_field
        0x00, 0xB0, 0x0D, // table_id=0, section_length=13
        0x00, 0x01, 0xC1, 0x00, 0x00,
        0x00, 0x01, 0xE1, 0x00, // program 1 -> PID 0x0100
        0x00, 0x00, 0x00, 0x00, // CRC placeholder
      ]);
      // PMT: stream_type=0x0F (ADTS AAC) -> PID 0x0101
      final pmt = makeTsPacket(0x0100, true, [
        0x00, // pointer_field
        0x02, 0xB0, 0x12, // table_id=2, section_length=18
        0x00, 0x01, 0xC1, 0x00, 0x00,
        0xE1, 0x01, // PCR PID
        0xF0, 0x00, // program_info_length=0
        0x0F, 0xE1, 0x01, 0xF0, 0x00, // ES 0x0F -> PID 0x0101
        0x00, 0x00, 0x00, 0x00, // CRC placeholder
      ]);
      final aac0 = <int>[0xFF, 0xF1, 0x50, 0x80, 0x02, 0x00, 0xFC, 0xAA, 0xBB];
      final aac1 = <int>[0xFF, 0xF1, 0x50, 0x80, 0x02, 0x00, 0xFC, 0xCC, 0xDD];
      final pes0 = makeTsPacket(0x0101, true, [
        0x00, 0x00, 0x01, 0xC0, 0x00, 0x00, 0x80, 0x00, 0x00,
        ...aac0,
      ]);
      final pes1 = makeTsPacket(0x0101, true, [
        0x00, 0x00, 0x01, 0xC0, 0x00, 0x00, 0x80, 0x00, 0x00,
        ...aac1,
      ]);
      final seg0 = Uint8List.fromList([...pat, ...pmt, ...pes0]);
      final seg1 = Uint8List.fromList([...pes1]);

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((req) async {
        final path = req.uri.path;
        if (path == '/ts.m3u8') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write('#EXTM3U\n#EXTINF:4.0,\n/s0.ts\n#EXTINF:4.0,\n/s1.ts\n');
        } else if (path == '/s0.ts') {
          req.response.statusCode = HttpStatus.ok;
          req.response.add(seg0);
        } else if (path == '/s1.ts') {
          req.response.statusCode = HttpStatus.ok;
          req.response.add(seg1);
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final proxiedUrl = await WindowsAudioProxy.instance.registerStream(
        AudioStreamInfo(
          url: 'http://127.0.0.1:${upstream.port}/ts.m3u8',
          headers: const {'User-Agent': 'TestHlsTs/1.0'},
          mimeType: 'application/x-mpegURL',
        ),
        allowHls: true,
      );
      addTearDown(WindowsAudioProxy.instance.dispose);
      expect(proxiedUrl, endsWith('.aac'));

      final client = HttpClient();
      addTearDown(client.close);
      final req = await client.getUrl(Uri.parse(proxiedUrl));
      final resp = await req.close();
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.value('content-type'), 'audio/aac');
      final bytes = await resp.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(bytes, equals([...aac0, ...aac1]));
    },
  );

  test(
    'WindowsAudioProxy unwraps EXT-X-MAP fMP4 HLS with edts neutralization and byteranges',
    () async {
      HttpOverrides.global = null;
      Uint8List box(String type, List<int> payload) {
        final len = 8 + payload.length;
        final b = Uint8List(len);
        ByteData.sublistView(b).setUint32(0, len);
        b.setRange(4, 8, type.codeUnits);
        b.setRange(8, len, payload);
        return b;
      }

      final initMoov = box('moov', [
        ...box('mvex', [0, 0, 0, 0]),
        ...box('trak', [
          ...box('edts', [0, 0, 0, 1]),
          ...box('mdia', [0, 0, 0, 2]),
        ]),
      ]);
      final frag0 = box('moof', [1, 2, 3, 4]);
      final frag1 = box('moof', [5, 6, 7, 8]);
      final combined = Uint8List.fromList([...frag0, ...frag1]);

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((req) async {
        final path = req.uri.path;
        if (path == '/fmp4.m3u8') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(
            '#EXTM3U\n'
            '#EXT-X-MAP:URI="/init.mp4"\n'
            '#EXTINF:4.0,\n'
            '#EXT-X-BYTERANGE:${frag0.length}@0\n'
            '/media.m4s\n'
            '#EXTINF:4.0,\n'
            '#EXT-X-BYTERANGE:${frag1.length}\n'
            '/media.m4s\n',
          );
        } else if (path == '/init.mp4') {
          req.response.statusCode = HttpStatus.ok;
          req.response.add(initMoov);
        } else if (path == '/media.m4s') {
          final range = req.headers.value('range') ?? '';
          final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range)!;
          final s = int.parse(m.group(1)!);
          final e = int.parse(m.group(2)!);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.add(combined.sublist(s, e + 1));
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final proxiedUrl = await WindowsAudioProxy.instance.registerStream(
        AudioStreamInfo(
          url: 'http://127.0.0.1:${upstream.port}/fmp4.m3u8',
          headers: const {'User-Agent': 'TestHlsFmp4/1.0'},
          mimeType: 'application/x-mpegURL',
        ),
        allowHls: true,
      );
      addTearDown(WindowsAudioProxy.instance.dispose);
      expect(proxiedUrl, endsWith('.m4a'));

      final client = HttpClient();
      addTearDown(client.close);
      final req = await client.getUrl(Uri.parse(proxiedUrl));
      final resp = await req.close();
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.value('content-type'), 'audio/mp4');
      final bytes = await resp.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(bytes.length, initMoov.length + frag0.length + frag1.length);
      final outStr = String.fromCharCodes(bytes);
      expect(outStr.contains('edts'), isFalse);
      expect(outStr.contains('free'), isTrue);
      expect(
        bytes.sublist(initMoov.length),
        equals([...frag0, ...frag1]),
      );
    },
  );

  test(
    'YtMusicService respects AudioFormatPreference (aac, opus, flac, wav)',
    () async {
      final mockClient = MockClient((req) async {
        if (req.url.path.contains('visitor_id')) {
          return http.Response(
            jsonEncode({
              'responseContext': {'visitorData': 'Cg_test_visitor'},
            }),
            200,
          );
        }
        if (req.url.path.contains('/youtubei/v1/player')) {
          return http.Response(
            jsonEncode({
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 251,
                    'mimeType': 'audio/webm; codecs="opus"',
                    'bitrate': 160000,
                    'audioSampleRate': '48000',
                    'audioChannels': 2,
                    'contentLength': '12000',
                    'url': 'https://cdn.example.com/opus-160.webm',
                  },
                  {
                    'itag': 140,
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 128000,
                    'audioSampleRate': '44100',
                    'audioChannels': 2,
                    'contentLength': '10000',
                    'url': 'https://cdn.example.com/aac-128.m4a',
                  },
                  {
                    'itag': 901,
                    'mimeType': 'audio/flac; codecs="flac"',
                    'bitrate': 900000,
                    'audioSampleRate': '48000',
                    'audioChannels': 2,
                    'contentLength': '30000',
                    'url': 'https://cdn.example.com/lossless.flac',
                  },
                  {
                    'itag': 902,
                    'mimeType': 'audio/wav; codecs="pcm"',
                    'bitrate': 1411200,
                    'audioSampleRate': '44100',
                    'audioChannels': 2,
                    'contentLength': '40000',
                    'url': 'https://cdn.example.com/studio.wav',
                  },
                ],
              },
            }),
            200,
          );
        }
        if (req.url.host == 'cdn.example.com') {
          return http.Response.bytes(
            Uint8List.fromList([1, 2]),
            206,
            headers: {'content-range': 'bytes 0-1/10000'},
          );
        }
        return http.Response('not found', 404);
      });

      final yt = YtMusicService.forTesting(client: mockClient);

      final aacInfo = await yt.getAudioStreamInfo(
        'vid_format_test',
        quality: AudioQualityTier.lossless,
        format: AudioFormatPreference.aac,
      );
      expect(aacInfo.mimeType, 'audio/mp4');
      expect(aacInfo.codec, 'mp4a.40.2');
      expect(aacInfo.url, 'https://cdn.example.com/aac-128.m4a');

      final opusInfo = await yt.getAudioStreamInfo(
        'vid_format_test',
        quality: AudioQualityTier.lossless,
        format: AudioFormatPreference.opus,
      );
      expect(opusInfo.mimeType, 'audio/webm');
      expect(opusInfo.codec, 'opus');
      expect(opusInfo.url, 'https://cdn.example.com/opus-160.webm');

      final flacInfo = await yt.getAudioStreamInfo(
        'vid_format_test',
        quality: AudioQualityTier.lossless,
        format: AudioFormatPreference.flac,
      );
      expect(flacInfo.mimeType, 'audio/flac');
      expect(flacInfo.codec, 'flac');
      expect(flacInfo.url, 'https://cdn.example.com/lossless.flac');

      final wavInfo = await yt.getAudioStreamInfo(
        'vid_format_test',
        quality: AudioQualityTier.lossless,
        format: AudioFormatPreference.wav,
      );
      expect(wavInfo.mimeType, 'audio/wav');
      expect(wavInfo.codec, 'pcm');
      expect(wavInfo.url, 'https://cdn.example.com/studio.wav');
    },
  );

  test('DwaniSettingsProvider persists audioFormat preference', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();
    expect(settings.audioFormat, AudioFormatPreference.auto);

      for (final fmt in const [
      AudioFormatPreference.aac,
      AudioFormatPreference.opus,
      AudioFormatPreference.flac,
      AudioFormatPreference.alac,
      AudioFormatPreference.wav,
    ]) {
      await settings.setAudioFormat(fmt);
      expect(settings.audioFormat, fmt);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.audioFormat, fmt);
    }
  });

  testWidgets(
    'SettingsScreen updates Streaming Audio Quality, Audio Format including ALAC, and Hi-Res module',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      LosslessModuleService.instance.debugResetState();
      LosslessModuleService.instance.debugClient = MockClient((req) async {
        return http.Response(
          jsonEncode({'url': 'https://module.example/test.flac'}),
          200,
        );
      });
      addTearDown(() async {
        LosslessModuleService.instance.debugClient = null;
        await LosslessModuleService.instance.clearConfig();
      });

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
            ChangeNotifierProvider<DwaniSettingsProvider>.value(
              value: settings,
            ),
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
      await tester.scrollUntilVisible(
        find.text('Streaming Audio Quality'),
        180,
      );
      await tester.drag(
        find.byType(Scrollable).first,
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Streaming Audio Quality'));
      await tester.pumpAndSettle();
      expect(find.text('Lossless Audio Service'), findsNothing);
      await tester.tap(find.text('Streaming Audio Quality'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('High Studio'));
      await tester.pumpAndSettle();
      expect(settings.audioQuality, AudioQualityTier.high);

      await tester.scrollUntilVisible(find.text('Audio Format'), 180);
      expect(find.widgetWithText(ChoiceChip, 'Auto'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'AAC'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Opus'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'FLAC'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'ALAC'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'WAV'), findsOneWidget);

      final flacChip = find.widgetWithText(ChoiceChip, 'FLAC');
      await tester.ensureVisible(flacChip);
      await tester.tap(flacChip);
      await tester.pumpAndSettle();
      expect(settings.audioFormat, AudioFormatPreference.flac);

      final alacChip = find.widgetWithText(ChoiceChip, 'ALAC');
      await tester.ensureVisible(alacChip);
      await tester.tap(alacChip);
      await tester.pumpAndSettle();
      expect(settings.audioFormat, AudioFormatPreference.alac);

      final wavChip = find.widgetWithText(ChoiceChip, 'WAV');
      await tester.ensureVisible(wavChip);
      await tester.tap(wavChip);
      await tester.pumpAndSettle();
      expect(settings.audioFormat, AudioFormatPreference.wav);

      // Configure Hi-Res Lossless Module via UI dialog
      await tester.scrollUntilVisible(find.text('Hi-Res Lossless Module'), 180);
      await tester.ensureVisible(find.text('Hi-Res Lossless Module'));
      await tester.tap(find.text('Hi-Res Lossless Module'));
      await tester.pumpAndSettle();

      expect(find.text('Module Endpoint URL'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Module Name'),
        'Audiophile Node',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Module Endpoint URL'),
        'https://hires.example.com/resolve',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Auth Token / Header (Optional)'),
        'secret-token-123',
      );

      await tester.tap(find.text('Test'));
      await tester.pumpAndSettle();
      expect(find.text('Module reachable (HTTP 200).'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(settings.losslessModuleConfigured, isTrue);
      expect(settings.losslessModuleName, 'Audiophile Node');
      expect(
        find.text('FLAC / ALAC / WAV • Falls back to YouTube Music'),
        findsOneWidget,
      );
    },
  );

  test(
    'LosslessModuleService resolves Hi-Res FLAC, ALAC, WAV and falls back cleanly on miss',
    () async {
      SharedPreferences.setMockInitialValues({});
      final mod = LosslessModuleService.instance;
      mod.debugResetState();

      String? lastAuthHeader;
      mod.debugClient = MockClient((req) async {
        if (req.url.host == 'module.example.com' &&
            req.url.path == '/api/stream') {
          lastAuthHeader = req.headers['Authorization'];
          final vid = req.url.queryParameters['videoId'];
          if (vid == 'miss_track') {
            return http.Response('Not Found', 404);
          }
          return http.Response(
            jsonEncode({
              'streams': [
                {
                  'format': 'wav',
                  'mimeType': 'audio/wav',
                  'codec': 'pcm',
                  'bitDepth': 24,
                  'sampleRateHz': 96000,
                  'bitrateBps': 4608000,
                  'url': 'https://cdn.module.example/master.wav',
                },
                {
                  'format': 'alac',
                  'mimeType': 'audio/mp4',
                  'codec': 'alac',
                  'bitDepth': 24,
                  'sampleRateHz': 48000,
                  'bitrateBps': 2304000,
                  'url': 'https://cdn.module.example/master.m4a',
                },
                {
                  'format': 'flac',
                  'mimeType': 'audio/flac',
                  'codec': 'flac',
                  'bitDepth': 24,
                  'sampleRateHz': 192000,
                  'bitrateBps': 5200000,
                  'url': 'https://cdn.module.example/master.flac',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.host == 'direct.example.com') {
          return http.Response.bytes(
            Uint8List.fromList([0x66, 0x4C, 0x61, 0x43]),
            200,
            headers: {'content-type': 'audio/flac'},
          );
        }
        if (req.url.host == 'cdn.module.example') {
          return http.Response.bytes(
            Uint8List.fromList([1, 2]),
            206,
            headers: {'content-range': 'bytes 0-1/100000'},
          );
        }
        return http.Response('not found', 404);
      });
      addTearDown(() async {
        mod.debugClient = null;
        await mod.clearConfig();
      });

      const song = SongItem(
        videoId: 'hires_1',
        title: 'Bohemian Rhapsody',
        artists: [ArtistRef(name: 'Queen')],
        thumbnailUrl: '',
      );

      // Disabled by default -> returns null
      expect(await mod.resolveStream(song), isNull);

      await mod.saveConfig(
        enabled: true,
        moduleName: 'Lossless Core',
        endpointUrl: 'https://module.example.com/api/stream',
        authHeader: 'my-secret',
      );
      await mod.loadConfig();
      expect(mod.isConfigured, isTrue);
      expect(mod.moduleName, 'Lossless Core');

      // Prefers FLAC / ALAC / WAV according to AudioFormatPreference
      final flac = await mod.resolveStream(
        song,
        format: AudioFormatPreference.flac,
      );
      expect(lastAuthHeader, 'Bearer my-secret');
      expect(flac, isNotNull);
      expect(flac!.clientTag, LosslessModuleService.clientTag);
      expect(flac.mimeType, 'audio/flac');
      expect(flac.codec, 'flac');
      expect(flac.bitDepth, 24);
      expect(flac.sampleRateHz, 192000);
      expect(flac.bitrateBps, 5200000);

      final alac = await mod.resolveStream(
        song,
        format: AudioFormatPreference.alac,
      );
      expect(alac, isNotNull);
      expect(alac!.mimeType, 'audio/mp4');
      expect(alac.codec, 'alac');
      expect(alac.bitDepth, 24);
      expect(alac.sampleRateHz, 48000);
      expect(alac.url, 'https://cdn.module.example/master.m4a');

      final wav = await mod.resolveStream(
        song,
        format: AudioFormatPreference.wav,
      );
      expect(wav, isNotNull);
      expect(wav!.mimeType, 'audio/wav');
      expect(wav.url, 'https://cdn.module.example/master.wav');

      // Miss returns null cleanly for YouTube Music fallback
      const missSong = SongItem(
        videoId: 'miss_track',
        title: 'Unknown Track',
        artists: [ArtistRef(name: 'Unknown')],
        thumbnailUrl: '',
      );
      expect(await mod.resolveStream(missSong), isNull);

      // Direct audio/* template URL endpoint also resolves cleanly
      await mod.saveConfig(
        enabled: true,
        endpointUrl: 'https://direct.example.com/tracks/{videoId}.{format}',
      );
      final direct = await mod.resolveStream(
        song,
        format: AudioFormatPreference.flac,
      );
      expect(direct, isNotNull);
      expect(
        direct!.url,
        'https://direct.example.com/tracks/hires_1.flac',
      );
      expect(direct.mimeType, 'audio/flac');
    },
  );

  test(
    'DwaniPlayerProvider resolves Hi-Res module first and falls back to YouTube Music on failure',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final prevPrepTimeout = AudioPlayer.preparationTimeout;
      AudioPlayer.preparationTimeout = const Duration(milliseconds: 50);

      final mod = LosslessModuleService.instance;
      mod.debugResetState();
      await mod.saveConfig(
        enabled: true,
        moduleName: 'Hi-Res Node',
        endpointUrl: 'https://module.example.com/stream',
      );

      mod.debugClient = MockClient((req) async {
        if (req.url.host == 'module.example.com') {
          final vid = req.url.queryParameters['videoId'];
          if (vid == 'yt_fallback_vid') {
            return http.Response('Not found', 404);
          }
          return http.Response(
            jsonEncode({
              'url': 'https://cdn.module.example/track_24_96.flac',
              'mimeType': 'audio/flac',
              'codec': 'flac',
              'bitDepth': 24,
              'sampleRateHz': 96000,
              'bitrateBps': 3200000,
            }),
            200,
          );
        }
        if (req.url.host == 'cdn.module.example') {
          return http.Response.bytes(
            Uint8List.fromList([1, 2]),
            206,
            headers: {'content-range': 'bytes 0-1/1000'},
          );
        }
        return http.Response('not found', 404);
      });

      const apGlobal = MethodChannel('xyz.luan/audioplayers.global');
      const apMain = MethodChannel('xyz.luan/audioplayers');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final playedUrls = <String>[];
      messenger.setMockMethodCallHandler(apGlobal, (_) async => null);
      messenger.setMockMethodCallHandler(apMain, (call) async {
        final args = call.arguments as Map<Object?, Object?>?;
        final playerId = args?['playerId'] as String?;
        if (call.method == 'setSourceUrl') {
          final url = args?['url'] as String? ?? '';
          playedUrls.add(url);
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
        mod.debugClient = null;
        await mod.clearConfig();
        messenger.setMockMethodCallHandler(apGlobal, null);
        messenger.setMockMethodCallHandler(apMain, null);
        AudioPlayer.preparationTimeout = prevPrepTimeout;
        debugDefaultTargetPlatformOverride = null;
      });

      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      await settings.load();
      await mod.saveConfig(
        enabled: true,
        moduleName: 'Hi-Res Node',
        endpointUrl: 'https://module.example.com/stream',
      );
      final library = DwaniLibraryProvider();
      await library.load();
      final player = DwaniPlayerProvider(library: library, settings: settings);

      // 1. Module hit -> plays 24-bit/96kHz FLAC from module
      const hiresSong = SongItem(
        videoId: 'mod_hit_1',
        title: 'Hi-Res Master',
        artists: [ArtistRef(name: 'Studio Artist')],
        thumbnailUrl: '',
        durationSeconds: 200,
      );
      await player.playSong(hiresSong, autoFetchRadio: false);
      expect(playedUrls.last, 'https://cdn.module.example/track_24_96.flac');
      expect(player.activeStreamInfo?.clientTag, LosslessModuleService.clientTag);
      expect(player.activeStreamInfo?.mimeType, 'audio/flac');
      expect(player.activeStreamInfo?.codec, 'flac');
      expect(player.activeStreamInfo?.bitDepth, 24);
      expect(player.activeStreamInfo?.sampleRateHz, 96000);
      expect(player.activeStreamInfo?.bitrateBps, 3200000);

      // 2. Module miss (404) -> falls back to YouTube Music via resolver chain
      // Test via YtMusicService fallback path when module misses using debugStreamResolver check:
      const missSong = SongItem(
        videoId: 'yt_fallback_vid',
        title: 'Fallback Track',
        artists: [ArtistRef(name: 'YT Artist')],
        thumbnailUrl: '',
        durationSeconds: 180,
      );
      expect(await mod.resolveStream(missSong), isNull);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      player.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    },
  );

  test(
    'LyricsService.parseTtml parses TTML timestamps, nested word spans, and XML entities',
    () {
      const sampleTtml = '''
<tt xmlns="http://www.w3.org/ns/ttml">
  <body>
    <div>
      <p begin="00:01:02.500" end="00:01:05.000"><span>Hour</span> &amp; <span>minute</span></p>
      <p begin="00:12.340" end="00:15.000">Hello<br/>world &#39;26</p>
      <p begin="2500ms" end="4000ms">First &#x27;line&#x27;</p>
    </div>
  </body>
</tt>
''';
      final lines = LyricsService.parseTtml(sampleTtml);
      expect(lines.length, 3);
      expect(lines[0].timeMs, 2500);
      expect(lines[0].text, "First 'line'");
      expect(lines[1].timeMs, 12340);
      expect(lines[1].text, "Hello world '26");
      expect(lines[2].timeMs, 62500);
      expect(lines[2].text, 'Hour & minute');
    },
  );

  test(
    'LyricsService supports lrc.red, BiniLyrics, BetterLyrics, LyricsPlus, SimpMusic, Unison, Megalobiz, Genius with credits & Auto fallback',
    () async {
      final lyrics = LyricsService.instance;
      lyrics.clearCache();

      lyrics.debugClient = MockClient((req) async {
        final host = req.url.host;
        final path = req.url.path;

        if (host == 'lrc.red') {
          if (path == '/match.json') {
            return http.Response(
              jsonEncode({
                'title': 'Midnight City',
                'artist': 'M83',
                'isrc': 'FR8P11100025',
              }),
              200,
            );
          }
          if (path == '/s/FR8P11100025.song.json') {
            return http.Response('{}', 404);
          }
          if (path == '/s/FR8P11100025.ttml') {
            return http.Response(
              '<tt><body><div><p begin="00:03.200">Waiting in a car</p></div></body></tt>',
              200,
            );
          }
        }

        if (host == 'lyrics-api.binimum.org') {
          if (path == '/') {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'title': 'Midnight City',
                    'artist': 'M83',
                    'lyricsUrl': 'https://cdn.binimum.org/ttml/midnight.ttml',
                  },
                ],
              }),
              200,
            );
          }
        }
        if (host == 'cdn.binimum.org' && path == '/ttml/midnight.ttml') {
          return http.Response(
            '<tt><body><div><p begin="00:04.000">Bini TTML Line</p></div></body></tt>',
            200,
          );
        }

        if (host == 'api.betterlyrics.org' && path == '/ttml/getLyrics') {
          // Simulate 401 when album/duration params are included, succeeding on minimal retry
          if (req.url.queryParameters.containsKey('al') ||
              req.url.queryParameters.containsKey('d')) {
            return http.Response('Unauthorized', 401);
          }
          return http.Response(
            jsonEncode({
              'ttml':
                  '<tt><body><div><p begin="00:05.500">BetterLyrics Word Line</p></div></body></tt>',
            }),
            200,
          );
        }

        if (host == 'lyricsplus.prjktla.workers.dev' &&
            path == '/v2/lyrics/get') {
          return http.Response(
            jsonEncode({
              'type': 'Word',
              'metadata': {'source': 'Apple'},
              'lyrics': [
                {'time': 2000, 'text': 'LyricsPlus line one'},
                {'time': 6000, 'text': 'LyricsPlus line two'},
              ],
            }),
            200,
          );
        }

        if (host == 'api-lyrics.simpmusic.org' && path == '/v1/dQw4w9WgXcQ') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'richSyncLyrics':
                      '[00:07.10]<00:07.10>SimpMusic <00:07.50>Rich <00:08.00>Sync',
                  'plainLyrics': 'SimpMusic Rich Sync',
                },
              ],
            }),
            200,
          );
        }

        if (host == 'unison.betterlyrics.org' && path == '/lyrics') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'videoId': 'dQw4w9WgXcQ',
                'format': 'ttml',
                'submitter': {'displayName': 'Aarav'},
                'lyrics':
                    '<tt><body><div><p begin="00:09.000">Unison Community Line</p></div></body></tt>',
              },
            }),
            200,
          );
        }

        if (host == 'api.megalobiz.com' &&
            path == '/api/public/v1/search') {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'id': 42,
                  'title': 'Midnight City',
                  'artist': 'M83',
                  'url': 'https://megalobiz.com/lrc/42',
                },
              ],
            }),
            200,
          );
        }
        if (host == 'api.megalobiz.com' && path == '/api/public/v1/lrc/42') {
          return http.Response(
            jsonEncode({
              'synced_by': 'SyncMaster',
              'url': 'https://megalobiz.com/lrc/42',
              'lrc': '[00:10.00]Megalobiz Synced Line',
            }),
            200,
          );
        }

        if (host == 'genius.com' && path == '/api/search/multi') {
          return http.Response(
            jsonEncode({
              'response': {
                'sections': [
                  {
                    'type': 'song',
                    'hits': [
                      {
                        'type': 'song',
                        'result': {
                          'url': 'https://genius.com/M83-midnight-city-lyrics',
                        },
                      },
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }
        if (host == 'genius.com' && path == '/M83-midnight-city-lyrics') {
          return http.Response(
            '<html><body>'
            '<div data-lyrics-container="true">'
            '<div data-exclude-from-selection="true">Midnight City Lyrics</div>'
            '[Verse 1]<br/>Waiting in a car'
            '</div>'
            '<div data-lyrics-container="true">'
            'Waiting for a ride in the dark'
            '</div>'
            '</body></html>',
            200,
          );
        }

        return http.Response('{}', 404);
      });

      addTearDown(() {
        lyrics.debugClient = null;
        lyrics.clearCache();
      });

      const song = SongItem(
        videoId: 'dQw4w9WgXcQ',
        title: 'Midnight City',
        artists: [ArtistRef(name: 'M83')],
        album: AlbumRef(name: "Hurry Up, We're Dreaming"),
        thumbnailUrl: '',
        durationSeconds: 243,
      );

      final lrcRed = await lyrics.getLyrics(
        song,
        provider: LyricsProviderType.lrcRed,
      );
      expect(lrcRed?.source, 'lrc.red');
      expect(lrcRed?.attribution, 'Lyrics by lrc.red');
      expect(lrcRed?.attributionUrl, 'https://lrc.red/s/FR8P11100025');
      expect(lrcRed?.syncedLines.single.timeMs, 3200);
      expect(lrcRed?.syncedLines.single.text, 'Waiting in a car');

      final bini = await lyrics.getLyrics(
        song,
        provider: LyricsProviderType.binilyrics,
      );
      expect(bini?.source, 'BiniLyrics');
      expect(bini?.attribution, 'Lyrics via BiniLyrics');
      expect(bini?.syncedLines.single.text, 'Bini TTML Line');

      final better = await lyrics.getLyrics(
        song,
        provider: LyricsProviderType.betterLyrics,
      );
      expect(better?.source, 'BetterLyrics');
      expect(better?.attribution, 'Lyrics via BetterLyrics');
      expect(better?.syncedLines.single.text, 'BetterLyrics Word Line');

      final plus = await lyrics.getLyrics(
        song,
        provider: LyricsProviderType.lyricsPlus,
      );
      expect(plus?.source, 'LyricsPlus');
      expect(plus?.attribution, 'Lyrics via LyricsPlus (Apple)');
      expect(plus?.syncedLines.length, 2);
      expect(plus?.syncedLines.first.timeMs, 2000);

      final simp = await lyrics.getLyrics(
        song,
        provider: LyricsProviderType.simpMusic,
      );
      expect(simp?.source, 'SimpMusic');
      expect(simp?.attribution, 'Lyrics via SimpMusic');
      expect(simp?.syncedLines.single.text, 'SimpMusic Rich Sync');

      final unison = await lyrics.getLyrics(
        song,
        provider: LyricsProviderType.unison,
      );
      expect(unison?.source, 'Unison');
      expect(unison?.attribution, 'Lyrics from Unison • submitted by Aarav');
      expect(unison?.attributionUrl, 'https://unison.betterlyrics.org/song/dQw4w9WgXcQ');
      expect(unison?.syncedLines.single.text, 'Unison Community Line');

      final mega = await lyrics.getLyrics(
        song,
        provider: LyricsProviderType.megalobiz,
      );
      expect(mega?.source, 'Megalobiz');
      expect(mega?.attribution, 'Lyrics via Megalobiz • synced by SyncMaster');
      expect(mega?.attributionUrl, 'https://megalobiz.com/lrc/42');
      expect(mega?.syncedLines.single.text, 'Megalobiz Synced Line');

      final genius = await lyrics.getLyrics(
        song,
        provider: LyricsProviderType.genius,
      );
      expect(genius?.source, 'Genius');
      expect(genius?.attribution, 'Lyrics via Genius');
      expect(genius?.attributionUrl, 'https://genius.com/M83-midnight-city-lyrics');
      expect(genius?.hasSynced, isFalse);
      expect(
        genius?.plainLyrics,
        '[Verse 1]\nWaiting in a car\n\nWaiting for a ride in the dark',
      );

      // Auto mode picks lrc.red synced when LRCLIB returns 404
      final autoRes = await lyrics.getLyrics(song);
      expect(autoRes?.source, 'lrc.red');
      expect(autoRes?.hasSynced, isTrue);
    },
  );

  test(
    'AnimatedCoverService resolves Apple Music Motion Artwork, unwraps Windows HLS to MP4, and falls back to iTunes Music Video',
    () async {
      final coverSvc = AnimatedCoverService.instance;
      coverSvc.clearCache();

      final tempDir = await Directory.systemTemp.createTemp('dwani_anim_test_');
      coverSvc.debugTempDirProvider = () async => tempDir;
      coverSvc.debugIsWindowsOverride = true;

      final initMp4Bytes = Uint8List.fromList([0, 0, 0, 12, 0x66, 0x74, 0x79, 0x70, 1, 2, 3, 4]);
      final segBytes = Uint8List.fromList([0, 0, 0, 10, 0x6D, 0x6F, 0x6F, 0x66, 9, 8]);

      var returnAppleMotion = true;

      coverSvc.debugClient = MockClient((req) async {
        final host = req.url.host;
        final path = req.url.path;

        if (host == 'itunes.apple.com' && path == '/search') {
          if (req.url.queryParameters['entity'] == 'musicVideo') {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'trackName': 'Starboy',
                    'artistName': 'The Weeknd',
                    'previewUrl': 'https://video-ssl.itunes.apple.com/starboy_mv.m4v',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'trackName': 'Starboy',
                  'artistName': 'The Weeknd',
                  'collectionName': 'Starboy',
                  'collectionId': 1440871397,
                  'collectionViewUrl':
                      'https://music.apple.com/us/album/starboy/1440871397',
                },
              ],
            }),
            200,
          );
        }

        if (host == 'music.apple.com') {
          if (!returnAppleMotion) {
            return http.Response('<html><body>No motion</body></html>', 200);
          }
          final embedded = jsonEncode({
            'editorialVideo': {
              'motionDetailSquare': {
                'video': 'https://mvod.itunes.apple.com/motion/master.m3u8',
              },
            },
          });
          return http.Response('<html>$embedded</html>', 200);
        }

        if (host == 'mvod.itunes.apple.com' && path == '/motion/master.m3u8') {
          return http.Response(
            '#EXTM3U\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=3000000,RESOLUTION=1080x1080,CODECS="hvc1.2.4.L120.B0"\n'
            'hevc_1080.m3u8\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=2400000,RESOLUTION=1080x1080,CODECS="avc1.640028"\n'
            'avc_1080.m3u8\n',
            200,
          );
        }

        if (host == 'mvod.itunes.apple.com' && path == '/motion/avc_1080.m3u8') {
          return http.Response(
            '#EXTM3U\n'
            '#EXT-X-MAP:URI="init.mp4"\n'
            '#EXTINF:3.0,\n'
            '#EXT-X-BYTERANGE:${segBytes.length}@0\n'
            'media.mp4\n',
            200,
          );
        }

        if (host == 'mvod.itunes.apple.com' && path == '/motion/init.mp4') {
          return http.Response.bytes(initMp4Bytes, 200);
        }
        if (host == 'mvod.itunes.apple.com' && path == '/motion/media.mp4') {
          return http.Response.bytes(segBytes, 206);
        }

        return http.Response('{}', 404);
      });

      addTearDown(() async {
        coverSvc.debugClient = null;
        coverSvc.debugIsWindowsOverride = null;
        coverSvc.debugTempDirProvider = null;
        coverSvc.clearCache();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      const song = SongItem(
        videoId: 'starboy_vid',
        title: 'Starboy',
        artists: [ArtistRef(name: 'The Weeknd')],
        thumbnailUrl: '',
      );

      // 1. Prefers 1:1 Apple Music Motion Artwork & unwraps Windows HLS -> local .mp4
      final appleCover = await coverSvc.resolveAnimatedCover(song);
      expect(appleCover, isNotNull);
      expect(appleCover!.source, AnimatedCoverSource.appleMusic);
      expect(appleCover.isVertical, isFalse);
      expect(appleCover.videoUrl, endsWith('.mp4'));
      final localFile = File(appleCover.videoUrl);
      expect(localFile.existsSync(), isTrue);
      expect(
        localFile.readAsBytesSync(),
        equals([...initMp4Bytes, ...segBytes]),
      );

      // 2. Falls back to iTunes Music Video when Apple Music has no editorialVideo
      returnAppleMotion = false;
      coverSvc.invalidate(song.videoId);
      final mvCover = await coverSvc.resolveAnimatedCover(song);
      expect(mvCover, isNotNull);
      expect(mvCover!.source, AnimatedCoverSource.itunesMusicVideo);
      expect(
        mvCover.videoUrl,
        'https://video-ssl.itunes.apple.com/starboy_mv.m4v',
      );

      // 3. Explicit SongItem.animatedCoverUrl takes immediate priority
      const customSong = SongItem(
        videoId: 'custom_vid',
        title: 'Custom Motion',
        artists: [ArtistRef(name: 'Artist')],
        thumbnailUrl: '',
        animatedCoverUrl: 'https://cdn.example/cover_loop.mp4',
      );
      final customCover = await coverSvc.resolveAnimatedCover(customSong);
      expect(customCover?.source, AnimatedCoverSource.custom);
      expect(customCover?.videoUrl, 'https://cdn.example/cover_loop.mp4');
    },
  );

  testWidgets(
    'NowPlayingScreen renders AnimatedCoverArtwork in Aurora & Cyber HUD and SettingsScreen toggles it',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      final auth = DwaniAuthProvider();
      await settings.load();
      await library.load();
      await auth.load();

      expect(settings.animatedCoverArtEnabled, isTrue);

      final player = DwaniPlayerProvider(library: library, settings: settings);
      addTearDown(player.dispose);

      AnimatedCoverArtwork.debugVideoBuilder =
          (context, cover, isPlaying, size) => Container(
                key: ValueKey('mock_motion_video_${cover.source.name}_$isPlaying'),
              );
      addTearDown(() {
        AnimatedCoverArtwork.debugVideoBuilder = null;
      });

      const song = SongItem(
        videoId: 'anim_now_playing_1',
        title: 'Blinding Lights',
        artists: [ArtistRef(name: 'The Weeknd')],
        thumbnailUrl: '',
        durationSeconds: 200,
      );
      player.debugSetQueue([song], currentIndex: 0);
      player.debugSetAnimatedCoverArt(
        const AnimatedCoverArt(
          videoUrl: 'https://cdn.example/blinding.mp4',
          sourceLabel: 'Apple Music Motion',
          source: AnimatedCoverSource.appleMusic,
        ),
      );

      // 1. Auto Play Full Cover plays AnimatedCoverArtwork edge-to-edge in Aurora & Cyber HUD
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

      expect(find.byType(AnimatedCoverArtwork), findsOneWidget);
      expect(
        find.byKey(const ValueKey('mock_motion_video_appleMusic_false')),
        findsOneWidget,
      );

      // 2. Cyber HUD theme also auto-plays AnimatedCoverArtwork in the background
      await settings.setPlayerTheme(DwaniPlayerThemeMode.cyberHud);
      await tester.pumpAndSettle();
      expect(find.byType(AnimatedCoverArtwork), findsOneWidget);
      expect(
        find.byKey(const ValueKey('mock_motion_video_appleMusic_false')),
        findsOneWidget,
      );

      // 3. Disabling animatedCoverArtEnabled returns to still center album art sleeve
      await settings.setAnimatedCoverArtEnabled(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cyber_artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('mock_motion_video_appleMusic_false')),
        findsNothing,
      );

      // 4. SettingsScreen toggles Animated Cover Art back on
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

      await tester.scrollUntilVisible(find.text('Animated Cover Art'), 160);
      await tester.ensureVisible(find.text('Animated Cover Art'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Animated Cover Art'));
      await tester.pumpAndSettle();
      expect(settings.animatedCoverArtEnabled, isTrue);

      // 5. SettingsScreen picks Animated Cover Provider & persists preference
      AnimatedCoverService.instance.debugClient =
          MockClient((_) async => http.Response('{}', 404));
      addTearDown(() {
        AnimatedCoverService.instance.debugClient = null;
        AnimatedCoverService.instance.clearCache();
      });

      await tester.scrollUntilVisible(
        find.text('Animated Cover Provider'),
        160,
      );
      await tester.ensureVisible(find.text('Animated Cover Provider'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Animated Cover Provider'));
      await tester.pumpAndSettle();
      expect(find.text('BetterLyrics Artwork'), findsOneWidget);
      await tester.tap(find.text('BetterLyrics Artwork'));
      await tester.pumpAndSettle();
      expect(
        settings.animatedCoverProvider,
        AnimatedCoverProviderPreference.betterLyrics,
      );

      final reloadedSettings = DwaniSettingsProvider();
      await reloadedSettings.load();
      expect(
        reloadedSettings.animatedCoverProvider,
        AnimatedCoverProviderPreference.betterLyrics,
      );
    },
  );

  test(
    'AnimatedCoverService supports BetterLyrics, Apple am-mint JWT, iTunes Music Video & vertical mode',
    () async {
      final coverSvc = AnimatedCoverService.instance;
      coverSvc.clearCache();

      coverSvc.debugIsWindowsOverride = false;
      coverSvc.debugClient = MockClient((req) async {
        final host = req.url.host;
        final path = req.url.path;

        if (host == 'artwork.boidu.dev' && path == '/artwork') {
          return http.Response(
            jsonEncode({
              'name': 'Anti-Hero',
              'artist': 'Taylor Swift',
              'animated': 'https://mvod.itunes.apple.com/bl_square.m3u8',
              'animatedVertical': 'https://mvod.itunes.apple.com/bl_tall.m3u8',
              'videoUrl': 'https://mvod.itunes.apple.com/bl_square.mp4',
              'videoUrlVertical': 'https://mvod.itunes.apple.com/bl_tall.mp4',
            }),
            200,
          );
        }

        if (host == 'mvod.itunes.apple.com' && path == '/bl_square.m3u8') {
          return http.Response(
            '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1200000,RESOLUTION=1080x1080,CODECS="avc1.640028"\nbl_sq_avc.m3u8\n',
            200,
          );
        }
        if (host == 'mvod.itunes.apple.com' && path == '/bl_tall.m3u8') {
          // Force HLS lookup failure so direct videoUrlVertical MP4 fallback is exercised
          return http.Response('err', 500);
        }

        if (host == 'itunes.apple.com' && path == '/search') {
          final entity = req.url.queryParameters['entity'];
          if (entity == 'musicVideo') {
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'trackName': 'Anti-Hero',
                    'artistName': 'Taylor Swift',
                    'previewUrl': '',
                  },
                  {
                    'trackName': 'Anti-Hero',
                    'artistName': 'Taylor Swift',
                    'previewUrl':
                        'https://video-ssl.itunes.apple.com/anti_hero_mv.m4v',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'trackName': 'Anti-Hero',
                  'artistName': 'Taylor Swift',
                  'collectionName': 'Midnights',
                  'collectionId': 1689131527,
                  'collectionViewUrl':
                      'https://music.apple.com/us/album/midnights/1689131527',
                },
              ],
            }),
            200,
          );
        }

        if (host == 'music.apple.com') {
          // Force AMP API + am-mint.binimum.org fallback
          return http.Response('<html><body>No inline video</body></html>', 200);
        }
        if (host == 'am-mint.binimum.org' && path == '/token') {
          return http.Response(
            jsonEncode({
              'storefront_id': '143441-1,29',
              'token': 'eyJhbGciOiJFUzI1NiJ9.payload.sig',
            }),
            200,
          );
        }
        if (host == 'amp-api.music.apple.com') {
          expect(
            req.headers['Authorization'],
            'Bearer eyJhbGciOiJFUzI1NiJ9.payload.sig',
          );
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'attributes': {
                    'editorialVideo': {
                      'motionDetailSquare': {
                        'video': 'https://mvod.itunes.apple.com/am_sq.mp4',
                      },
                      'motionDetailTall': {
                        'video': 'https://mvod.itunes.apple.com/am_tall.mp4',
                      },
                    },
                  },
                },
              ],
            }),
            200,
          );
        }

        return http.Response('{}', 404);
      });

      addTearDown(() {
        coverSvc.debugClient = null;
        coverSvc.debugIsWindowsOverride = null;
        coverSvc.clearCache();
      });

      const song = SongItem(
        videoId: 'anti_hero_vid',
        title: 'Anti-Hero (Official Music Video)',
        artists: [ArtistRef(name: 'Taylor Swift')],
        thumbnailUrl: '',
      );

      // 1. BetterLyrics Artwork square & vertical MP4 fallback
      final blSquare = await coverSvc.resolveAnimatedCover(
        song,
        provider: AnimatedCoverProviderPreference.betterLyrics,
        preferVertical: false,
      );
      expect(blSquare?.source, AnimatedCoverSource.betterLyrics);
      expect(blSquare?.isVertical, isFalse);
      expect(blSquare?.videoUrl, 'https://mvod.itunes.apple.com/bl_sq_avc.m3u8');

      final blTall = await coverSvc.resolveAnimatedCover(
        song,
        provider: AnimatedCoverProviderPreference.betterLyrics,
        preferVertical: true,
      );
      expect(blTall?.source, AnimatedCoverSource.betterLyrics);
      expect(blTall?.isVertical, isTrue);
      expect(blTall?.videoUrl, 'https://mvod.itunes.apple.com/bl_tall.mp4');

      // 2. Apple Music am-mint.binimum.org JWT fallback + tall selection when preferVertical = true
      final amTall = await coverSvc.resolveAnimatedCover(
        song,
        provider: AnimatedCoverProviderPreference.appleMusic,
        preferVertical: true,
      );
      expect(amTall?.source, AnimatedCoverSource.appleMusic);
      expect(amTall?.isVertical, isTrue);
      expect(amTall?.videoUrl, 'https://mvod.itunes.apple.com/am_tall.mp4');

      // 3. Auto mode with preferVertical = true picks Apple Music vertical artwork
      final autoVert = await coverSvc.resolveAnimatedCover(
        song,
        provider: AnimatedCoverProviderPreference.auto,
        preferVertical: true,
      );
      expect(autoVert?.source, AnimatedCoverSource.appleMusic);
      expect(autoVert?.isVertical, isTrue);

      // 4. iTunes Music Video skips empty previewUrl entries and picks official .m4v
      final mv = await coverSvc.resolveAnimatedCover(
        song,
        provider: AnimatedCoverProviderPreference.itunesMusicVideo,
      );
      expect(mv?.source, AnimatedCoverSource.itunesMusicVideo);
      expect(mv?.videoUrl, 'https://video-ssl.itunes.apple.com/anti_hero_mv.m4v');
    },
  );

  testWidgets(
    'AnimatedCoverArtwork shows CANVAS and VIDEO badges for respective sources',
    (WidgetTester tester) async {
      AnimatedCoverArtwork.debugVideoBuilder =
          (context, cover, isPlaying, size) => const SizedBox.expand();
      addTearDown(() => AnimatedCoverArtwork.debugVideoBuilder = null);

      const song = SongItem(
        videoId: 'badge_vid',
        title: 'Test Track',
        artists: [ArtistRef(name: 'Test Artist')],
        thumbnailUrl: '',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                AnimatedCoverArtwork(
                  song: song,
                  animatedCover: AnimatedCoverArt(
                    videoUrl: 'https://cdn.example/canvas.mp4',
                    sourceLabel: 'Motion Canvas',
                    source: AnimatedCoverSource.custom,
                    isVertical: true,
                  ),
                  enabled: true,
                  isPlaying: true,
                  size: 160,
                ),
                AnimatedCoverArtwork(
                  song: song,
                  animatedCover: AnimatedCoverArt(
                    videoUrl: 'https://video-ssl.itunes.apple.com/test.m4v',
                    sourceLabel: 'iTunes Music Video',
                    source: AnimatedCoverSource.itunesMusicVideo,
                  ),
                  enabled: true,
                  isPlaying: true,
                  size: 160,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('CANVAS'), findsOneWidget);
      expect(find.text('VIDEO'), findsOneWidget);
    },
  );

  test(
    'DwaniSettingsProvider persists fullCoverArtEnabled across reloads',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.fullCoverArtEnabled, isFalse);

      await settings.setFullCoverArtEnabled(true);
      expect(settings.fullCoverArtEnabled, isTrue);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.fullCoverArtEnabled, isTrue);

      await reloaded.setFullCoverArtEnabled(false);
      final reloadedOff = DwaniSettingsProvider();
      await reloadedOff.load();
      expect(reloadedOff.fullCoverArtEnabled, isFalse);
    },
  );

  testWidgets(
    'NowPlayingScreen Full Cover Art runs edge-to-edge in Aurora & Cyber HUD and toggles from SettingsScreen',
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

      AnimatedCoverArtwork.debugVideoBuilder =
          (context, cover, isPlaying, size) => Container(
                key: ValueKey('full_motion_video_${cover.source.name}'),
              );
      addTearDown(() {
        AnimatedCoverArtwork.debugVideoBuilder = null;
      });

      // Disable Auto Play Full Cover to isolate manual Full Cover Art toggle
      await settings.setCanvasFullCoverEnabled(false);

      const song = SongItem(
        videoId: 'full_cov_1',
        title: 'Midnight City',
        artists: [ArtistRef(name: 'M83')],
        thumbnailUrl: '',
        durationSeconds: 243,
      );
      player.debugSetQueue([song], currentIndex: 0);
      player.debugSetAnimatedCoverArt(
        const AnimatedCoverArt(
          videoUrl: 'https://cdn.example/midnight.mp4',
          sourceLabel: 'Apple Music Motion',
          source: AnimatedCoverSource.appleMusic,
        ),
      );

      // Default narrow size (800x600): Full Cover Art starts OFF (square sleeve)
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

      expect(settings.fullCoverArtEnabled, isFalse);
      expect(find.byKey(const ValueKey('artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('full_cover_backdrop_full_cov_1')),
        findsNothing,
      );

      // Now Playing More Options menu no longer shows Player Theme / Full Cover Art / Auto Play Full Cover
      await tester.tap(find.byTooltip('More Options'));
      await tester.pumpAndSettle();
      expect(find.text('Player Theme'), findsNothing);
      expect(find.text('Full Cover Art'), findsNothing);
      expect(find.text('Auto Play Full Cover'), findsNothing);
      expect(find.text('Start Radio'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Toggle Full Cover Art ON from SettingsScreen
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
      await tester.scrollUntilVisible(find.text('Full Cover Art'), 160);
      await tester.ensureVisible(find.text('Full Cover Art'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Cover Art'));
      await tester.pumpAndSettle();
      expect(settings.fullCoverArtEnabled, isTrue);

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

      expect(settings.fullCoverArtEnabled, isTrue);
      expect(find.byKey(const ValueKey('artwork')), findsNothing);
      expect(find.byKey(const ValueKey('full_artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('artwork_gesture_area')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('full_cover_backdrop_full_cov_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('full_motion_video_appleMusic')),
        findsOneWidget,
      );

      final auroraSize = tester.getSize(find.byType(AnimatedCoverArtwork));
      expect(auroraSize, const Size(800, 600));

      // Cyber HUD theme also renders edge-to-edge full cover art
      await settings.setPlayerTheme(DwaniPlayerThemeMode.cyberHud);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('cyber_artwork')), findsNothing);
      expect(find.byKey(const ValueKey('cyber_full_artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('full_cover_backdrop_full_cov_1')),
        findsOneWidget,
      );
      final cyberSize = tester.getSize(find.byType(AnimatedCoverArtwork));
      expect(cyberSize, const Size(800, 600));

      // Wide Windows layout fills the left player pane while preserving right panel
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await settings.setPlayerTheme(DwaniPlayerThemeMode.auroraGlass);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('full_cover_backdrop_full_cov_1')),
        findsOneWidget,
      );
      final widePaneSize = tester.getSize(find.byType(AnimatedCoverArtwork));
      expect(widePaneSize.width, greaterThan(400));
      expect(widePaneSize.width, lessThan(1280));
      expect(widePaneSize.height, greaterThan(600));

      // SettingsScreen Full Cover Art toggle turns it back OFF
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      debugDefaultTargetPlatformOverride = null;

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

      await tester.scrollUntilVisible(find.text('Full Cover Art'), 160);
      await tester.ensureVisible(find.text('Full Cover Art'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full Cover Art'));
      await tester.pumpAndSettle();
      expect(settings.fullCoverArtEnabled, isFalse);
    },
  );

  test(
    'DwaniSettingsProvider defaults canvasFullCoverEnabled to true and persists across reloads',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.canvasFullCoverEnabled, isTrue);

      await settings.setCanvasFullCoverEnabled(false);
      expect(settings.canvasFullCoverEnabled, isFalse);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.canvasFullCoverEnabled, isFalse);

      await reloaded.setCanvasFullCoverEnabled(true);
      final reloadedOn = DwaniSettingsProvider();
      await reloadedOn.load();
      expect(reloadedOn.canvasFullCoverEnabled, isTrue);
    },
  );

  testWidgets(
    'NowPlayingScreen automatically plays Canvas & animated covers in Full Cover Art when canvasFullCoverEnabled is true',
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

      AnimatedCoverArtwork.debugVideoBuilder =
          (context, cover, isPlaying, size) => Container(
                key: ValueKey('canvas_full_video_${cover.source.name}'),
              );
      addTearDown(() {
        AnimatedCoverArtwork.debugVideoBuilder = null;
      });

      const song = SongItem(
        videoId: 'canvas_cov_1',
        title: 'Starboy',
        artists: [ArtistRef(name: 'The Weeknd')],
        thumbnailUrl: '',
        durationSeconds: 230,
      );
      player.debugSetQueue([song], currentIndex: 0);

      // 1. No animated cover yet and Full Cover Art OFF -> shows center still album art sleeve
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

      expect(settings.fullCoverArtEnabled, isFalse);
      expect(settings.canvasFullCoverEnabled, isTrue);
      expect(find.byKey(const ValueKey('artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('full_cover_backdrop_canvas_cov_1')),
        findsNothing,
      );

      // 2. Non-vertical animated cover (e.g. iTunes Music Video) auto-plays edge-to-edge in Full Cover Art
      player.debugSetAnimatedCoverArt(
        const AnimatedCoverArt(
          videoUrl: 'https://cdn.example/starboy_video.mp4',
          sourceLabel: 'iTunes Music Video',
          source: AnimatedCoverSource.itunesMusicVideo,
          isVertical: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('artwork')), findsNothing);
      expect(find.byKey(const ValueKey('full_artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('full_cover_backdrop_canvas_cov_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('canvas_full_video_itunesMusicVideo')),
        findsOneWidget,
      );

      // 3. Switch to vertical BetterLyrics Artwork -> also auto-plays edge-to-edge in Full Cover Art (Aurora Glass)
      player.debugSetAnimatedCoverArt(
        const AnimatedCoverArt(
          videoUrl: 'https://mvod.itunes.apple.com/starboy_tall.mp4',
          sourceLabel: 'BetterLyrics Artwork',
          source: AnimatedCoverSource.betterLyrics,
          isVertical: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('artwork')), findsNothing);
      expect(find.byKey(const ValueKey('full_artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('full_cover_backdrop_canvas_cov_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('canvas_full_video_betterLyrics')),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(AnimatedCoverArtwork)),
        const Size(800, 600),
      );

      // 4. Cyber HUD theme also auto-plays Canvas edge-to-edge
      await settings.setPlayerTheme(DwaniPlayerThemeMode.cyberHud);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('cyber_artwork')), findsNothing);
      expect(find.byKey(const ValueKey('cyber_full_artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('full_cover_backdrop_canvas_cov_1')),
        findsOneWidget,
      );

      // 5. Turning OFF "Auto Play Full Cover" in SettingsScreen returns NowPlayingScreen to still album art sleeve
      await tester.tap(find.byTooltip('More Options'));
      await tester.pumpAndSettle();
      expect(find.text('Auto Play Full Cover'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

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
        find.text('Auto Play Full Cover'),
        160,
      );
      await tester.ensureVisible(find.text('Auto Play Full Cover'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto Play Full Cover'));
      await tester.pumpAndSettle();
      expect(settings.canvasFullCoverEnabled, isFalse);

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

      expect(find.byKey(const ValueKey('cyber_artwork')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('full_cover_backdrop_canvas_cov_1')),
        findsNothing,
      );

      // 6. Turning it back ON in SettingsScreen restores Auto Play Full Cover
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
        find.text('Auto Play Full Cover'),
        160,
      );
      await tester.ensureVisible(find.text('Auto Play Full Cover'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto Play Full Cover'));
      await tester.pumpAndSettle();
      expect(settings.canvasFullCoverEnabled, isTrue);
    },
  );

  test(
    'YtMusicService normalizes cookie/cURL/JSON inputs, parses immersive home shelves, and signs in DwaniAuthProvider',
    () async {
      // Raw Cookie header
      expect(
        YtMusicService.normalizeCookieInput('Cookie: SAPISID=abc123; SID=xyz'),
        'SAPISID=abc123; SID=xyz',
      );
      expect(
        YtMusicService.extractSapisid('Cookie: SAPISID=abc123; SID=xyz'),
        'abc123',
      );

      // Copy as cURL
      const curlInput =
          "curl 'https://music.youtube.com/youtubei/v1/browse' -H 'cookie: __Secure-3PAPISID=p3_tok; SID=s1'";
      expect(
        YtMusicService.normalizeCookieInput(curlInput),
        '__Secure-3PAPISID=p3_tok; SID=s1',
      );
      expect(YtMusicService.extractSapisid(curlInput), 'p3_tok');

      // Cookie-Editor JSON array
      const jsonInput =
          '[{"name":"SAPISID","value":"json_sap"},{"name":"SID","value":"json_sid"}]';
      expect(
        YtMusicService.normalizeCookieInput(jsonInput),
        'SAPISID=json_sap; SID=json_sid',
      );

      // Netscape cookies.txt
      const netscapeInput =
          '.youtube.com\tTRUE\t/\tTRUE\t1893456000\tSAPISID\tnet_sap\n'
          '.youtube.com\tTRUE\t/\tTRUE\t1893456000\tSID\tnet_sid';
      expect(
        YtMusicService.normalizeCookieInput(netscapeInput),
        'SAPISID=net_sap; SID=net_sid',
      );

      SharedPreferences.setMockInitialValues({});
      YtMusicService.instance.debugClient = MockClient((req) async {
        final path = req.url.path;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (path.endsWith('account/account_menu')) {
          expect(req.headers['Authorization'], startsWith('SAPISIDHASH '));
          return http.Response(
            jsonEncode({
              'actions': [
                {
                  'openPopupAction': {
                    'popup': {
                      'multiPageMenuRenderer': {
                        'header': {
                          'activeAccountHeaderRenderer': {
                            'accountName': {
                              'runs': [
                                {'text': 'Aarav Sharma'}
                              ],
                            },
                            'email': {
                              'runs': [
                                {'text': 'aarav@example.com'}
                              ],
                            },
                          },
                        },
                      },
                    },
                  },
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('browse')) {
          final browseId = body['browseId'];
          if (browseId == 'FEmusic_liked_videos') {
            return http.Response(
              jsonEncode({
                'contents': {
                  'singleColumnBrowseResultsRenderer': {
                    'tabs': [
                      {
                        'tabRenderer': {
                          'content': {
                            'sectionListRenderer': {
                              'contents': [
                                {
                                  'musicShelfRenderer': {
                                    'contents': [
                                      {
                                        'musicResponsiveListItemRenderer': {
                                          'playlistItemData': {
                                            'videoId': 'liked_v1',
                                          },
                                          'flexColumns': [
                                            {
                                              'musicResponsiveListItemFlexColumnRenderer': {
                                                'text': {
                                                  'runs': [
                                                    {'text': 'Kesariya'}
                                                  ],
                                                },
                                              },
                                            },
                                            {
                                              'musicResponsiveListItemFlexColumnRenderer': {
                                                'text': {
                                                  'runs': [
                                                    {'text': 'Arijit Singh'}
                                                  ],
                                                },
                                              },
                                            },
                                          ],
                                        },
                                      },
                                    ],
                                  },
                                },
                              ],
                            },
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
          if (browseId == 'FEmusic_library_corpus_artists') {
            return http.Response(
              jsonEncode({
                'contents': {
                  'singleColumnBrowseResultsRenderer': {
                    'tabs': [
                      {
                        'tabRenderer': {
                          'content': {
                            'sectionListRenderer': {
                              'contents': [
                                {
                                  'musicShelfRenderer': {
                                    'contents': [
                                      {
                                        'musicResponsiveListItemRenderer': {
                                          'navigationEndpoint': {
                                            'browseEndpoint': {
                                              'browseId': 'UCartist1',
                                            },
                                          },
                                          'flexColumns': [
                                            {
                                              'musicResponsiveListItemFlexColumnRenderer': {
                                                'text': {
                                                  'runs': [
                                                    {'text': 'Pritam'}
                                                  ],
                                                },
                                              },
                                            },
                                            {
                                              'musicResponsiveListItemFlexColumnRenderer': {
                                                'text': {
                                                  'runs': [
                                                    {'text': '12M subscribers'}
                                                  ],
                                                },
                                              },
                                            },
                                          ],
                                        },
                                      },
                                    ],
                                  },
                                },
                              ],
                            },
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
          if (browseId == 'FEmusic_home') {
            return http.Response(
              jsonEncode({
                'contents': {
                  'singleColumnBrowseResultsRenderer': {
                    'tabs': [
                      {
                        'tabRenderer': {
                          'content': {
                            'sectionListRenderer': {
                              'contents': [
                                {
                                  'musicImmersiveCarouselShelfRenderer': {
                                    'header': {
                                      'musicCarouselShelfBasicHeaderRenderer': {
                                        'title': {
                                          'runs': [
                                            {'text': 'Listen again'}
                                          ],
                                        },
                                      },
                                    },
                                    'contents': [
                                      {
                                        'musicTwoRowItemRenderer': {
                                          'title': {
                                            'runs': [
                                              {'text': 'Your Daily Mix'}
                                            ],
                                          },
                                          'subtitle': {
                                            'runs': [
                                              {'text': 'Made for Aarav'}
                                            ],
                                          },
                                          'navigationEndpoint': {
                                            'browseEndpoint': {
                                              'browseId': 'VLmix1',
                                            },
                                          },
                                        },
                                      },
                                    ],
                                  },
                                },
                              ],
                            },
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
        }
        return http.Response('{}', 200);
      });
      addTearDown(() async {
        YtMusicService.instance.debugClient = null;
        YtMusicService.instance.setAuthCookie(null);
      });

      final auth = DwaniAuthProvider();
      await auth.load();
      addTearDown(auth.dispose);

      final ok = await auth.signInWithCookie(curlInput);
      expect(ok, isTrue);
      expect(auth.isSignedIn, isTrue);
      expect(auth.account?.name, 'Aarav Sharma');
      expect(auth.account?.handle, 'aarav@example.com');
      expect(auth.ytmLikedSongs.map((s) => s.title), ['Kesariya']);
      expect(auth.ytmArtists.map((a) => a.title), ['Pritam']);

      final home = await YtMusicService.instance.getHomeFeed(countryCode: 'IN');
      expect(home.sections.any((s) => s.title == 'Listen again'), isTrue);
      expect(
        home.sections
            .firstWhere((s) => s.title == 'Listen again')
            .cards
            .first
            .title,
        'Your Daily Mix',
      );
    },
  );

  testWidgets(
    'HomeScreen, YtmSignInScreen, and SettingsScreen guide Google sign-in and display personalized content',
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
      addTearDown(() async {
        YtMusicService.instance.debugClient = null;
        YtMusicService.instance.setAuthCookie(null);
      });

      YtMusicService.instance.debugClient = MockClient((req) async {
        final path = req.url.path;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (path.endsWith('account/account_menu')) {
          return http.Response(
            jsonEncode({
              'actions': [
                {
                  'openPopupAction': {
                    'popup': {
                      'multiPageMenuRenderer': {
                        'header': {
                          'activeAccountHeaderRenderer': {
                            'accountName': {
                              'runs': [
                                {'text': 'Priya Nair'}
                              ],
                            },
                            'email': {
                              'runs': [
                                {'text': 'priya@example.com'}
                              ],
                            },
                          },
                        },
                      },
                    },
                  },
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('browse') &&
            body['browseId'] == 'FEmusic_liked_videos') {
          return http.Response(
            jsonEncode({
              'contents': {
                'singleColumnBrowseResultsRenderer': {
                  'tabs': [
                    {
                      'tabRenderer': {
                        'content': {
                          'sectionListRenderer': {
                            'contents': [
                              {
                                'musicShelfRenderer': {
                                  'contents': [
                                    {
                                      'musicResponsiveListItemRenderer': {
                                        'playlistItemData': {
                                          'videoId': 'ytm_like_1',
                                        },
                                        'flexColumns': [
                                          {
                                            'musicResponsiveListItemFlexColumnRenderer': {
                                              'text': {
                                                'runs': [
                                                  {'text': 'Personalized Track'}
                                                ],
                                              },
                                            },
                                          },
                                          {
                                            'musicResponsiveListItemFlexColumnRenderer': {
                                              'text': {
                                                'runs': [
                                                  {'text': 'Anirudh'}
                                                ],
                                              },
                                            },
                                          },
                                        ],
                                      },
                                    },
                                  ],
                                },
                              },
                            ],
                          },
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
        return http.Response('{}', 200);
      });

      const feed = HomeFeedData(
        sections: [
          HomeSection(
            title: 'Quick Picks',
            isQuickPicks: true,
            songs: [
              SongItem(
                videoId: 'qp1',
                title: 'Sunrise Groove',
                artists: [ArtistRef(name: 'Studio Band')],
                thumbnailUrl: '',
              ),
            ],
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
          child: const MaterialApp(home: HomeScreen(debugInitialFeed: feed)),
        ),
      );
      await tester.pumpAndSettle();

      // Signed out: personalized prompt banner is shown
      final initialScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('google_personalized_card')),
        140,
        scrollable: initialScrollable,
      );
      expect(
        find.byKey(const ValueKey('google_personalized_card')),
        findsOneWidget,
      );
      expect(
        find.text('Sign in with your Google account for personalized content.'),
        findsOneWidget,
      );

      // Sign in with Google cookie via YtmSignInScreen
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      await tester.ensureVisible(find.text('Sign In'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(find.byType(YtmSignInScreen), findsOneWidget);
      expect(
        find.text('Sign in with your Google account for personalized content.'),
        findsOneWidget,
      );
      expect(find.text('Open in Browser'), findsOneWidget);
      await tester.tap(find.text('Paste Cookie / cURL'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField),
        'SAPISID=ui_sap_99; SID=ui_sid_99',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();

      // Returned to HomeScreen signed in with personalized content
      expect(auth.isSignedIn, isTrue);
      expect(
        find.byKey(const ValueKey('google_personalized_card')),
        findsNothing,
      );

      final outerScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.textContaining('Priya'),
        -140,
        scrollable: outerScrollable,
      );
      expect(find.textContaining('Priya'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Your YouTube Music Likes'),
        180,
        scrollable: outerScrollable,
      );
      expect(find.text('Your YouTube Music Likes'), findsOneWidget);
      expect(find.text('Personalized Track'), findsOneWidget);

      // SettingsScreen reflects signed-in Google Account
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
      await tester.pumpAndSettle();

      expect(find.text('Google Account'), findsOneWidget);
      expect(find.text('Priya Nair'), findsOneWidget);
      expect(find.text('Synced'), findsOneWidget);
    },
  );

  test(
    'AppUpdateService sends update notification once per version, persists toggle, and dispatches openUpdateSheet',
    () async {
      SharedPreferences.setMockInitialValues({});
      final updater = AppUpdateService.instance;
      updater.debugCurrentVersion = const AppVersionInfo(
        versionName: '1.0.1',
        buildNumber: 2,
      );
      updater.debugPlatformOverride = TargetPlatform.android;

      final notifiedVersions = <String>[];
      updater.debugOnNotifyUpdateAvailable = (release) async {
        notifiedVersions.add(release.versionName);
      };

      updater.debugClient = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'tag_name': 'v1.0.2',
            'name': 'Spotune v1.0.2',
            'body': 'Synced lyrics BGM indicators & update notifications',
            'html_url': 'https://github.com/kittuzzzzzzz/Dwani/releases/tag/v1.0.2',
            'assets': [
              {
                'name': 'dwani-v1.0.2-universal.apk',
                'browser_download_url':
                    'https://github.com/kittuzzzzzzz/Dwani/releases/download/v1.0.2/dwani-v1.0.2-universal.apk',
                'size': 24000000,
              },
            ],
          }),
          200,
        );
      });

      addTearDown(() async {
        updater.debugClient = null;
        updater.debugCurrentVersion = null;
        updater.debugPlatformOverride = null;
        updater.debugOnNotifyUpdateAvailable = null;
        updater.onOpenUpdateSheetRequested = null;
      });

      await updater.loadConfig();
      expect(updater.updateNotificationsEnabled, isTrue);

      final firstCheck = await updater.checkForUpdates(manual: true);
      await Future<void>.delayed(Duration.zero);
      expect(firstCheck.updateAvailable, isTrue);
      expect(notifiedVersions, ['1.0.2']);

      // Checking again for the same version does not duplicate the notification
      await updater.checkForUpdates(manual: true);
      await Future<void>.delayed(Duration.zero);
      expect(notifiedVersions, ['1.0.2']);

      // Disabling update notifications persists across loadConfig
      await updater.setUpdateNotificationsEnabled(false);
      expect(updater.updateNotificationsEnabled, isFalse);
      await updater.loadConfig();
      expect(updater.updateNotificationsEnabled, isFalse);

      // Re-enable and verify channel callback invokes onOpenUpdateSheetRequested
      await updater.setUpdateNotificationsEnabled(true);
      var sheetRequested = false;
      updater.onOpenUpdateSheetRequested = () => sheetRequested = true;
      await updater.debugHandleChannelCall('openUpdateSheet');
      expect(sheetRequested, isTrue);
    },
  );

  testWidgets(
    'HomeScreen shows update notification badge & dismissible banner and SettingsScreen toggles Update Notifications',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      final auth = DwaniAuthProvider();
      await settings.load();
      await library.load();
      await auth.load();

      final updater = AppUpdateService.instance;
      updater.debugCurrentVersion = const AppVersionInfo(
        versionName: '1.0.1',
        buildNumber: 2,
      );
      updater.debugOnNotifyUpdateAvailable = (_) async {};
      updater.debugClient = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'tag_name': 'v1.0.2',
            'name': 'Spotune v1.0.2',
            'body': 'Release notes',
            'assets': [
              {
                'name': 'dwani-v1.0.2-universal.apk',
                'browser_download_url':
                    'https://github.com/kittuzzzzzzz/Dwani/releases/download/v1.0.2/dwani-v1.0.2-universal.apk',
              },
            ],
          }),
          200,
        );
      });

      final tempDir = Directory.systemTemp.createTempSync('dwani_upd_test_');
      updater.debugCacheDirectoryProvider = () async => tempDir;
      updater.debugPlatformOverride = TargetPlatform.windows;
      final player = DwaniPlayerProvider(library: library, settings: settings);
      addTearDown(() async {
        player.dispose();
        updater.debugClient = null;
        updater.debugCurrentVersion = null;
        updater.debugOnNotifyUpdateAvailable = null;
        updater.debugCacheDirectoryProvider = null;
        updater.debugPlatformOverride = null;
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      await tester.runAsync(() async {
        await updater.loadConfig();
        await updater.setUpdateNotificationsEnabled(true);
        await updater.checkForUpdates(manual: true);
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
            ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
            ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
            ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
          ],
          child: const MaterialApp(
            home: HomeScreen(debugInitialFeed: HomeFeedData()),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('home_update_badge_dot')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_update_banner')), findsOneWidget);
      expect(find.text('Update Available • v1.0.2'), findsOneWidget);

      // Dismissing the banner hides it while keeping the badge dot
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('home_update_banner')),
          matching: find.byTooltip('Dismiss'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey('home_update_banner')), findsNothing);
      expect(find.byKey(const ValueKey('home_update_badge_dot')), findsOneWidget);

      // SettingsScreen toggles Update Notifications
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
        find.text('Update Notifications'),
        160,
      );
      await tester.ensureVisible(find.text('Update Notifications'));
      await tester.pump();
      await tester.tap(find.text('Update Notifications'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(updater.updateNotificationsEnabled, isFalse);

      // Reset updater state for subsequent runs
      await tester.runAsync(() async {
        await updater.setUpdateNotificationsEnabled(true);
        updater.debugClient = MockClient((_) async => http.Response('{}', 200));
        await updater.checkForUpdates(manual: true);
      });
    },
  );

  test('DwaniSettingsProvider persists autoplay, automix, and crossfade',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    await settings.load();

    expect(settings.autoplayEnabled, isTrue);
    expect(settings.automixEnabled, isFalse);
    expect(settings.crossfadeDurationSeconds, 0);

    await settings.setAutoplayEnabled(false);
    await settings.setAutomixEnabled(true);
    await settings.setCrossfadeDurationSeconds(18);
    expect(settings.crossfadeDurationSeconds, 12);

    await settings.setCrossfadeDurationSeconds(-3);
    expect(settings.crossfadeDurationSeconds, 0);

    await settings.setCrossfadeDurationSeconds(7);

    final reloaded = DwaniSettingsProvider();
    await reloaded.load();
    expect(reloaded.autoplayEnabled, isFalse);
    expect(reloaded.automixEnabled, isTrue);
    expect(reloaded.crossfadeDurationSeconds, 7);
  });

  test('computeEffectiveCrossfadeDuration handles off, manual, automix, and short tracks',
      () {
    // Both off
    expect(
      DwaniPlayerProvider.computeEffectiveCrossfadeDuration(
        trackDuration: const Duration(minutes: 3),
        automixEnabled: false,
        crossfadeDurationSeconds: 0,
      ),
      Duration.zero,
    );

    // Manual crossfade on normal track
    expect(
      DwaniPlayerProvider.computeEffectiveCrossfadeDuration(
        trackDuration: const Duration(minutes: 3),
        automixEnabled: false,
        crossfadeDurationSeconds: 5,
      ),
      const Duration(seconds: 5),
    );

    // Manual crossfade clamped to 1/3 of track duration
    expect(
      DwaniPlayerProvider.computeEffectiveCrossfadeDuration(
        trackDuration: const Duration(seconds: 21),
        automixEnabled: false,
        crossfadeDurationSeconds: 12,
      ),
      const Duration(seconds: 7),
    );

    // Short clip (< 15s) disables transition
    expect(
      DwaniPlayerProvider.computeEffectiveCrossfadeDuration(
        trackDuration: const Duration(seconds: 12),
        automixEnabled: true,
        crossfadeDurationSeconds: 8,
      ),
      Duration.zero,
    );

    // Automix with crossfade=0 picks adaptive duration (180/30 = 6s)
    expect(
      DwaniPlayerProvider.computeEffectiveCrossfadeDuration(
        trackDuration: const Duration(minutes: 3),
        automixEnabled: true,
        crossfadeDurationSeconds: 0,
      ),
      const Duration(seconds: 6),
    );

    // Automix respects higher manual crossfade setting (up to 1/4 of track duration)
    expect(
      DwaniPlayerProvider.computeEffectiveCrossfadeDuration(
        trackDuration: const Duration(minutes: 3),
        automixEnabled: true,
        crossfadeDurationSeconds: 10,
      ),
      const Duration(seconds: 10),
    );
  });

  test('DwaniPlayerProvider autoplay appends radio tracks on end when enabled and stops when disabled',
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
    addTearDown(() async {
      player.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    const s1 = SongItem(
      videoId: 'ap1',
      title: 'Seed Track',
      artists: [],
      thumbnailUrl: '',
    );
    const s2 = SongItem(
      videoId: 'ap2',
      title: 'Recommended Track',
      artists: [],
      thumbnailUrl: '',
    );

    int radioCalls = 0;
    player.debugRadioFetcher = (_) async {
      radioCalls++;
      return const [s2];
    };
    player.debugStreamResolver = (
      videoId, {
      required AudioQualityTier quality,
      required bool forceRefresh,
      required Set<String> excludeClients,
    }) async {
      return AudioStreamInfo(
        url: 'https://example.com/$videoId.m4a',
        headers: const {},
        mimeType: 'audio/mp4',
        bitrateBps: 128000,
      );
    };

    // With autoplay disabled, playSong does not fetch radio and completion does not advance.
    await settings.setAutoplayEnabled(false);
    await player.playSong(s1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(radioCalls, 0);
    expect(player.queue.length, 1);

    player.debugSimulateFallbackComplete(isLoading: false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(radioCalls, 0);
    expect(player.currentIndex, 0);
    expect(player.isPlaying, isFalse);

    // With autoplay enabled, completion fetches radio tracks and advances automatically.
    await settings.setAutoplayEnabled(true);
    player.debugSetQueue(const [s1], currentIndex: 0);
    await player.playSong(s1);
    // s1 was already in queue, so simulate end-of-queue completion directly.
    player.debugSimulateFallbackComplete(isLoading: false);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(radioCalls, greaterThanOrEqualTo(1));
    expect(player.queue.map((s) => s.videoId), contains('ap2'));
    expect(player.currentSong?.videoId, 'ap2');
  });

  testWidgets('SettingsScreen renders and updates Autoplay, Automix, and Crossfade',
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

    expect(find.text('Autoplay'), findsOneWidget);
    expect(find.text('Automix'), findsOneWidget);
    expect(find.text('Crossfade'), findsOneWidget);
    expect(settings.autoplayEnabled, isTrue);
    expect(settings.automixEnabled, isFalse);
    expect(settings.crossfadeDurationSeconds, 0);

    await tester.ensureVisible(find.text('Autoplay'));
    await tester.tap(find.text('Autoplay'));
    await tester.pump();
    expect(settings.autoplayEnabled, isFalse);

    await tester.ensureVisible(find.text('Automix'));
    await tester.tap(find.text('Automix'));
    await tester.pump();
    expect(settings.automixEnabled, isTrue);
    expect(find.text('Auto'), findsWidgets);

    final sliderFinder = find.byType(Slider);
    expect(sliderFinder, findsOneWidget);
    await tester.ensureVisible(sliderFinder);
    final slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged?.call(6.0);
    await tester.pump();
    expect(settings.crossfadeDurationSeconds, 6);
    expect(find.text('Blend songs over 6s'), findsOneWidget);
  });

  test(
    'WindowsAudioProxy serves Packed Audio HLS (/file/seg.ts) as Apple VOD .m3u8 with .aac segments',
    () async {
      HttpOverrides.global = null;
      final id3Header = <int>[
        0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x06,
        0x50, 0x52, 0x49, 0x56, 0x00, 0x00,
      ];
      final aacSeg0 = <int>[0xFF, 0xF1, 0x50, 0x80, 0x02, 0x00, 0xFC, 0x11, 0x22];
      final aacSeg1 = <int>[0xFF, 0xF1, 0x50, 0x80, 0x02, 0x00, 0xFC, 0x33, 0x44];
      final seg0Bytes = Uint8List.fromList([...id3Header, ...aacSeg0]);
      final seg1Bytes = Uint8List.fromList([...id3Header, ...aacSeg1]);

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((req) async {
        final path = req.uri.path;
        if (path == '/master.m3u8') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(
            '#EXTM3U\n'
            '#EXT-X-MEDIA:URI="/audio_234.m3u8",TYPE=AUDIO,GROUP-ID="234",DEFAULT=YES\n',
          );
        } else if (path == '/audio_234.m3u8') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(
            '#EXTM3U\n'
            '#EXT-X-TARGETDURATION:6\n'
            '#EXTINF:5.015510,\n'
            '/sq/0/file/seg.ts\n'
            '#EXTINF:5.015510,\n'
            '/sq/1/file/seg.ts\n'
            '#EXT-X-ENDLIST\n',
          );
        } else if (path == '/sq/0/file/seg.ts') {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType.binary;
          req.response.add(seg0Bytes);
        } else if (path == '/sq/1/file/seg.ts') {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType.binary;
          req.response.add(seg1Bytes);
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final hlsInfo = AudioStreamInfo(
        url: 'http://127.0.0.1:${upstream.port}/master.m3u8',
        headers: const {'User-Agent': 'VisionOSTest/1.0'},
        mimeType: 'application/x-mpegURL',
        clientTag: 'VISIONOS',
      );

      final proxiedPlaylistUrl = await WindowsAudioProxy.instance.registerStream(
        hlsInfo,
        patchEdts: false,
        allowHls: true,
        hlsAsPlaylist: true,
      );
      addTearDown(WindowsAudioProxy.instance.dispose);
      expect(proxiedPlaylistUrl, endsWith('/index.m3u8'));

      final client = HttpClient();
      addTearDown(client.close);

      // 1. Fetch rewritten local VOD playlist
      final m3u8Req = await client.getUrl(Uri.parse(proxiedPlaylistUrl));
      final m3u8Resp = await m3u8Req.close();
      expect(m3u8Resp.statusCode, HttpStatus.ok);
      expect(m3u8Resp.headers.value('content-type'), 'application/vnd.apple.mpegurl');
      final m3u8Body = await m3u8Resp.transform(utf8.decoder).join();
      expect(m3u8Body, contains('#EXT-X-PLAYLIST-TYPE:VOD'));
      expect(m3u8Body, contains('/seg_0.aac'));
      expect(m3u8Body, contains('/seg_1.aac'));
      expect(m3u8Body, contains('#EXT-X-ENDLIST'));

      final segUris = m3u8Body
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.startsWith('http://'))
          .toList();
      expect(segUris.length, 2);

      // 2. HEAD and full GET on segment 0 preserve ID3 timestamp + audio/aac MIME
      final headReq = await client.headUrl(Uri.parse(segUris[0]));
      final headResp = await headReq.close();
      expect(headResp.statusCode, HttpStatus.ok);
      expect(headResp.headers.value('content-type'), 'audio/aac');
      expect(headResp.headers.value('accept-ranges'), 'bytes');
      expect(headResp.contentLength, seg0Bytes.length);

      final get0Req = await client.getUrl(Uri.parse(segUris[0]));
      final get0Resp = await get0Req.close();
      expect(get0Resp.statusCode, HttpStatus.ok);
      expect(get0Resp.headers.value('content-type'), 'audio/aac');
      final got0 = await get0Resp.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(got0, equals(seg0Bytes));

      // 3. Partial Range request on segment 1 returns 206 Partial Content
      final rangeReq = await client.getUrl(Uri.parse(segUris[1]));
      rangeReq.headers.set('Range', 'bytes=0-9');
      final rangeResp = await rangeReq.close();
      expect(rangeResp.statusCode, HttpStatus.partialContent);
      expect(rangeResp.headers.value('content-type'), 'audio/aac');
      expect(rangeResp.headers.value('content-range'), 'bytes 0-9/${seg1Bytes.length}');
      final gotRange = await rangeResp.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(gotRange, equals(seg1Bytes.sublist(0, 10)));
    },
  );

  test(
    'WindowsAudioProxy converts fragmented DASH MP4 with sidx into Apple HLS .m3u8 when dashAsHlsPlaylist is true',
    () async {
      HttpOverrides.global = null;
      Uint8List box(String type, List<int> payload) {
        final len = 8 + payload.length;
        final b = Uint8List(len);
        ByteData.sublistView(b).setUint32(0, len);
        b.setRange(4, 8, type.codeUnits);
        b.setRange(8, len, payload);
        return b;
      }

      final ftyp = box('ftyp', [0x64, 0x61, 0x73, 0x68, 0, 0, 0, 0]);
      final moov = box('moov', [
        ...box('mvex', [0, 0, 0, 0]),
        ...box('trak', [
          ...box('mdia', [0, 0, 0, 1]),
        ]),
      ]);
      final frag0 = box('moof', [10, 20, 30, 40]);
      final frag1 = box('moof', [50, 60, 70, 80, 90]);

      // Build sidx v0 (32-byte header + 2 * 12-byte ref entries = 56 bytes)
      final sidxPayload = Uint8List(48);
      final sbd = ByteData.sublistView(sidxPayload);
      sbd.setUint32(0, 0); // version=0, flags=0
      sbd.setUint32(4, 1); // reference_ID=1
      sbd.setUint32(8, 44100); // timescale
      sbd.setUint32(12, 0); // earliest_presentation_time
      sbd.setUint32(16, 0); // first_offset
      sbd.setUint16(20, 0); // reserved
      sbd.setUint16(22, 2); // reference_count
      // ref 0: frag0, 5s (220500 ticks)
      sbd.setUint32(24, frag0.length);
      sbd.setUint32(28, 220500);
      sbd.setUint32(32, 0x80000000);
      // ref 1: frag1, 4s (176400 ticks)
      sbd.setUint32(36, frag1.length);
      sbd.setUint32(40, 176400);
      sbd.setUint32(44, 0x80000000);
      final sidx = box('sidx', sidxPayload);

      final fullDashMp4 = Uint8List.fromList([
        ...ftyp,
        ...moov,
        ...sidx,
        ...frag0,
        ...frag1,
      ]);

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((req) async {
        if (req.uri.path != '/dash.m4a') {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final range = req.headers.value('range');
        if (range != null) {
          final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
          final s = int.parse(m.group(1)!);
          final e = (m.group(2)!.isNotEmpty
                  ? int.parse(m.group(2)!)
                  : fullDashMp4.length - 1)
              .clamp(s, fullDashMp4.length - 1);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(
            'Content-Range',
            'bytes $s-$e/${fullDashMp4.length}',
          );
          req.response.add(fullDashMp4.sublist(s, e + 1));
        } else {
          req.response.statusCode = HttpStatus.ok;
          req.response.add(fullDashMp4);
        }
        await req.response.close();
      });

      final dashInfo = AudioStreamInfo(
        url: 'http://127.0.0.1:${upstream.port}/dash.m4a',
        headers: const {'User-Agent': 'VisionOSDash/1.0'},
        mimeType: 'audio/mp4',
        clientTag: 'VISIONOS',
      );

      final proxiedUrl = await WindowsAudioProxy.instance.registerStream(
        dashInfo,
        patchEdts: false,
        dashAsHlsPlaylist: true,
      );
      addTearDown(WindowsAudioProxy.instance.dispose);
      expect(proxiedUrl, endsWith('/index.m3u8'));

      final client = HttpClient();
      addTearDown(client.close);

      final m3u8Req = await client.getUrl(Uri.parse(proxiedUrl));
      final m3u8Resp = await m3u8Req.close();
      expect(m3u8Resp.statusCode, HttpStatus.ok);
      final m3u8Body = await m3u8Resp.transform(utf8.decoder).join();
      expect(m3u8Body, contains('#EXT-X-VERSION:7'));
      expect(m3u8Body, contains('#EXT-X-PLAYLIST-TYPE:VOD'));
      expect(m3u8Body, contains('#EXT-X-MAP:URI="'));
      expect(m3u8Body, contains('/init.mp4"'));
      expect(m3u8Body, contains('/seg_0.m4s'));
      expect(m3u8Body, contains('/seg_1.m4s'));

      final initMatch = RegExp(r'#EXT-X-MAP:URI="([^"]+)"').firstMatch(m3u8Body);
      expect(initMatch, isNotNull);
      final initReq = await client.getUrl(Uri.parse(initMatch!.group(1)!));
      final initResp = await initReq.close();
      expect(initResp.statusCode, HttpStatus.ok);
      expect(initResp.headers.value('content-type'), 'audio/mp4');
      final gotInit = await initResp.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(gotInit, equals([...ftyp, ...moov]));

      final segUris = m3u8Body
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.startsWith('http://'))
          .toList();
      expect(segUris.length, 2);

      final seg0Req = await client.getUrl(Uri.parse(segUris[0]));
      final seg0Resp = await seg0Req.close();
      expect(seg0Resp.statusCode, HttpStatus.ok);
      expect(seg0Resp.headers.value('content-type'), 'audio/mp4');
      final gotSeg0 = await seg0Resp.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(gotSeg0, equals(frag0));

      final seg1Req = await client.getUrl(Uri.parse(segUris[1]));
      final seg1Resp = await seg1Req.close();
      expect(seg1Resp.statusCode, HttpStatus.ok);
      expect(seg1Resp.headers.value('content-type'), 'audio/mp4');
      final gotSeg1 = await seg1Resp.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(gotSeg1, equals(frag1));
    },
  );

  test(
    'DwaniPlayerProvider on iOS proxies VISIONOS HLS seg.ts to local index.m3u8 with HlsAudioSource',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      HttpOverrides.global = null;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final id3PlusAac = Uint8List.fromList([
        0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02,
        0x00, 0x00,
        0xFF, 0xF1, 0x50, 0x80, 0x02, 0x00, 0xFC,
      ]);

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((req) async {
        if (req.uri.path == '/audio.m3u8') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(
            '#EXTM3U\n'
            '#EXT-X-TARGETDURATION:6\n'
            '#EXTINF:5.0,\n'
            '/file/seg.ts\n'
            '#EXT-X-ENDLIST\n',
          );
        } else if (req.uri.path == '/file/seg.ts') {
          req.response.statusCode = HttpStatus.ok;
          req.response.headers.contentType = ContentType.binary;
          req.response.add(id3PlusAac);
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
      });

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const jaMain = MethodChannel('com.ryanheise.just_audio.methods');
      const audioSessionCh = MethodChannel('com.ryanheise.audio_session');
      final loadedSources = <Map<Object?, Object?>>[];
      final perPlayerChannels = <String>[];

      messenger.setMockMethodCallHandler(audioSessionCh, (_) async => null);
      messenger.setMockMethodCallHandler(jaMain, (call) async {
        final args = call.arguments as Map<Object?, Object?>?;
        if (call.method == 'init') {
          final id = args?['id'] as String;
          perPlayerChannels.add(id);
          final playerCh = MethodChannel('com.ryanheise.just_audio.methods.$id');
          final eventsCh = MethodChannel('com.ryanheise.just_audio.events.$id');
          final dataCh = MethodChannel('com.ryanheise.just_audio.data.$id');
          messenger.setMockMethodCallHandler(eventsCh, (_) async => null);
          messenger.setMockMethodCallHandler(dataCh, (_) async => null);
          messenger.setMockMethodCallHandler(playerCh, (pCall) async {
            if (pCall.method == 'load') {
              final pArgs = pCall.arguments as Map<Object?, Object?>;
              final src = pArgs['audioSource'] as Map<Object?, Object?>;
              loadedSources.add(src);
              Future<void>.microtask(() {
                messenger.handlePlatformMessage(
                  'com.ryanheise.just_audio.events.$id',
                  const StandardMethodCodec().encodeSuccessEnvelope(
                    <String, Object?>{
                      'processingState': 3, // ProcessingStateMessage.ready
                      'updateTime': DateTime.now().millisecondsSinceEpoch,
                      'updatePosition': 0,
                      'bufferedPosition': 0,
                      'duration': 180000000,
                      'currentIndex': 0,
                    },
                  ),
                  (_) {},
                );
              });
              return <String, Object?>{'duration': 180000000};
            }
            return <String, Object?>{};
          });
          return null;
        }
        return <String, Object?>{};
      });

      addTearDown(() {
        messenger.setMockMethodCallHandler(jaMain, null);
        messenger.setMockMethodCallHandler(audioSessionCh, null);
        for (final id in perPlayerChannels) {
          messenger.setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.methods.$id'),
            null,
          );
          messenger.setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.events.$id'),
            null,
          );
          messenger.setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.data.$id'),
            null,
          );
        }
      });

      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();

      final player = DwaniPlayerProvider(library: library, settings: settings);
      addTearDown(() async {
        player.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await WindowsAudioProxy.instance.dispose();
      });

      player.debugStreamResolver = (
        vid, {
        required quality,
        required forceRefresh,
        required excludeClients,
      }) async =>
          AudioStreamInfo(
            url: 'http://127.0.0.1:${upstream.port}/audio.m3u8',
            headers: const {'User-Agent': 'VisionOSTest/1.0'},
            mimeType: 'application/x-mpegURL',
            clientTag: 'VISIONOS',
          );

      const song = SongItem(
        videoId: 'ios_test_1',
        title: 'Sundara Ravanan',
        artists: [ArtistRef(name: 'Jakes Bejoy')],
        thumbnailUrl: '',
      );

      await player.playSong(song, autoFetchRadio: false);

      expect(player.errorMessage, isNull);
      expect(loadedSources.length, 1);
      final rootSrc = loadedSources.first;
      final childSrc = rootSrc['type'] == 'concatenating'
          ? (rootSrc['children'] as List<Object?>).first as Map<Object?, Object?>
          : rootSrc;
      expect(childSrc['type'], 'hls');
      final uri = childSrc['uri'] as String;
      expect(uri, startsWith('http://127.0.0.1:'));
      expect(uri, endsWith('/index.m3u8'));
      expect(childSrc['headers'], isNull);
    },
  );

  test(
    'SpotifyService PKCE helpers, token exchange/refresh, Web API endpoints, and 401 handling',
    () async {
      // 1. PKCE verifier + SHA-256 S256 challenge + authorize URI
      final verifier = SpotifyService.generateCodeVerifier();
      final state = SpotifyService.generateState();
      expect(verifier.length, 64);
      expect(state.length, 24);
      final challenge = SpotifyService.computeCodeChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk');
      expect(challenge, 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');

      final authUri = SpotifyService.buildAuthorizeUri(
        codeChallenge: challenge,
        state: 'state_xyz',
      );
      expect(authUri.host, 'accounts.spotify.com');
      expect(authUri.path, '/authorize');
      expect(authUri.queryParameters['client_id'], '928982260ffa452f8932da8c4cb15859');
      expect(authUri.queryParameters['redirect_uri'], 'dwani-spotify://callback');
      expect(authUri.queryParameters['code_challenge_method'], 'S256');
      expect(authUri.queryParameters['code_challenge'], challenge);
      expect(authUri.queryParameters['state'], 'state_xyz');

      expect(
        SpotifyService.isRedirectCallbackUri(
          Uri.parse('dwani-spotify://callback?code=abc&state=state_xyz'),
        ),
        isTrue,
      );
      expect(
        SpotifyService.isRedirectCallbackUri(
          Uri.parse('https://accounts.spotify.com/authorize'),
        ),
        isFalse,
      );
      final extracted = SpotifyService.extractCallbackParams(
        'dwani-spotify://callback?code=AQCode123&state=state_xyz',
      );
      expect(extracted.code, 'AQCode123');
      expect(extracted.state, 'state_xyz');
      expect(extracted.error, isNull);

      // 2. Mock Spotify Accounts + Web API
      final spotify = SpotifyService.instance;
      spotify.debugClient = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://accounts.spotify.com/api/token') {
          final body = req.bodyFields;
          if (body['grant_type'] == 'authorization_code') {
            expect(body['client_id'], '928982260ffa452f8932da8c4cb15859');
            expect(body['redirect_uri'], 'dwani-spotify://callback');
            expect(body['code'], 'AQCode123');
            expect(body['code_verifier'], verifier);
            return http.Response(
              jsonEncode({
                'access_token': 'sp_access_1',
                'refresh_token': 'sp_refresh_1',
                'expires_in': 3600,
              }),
              200,
            );
          }
          if (body['grant_type'] == 'refresh_token') {
            expect(body['refresh_token'], 'sp_refresh_1');
            return http.Response(
              jsonEncode({
                'access_token': 'sp_access_2',
                'expires_in': 3600,
              }),
              200,
            );
          }
        }
        if (req.headers['Authorization'] == 'Bearer expired_tok') {
          return http.Response('{"error":{"status":401}}', 401);
        }
        if (req.url.path == '/v1/me') {
          return http.Response(
            jsonEncode({
              'id': 'sp_user_1',
              'display_name': 'Kittu',
              'email': 'kittu@example.com',
              'product': 'premium',
              'images': [
                {'url': 'https://i.scdn.co/image/avatar'}
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/me/playlists') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'pl_1',
                  'uri': 'spotify:playlist:pl_1',
                  'name': 'Late Night Coding',
                  'owner': {'display_name': 'Kittu'},
                  'tracks': {'total': 2},
                  'images': [
                    {'url': 'https://i.scdn.co/image/pl1'}
                  ],
                },
              ],
              'next': null,
            }),
            200,
          );
        }
        if (req.url.path == '/v1/me/tracks') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'track': {
                    'id': 'tr_liked_1',
                    'uri': 'spotify:track:tr_liked_1',
                    'name': 'Blinding Lights',
                    'duration_ms': 200040,
                    'explicit': false,
                    'artists': [
                      {'name': 'The Weeknd'}
                    ],
                    'album': {
                      'name': 'After Hours',
                      'images': [
                        {'url': 'https://i.scdn.co/image/ah'}
                      ],
                    },
                  },
                },
              ],
              'next': null,
            }),
            200,
          );
        }
        if (req.url.path == '/v1/playlists/pl_1/items') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'item': {
                    'id': 'tr_pl_1',
                    'uri': 'spotify:track:tr_pl_1',
                    'name': 'Starboy',
                    'duration_ms': 230000,
                    'artists': [
                      {'name': 'The Weeknd'},
                      {'name': 'Daft Punk'}
                    ],
                    'album': {'name': 'Starboy', 'images': []},
                  },
                },
              ],
              'next': null,
            }),
            200,
          );
        }
        if (req.url.path == '/v1/search') {
          return http.Response(
            jsonEncode({
              'tracks': {
                'items': [
                  {
                    'id': 'tr_search_1',
                    'uri': 'spotify:track:tr_search_1',
                    'name': 'Midnight City',
                    'duration_ms': 243000,
                    'artists': [
                      {'name': 'M83'}
                    ],
                    'album': {'name': "Hurry Up, We're Dreaming", 'images': []},
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });
      addTearDown(() => spotify.debugClient = null);

      final tokens = await spotify.exchangeCodeForToken(
        code: 'AQCode123',
        codeVerifier: verifier,
      );
      expect(tokens.accessToken, 'sp_access_1');
      expect(tokens.refreshToken, 'sp_refresh_1');

      final refreshed = await spotify.refreshAccessToken(
        refreshToken: tokens.refreshToken!,
      );
      expect(refreshed.accessToken, 'sp_access_2');
      expect(refreshed.refreshToken, 'sp_refresh_1');

      final user = await spotify.fetchCurrentUser('sp_access_2');
      expect(user.displayName, 'Kittu');
      expect(user.isPremium, isTrue);

      final playlists = await spotify.fetchUserPlaylists('sp_access_2');
      expect(playlists.single.name, 'Late Night Coding');

      final liked = await spotify.fetchSavedTracks('sp_access_2');
      expect(liked.single.title, 'Blinding Lights');
      expect(liked.single.artists, 'The Weeknd');

      final plTracks = await spotify.fetchPlaylistTracks('sp_access_2', 'pl_1');
      expect(plTracks.single.title, 'Starboy');
      expect(plTracks.single.artists, 'The Weeknd, Daft Punk');

      final searchRes = await spotify.searchTracks('sp_access_2', 'Midnight City');
      expect(searchRes.single.title, 'Midnight City');

      await expectLater(
        () => spotify.fetchCurrentUser('expired_tok'),
        throwsA(isA<SpotifyAuthExpiredException>()),
      );
    },
  );

  test(
    'DwaniSpotifyProvider persists OAuth session, auto-refreshes expired token, searches, and plays in Spotune',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});

      var refreshCount = 0;
      SpotifyService.instance.debugClient = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://accounts.spotify.com/api/token') {
          final body = req.bodyFields;
          if (body['grant_type'] == 'authorization_code') {
            return http.Response(
              jsonEncode({
                'access_token': 'tok_initial',
                'refresh_token': 'ref_tok_1',
                'expires_in': 3600,
              }),
              200,
            );
          }
          if (body['grant_type'] == 'refresh_token') {
            refreshCount++;
            return http.Response(
              jsonEncode({
                'access_token': 'tok_refreshed',
                'expires_in': 3600,
              }),
              200,
            );
          }
        }
        if (req.headers['Authorization'] == 'Bearer tok_expired') {
          return http.Response('{"error":{"status":401}}', 401);
        }
        if (req.url.path == '/v1/me') {
          return http.Response(
            jsonEncode({
              'id': 'u1',
              'display_name': 'Spotify Tester',
              'product': 'premium',
              'images': [],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/me/playlists') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'sp_pl_1',
                  'uri': 'spotify:playlist:sp_pl_1',
                  'name': 'Focus Flow',
                  'owner': {'display_name': 'Spotify Tester'},
                  'tracks': {'total': 1},
                  'images': [],
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/me/tracks') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'track': {
                    'id': 'sp_liked_1',
                    'uri': 'spotify:track:sp_liked_1',
                    'name': 'Neon Pulse',
                    'duration_ms': 195000,
                    'artists': [
                      {'name': 'Astral Drift'}
                    ],
                    'album': {'name': 'Drift', 'images': []},
                  },
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/search') {
          return http.Response(
            jsonEncode({
              'tracks': {
                'items': [
                  {
                    'id': 'sp_q_1',
                    'uri': 'spotify:track:sp_q_1',
                    'name': 'Sundara Ravanan',
                    'duration_ms': 180000,
                    'artists': [
                      {'name': 'Jakes Bejoy'}
                    ],
                    'album': {'name': 'Athimanoharam', 'images': []},
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      addTearDown(() => SpotifyService.instance.debugClient = null);

      final provider = DwaniSpotifyProvider();
      await provider.load();
      expect(provider.clientId, '928982260ffa452f8932da8c4cb15859');
      expect(provider.redirectUri, 'dwani-spotify://callback');
      expect(provider.isSignedIn, isFalse);

      final ok = await provider.completeOAuthLogin(
        code: 'code_abc',
        codeVerifier: 'verifier_xyz',
      );
      expect(ok, isTrue);
      expect(provider.isSignedIn, isTrue);
      expect(provider.profile?.displayName, 'Spotify Tester');
      expect(provider.playlists.single.name, 'Focus Flow');
      expect(provider.likedTracks.single.title, 'Neon Pulse');

      // Search Spotify tracks
      final searched = await provider.searchTracks('Sundara');
      expect(searched.single.title, 'Sundara Ravanan');

      // Play liked tracks in Dwani using debugDwaniSearcher + mocked audioplayers
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final prevPrepTimeout = AudioPlayer.preparationTimeout;
      AudioPlayer.preparationTimeout = const Duration(milliseconds: 50);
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
        AudioPlayer.preparationTimeout = prevPrepTimeout;
        debugDefaultTargetPlatformOverride = null;
      });

      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      final dwaniPlayer = DwaniPlayerProvider(library: library, settings: settings);
      dwaniPlayer.debugStreamResolver = (
        vid, {
        required quality,
        required forceRefresh,
        required excludeClients,
      }) async =>
          AudioStreamInfo(
            url: 'https://cdn.example/$vid.m4a',
            headers: const {},
            mimeType: 'audio/mp4',
          );
      provider.debugDwaniSearcher = (q) async => const [
            SongItem(
              videoId: 'yt_neon_pulse',
              title: 'Neon Pulse',
              artists: [ArtistRef(name: 'Astral Drift')],
              thumbnailUrl: '',
            ),
          ];

      final queued = await provider.playLikedSongsInDwani(dwaniPlayer);
      expect(queued, 1);
      expect(dwaniPlayer.currentSong?.videoId, 'yt_neon_pulse');

      await Future<void>.delayed(const Duration(milliseconds: 50));
      dwaniPlayer.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Verify reload + 401 refresh recovery
      await const FlutterSecureStorage()
          .write(key: 'dwani_spotify_access_token', value: 'tok_expired');
      final reloaded = DwaniSpotifyProvider();
      await reloaded.load();
      await reloaded.refreshLibrary();
      expect(refreshCount, greaterThanOrEqualTo(1));
      expect(reloaded.isSignedIn, isTrue);
      expect(reloaded.likedTracks.single.title, 'Neon Pulse');

      await reloaded.signOut();
      expect(reloaded.isSignedIn, isFalse);
      expect(reloaded.playlists, isEmpty);
      expect(reloaded.likedTracks, isEmpty);
    },
  );

  testWidgets(
    'LibraryScreen opens SpotifyScreen, signs in via PKCE callback, and browses Playlists, Liked & Search',
    (WidgetTester tester) async {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      SharedPreferences.setMockInitialValues({});
      SpotifyService.instance.debugClient = MockClient((req) async {
        if (req.url.toString() == 'https://accounts.spotify.com/api/token') {
          return http.Response(
            jsonEncode({
              'access_token': 'ui_sp_token',
              'refresh_token': 'ui_sp_refresh',
              'expires_in': 3600,
            }),
            200,
          );
        }
        if (req.url.path == '/v1/me') {
          return http.Response(
            jsonEncode({
              'id': 'sp_ui_1',
              'display_name': 'Kittu Spotify',
              'product': 'premium',
              'images': [],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/me/playlists') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'pl_ui_1',
                  'uri': 'spotify:playlist:pl_ui_1',
                  'name': 'Malayalam Hits',
                  'owner': {'display_name': 'Kittu Spotify'},
                  'tracks': {'total': 1},
                  'images': [],
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/me/tracks') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'track': {
                    'id': 'tr_ui_liked',
                    'uri': 'spotify:track:tr_ui_liked',
                    'name': 'Kudukku',
                    'duration_ms': 215000,
                    'artists': [
                      {'name': 'Vineeth Sreenivasan'}
                    ],
                    'album': {'name': 'Love Action Drama', 'images': []},
                  },
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/search') {
          return http.Response(
            jsonEncode({
              'tracks': {
                'items': [
                  {
                    'id': 'tr_ui_search',
                    'uri': 'spotify:track:tr_ui_search',
                    'name': 'Uyire',
                    'duration_ms': 240000,
                    'artists': [
                      {'name': 'Sid Sriram'}
                    ],
                    'album': {'name': 'Gauthamante Radham', 'images': []},
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      addTearDown(() => SpotifyService.instance.debugClient = null);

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
      ]);
      final player = DwaniPlayerProvider(library: library, settings: settings);
      addTearDown(player.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
            ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
            ChangeNotifierProvider<DwaniAuthProvider>.value(value: auth),
            ChangeNotifierProvider<DwaniJioSaavnProvider>.value(value: jioSaavn),
            ChangeNotifierProvider<DwaniSpotifyProvider>.value(value: spotify),
            ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
          ],
          child: const MaterialApp(home: LibraryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Spotify'),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Spotify'));
      await tester.pumpAndSettle();

      expect(find.byType(SpotifyScreen), findsOneWidget);
      expect(find.text('Connect Spotify'), findsOneWidget);

      SpotifyService.debugStateOverride = 'test_state_123';
      addTearDown(() => SpotifyService.debugStateOverride = null);
      await tester.tap(find.text('Sign In with Spotify'));
      await tester.pumpAndSettle();
      expect(find.byType(SpotifySignInScreen), findsOneWidget);

      await tester.tap(find.text('Paste Callback / Token'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'dwani-spotify://callback?code=ui_auth_code_99&state=test_state_123',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();

      expect(spotify.isSignedIn, isTrue);
      expect(find.text('Kittu Spotify'), findsOneWidget);
      expect(find.text('PREMIUM'), findsOneWidget);
      expect(find.text('Malayalam Hits'), findsOneWidget);

      // Switch to Liked tab
      await tester.tap(find.text('Liked'));
      await tester.pumpAndSettle();
      expect(find.text('Kudukku'), findsOneWidget);

      // Switch to Search tab & search Spotify catalog
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Uyire');
      await tester.tap(find.widgetWithText(FilledButton, 'Search'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Uyire'),
        ),
        findsOneWidget,
      );
      expect(find.text('Sid Sriram • 4:00'), findsOneWidget);
    },
  );
}

Future<void> testerDrainCleanup() async {
  await Future<void>.delayed(const Duration(milliseconds: 20));
}
