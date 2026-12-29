import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/screens/karaoke_screen.dart';
import 'package:dwani_music/screens/now_playing_screen.dart';
import 'package:dwani_music/services/audio_pipeline.dart';
import 'package:dwani_music/services/karaoke_lyrics.dart';
import 'package:dwani_music/services/lyrics_romanizer.dart';
import 'package:dwani_music/services/lyrics_service.dart';

const _song = SongItem(
  videoId: 'karaoke1',
  title: 'Karaoke Song',
  artists: [ArtistRef(name: 'Singer')],
  thumbnailUrl: '',
  durationSeconds: 180,
);

Future<
  ({
    DwaniSettingsProvider settings,
    DwaniLibraryProvider library,
    DwaniPlayerProvider player,
  })
>
_harness(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final settings = DwaniSettingsProvider();
  final library = DwaniLibraryProvider();
  await settings.load();
  await library.load();
  final player = DwaniPlayerProvider(library: library, settings: settings);
  addTearDown(player.dispose);
  player.debugSetQueue([_song], currentIndex: 0);
  return (settings: settings, library: library, player: player);
}

Widget _app(
  ({
    DwaniSettingsProvider settings,
    DwaniLibraryProvider library,
    DwaniPlayerProvider player,
  })
  h,
  Widget home,
) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<DwaniSettingsProvider>.value(value: h.settings),
      ChangeNotifierProvider<DwaniLibraryProvider>.value(value: h.library),
      ChangeNotifierProvider<DwaniPlayerProvider>.value(value: h.player),
    ],
    child: MaterialApp(home: home),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('word timing parsers', () {
    test('enhanced LRC word tags become timed words', () {
      final lines = LyricsService.parseLrc(
        '[00:10.00]<00:10.00>Hello <00:10.50>brave <00:11.20>world\n'
        '[00:14.00]Next line here\n',
      );
      expect(lines, hasLength(2));
      expect(lines[0].text, 'Hello brave world');
      expect(lines[0].hasWordTiming, isTrue);
      expect(lines[0].words.map((w) => w.text), ['Hello', 'brave', 'world']);
      expect(lines[0].words.map((w) => w.timeMs), [10000, 10500, 11200]);
      expect(lines[0].words[0].endTimeMs, 10500);
      expect(lines[0].words[0].spaceAfter, isTrue);
      expect(lines[0].words.last.spaceAfter, isFalse);
      // Plain line-synced LRC carries no invented word timing.
      expect(lines[1].words, isEmpty);
      expect(LyricsResult(syncedLines: lines).hasWordSynced, isTrue);
    });

    test('enhanced LRC glued syllables keep no space between segments', () {
      final lines = LyricsService.parseLrc(
        '[00:05.00]<00:05.00>sne<00:05.40>ham <00:06.00>mazha\n',
      );
      expect(lines.single.words.map((w) => w.text), ['sne', 'ham', 'mazha']);
      expect(lines.single.words[0].spaceAfter, isFalse);
      expect(lines.single.words[1].spaceAfter, isTrue);
    });

    test('repeated LRC line shifts its word tags with the line', () {
      final lines = LyricsService.parseLrc(
        '[00:10.00][00:40.00]<00:10.00>Sing <00:10.60>along\n',
      );
      expect(lines, hasLength(2));
      expect(lines[1].timeMs, 40000);
      expect(lines[1].words.map((w) => w.timeMs), [40000, 40600]);
    });

    test('TTML timed spans become words, glued syllables stay glued', () {
      const ttml = '''
<tt><body><div>
<p begin="00:10.000" end="00:14.000"><span begin="00:10.000" end="00:10.400">sne</span><span begin="00:10.400" end="00:11.000">ham</span> <span begin="00:11.000" end="00:12.000">mazha</span></p>
<p begin="00:14.000" end="00:18.000">Plain timed line</p>
</div></body></tt>''';
      final lines = LyricsService.parseTtml(ttml);
      expect(lines, hasLength(2));
      expect(lines[0].text, 'sneham mazha');
      expect(lines[0].words.map((w) => w.text), ['sne', 'ham', 'mazha']);
      expect(lines[0].words.map((w) => w.timeMs), [10000, 10400, 11000]);
      expect(lines[0].words[0].spaceAfter, isFalse);
      expect(lines[0].words[1].spaceAfter, isTrue);
      expect(lines[0].words[2].endTimeMs, 12000);
      expect(lines[1].words, isEmpty);
    });

    test('LyricsPlus syllabus array becomes timed words', () {
      final words = LyricsService.parseLyricsPlusWords({
        'text': 'Hello world',
        'syllabus': [
          {'time': 10000, 'duration': 500, 'text': 'Hello '},
          {'time': 10500, 'duration': 700, 'text': 'world'},
        ],
      });
      expect(words.map((w) => w.text), ['Hello', 'world']);
      expect(words[0].endTimeMs, 10500);
      expect(words[0].spaceAfter, isTrue);
      expect(words[1].spaceAfter, isFalse);
      expect(LyricsService.parseLyricsPlusWords({'text': 'x'}), isEmpty);
    });
  });

  group('karaoke timing logic', () {
    const lines = [
      LyricLine(
        timeMs: 10000,
        endTimeMs: 14000,
        text: 'Hello brave world',
        words: [
          LyricWord(timeMs: 10000, endTimeMs: 10500, text: 'Hello'),
          LyricWord(timeMs: 10500, endTimeMs: 11200, text: 'brave'),
          LyricWord(
            timeMs: 11200,
            endTimeMs: 12000,
            text: 'world',
            spaceAfter: false,
          ),
        ],
      ),
      LyricLine(timeMs: 14000, text: 'Next line'),
    ];

    test('active word follows word timing', () {
      expect(KaraokeLyrics.activeWordIndex(lines[0], 9900), -1);
      expect(KaraokeLyrics.activeWordIndex(lines[0], 10200), 0);
      expect(KaraokeLyrics.activeWordIndex(lines[0], 11000), 1);
      expect(KaraokeLyrics.activeWordIndex(lines[0], 13000), 2);
    });

    test('line progress is word-weighted, not just clock fraction', () {
      expect(KaraokeLyrics.lineProgress(lines, 0, 10000), 0);
      // Halfway through "brave" (5+1 chars sung + half of 6).
      final mid = KaraokeLyrics.lineProgress(lines, 0, 10850);
      expect(mid, closeTo(9 / 17, 0.02));
      expect(KaraokeLyrics.lineProgress(lines, 0, 14000), 1);
    });

    test('estimated words split line time by word length and cap gaps', () {
      const longGap = [
        LyricLine(timeMs: 0, text: 'a verylongword'),
        LyricLine(timeMs: 60000, text: 'later'),
      ];
      final words = KaraokeLyrics.estimatedWords(longGap, 0);
      expect(words.map((w) => w.text), ['a', 'verylongword']);
      // The short first word gets a small slice, and the sung span is
      // capped instead of crawling across the 60s instrumental gap.
      expect(words[0].endTimeMs, lessThan(2000));
      expect(words[1].endTimeMs, lessThanOrEqualTo(9000));
    });

    test('plain lines collapse blank runs', () {
      expect(KaraokeLyrics.plainLines('\nOne\n\n\nTwo\n\n'), [
        'One',
        '',
        'Two',
      ]);
      expect(KaraokeLyrics.plainLines(null), isEmpty);
      expect(KaraokeLyrics.plainLines('   '), isEmpty);
    });
  });

  group('vocal reduce EQ preset', () {
    test('preset cuts vocal mids and is labelled EQ-based', () {
      final gains = EqPreset.vocalReduce.gainsDb;
      expect(gains, hasLength(5));
      // 910 Hz and 3.6 kHz canonical bands carry the vocal cut.
      expect(gains[2], lessThanOrEqualTo(-8));
      expect(gains[3], lessThanOrEqualTo(-6));
      expect(gains[0], greaterThan(0));
      expect(EqPreset.vocalReduce.label, contains('EQ'));
      expect(EqPreset.fromName('vocalReduce'), EqPreset.vocalReduce);
    });

    test('toggle restores the previous EQ preset and enabled state', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.vocalReduceEnabled, isFalse);

      await settings.setEqPreset(EqPreset.malayalamMelody);
      await settings.setVocalReduceEnabled(true);
      expect(settings.vocalReduceEnabled, isTrue);
      expect(settings.eqPreset, EqPreset.vocalReduce);
      expect(settings.equalizerEnabled, isTrue);

      await settings.setVocalReduceEnabled(false);
      expect(settings.vocalReduceEnabled, isFalse);
      expect(settings.eqPreset, EqPreset.malayalamMelody);
      expect(settings.equalizerEnabled, isTrue);

      // From EQ-off, switching off returns to EQ-off.
      await settings.setEqualizerEnabled(false);
      await settings.setVocalReduceEnabled(true);
      await settings.setVocalReduceEnabled(false);
      expect(settings.equalizerEnabled, isFalse);
      expect(settings.eqPreset, EqPreset.malayalamMelody);
    });
  });

  group('karaoke screen', () {
    testWidgets('synced lyrics highlight current line and tap seeks', (
      tester,
    ) async {
      final h = await _harness(tester);
      const lyrics = LyricsResult(
        source: 'Test',
        syncedLines: [
          LyricLine(timeMs: 0, endTimeMs: 10000, text: 'First line here'),
          LyricLine(
            timeMs: 10000,
            endTimeMs: 20000,
            text: 'Second line sings',
            words: [
              LyricWord(timeMs: 10000, endTimeMs: 11000, text: 'Second'),
              LyricWord(timeMs: 11000, endTimeMs: 12000, text: 'line'),
              LyricWord(
                timeMs: 12000,
                endTimeMs: 14000,
                text: 'sings',
                spaceAfter: false,
              ),
            ],
          ),
          LyricLine(timeMs: 20000, endTimeMs: 30000, text: 'Third line now'),
        ],
      );
      h.player.debugSetLyrics(
        lyrics,
        position: const Duration(milliseconds: 11500),
      );
      h.player.debugSetPlaybackState(
        duration: const Duration(seconds: 60),
        isPlaying: true,
      );

      await tester.pumpWidget(
        _app(h, const KaraokeScreen(vocalReduceSupported: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byKey(const ValueKey('karaoke_synced')), findsOneWidget);
      expect(find.textContaining('Word-synced'), findsOneWidget);
      expect(find.byKey(const ValueKey('karaoke_active_line')), findsOneWidget);
      // Current line renders as word spans.
      final rich = tester.widgetList<RichText>(find.byType(RichText));
      expect(
        rich.any((r) => r.text.toPlainText().contains('Second line sings')),
        isTrue,
      );

      await tester.tap(find.byKey(const ValueKey('karaoke_line_2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(h.player.position, const Duration(seconds: 20));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('auto-scroll follows the active line', (tester) async {
      final h = await _harness(tester);
      final lyrics = LyricsResult(
        source: 'Test',
        syncedLines: [
          for (var i = 0; i < 30; i++)
            LyricLine(
              timeMs: i * 5000,
              endTimeMs: i * 5000 + 5000,
              text: 'Line number $i',
            ),
        ],
      );
      h.player.debugSetLyrics(
        lyrics,
        position: const Duration(milliseconds: 102500),
      );
      h.player.debugSetPlaybackState(
        duration: const Duration(seconds: 180),
        isPlaying: true,
      );

      await tester.pumpWidget(
        _app(h, const KaraokeScreen(vocalReduceSupported: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byKey(const ValueKey('karaoke_active_line')), findsOneWidget);
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scrollable.position.pixels, greaterThan(0));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('Manglish script mode romanizes Malayalam lines', (
      tester,
    ) async {
      final h = await _harness(tester);
      const lyrics = LyricsResult(
        source: 'Test',
        syncedLines: [
          LyricLine(timeMs: 0, endTimeMs: 10000, text: 'മഴ പെയ്യുന്നു'),
          LyricLine(timeMs: 10000, endTimeMs: 20000, text: 'സ്നേഹം നിറയുന്നു'),
        ],
      );
      h.player.debugSetLyrics(
        lyrics,
        position: const Duration(milliseconds: 2000),
      );
      h.player.debugSetPlaybackState(
        duration: const Duration(seconds: 60),
        isPlaying: true,
      );

      await tester.pumpWidget(
        _app(h, const KaraokeScreen(vocalReduceSupported: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.byKey(const ValueKey('karaoke_script_romanized')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('karaoke_script_romanized')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(h.settings.lyricsScriptMode, LyricsScriptMode.romanized);
      expect(find.textContaining('mazha'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('plain lyrics fallback shows untimed lines', (tester) async {
      final h = await _harness(tester);
      const lyrics = LyricsResult(
        source: 'Test',
        plainLyrics: 'Plain first line\nPlain second line',
      );
      h.player.debugSetLyrics(lyrics, position: Duration.zero);
      h.player.debugSetPlaybackState(
        duration: const Duration(seconds: 60),
        isPlaying: true,
      );

      await tester.pumpWidget(
        _app(h, const KaraokeScreen(vocalReduceSupported: true)),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('karaoke_plain')), findsOneWidget);
      expect(find.text('Plain first line'), findsOneWidget);
      expect(find.textContaining('no timing'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('vocal reduce toggle applies EQ and restores on exit', (
      tester,
    ) async {
      final h = await _harness(tester);
      const lyrics = LyricsResult(
        source: 'Test',
        syncedLines: [
          LyricLine(timeMs: 0, endTimeMs: 10000, text: 'Sing along now'),
        ],
      );
      h.player.debugSetLyrics(lyrics, position: Duration.zero);
      h.player.debugSetPlaybackState(
        duration: const Duration(seconds: 60),
        isPlaying: true,
      );
      await h.settings.setEqPreset(EqPreset.bassBoost);

      await tester.pumpWidget(
        _app(h, const KaraokeScreen(vocalReduceSupported: true)),
      );
      await tester.pump();

      expect(find.text('Vocal Reduce (EQ)'), findsOneWidget);
      expect(find.textContaining('Not true vocal removal'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('karaoke_vocal_reduce_switch')),
      );
      await tester.pump();
      expect(h.settings.vocalReduceEnabled, isTrue);
      expect(h.settings.eqPreset, EqPreset.vocalReduce);

      // Leaving karaoke restores the EQ the user had before.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump();
      expect(h.settings.vocalReduceEnabled, isFalse);
      expect(h.settings.eqPreset, EqPreset.bassBoost);
    });

    testWidgets('vocal reduce is disabled honestly when unsupported', (
      tester,
    ) async {
      final h = await _harness(tester);
      const lyrics = LyricsResult(
        source: 'Test',
        syncedLines: [
          LyricLine(timeMs: 0, endTimeMs: 10000, text: 'Sing along now'),
        ],
      );
      h.player.debugSetLyrics(lyrics, position: Duration.zero);
      h.player.debugSetPlaybackState(
        duration: const Duration(seconds: 60),
        isPlaying: true,
      );

      await tester.pumpWidget(
        _app(h, const KaraokeScreen(vocalReduceSupported: false)),
      );
      await tester.pump();

      final toggle = tester.widget<Switch>(
        find.byKey(const ValueKey('karaoke_vocal_reduce_switch')),
      );
      expect(toggle.onChanged, isNull);
      expect(find.textContaining('Android only'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('entry point in Now Playing lyrics view opens karaoke', (
      tester,
    ) async {
      final h = await _harness(tester);
      const lyrics = LyricsResult(
        source: 'Test',
        syncedLines: [
          LyricLine(timeMs: 0, endTimeMs: 10000, text: 'Opening karaoke line'),
          LyricLine(timeMs: 10000, endTimeMs: 20000, text: 'Second line'),
        ],
      );
      h.player.debugSetLyrics(
        lyrics,
        position: const Duration(milliseconds: 2000),
      );
      h.player.debugSetPlaybackState(
        duration: const Duration(seconds: 60),
        isPlaying: true,
      );

      await tester.pumpWidget(_app(h, const NowPlayingScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byTooltip('Lyrics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(const ValueKey('open_karaoke')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('open_karaoke')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byKey(const ValueKey('karaoke_screen')), findsOneWidget);
      expect(find.byKey(const ValueKey('karaoke_synced')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
