import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/daily_mix_provider.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/ai_dj.dart';
import 'package:dwani_music/services/daily_mix.dart';
import 'package:dwani_music/screens/daily_mix_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongItem song(
  String id, {
  String? title,
  String artist = 'Artist',
  int duration = 240,
}) => SongItem(
  videoId: id,
  title: title ?? 'Song $id',
  artists: [ArtistRef(name: artist)],
  durationSeconds: duration,
  thumbnailUrl: 'https://example.com/$id.jpg',
);

List<SongItem> pool(int count, {int artists = 10, String prefix = 's'}) => [
  for (var i = 0; i < count; i++)
    song('$prefix$i', artist: 'Artist ${i % artists}'),
];

void main() {
  final day1 = DateTime(2026, 12, 31, 9);
  final day2 = DateTime(2027, 1, 1, 9);

  group('DailyMixLogic dates', () {
    test('dateKey is the local calendar day and staleness rolls over', () {
      expect(DailyMixLogic.dateKey(day1), '2026-12-31');
      final mix = DailyMixLogic.build(
        now: day1,
        likedSongs: pool(30),
        history: const [],
        playCounts: const {},
      );
      expect(
        DailyMixLogic.isStale(mix, DateTime(2026, 12, 31, 23, 59)),
        isFalse,
      );
      expect(DailyMixLogic.isStale(mix, day2), isTrue);
      expect(DailyMixLogic.isStale(null, day1), isTrue);
    });

    test('mood of day follows time, with weekend flavour', () {
      // Wednesday morning -> happy; Saturday evening -> party;
      // Sunday morning -> old classics.
      expect(DailyMixLogic.moodOfDay(DateTime(2026, 12, 30, 9)), DjMood.happy);
      expect(DailyMixLogic.moodOfDay(DateTime(2027, 1, 2, 19)), DjMood.party);
      expect(
        DailyMixLogic.moodOfDay(DateTime(2027, 1, 3, 9)),
        DjMood.oldClassics,
      );
    });
  });

  group('DailyMixLogic.build', () {
    test('same day + same taste is deterministic, next day differs', () {
      final liked = pool(60);
      DailyMixSnapshot build(DateTime at) => DailyMixLogic.build(
        now: at,
        likedSongs: liked,
        history: pool(10, prefix: 'h'),
        playCounts: const {},
        discovery: pool(40, prefix: 'd'),
      );
      final a = build(day1);
      final b = build(DateTime(2026, 12, 31, 21));
      expect(a.songIds, b.songIds);
      expect(a.songs, hasLength(25));
      final next = build(day2);
      expect(next.songIds, isNot(a.songIds));
    });

    test('dedupes by videoId across familiar and discovery', () {
      final liked = pool(10);
      final mix = DailyMixLogic.build(
        now: day1,
        likedSongs: liked,
        history: liked,
        playCounts: const {},
        discovery: [
          ...liked,
          ...pool(30, prefix: 'd'),
        ],
      );
      expect(mix.songIds.toSet(), hasLength(mix.songIds.length));
    });

    test('artist cap holds when the pool is wide enough', () {
      final songs = [
        for (var i = 0; i < 20; i++) song('a$i', artist: 'Same Artist'),
        ...pool(40, artists: 20, prefix: 'b'),
      ];
      final mix = DailyMixLogic.build(
        now: day1,
        likedSongs: songs,
        history: const [],
        playCounts: {for (final s in songs) s.videoId: 5},
      );
      final sameArtist = mix.songs
          .where((s) => s.artistText == 'Same Artist')
          .length;
      expect(sameArtist, lessThanOrEqualTo(DailyMixLogic.artistCap));
      expect(mix.songs, hasLength(25));
    });

    test('artist cap relaxes for a tiny library', () {
      final mix = DailyMixLogic.build(
        now: day1,
        likedSongs: [
          for (var i = 0; i < 8; i++) song('a$i', artist: 'Only Artist'),
        ],
        history: const [],
        playCounts: const {},
      );
      expect(mix.songs, hasLength(8));
    });

    test('yesterday songs are avoided when alternatives exist', () {
      final liked = pool(80);
      final yesterday = DailyMixLogic.build(
        now: day1,
        likedSongs: liked,
        history: const [],
        playCounts: const {},
      );
      final today = DailyMixLogic.build(
        now: day2,
        likedSongs: liked,
        history: const [],
        playCounts: const {},
        yesterdayIds: yesterday.songIds.toSet(),
      );
      expect(
        today.songIds.toSet().intersection(yesterday.songIds.toSet()),
        isEmpty,
      );
    });

    test('offline mix comes only from downloads and is labelled', () {
      final downloads = pool(30, prefix: 'dl');
      final mix = DailyMixLogic.build(
        now: day1,
        likedSongs: pool(30),
        history: const [],
        playCounts: const {},
        discovery: pool(30, prefix: 'd'),
        downloads: downloads,
        offline: true,
      );
      expect(mix.source, DailyMixSource.offline);
      expect(mix.songIds.every((id) => id.startsWith('dl')), isTrue);
    });

    test('new user gets the honest popular fallback label', () {
      final mix = DailyMixLogic.build(
        now: day1,
        likedSongs: const [],
        history: const [],
        playCounts: const {},
        discovery: pool(30, prefix: 'pop'),
      );
      expect(mix.source, DailyMixSource.popular);
      expect(mix.songs, hasLength(25));
      expect(
        DailyMixLogic.discoveryQueries(
          mood: DjMood.chill,
          isNewUser: true,
          malayalamWeight: 0,
        ).first,
        contains('malayalam'),
      );
    });

    test('Malayalam listening weights Malayalam songs in', () {
      final malayalam = [
        for (var i = 0; i < 15; i++)
          song('m$i', title: 'മഴ പാട്ട് $i', artist: 'ഗായകൻ ${i % 5}'),
      ];
      final mix = DailyMixLogic.build(
        now: day1,
        likedSongs: malayalam,
        history: const [],
        playCounts: const {},
        discovery: pool(60, prefix: 'x'),
      );
      final malayalamPicked = mix.songs
          .where(DailyMixLogic.looksMalayalam)
          .length;
      expect(malayalamPicked, greaterThanOrEqualTo(10));
      expect(DailyMixLogic.malayalamShare(malayalam), 1.0);
    });

    test('manual refresh nonce changes the mix', () {
      final liked = pool(80);
      final a = DailyMixLogic.build(
        now: day1,
        likedSongs: liked,
        history: const [],
        playCounts: const {},
      );
      final b = DailyMixLogic.build(
        now: day1,
        likedSongs: liked,
        history: const [],
        playCounts: const {},
        yesterdayIds: a.songIds.toSet(),
        refreshNonce: 1,
      );
      expect(b.songIds, isNot(a.songIds));
      expect(b.refreshNonce, 1);
    });
  });

  group('DwaniDailyMixProvider', () {
    late DwaniSettingsProvider settings;
    late DwaniLibraryProvider library;
    var now = day1;
    var fetchCount = 0;
    var offline = false;

    DwaniDailyMixProvider makeProvider() => DwaniDailyMixProvider(
      settings: settings,
      library: library,
      isOfflineOverride: () => offline,
      nowOverride: () => now,
      discoveryFetcher: (request) async {
        fetchCount++;
        return pool(40, prefix: 'd$fetchCount-');
      },
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      settings = DwaniSettingsProvider();
      library = DwaniLibraryProvider();
      now = day1;
      fetchCount = 0;
      offline = false;
      for (final s in pool(30)) {
        await library.toggleLike(s);
      }
    });

    test('generates once, persists date + ids, restores same day', () async {
      final provider = makeProvider();
      await provider.load();
      // load() kicks generation unawaited for a stale day.
      await provider.ensureToday();
      expect(provider.songs, hasLength(25));
      expect(fetchCount, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(DwaniDailyMixProvider.keyDate), '2026-12-31');
      expect(
        prefs.getStringList(DwaniDailyMixProvider.keySongIds),
        provider.snapshot!.songIds,
      );

      // Same day again: no regeneration, same list.
      final ids = provider.snapshot!.songIds;
      await provider.ensureToday();
      expect(fetchCount, 1);
      expect(provider.snapshot!.songIds, ids);

      // A fresh provider (app restart) restores without fetching.
      final restored = makeProvider();
      await restored.load();
      await restored.ensureToday();
      expect(fetchCount, 1);
      expect(restored.snapshot!.songIds, ids);
    });

    test('date rollover regenerates and stores yesterday ids', () async {
      final provider = makeProvider();
      await provider.load();
      await provider.ensureToday();
      final day1Ids = provider.snapshot!.songIds;

      now = day2;
      await provider.ensureToday();
      expect(fetchCount, 2);
      expect(provider.snapshot!.dateKey, '2027-01-01');
      expect(provider.snapshot!.songIds, isNot(day1Ids));

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList(DwaniDailyMixProvider.keyYesterdayIds),
        containsAll(day1Ids),
      );
    });

    test('manual refresh regenerates with a new nonce', () async {
      final provider = makeProvider();
      await provider.load();
      await provider.ensureToday();
      final before = provider.snapshot!.songIds;
      await provider.refresh();
      expect(fetchCount, 2);
      expect(provider.snapshot!.refreshNonce, 1);
      expect(provider.snapshot!.songIds, isNot(before));
    });

    test('offline generation never fetches discovery', () async {
      offline = true;
      final provider = makeProvider();
      await provider.load();
      final ok = await provider.ensureToday();
      expect(fetchCount, 0);
      // No downloads in this test library: honest empty + error,
      // and the empty day is not persisted.
      expect(ok, isFalse);
      expect(provider.error, contains('offline'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(DwaniDailyMixProvider.keyDate), isNull);
    });

    test('save as playlist creates a dated local playlist', () async {
      final provider = makeProvider();
      await provider.load();
      await provider.ensureToday();
      final name = await provider.saveAsPlaylist();
      expect(name, startsWith('Daily Mix •'));
      expect(library.playlists, hasLength(1));
      expect(library.playlists.first.songs, hasLength(25));
    });
  });

  testWidgets('Daily Mix card and screen render with actions', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = DwaniSettingsProvider();
    final library = DwaniLibraryProvider();
    for (final s in pool(30)) {
      await library.toggleLike(s);
    }
    final player = DwaniPlayerProvider(library: library, settings: settings);
    addTearDown(player.dispose);
    final dailyMix = DwaniDailyMixProvider(
      settings: settings,
      library: library,
      isOfflineOverride: () => false,
      nowOverride: () => day1,
      discoveryFetcher: (_) async => pool(40, prefix: 'd'),
    );
    await dailyMix.load();
    await dailyMix.ensureToday();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DwaniSettingsProvider>.value(value: settings),
          ChangeNotifierProvider<DwaniLibraryProvider>.value(value: library),
          ChangeNotifierProvider<DwaniPlayerProvider>.value(value: player),
          ChangeNotifierProvider<DwaniDailyMixProvider>.value(value: dailyMix),
        ],
        child: const MaterialApp(home: Scaffold(body: DailyMixCard())),
      ),
    );
    await tester.pump();
    expect(find.text('Daily Mix'), findsOneWidget);
    expect(find.textContaining('25 songs'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('daily_mix_card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('daily_mix_play_all')), findsOneWidget);
    expect(find.byKey(const ValueKey('daily_mix_shuffle')), findsOneWidget);
    expect(find.byKey(const ValueKey('daily_mix_save')), findsOneWidget);
    expect(find.byKey(const ValueKey('daily_mix_refresh')), findsOneWidget);
  });
}
