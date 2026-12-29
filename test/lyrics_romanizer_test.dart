import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/screens/now_playing_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:dwani_music/services/lyrics_romanizer.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });
  group('LyricsRomanizer common song words', () {
    const cases = {
      'സ്നേഹം': 'sneham',
      'മഴ': 'mazha',
      'കേരളം': 'keralam',
      'പാട്ട്': 'paattu',
      'എന്റെ': 'ente',
      'നീ': 'nee',
      'ഹൃദയം': 'hridayam',
      'പ്രണയം': 'pranayam',
      'ഓർമ്മ': 'ormma',
      'വസന്തം': 'vasantham',
      'ചന്ദ്രൻ': 'chandran',
      'നിലാവ്': 'nilaavu',
      'കടൽ': 'kadal',
      'ആകാശം': 'aakaasham',
      'ജീവിതം': 'jeevitham',
      'മനസ്സ്': 'manassu',
      'കണ്ണീർ': 'kanneer',
      'പൂവ്': 'poovu',
      'രാത്രി': 'raathri',
      'സ്വപ്നം': 'swapnam',
    };
    cases.forEach((malayalam, manglish) {
      test('$malayalam -> $manglish', () {
        expect(LyricsRomanizer.romanize(malayalam), manglish);
      });
    });
  });

  group('LyricsRomanizer vowels and signs', () {
    test('independent vowels', () {
      expect(LyricsRomanizer.romanize('അ ആ ഇ ഈ ഉ ഊ ഋ എ ഏ ഐ ഒ ഓ ഔ'),
          'a aa i ee u oo ri e e ai o o au');
    });

    test('vowel signs on a consonant', () {
      expect(
        LyricsRomanizer.romanize('ക കാ കി കീ കു കൂ കൃ കെ കേ കൈ കൊ കോ കൗ'),
        'ka kaa ki kee ku koo kri ke ke kai ko ko kau',
      );
    });

    test('long vowels double, e/o stay single', () {
      expect(LyricsRomanizer.romanize('ആലാപനം'), 'aalaapanam');
      expect(LyricsRomanizer.romanize('ഏകം'), 'ekam');
      expect(LyricsRomanizer.romanize('ഓണം'), 'onam');
      expect(LyricsRomanizer.romanize('സൗന്ദര്യം'), 'saundaryam');
      expect(LyricsRomanizer.romanize('ഐശ്വര്യം'), 'aishwaryam');
    });
  });

  group('LyricsRomanizer consonants and clusters', () {
    test('ക്ഷ and ജ്ഞ', () {
      expect(LyricsRomanizer.romanize('ക്ഷമ'), 'kshama');
      expect(LyricsRomanizer.romanize('ജ്ഞാനം'), 'jnjaanam');
    });

    test('gemination doubles k/t/p/m/n/l/ss', () {
      expect(LyricsRomanizer.romanize('വാക്ക്'), 'vaakku');
      expect(LyricsRomanizer.romanize('അപ്പം'), 'appam');
      expect(LyricsRomanizer.romanize('അമ്മ'), 'amma');
      expect(LyricsRomanizer.romanize('എന്നെ'), 'enne');
      expect(LyricsRomanizer.romanize('കണ്ണ്'), 'kannu');
      expect(LyricsRomanizer.romanize('വെള്ളം'), 'vellam');
    });

    test('ച്ച/ത്ത/ദ്ധ stay single, ച്ഛ keeps cch', () {
      expect(LyricsRomanizer.romanize('കൊച്ചി'), 'kochi');
      expect(LyricsRomanizer.romanize('പത്തു'), 'pathu');
      expect(LyricsRomanizer.romanize('ബുദ്ധി'), 'budhi');
      expect(LyricsRomanizer.romanize('അച്ഛൻ'), 'acchan');
      expect(LyricsRomanizer.romanize('സ്നേഹിച്ച്'), 'snehichu');
    });

    test('nasal clusters ങ്ങ/ഞ്ച/ഞ്ജ/ഞ്ഞ', () {
      expect(LyricsRomanizer.romanize('അങ്ങനെ'), 'angane');
      expect(LyricsRomanizer.romanize('പഞ്ചം'), 'pancham');
      expect(LyricsRomanizer.romanize('അഞ്ജലി'), 'anjali');
      expect(LyricsRomanizer.romanize('പറഞ്ഞു'), 'paranju');
      expect(LyricsRomanizer.romanize('കുറച്ചു'), 'kurachu');
    });

    test('ന്റ and റ്റ', () {
      expect(LyricsRomanizer.romanize('അവന്റെ'), 'avante');
      expect(LyricsRomanizer.romanize('നിന്റെ'), 'ninte');
      expect(LyricsRomanizer.romanize('കുറ്റം'), 'kuttam');
      expect(LyricsRomanizer.romanize('മറ്റു'), 'mattu');
    });

    test('cluster വ becomes w', () {
      expect(LyricsRomanizer.romanize('വിശ്വാസം'), 'vishwaasam');
      expect(LyricsRomanizer.romanize('അന്വേഷണം'), 'anweshanam');
      expect(LyricsRomanizer.romanize('ജിഹ്വ'), 'jihwa');
    });

    test('loanword റ്റ after a cluster is single t', () {
      expect(LyricsRomanizer.romanize('സ്റ്റേഷൻ'), 'steshan');
      expect(LyricsRomanizer.romanize('ലിഫ്റ്റ്'), 'lift');
    });

    test('ordinary conjuncts', () {
      expect(LyricsRomanizer.romanize('സത്യം'), 'sathyam');
      expect(LyricsRomanizer.romanize('വിദ്യ'), 'vidya');
      expect(LyricsRomanizer.romanize('പുസ്തകം'), 'pusthakam');
      expect(LyricsRomanizer.romanize('പുഷ്പം'), 'pushpam');
      expect(LyricsRomanizer.romanize('പ്രശ്നം'), 'prashnam');
      expect(LyricsRomanizer.romanize('ഉത്സവം'), 'uthsavam');
      expect(LyricsRomanizer.romanize('ബന്ധം'), 'bandham');
      expect(LyricsRomanizer.romanize('ജന്മം'), 'janmam');
      expect(LyricsRomanizer.romanize('അർത്ഥം'), 'artham');
      expect(LyricsRomanizer.romanize('കൃഷ്ണൻ'), 'krishnan');
      expect(LyricsRomanizer.romanize('സൂര്യൻ'), 'sooryan');
    });
  });

  group('LyricsRomanizer chillu, anusvara, visarga, final virama', () {
    test('chillu letters', () {
      expect(LyricsRomanizer.romanize('അവൻ'), 'avan');
      expect(LyricsRomanizer.romanize('അവൾ'), 'aval');
      expect(LyricsRomanizer.romanize('അവർ'), 'avar');
      expect(LyricsRomanizer.romanize('പേർ'), 'per');
      expect(LyricsRomanizer.romanize('ഫോൺ'), 'fon');
    });

    test('old chillu spelling consonant + virama + ZWJ', () {
      expect(LyricsRomanizer.romanize('അവന്‍'), 'avan');
      expect(LyricsRomanizer.romanize('അവന്‍റെ'), 'avante');
    });

    test('anusvara is m, assimilating to n before velars', () {
      expect(LyricsRomanizer.romanize('മരം'), 'maram');
      expect(LyricsRomanizer.romanize('സംഗീതം'), 'sangeetham');
      expect(LyricsRomanizer.romanize('അംഗം'), 'angam');
      expect(LyricsRomanizer.romanize('ശംഖ്'), 'shankhu');
      expect(LyricsRomanizer.romanize('സംസാരം'), 'samsaaram');
    });

    test('visarga is final h, dropped before consonants', () {
      expect(LyricsRomanizer.romanize('നമഃ'), 'namah');
      expect(LyricsRomanizer.romanize('ദുഃഖം'), 'dukham');
    });

    test('word-final virama takes spoken u', () {
      expect(LyricsRomanizer.romanize('ഇത്'), 'ithu');
      expect(LyricsRomanizer.romanize('ഏഴ്'), 'ezhu');
      expect(LyricsRomanizer.romanize('എന്ത്'), 'enthu');
    });

    test('final ട് is du, geminate ട്ട് is ttu, ണ്ട് is ndu', () {
      expect(LyricsRomanizer.romanize('നാട്'), 'naadu');
      expect(LyricsRomanizer.romanize('വീട്'), 'veedu');
      expect(LyricsRomanizer.romanize('ഉണ്ട്'), 'undu');
    });

    test('medial single ട is d, cluster ട stays t except after ണ', () {
      expect(LyricsRomanizer.romanize('പാടി'), 'paadi');
      expect(LyricsRomanizer.romanize('പടം'), 'padam');
      expect(LyricsRomanizer.romanize('കഷ്ടം'), 'kashtam');
      expect(LyricsRomanizer.romanize('വണ്ടി'), 'vandi');
    });

    test('bare final chillu consonants in old spelling', () {
      expect(LyricsRomanizer.romanize('പേര്'), 'per');
      expect(LyricsRomanizer.romanize('അവന്'), 'avan');
      expect(LyricsRomanizer.romanize('മുതല്'), 'muthal');
    });
  });

  group('LyricsRomanizer phrases and mixed text', () {
    test('full lines', () {
      expect(LyricsRomanizer.romanize('നീയെന്റെ ജീവനാണ്'),
          'neeyente jeevanaanu');
      expect(LyricsRomanizer.romanize('മഴ പെയ്യുന്നു'), 'mazha peyyunnu');
      expect(LyricsRomanizer.romanize('ഓർമ്മകൾ മാത്രം'), 'ormmakal maathram');
      expect(LyricsRomanizer.romanize('ഹൃദയത്തിൽ നീ മാത്രം'),
          'hridayathil nee maathram');
      expect(LyricsRomanizer.romanize('ശുഭരാത്രി'), 'shubharaathri');
      expect(LyricsRomanizer.romanize('തിരുവനന്തപുരം'), 'thiruvananthapuram');
    });

    test('mixed English and Malayalam keeps English untouched', () {
      expect(LyricsRomanizer.romanize('Hello മഴ!'), 'Hello mazha!');
      expect(LyricsRomanizer.romanize('I love you സ്നേഹം'),
          'I love you sneham');
      expect(LyricsRomanizer.romanize('(മഴ) [rain]'), '(mazha) [rain]');
    });

    test('punctuation, digits and line breaks preserved', () {
      expect(LyricsRomanizer.romanize('എന്താണ് പേര്?'), 'enthaanu per?');
      expect(LyricsRomanizer.romanize('മഴ...\nവെയിൽ!'), 'mazha...\nveyil!');
      expect(LyricsRomanizer.romanize('൧൨൩'), '123');
    });

    test('non-Malayalam passes through unchanged', () {
      expect(LyricsRomanizer.romanize(''), '');
      expect(LyricsRomanizer.romanize('Hello world'), 'Hello world');
      expect(LyricsRomanizer.romanize('123 !@#'), '123 !@#');
      // Devanagari intentionally untouched (schwa deletion).
      expect(LyricsRomanizer.romanize('राम'), 'राम');
    });

    test('containsMalayalam', () {
      expect(LyricsRomanizer.containsMalayalam('മഴ'), isTrue);
      expect(LyricsRomanizer.containsMalayalam('Hello മഴ'), isTrue);
      expect(LyricsRomanizer.containsMalayalam('Hello'), isFalse);
      expect(LyricsRomanizer.containsMalayalam(''), isFalse);
    });

    test('displayLine honours mode', () {
      expect(
        LyricsRomanizer.displayLine('മഴ', LyricsScriptMode.original),
        'മഴ',
      );
      expect(
        LyricsRomanizer.displayLine('മഴ', LyricsScriptMode.romanized),
        'mazha',
      );
      expect(
        LyricsRomanizer.displayLine('മഴ', LyricsScriptMode.both),
        'mazha',
      );
    });
  });

  group('LyricsScriptMode preference', () {
    test('defaults to original and persists', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.lyricsScriptMode, LyricsScriptMode.original);

      await settings.setLyricsScriptMode(LyricsScriptMode.both);
      expect(settings.lyricsScriptMode, LyricsScriptMode.both);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.lyricsScriptMode, LyricsScriptMode.both);
    });

    test('unknown stored value falls back to original', () async {
      SharedPreferences.setMockInitialValues({
        'dwani_lyrics_script_mode': 'klingon',
      });
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.lyricsScriptMode, LyricsScriptMode.original);
    });
  });

  testWidgets('lyrics view Manglish/Both chips romanize Malayalam lines',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    await settings.load();
    await library.load();
    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);

    const song = SongItem(
      videoId: 'malayalam1',
      title: 'Mazha',
      artists: [ArtistRef(name: 'Test Artist')],
      thumbnailUrl: '',
      durationSeconds: 200,
    );
    player.debugSetQueue([song], currentIndex: 0);
    player.debugSetLyrics(
      const LyricsResult(
        syncedLines: [
          LyricLine(timeMs: 1000, text: 'മഴ പെയ്യുന്നു'),
          LyricLine(timeMs: 8000, text: 'സ്നേഹം മാത്രം'),
        ],
        source: 'LRCLIB',
      ),
      position: const Duration(milliseconds: 2000),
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
    await tester.tap(find.byIcon(Icons.lyrics_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Original by default, chips visible because lyrics are Malayalam.
    expect(find.text('മഴ പെയ്യുന്നു'), findsOneWidget);
    expect(find.byKey(const ValueKey('lyrics_script_romanized')),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lyrics_script_romanized')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.lyricsScriptMode, LyricsScriptMode.romanized);
    expect(find.text('mazha peyyunnu'), findsOneWidget);
    expect(find.text('മഴ പെയ്യുന്നു'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('lyrics_script_both')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('മഴ പെയ്യുന്നു'), findsOneWidget);
    expect(find.text('mazha peyyunnu'), findsOneWidget);
    expect(find.text('sneham maathram'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
