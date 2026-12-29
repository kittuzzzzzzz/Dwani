import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/listening_stats.dart';
import 'package:dwani_music/services/smart_playlists.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongItem song(String id, {String? title}) => SongItem(
      videoId: id,
      title: title ?? 'Song $id',
      artists: [ArtistRef(name: 'Artist $id')],
      durationSeconds: 200,
      thumbnailUrl: 'https://example.com/$id.jpg',
    );

PlayEvent event(String id, DateTime at, {String? title}) => PlayEvent(
      videoId: id,
      title: title ?? 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: 'https://example.com/$id.jpg',
      timestampMs: at.millisecondsSinceEpoch,
      durationSeconds: 200,
    );

void main() {
  final now = DateTime(2026, 12, 30, 12);
  DateTime daysAgo(int days) => now.subtract(Duration(days: days));

  group('On Repeat', () {
    test('most played in last 30 days first, older plays excluded', () {
      final entries = SmartPlaylists.onRepeat(
        playEvents: [
          event('a', daysAgo(2)),
          event('a', daysAgo(5)),
          event('a', daysAgo(40)), // outside window: not counted
          event('b', daysAgo(1)),
          event('b', daysAgo(3)),
          event('b', daysAgo(10)),
          event('old', daysAgo(31)),
        ],
        likedSongs: const [],
        knownSongs: {'a': song('a'), 'b': song('b')},
        now: now,
      );
      expect(entries.map((e) => e.song.videoId), ['b', 'a']);
      expect(entries.first.plays, 3);
      expect(entries.last.plays, 2);
    });

    test('window boundary: exactly 30 days ago counts, older does not', () {
      final entries = SmartPlaylists.onRepeat(
        playEvents: [
          event('edge', daysAgo(30)),
          event('past', daysAgo(30).subtract(const Duration(seconds: 1))),
        ],
        likedSongs: const [],
        knownSongs: const {},
        now: now,
      );
      expect(entries.map((e) => e.song.videoId), ['edge']);
    });

    test('ties break towards most recently played', () {
      final entries = SmartPlaylists.onRepeat(
        playEvents: [
          event('a', daysAgo(9)),
          event('a', daysAgo(8)),
          event('b', daysAgo(2)),
          event('b', daysAgo(1)),
        ],
        likedSongs: const [],
        knownSongs: const {},
        now: now,
      );
      expect(entries.map((e) => e.song.videoId), ['b', 'a']);
    });

    test('unknown songs are rebuilt from event metadata and playable', () {
      final entries = SmartPlaylists.onRepeat(
        playEvents: [event('gone', daysAgo(1), title: 'Trimmed Track')],
        likedSongs: [song('gone')],
        knownSongs: const {},
        now: now,
      );
      expect(entries.single.song.title, 'Trimmed Track');
      expect(entries.single.song.artistText, 'Artist gone');
      expect(entries.single.song.durationSeconds, 200);
      expect(entries.single.isLiked, isTrue);
    });

    test('empty with no recent plays and respects limit', () {
      expect(
        SmartPlaylists.onRepeat(
          playEvents: [event('a', daysAgo(90))],
          likedSongs: const [],
          knownSongs: const {},
          now: now,
        ),
        isEmpty,
      );
      final many = SmartPlaylists.onRepeat(
        playEvents: [
          for (var i = 0; i < 30; i++) event('s$i', daysAgo(1)),
        ],
        likedSongs: const [],
        knownSongs: const {},
        now: now,
      );
      expect(many.length, SmartPlaylists.defaultLimit);
    });
  });

  group('Forgotten Favourites', () {
    test('liked and high-play songs not played in 60+ days', () {
      final entries = SmartPlaylists.forgottenFavourites(
        playEvents: [
          event('liked', daysAgo(90)),
          event('heavy', daysAgo(75)),
          event('recent', daysAgo(10)),
          event('light', daysAgo(90)),
        ],
        playCounts: {'liked': 2, 'heavy': 12, 'recent': 20, 'light': 3},
        likedSongs: [song('liked'), song('recent')],
        knownSongs: {
          'liked': song('liked'),
          'heavy': song('heavy'),
          'recent': song('recent'),
          'light': song('light'),
        },
        now: now,
      );
      // heavy (12 plays) before liked (2); recent excluded despite
      // being liked+heavy; light excluded (not liked, <5 plays).
      expect(entries.map((e) => e.song.videoId), ['heavy', 'liked']);
      expect(entries.last.isLiked, isTrue);
    });

    test('a recent replay removes a song (latest event wins)', () {
      final entries = SmartPlaylists.forgottenFavourites(
        playEvents: [
          event('a', daysAgo(120)),
          event('a', daysAgo(1)), // replayed yesterday
        ],
        playCounts: {'a': 9},
        likedSongs: [song('a')],
        knownSongs: {'a': song('a')},
        now: now,
      );
      expect(entries, isEmpty);
    });

    test('60-day boundary: exactly 60 days ago counts as forgotten', () {
      final entries = SmartPlaylists.forgottenFavourites(
        playEvents: [
          event('edge', daysAgo(60)),
          event('fresh', daysAgo(60).add(const Duration(seconds: 1))),
        ],
        playCounts: {'edge': 5, 'fresh': 5},
        likedSongs: const [],
        knownSongs: const {},
        now: now,
      );
      expect(entries.map((e) => e.song.videoId), ['edge']);
    });

    test('songs with no recorded play event are left out', () {
      // Liked but never played (or played before stats tracking):
      // no last-played date, so we cannot call it forgotten.
      final entries = SmartPlaylists.forgottenFavourites(
        playEvents: const [],
        playCounts: {'heavy': 50},
        likedSongs: [song('liked')],
        knownSongs: {'liked': song('liked'), 'heavy': song('heavy')},
        now: now,
      );
      expect(entries, isEmpty);
    });

    test('ties break towards longest forgotten', () {
      final entries = SmartPlaylists.forgottenFavourites(
        playEvents: [
          event('a', daysAgo(70)),
          event('b', daysAgo(200)),
        ],
        playCounts: {'a': 6, 'b': 6},
        likedSongs: const [],
        knownSongs: const {},
        now: now,
      );
      expect(entries.map((e) => e.song.videoId), ['b', 'a']);
    });
  });

  group('kind metadata', () {
    test('empty messages explain the data each playlist needs', () {
      expect(
        SmartPlaylistKind.onRepeat.emptyMessage,
        contains('30 days'),
      );
      expect(
        SmartPlaylistKind.forgottenFavourites.emptyMessage,
        contains('60+ days'),
      );
      expect(
        SmartPlaylistKind.forgottenFavourites.emptyMessage,
        contains('liked'),
      );
    });
  });

  group('library provider integration', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('smart playlists auto-update as plays are recorded', () async {
      SharedPreferences.setMockInitialValues({});
      final library = DwaniLibraryProvider();
      await library.load();
      expect(library.onRepeatSongs, isEmpty);
      expect(library.forgottenFavouriteSongs, isEmpty);

      await library.recordPlay(song('a'));
      await library.recordPlay(song('a'));
      await library.recordPlay(song('b'));
      expect(
        library.onRepeatSongs.map((s) => s.videoId),
        ['a', 'b'],
      );
      // Just played, so nothing can be forgotten yet.
      expect(library.forgottenFavouriteSongs, isEmpty);
    });
  });
}
