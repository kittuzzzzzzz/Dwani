import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/widgets/queue_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongItem song(String id, String title) => SongItem(
      videoId: id,
      title: title,
      artists: const [ArtistRef(name: 'Artist')],
      thumbnailUrl: '',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DwaniSettingsProvider settings;
  late DwaniLibraryProvider library;
  late DwaniPlayerProvider player;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = DwaniSettingsProvider();
    library = DwaniLibraryProvider();
    await settings.load();
    await library.load();
    player = DwaniPlayerProvider(library: library, settings: settings);
  });

  tearDown(() => player.dispose());

  group('bulk queue actions', () {
    test('removeQueueItems never removes current, adjusts index', () {
      player.debugSetQueue(
        [song('1', 'One'), song('2', 'Two'), song('3', 'Three'), song('4', 'Four')],
        currentIndex: 2,
      );
      // Includes the current index (2) and an out-of-range index.
      final removed = player.removeQueueItems({0, 2, 3, 99});
      expect(removed, 2);
      expect(player.queue.map((s) => s.videoId), ['2', '3']);
      expect(player.currentIndex, 1);
      expect(player.currentSong?.videoId, '3');
    });

    test('moveQueueItemsToPlayNext preserves order after current', () {
      player.debugSetQueue(
        [
          song('1', 'One'),
          song('2', 'Two'),
          song('3', 'Three'),
          song('4', 'Four'),
          song('5', 'Five'),
        ],
        currentIndex: 0,
      );
      final moved = player.moveQueueItemsToPlayNext({4, 2});
      expect(moved, 2);
      expect(
        player.queue.map((s) => s.videoId),
        ['1', '3', '5', '2', '4'],
      );
      expect(player.currentIndex, 0);
    });

    test('moveQueueItemsToPlayNext from before current keeps current', () {
      player.debugSetQueue(
        [song('1', 'One'), song('2', 'Two'), song('3', 'Three')],
        currentIndex: 2,
      );
      player.moveQueueItemsToPlayNext({0});
      expect(player.queue.map((s) => s.videoId), ['2', '3', '1']);
      expect(player.currentSong?.videoId, '3');
      expect(player.currentIndex, 1);
    });
  });

  group('autoplay origin tagging', () {
    test('tagged items report, removal prunes, manual add untags', () {
      final s1 = song('1', 'One');
      final s2 = song('2', 'Two');
      final s3 = song('3', 'Three');
      player.debugSetQueue([s1, s2, s3], currentIndex: 0, autoplayIds: {'2', '3'});
      expect(player.isAutoplayQueueItem(s2), isTrue);
      expect(player.isAutoplayQueueItem(s1), isFalse);
      expect(player.autoplayQueuedCount, 2);

      player.removeFromQueue(2);
      expect(player.isAutoplayQueueItem(s3), isFalse);
      expect(player.autoplayQueuedCount, 1);

      // Re-adding the same song manually makes it user-queued.
      player.addToQueue(s3);
      expect(player.isAutoplayQueueItem(s3), isFalse);
    });

    test('radio appends are tagged via debugRadioFetcher', () async {
      final seed = song('1', 'Seed');
      final similar = song('2', 'Similar');
      player.debugRadioFetcher = (_) async => [similar];
      player.debugSetQueue([seed], currentIndex: 0);
      await player.startRadio(seed);
      // startRadio appends after starting; let the append land.
      await Future<void>.delayed(Duration.zero);
      expect(player.queue.map((s) => s.videoId), contains('2'));
      expect(player.isAutoplayQueueItem(similar), isTrue);
      expect(player.isAutoplayQueueItem(seed), isFalse);
    });
  });

  group('addSongsToPlaylist', () {
    test('dedupes against playlist and within input', () async {
      final pl = await library.createPlaylist('Mix');
      final added = await library.addSongsToPlaylist(pl.id, [
        song('1', 'One'),
        song('1', 'One again'),
        song('2', 'Two'),
      ]);
      expect(added, 2);
      final again = await library.addSongsToPlaylist(pl.id, [song('2', 'Two')]);
      expect(again, 0);
      expect(library.playlists.first.songs.length, 2);
    });
  });

  testWidgets('queue sheet: AutoPlay row toggles, Select bulk-removes',
      (tester) async {
    player.debugSetQueue(
      [song('1', 'One'), song('2', 'Two'), song('3', 'Three')],
      currentIndex: 0,
      autoplayIds: {'3'},
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: player),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: QueueSheetContent(scrollController: ScrollController()),
          ),
        ),
      ),
    );
    await tester.pump();

    // Header + AutoPlay row like the reference screenshot.
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('AutoPlay'), findsOneWidget);
    expect(
      find.textContaining('Similar music, selected to play next'),
      findsOneWidget,
    );
    expect(settings.autoplayEnabled, isTrue);

    // Tapping the row toggles the persisted setting.
    await tester.tap(find.byKey(const ValueKey('queue_autoplay_row')));
    await tester.pump();
    expect(settings.autoplayEnabled, isFalse);
    expect(find.text('OFF'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('queue_autoplay_toggle')));
    await tester.pump();
    expect(settings.autoplayEnabled, isTrue);

    // Select mode: check Two, bulk remove it.
    await tester.tap(find.byKey(const ValueKey('queue_select')));
    await tester.pump();
    expect(find.text('0 selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('queue_check_1')));
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('queue_bulk_remove')));
    await tester.pump();
    expect(player.queue.map((s) => s.videoId), ['1', '3']);
    // Back out of select mode automatically.
    expect(find.text('Select'), findsOneWidget);
  });
}
