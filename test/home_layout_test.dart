import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/ai_dj.dart';
import 'package:dwani_music/services/home_layout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongItem song(String id) => SongItem(
      videoId: id,
      title: 'Song $id',
      artists: const [ArtistRef(name: 'Artist')],
      thumbnailUrl: '',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('HomeStyle', () {
    test('defaults to YouTube Music style, parses stored names', () {
      expect(HomeStyle.fromName(null), HomeStyle.youtubeMusic);
      expect(HomeStyle.fromName('bogus'), HomeStyle.youtubeMusic);
      expect(HomeStyle.fromName('spotune'), HomeStyle.spotune);
      expect(HomeStyle.fromName('youtubeMusic'), HomeStyle.youtubeMusic);
    });

    test('persists through settings provider', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.homeStyle, HomeStyle.youtubeMusic);
      await settings.setHomeStyle(HomeStyle.spotune);
      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.homeStyle, HomeStyle.spotune);
    });
  });

  group('chip mapping', () {
    test('mood chips map to AI DJ moods', () {
      expect(HomeLayoutLogic.djMoodForChip('Relax'), DjMood.chill);
      expect(HomeLayoutLogic.djMoodForChip('Workout'), DjMood.energy);
      expect(HomeLayoutLogic.djMoodForChip('Romance'), DjMood.romantic);
      expect(HomeLayoutLogic.djMoodForChip('Devotional'), DjMood.devotional);
      expect(HomeLayoutLogic.djMoodForChip('All'), isNull);
    });
  });

  group('quick picks synthesis', () {
    test('feed quick picks first, then history/liked interleave, deduped',
        () {
      final picks = HomeLayoutLogic.buildQuickPicks(
        feedSections: [
          HomeSection(
              title: 'Quick Picks',
              isQuickPicks: true,
              songs: [song('a'), song('b')]),
          HomeSection(title: 'Recommended', songs: [song('b'), song('c')]),
        ],
        history: [song('h1'), song('a')],
        liked: [song('l1')],
      );
      expect(picks.map((s) => s.videoId), ['a', 'b', 'h1', 'l1', 'c']);
    });

    test('works with no feed quick-picks shelf and respects limit', () {
      final picks = HomeLayoutLogic.buildQuickPicks(
        feedSections: const [],
        history: [for (int i = 0; i < 20; i++) song('h$i')],
        liked: const [],
        limit: 12,
      );
      expect(picks.length, 12);
    });

    test('empty inputs give empty quick picks', () {
      expect(
        HomeLayoutLogic.buildQuickPicks(
            feedSections: const [], history: const [], liked: const []),
        isEmpty,
      );
    });
  });

  group('shelf mapping', () {
    test('classifies shelf titles', () {
      expect(HomeLayoutLogic.shelfKindForTitle('Quick Picks'),
          HomeShelfKind.quickPicks);
      expect(HomeLayoutLogic.shelfKindForTitle('Listen again'),
          HomeShelfKind.listenAgain);
      expect(HomeLayoutLogic.shelfKindForTitle('New releases'),
          HomeShelfKind.newReleases);
      expect(HomeLayoutLogic.shelfKindForTitle('Charts'),
          HomeShelfKind.charts);
      expect(HomeLayoutLogic.shelfKindForTitle('Recommended playlists'),
          HomeShelfKind.playlists);
      expect(HomeLayoutLogic.shelfKindForTitle('Whatever'),
          HomeShelfKind.other);
    });

    test('shelfSections drops quick picks, keeps feed order', () {
      final sections = [
        const HomeSection(title: 'A'),
        const HomeSection(title: 'Quick Picks', isQuickPicks: true),
        const HomeSection(title: 'B'),
      ];
      expect(HomeLayoutLogic.shelfSections(sections).map((s) => s.title),
          ['A', 'B']);
    });
  });
}
