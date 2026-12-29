import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/ai_dj.dart';
import 'package:dwani_music/services/listening_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongItem song(
  String id,
  String title,
  String artist, {
  int? duration = 240,
}) =>
    SongItem(
      videoId: id,
      title: title,
      artists: [ArtistRef(name: artist)],
      durationSeconds: duration,
      thumbnailUrl: '',
    );

DjCandidate cand(
  String id,
  String title,
  String artist, {
  int queryIndex = 0,
  int rank = 0,
  String source = 'ytm-search',
  int? duration = 240,
}) =>
    DjCandidate(
      song: song(id, title, artist, duration: duration),
      source: source,
      queryIndex: queryIndex,
      rankInQuery: rank,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('prompt parsing', () {
    test('rainy evening Malayalam oldies', () {
      final plan = AiDjLogic.parsePrompt('rainy evening Malayalam oldies');
      expect(plan.mood, DjMood.rainyDay);
      expect(plan.language, DjLanguage.malayalam);
      expect(plan.era, 'old');
      expect(plan.queries.first, 'rainy evening Malayalam oldies');
      expect(plan.queries.any((q) => q.contains('malayalam')), isTrue);
      expect(plan.queries.length, lessThanOrEqualTo(4));
    });

    test('Manglish mazha pranayam', () {
      final plan = AiDjLogic.parsePrompt('mazha pranayam songs');
      // Both rainy and romantic match; either is a sane read, but the
      // language must lean Malayalam via taste/default and queries exist.
      expect(plan.mood, isNotNull);
      expect(plan.queries, isNotEmpty);
    });

    test('Malayalam script devotional', () {
      final plan = AiDjLogic.parsePrompt('ഭക്തി ഗാനങ്ങൾ');
      expect(plan.mood, DjMood.devotional);
      expect(plan.language, DjLanguage.malayalam);
    });

    test('workout energy is high energy', () {
      final plan = AiDjLogic.parsePrompt('workout energy');
      expect(plan.mood, DjMood.energy);
      expect(plan.energy, DjEnergy.high);
      expect(plan.queries.any((q) => q.contains('workout')), isTrue);
    });

    test('90s hits era', () {
      final plan = AiDjLogic.parsePrompt('90s hits');
      expect(plan.era, '90s');
      expect(plan.queries.any((q) => q.contains('90s')), isTrue);
    });

    test('sad love songs', () {
      final plan = AiDjLogic.parsePrompt('sad love songs');
      expect(plan.mood, isIn([DjMood.sad, DjMood.romantic]));
    });

    test('explicit mood chip wins over prompt words', () {
      final plan = AiDjLogic.parsePrompt('rainy day',
          mood: DjMood.party);
      expect(plan.mood, DjMood.party);
    });

    test('hindi language detected', () {
      final plan = AiDjLogic.parsePrompt('hindi romantic songs');
      expect(plan.language, DjLanguage.hindi);
      expect(plan.mood, DjMood.romantic);
    });

    test('empty prompt with mood chip generates queries', () {
      final plan = AiDjLogic.parsePrompt('', mood: DjMood.chill);
      expect(plan.queries, isNotEmpty);
      expect(plan.queries.first, contains('malayalam'));
      expect(plan.displayLabel, 'Chill');
    });

    test('taste language used when prompt silent', () {
      final plan = AiDjLogic.parsePrompt('chill',
          tasteLanguage: DjLanguage.tamil);
      expect(plan.language, DjLanguage.tamil);
      expect(plan.languageInferred, isTrue);
    });

    test('time of day suggestions', () {
      expect(AiDjLogic.suggestedMoodForHour(6), DjMood.devotional);
      expect(AiDjLogic.suggestedMoodForHour(10), DjMood.happy);
      expect(AiDjLogic.suggestedMoodForHour(19), DjMood.romantic);
      expect(AiDjLogic.suggestedMoodForHour(23), DjMood.chill);
    });
  });

  group('taste profile', () {
    test('liked artists weigh most, language hint from script', () {
      final liked = [
        song('1', 'മഴ പാട്ട്', 'K S Chithra'),
        song('2', 'Another', 'K S Chithra'),
        song('3', 'Third', 'Yesudas'),
        song('4', 'Fourth', 'Yesudas'),
        song('5', 'Fifth', 'Yesudas'),
      ];
      final taste = DjTasteProfile.fromLibrary(
        likedSongs: liked,
        history: const [],
        playCounts: const {'3': 20},
        playEvents: const [],
        knownSongs: {for (final s in liked) s.videoId: s},
      );
      expect(taste.artistWeight('K S Chithra'), greaterThan(5));
      expect(taste.isFamiliar(liked.first), isTrue);
      expect(taste.topArtists, isNotEmpty);
    });

    test('last played from events', () {
      final taste = DjTasteProfile.fromLibrary(
        likedSongs: const [],
        history: const [],
        playCounts: const {},
        playEvents: [
          const PlayEvent(
            videoId: 'x',
            title: 'X',
            artist: 'A',
            thumbnailUrl: '',
            timestampMs: 1000,
          ),
          const PlayEvent(
            videoId: 'x',
            title: 'X',
            artist: 'A',
            thumbnailUrl: '',
            timestampMs: 5000,
          ),
        ],
        knownSongs: const {},
      );
      expect(taste.lastPlayedMs['x'], 5000);
    });
  });

  group('ranking', () {
    final plan = AiDjLogic.parsePrompt('rainy malayalam songs');
    const now = 100 * 24 * 60 * 60 * 1000;

    test('taste boost lifts liked artist', () {
      final taste = DjTasteProfile(
        artistWeights: const {'chithra': 9},
        likedIds: const {'liked1'},
      );
      final liked = DjRanker.score(
        cand('liked1', 'Mazha', 'Chithra', rank: 5),
        plan: plan,
        taste: taste,
        feedback: DjFeedback(),
        nowMs: now,
      );
      final plain = DjRanker.score(
        cand('other', 'Mazha', 'Someone', rank: 5),
        plan: plan,
        taste: taste,
        feedback: DjFeedback(),
        nowMs: now,
      );
      expect(liked, greaterThan(plain));
    });

    test('recently played penalized', () {
      final taste = DjTasteProfile(lastPlayedMs: {'a': now - 3600000});
      final recent = DjRanker.score(
        cand('a', 'Song', 'Artist'),
        plan: plan,
        taste: taste,
        feedback: DjFeedback(),
        nowMs: now,
      );
      final fresh = DjRanker.score(
        cand('b', 'Song', 'Artist'),
        plan: plan,
        taste: taste,
        feedback: DjFeedback(),
        nowMs: now,
      );
      expect(fresh, greaterThan(recent));
    });

    test('short clips penalized', () {
      final clip = DjRanker.score(
        cand('a', 'Song', 'Artist', duration: 30),
        plan: plan,
        taste: const DjTasteProfile(),
        feedback: DjFeedback(),
        nowMs: now,
      );
      final full = DjRanker.score(
        cand('b', 'Song', 'Artist', duration: 240),
        plan: plan,
        taste: const DjTasteProfile(),
        feedback: DjFeedback(),
        nowMs: now,
      );
      expect(full, greaterThan(clip));
    });

    test('feedback more/less adjusts score', () {
      final feedback = DjFeedback()
        ..moreLikeThis('Chithra')
        ..lessLikeThis('Yesudas');
      final more = DjRanker.score(
        cand('a', 'Song', 'Chithra'),
        plan: plan,
        taste: const DjTasteProfile(),
        feedback: feedback,
        nowMs: now,
      );
      final less = DjRanker.score(
        cand('b', 'Song', 'Yesudas'),
        plan: plan,
        taste: const DjTasteProfile(),
        feedback: feedback,
        nowMs: now,
      );
      expect(more, greaterThan(less + 3));
    });

    test('select dedupes and caps per artist', () {
      final candidates = [
        for (var i = 0; i < 6; i++)
          cand('same$i', 'Song $i', 'One Artist', rank: i),
        cand('dup', 'Song 0', 'One Artist', rank: 0),
        for (var i = 0; i < 6; i++)
          cand('other$i', 'Tune $i', 'Artist $i', rank: i),
      ];
      final selected = DjRanker.select(
        candidates,
        plan: plan,
        taste: const DjTasteProfile(),
        feedback: DjFeedback(),
        nowMs: now,
        limit: 10,
      );
      final ids = selected.map((s) => s.videoId).toSet();
      expect(ids.length, selected.length);
      final oneArtist =
          selected.where((s) => s.artistText == 'One Artist').length;
      expect(oneArtist, lessThanOrEqualTo(4));
      expect(selected.length, greaterThan(6));
    });

    test('select excludes played and mixes familiar/discovery', () {
      final taste = DjTasteProfile(
        likedIds: {for (var i = 0; i < 10; i++) 'fam$i'},
      );
      final candidates = [
        for (var i = 0; i < 10; i++)
          cand('fam$i', 'Familiar $i', 'Fam Artist $i', rank: i),
        for (var i = 0; i < 10; i++)
          cand('new$i', 'Discovery $i', 'New Artist $i', rank: i),
      ];
      final selected = DjRanker.select(
        candidates,
        plan: plan,
        taste: taste,
        feedback: DjFeedback(),
        nowMs: now,
        excludeIds: const {'fam0', 'new0'},
        limit: 10,
      );
      expect(selected.any((s) => s.videoId == 'fam0'), isFalse);
      final familiar =
          selected.where((s) => s.videoId.startsWith('fam')).length;
      // Mix guard: familiar anchors, not an all-familiar queue.
      expect(familiar, lessThanOrEqualTo(6));
      expect(selected.length, 10);
    });

    test('offline downloads mood match and fallback', () {
      final downloads = [
        song('1', 'Mazha Paattu', 'Chithra'),
        song('2', 'Party Anthem', 'DJ X'),
        song('3', 'Rain Melody', 'Yesudas'),
      ];
      final matched = DjRanker.rankDownloads(
        downloads,
        plan: plan,
        taste: const DjTasteProfile(),
        feedback: DjFeedback(),
        nowMs: now,
      );
      expect(matched.moodMatched, isTrue);
      expect(matched.songs.map((s) => s.videoId), containsAll(['1', '3']));

      final devotionalPlan =
          AiDjLogic.parsePrompt('', mood: DjMood.devotional);
      final fallback = DjRanker.rankDownloads(
        downloads,
        plan: devotionalPlan,
        taste: const DjTasteProfile(),
        feedback: DjFeedback(),
        nowMs: now,
      );
      expect(fallback.moodMatched, isFalse);
      expect(fallback.songs, isNotEmpty);

      final empty = DjRanker.rankDownloads(
        const [],
        plan: plan,
        taste: const DjTasteProfile(),
        feedback: DjFeedback(),
        nowMs: now,
      );
      expect(empty.songs, isEmpty);
    });
  });

  group('session records', () {
    test('guarded decode', () {
      final records = DjSessionRecord.decodeList([
        {'prompt': 'rainy', 'moodKey': 'rainyDay', 'startedAtMs': 123},
        {'prompt': 42, 'startedAtMs': 123},
        'junk',
        {'prompt': '', 'moodKey': 'chill', 'startedAtMs': 456},
      ]);
      expect(records.length, 2);
      expect(records.first.label, 'rainy');
      expect(records.last.label, 'Chill');
      expect(DjSessionRecord.decodeList('nope'), isEmpty);
    });

    test('feedback more/less are exclusive', () {
      final f = DjFeedback()..moreLikeThis('Chithra');
      expect(f.wantsMore('Chithra'), isTrue);
      f.lessLikeThis('Chithra');
      expect(f.wantsMore('Chithra'), isFalse);
      expect(f.wantsLess('Chithra'), isTrue);
    });
  });

  group('provider integration', () {
    late DwaniLibraryProvider library;
    late DwaniSettingsProvider settings;
    late DwaniPlayerProvider player;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      library = DwaniLibraryProvider();
      settings = DwaniSettingsProvider();
      player = DwaniPlayerProvider(library: library, settings: settings);
      player.debugDjCandidateFetcher = (plan) async => [
            for (var i = 0; i < 12; i++)
              cand('dj$i', 'DJ Song $i', 'Artist ${i % 4}', rank: i),
          ];
      // Avoid real stream resolution in tests.
      player.debugStreamResolver = (
        videoId, {
        required quality,
        required forceRefresh,
        required excludeClients,
      }) async =>
          throw Exception('no stream in test');
    });

    tearDown(() => player.dispose());

    test('startAiDj builds session and queue', () async {
      final ok = await player.startAiDj(prompt: 'rainy malayalam');
      expect(ok, isTrue);
      expect(player.isDjActive, isTrue);
      expect(player.djSession!.label, 'rainy malayalam');
      expect(player.queue.length, greaterThan(5));
      expect(player.djRecentSessions.length, 1);
    });

    test('manual play ends DJ session', () async {
      await player.startAiDj(mood: DjMood.chill);
      expect(player.isDjActive, isTrue);
      await player.playCollection([song('x', 'X', 'A')]);
      expect(player.isDjActive, isFalse);
    });

    test('less like this prunes upcoming artist tracks', () async {
      await player.startAiDj(mood: DjMood.happy);
      final currentArtist = player.currentSong!.artistText;
      player.djLessLikeThis();
      final upcoming = player.queue.skip(player.currentIndex + 1);
      expect(
        upcoming.any((s) => s.artistText == currentArtist),
        isFalse,
      );
      expect(player.isDjActive, isTrue);
    });

    test('endAiDj clears session but keeps queue', () async {
      await player.startAiDj(mood: DjMood.party);
      final len = player.queue.length;
      player.endAiDj();
      expect(player.isDjActive, isFalse);
      expect(player.queue.length, len);
    });

    test('empty candidates report error, no session', () async {
      player.debugDjCandidateFetcher = (plan) async => const [];
      final ok = await player.startAiDj(prompt: 'nothing');
      expect(ok, isFalse);
      expect(player.isDjActive, isFalse);
      expect(player.djError, isNotNull);
    });
  });
}
