import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/screens/listening_stats_screen.dart';
import 'package:dwani_music/services/listening_stats.dart';
import 'package:dwani_music/theme/dwani_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlayEvent event(
  String id,
  String artist,
  DateTime at, {
  int? duration = 200,
  String? title,
}) =>
    PlayEvent(
      videoId: id,
      title: title ?? 'Song $id',
      artist: artist,
      thumbnailUrl: '',
      timestampMs: at.millisecondsSinceEpoch,
      durationSeconds: duration,
    );

void main() {
  group('ListeningStats aggregation', () {
    final events = [
      event('a', 'Artist One', DateTime(2026, 12, 1, 9)),
      event('a', 'Artist One', DateTime(2026, 12, 1, 21)),
      event('b', 'Artist Two', DateTime(2026, 12, 3, 21), duration: 100),
      event('a', 'Artist One', DateTime(2026, 11, 30, 10)),
      event('c', 'Artist Two', DateTime(2026, 12, 3, 8), duration: null),
    ];

    test('month filtering', () {
      final dec = ListeningStats.eventsInMonth(events, 2026, 12);
      expect(dec.length, 4);
      expect(ListeningStats.eventsInMonth(events, 2026, 11).length, 1);
      expect(ListeningStats.eventsInMonth(events, 2027, 1), isEmpty);
    });

    test('top songs and artists', () {
      final dec = ListeningStats.eventsInMonth(events, 2026, 12);
      final songs = ListeningStats.topSongs(dec);
      expect(songs.first.videoId, 'a');
      expect(songs.first.plays, 2);
      final artists = ListeningStats.topArtists(dec);
      expect(artists.map((a) => a.plays), [2, 2]);
      expect(ListeningStats.uniqueSongs(dec), 3);
      expect(ListeningStats.uniqueArtists(dec), 2);
    });

    test('listening time sums known durations only', () {
      final dec = ListeningStats.eventsInMonth(events, 2026, 12);
      expect(ListeningStats.totalListeningSeconds(dec), 500);
      expect(ListeningStats.formatListeningTime(0), '0m');
      expect(ListeningStats.formatListeningTime(2700), '45m');
      expect(ListeningStats.formatListeningTime(12300), '3h 25m');
    });

    test('plays by day and hour buckets', () {
      final byDay = ListeningStats.playsByDay(events, 2026, 12);
      expect(byDay.length, 31);
      expect(byDay[0], 2);
      expect(byDay[2], 2);
      expect(byDay.fold(0, (a, b) => a + b), 4);
      final feb = ListeningStats.playsByDay(events, 2024, 2);
      expect(feb.length, 29);
      final byHour = ListeningStats.playsByHour(
          ListeningStats.eventsInMonth(events, 2026, 12));
      expect(byHour.length, 24);
      expect(byHour[21], 2);
      expect(byHour[9], 1);
    });

    test('event cap keeps most recent', () {
      final many = [
        for (var i = 0; i < 10; i++)
          event('s$i', 'A', DateTime(2026, 12, 1).add(Duration(minutes: i))),
      ];
      final capped = ListeningStats.capEvents(many, max: 4);
      expect(capped.length, 4);
      expect(capped.first.videoId, 's6');
      expect(capped.last.videoId, 's9');
      expect(ListeningStats.capEvents(many, max: 20).length, 10);
    });

    test('all-time tops from play counts skip unknown songs', () {
      const known = {
        'a': SongItem(
          videoId: 'a',
          title: 'Alpha',
          artists: [ArtistRef(name: 'Artist One')],
          thumbnailUrl: '',
        ),
        'b': SongItem(
          videoId: 'b',
          title: 'Beta',
          artists: [ArtistRef(name: 'Artist Two')],
          thumbnailUrl: '',
        ),
      };
      final songs = ListeningStats.topSongsAllTime(
          {'a': 5, 'b': 9, 'gone': 100}, known);
      expect(songs.map((s) => s.videoId), ['b', 'a']);
      final artists = ListeningStats.topArtistsAllTime(
          {'a': 5, 'b': 9, 'gone': 100}, known);
      expect(artists.first.artist, 'Artist Two');
      expect(artists.first.plays, 9);
    });

    test('guarded event decode', () {
      expect(PlayEvent.tryFromJson(null), isNull);
      expect(PlayEvent.tryFromJson('junk'), isNull);
      expect(PlayEvent.tryFromJson({'videoId': ''}), isNull);
      expect(
          PlayEvent.tryFromJson({'videoId': 'x', 'timestampMs': 'soon'}),
          isNull);
      final ok = PlayEvent.tryFromJson({
        'videoId': 'x',
        'timestampMs': 123456789,
        'durationSeconds': -5,
      });
      expect(ok, isNotNull);
      expect(ok!.title, 'Untitled');
      expect(ok.durationSeconds, isNull);
    });
  });

  group('library play events persistence', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('recordPlay records event and count together', () async {
      SharedPreferences.setMockInitialValues({});
      final library = DwaniLibraryProvider();
      await library.load();
      const song = SongItem(
        videoId: 'v1',
        title: 'Track',
        artists: [ArtistRef(name: 'Singer')],
        durationSeconds: 180,
        thumbnailUrl: '',
      );
      await library.recordPlay(song);
      await library.recordPlay(song);
      expect(library.totalPlays, 2);
      expect(library.playEvents.length, 2);
      expect(library.playEvents.first.artist, 'Singer');

      final reloaded = DwaniLibraryProvider();
      await reloaded.load();
      expect(reloaded.totalPlays, 2);
      expect(reloaded.playEvents.length, 2);

      await reloaded.clearHistory();
      expect(reloaded.playEvents, isEmpty);
      expect(reloaded.totalPlays, 0);
    });

    test('corrupt stored stats do not crash load', () async {
      SharedPreferences.setMockInitialValues({
        'dwani_play_counts': '{"a": "many", "b": 3}',
        'dwani_play_events': '[{"videoId": 7}, "junk", '
            '{"videoId": "ok", "timestampMs": 1767225600000}]',
      });
      final library = DwaniLibraryProvider();
      await library.load();
      expect(library.totalPlays, 3);
      expect(library.playEvents.length, 1);
      expect(library.playEvents.first.videoId, 'ok');
    });
  });

  testWidgets('stats screen shows empty state with no data', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = DwaniLibraryProvider();
    await library.load();
    await tester.pumpWidget(
      ChangeNotifierProvider<DwaniLibraryProvider>.value(
        value: library,
        child: MaterialApp(
          theme: DwaniTheme.buildTheme(DwaniThemeMode.dark),
          home: const ListeningStatsScreen(),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Listening Stats'), findsOneWidget);
    expect(
      find.text('Play some songs and your stats will appear here'),
      findsOneWidget,
    );
  });
}
