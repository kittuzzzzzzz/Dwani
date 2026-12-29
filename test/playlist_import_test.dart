import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/services/playlist_import.dart';
import 'package:flutter_test/flutter_test.dart';

SongItem song(
  String id,
  String title,
  String artist, {
  int? duration,
  String album = '',
}) =>
    SongItem(
      videoId: id,
      title: title,
      artists: [ArtistRef(name: artist)],
      album: album.isEmpty ? null : AlbumRef(name: album),
      durationSeconds: duration,
      thumbnailUrl: '',
    );

ImportSourceTrack src(
  String title,
  String artists, {
  int? duration,
  String album = '',
  String id = 'src1',
}) =>
    ImportSourceTrack(
      sourceId: id,
      title: title,
      artists: artists,
      album: album,
      durationSeconds: duration,
    );

void main() {
  group('matcher scoring', () {
    test('exact title+artist+duration is high confidence', () {
      final m = PlaylistImportMatcher.match(
        src('Believer', 'Imagine Dragons', duration: 204),
        [song('a', 'Believer', 'Imagine Dragons', duration: 204)],
      );
      expect(m.confidence, MatchConfidence.high);
      expect(m.best!.videoId, 'a');
    });

    test('feat. and remaster noise still matches', () {
      final m = PlaylistImportMatcher.match(
        src('Perfect', 'Ed Sheeran', duration: 263),
        [
          song('a', 'Perfect (feat. Beyoncé) [Remastered]', 'Ed Sheeran',
              duration: 264),
        ],
      );
      expect(m.confidence, MatchConfidence.high);
    });

    test('official lyric video suffix stripped', () {
      final m = PlaylistImportMatcher.match(
        src('Minnalvala', 'Jakes Bejoy', duration: 210),
        [
          song('a', 'Minnalvala - Official Lyric Video', 'Jakes Bejoy',
              duration: 211),
        ],
      );
      expect(m.isMatched, isTrue);
      expect(m.bestScore, greaterThan(0.8));
    });

    test('live version penalized below studio cut', () {
      final source = src('Hallelujah', 'Jeff Buckley', duration: 407);
      final studio = song('s', 'Hallelujah', 'Jeff Buckley', duration: 407);
      final live =
          song('l', 'Hallelujah (Live)', 'Jeff Buckley', duration: 407);
      expect(
        PlaylistImportMatcher.scoreCandidate(source, studio),
        greaterThan(PlaylistImportMatcher.scoreCandidate(source, live)),
      );
      final m = PlaylistImportMatcher.match(source, [live, studio]);
      expect(m.best!.videoId, 's');
    });

    test('source live track prefers live candidate', () {
      final source = src('Hallelujah (Live)', 'Jeff Buckley', duration: 407);
      final studio = song('s', 'Hallelujah', 'Jeff Buckley', duration: 407);
      final live =
          song('l', 'Hallelujah (Live)', 'Jeff Buckley', duration: 407);
      final m = PlaylistImportMatcher.match(source, [studio, live]);
      expect(m.best!.videoId, 'l');
    });

    test('cover/karaoke penalized', () {
      final source = src('Someone Like You', 'Adele', duration: 285);
      final cover = song('c', 'Someone Like You (Karaoke Version)',
          'Karaoke Hits', duration: 285);
      final m = PlaylistImportMatcher.match(source, [cover]);
      expect(m.confidence, isNot(MatchConfidence.high));
    });

    test('duration mismatch lowers score', () {
      final source = src('Song', 'Artist', duration: 200);
      final close = song('a', 'Song', 'Artist', duration: 201);
      final far = song('b', 'Song', 'Artist', duration: 320);
      expect(
        PlaylistImportMatcher.scoreCandidate(source, close),
        greaterThan(PlaylistImportMatcher.scoreCandidate(source, far)),
      );
    });

    test('artist mismatch is not high confidence', () {
      final m = PlaylistImportMatcher.match(
        src('Home', 'Edward Sharpe', duration: 300),
        [song('a', 'Home', 'Michael Bublé', duration: 230)],
      );
      expect(m.confidence, isNot(MatchConfidence.high));
    });

    test('Malayalam title exact match', () {
      final m = PlaylistImportMatcher.match(
        src('മിന്നൽവള', 'ജേക്സ് ബിജോയ്', duration: 210),
        [song('a', 'മിന്നൽവള', 'ജേക്സ് ബിജോയ്', duration: 210)],
      );
      expect(m.confidence, MatchConfidence.high);
    });

    test('unrelated candidate is unmatched', () {
      final m = PlaylistImportMatcher.match(
        src('Bohemian Rhapsody', 'Queen', duration: 354),
        [song('a', 'Baby Shark', 'Pinkfong', duration: 96)],
      );
      expect(m.confidence, MatchConfidence.none);
      expect(m.isMatched, isFalse);
    });

    test('near tie downgrades to medium for review', () {
      final m = PlaylistImportMatcher.match(
        src('Song', 'Artist', duration: 200),
        [
          song('a', 'Song', 'Artist', duration: 200),
          song('b', 'Song', 'Artist', duration: 201),
        ],
      );
      // exact+exact reaches >=0.95 so stays high; use weaker pair:
      final m2 = PlaylistImportMatcher.match(
        src('My Song Title', 'Artist', duration: 200),
        [
          song('a', 'My Song', 'Artist', duration: 200),
          song('b', 'My Song', 'Artist', duration: 202),
        ],
      );
      expect(m.confidence, MatchConfidence.high);
      expect(m2.confidence, MatchConfidence.medium);
    });

    test('normalize strips feat and punctuation', () {
      expect(
        PlaylistImportMatcher.normalize('Song (feat. X) - Official Audio!'),
        'song',
      );
    });
  });

  group('link parsing', () {
    test('spotify urls and uri and raw id', () {
      expect(
        PlaylistImportLinks.spotifyPlaylistId(
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=x',
        ),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(
        PlaylistImportLinks.spotifyPlaylistId(
          'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M',
        ),
        '37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(PlaylistImportLinks.spotifyPlaylistId('not a link'), isNull);
    });

    test('youtube music urls', () {
      expect(
        PlaylistImportLinks.youTubeMusicPlaylistId(
          'https://music.youtube.com/playlist?list=PLabc123456789',
        ),
        'PLabc123456789',
      );
      expect(
        PlaylistImportLinks.youTubeMusicPlaylistId(
          'https://www.youtube.com/watch?v=x&list=OLAK5uy_abc123',
        ),
        'OLAK5uy_abc123',
      );
      expect(PlaylistImportLinks.youTubeMusicPlaylistId('hello'), isNull);
    });

    test('jiosaavn link token', () {
      expect(
        PlaylistImportLinks.jioSaavnPlaylistId(
          'https://www.jiosaavn.com/featured/malayalam-hits/AbC123xYz',
        ),
        'AbC123xYz',
      );
    });
  });

  group('merge dedupe', () {
    test('re-import adds only new, dedupes by source id and videoId', () {
      final existing = [song('v1', 'A', 'X'), song('v2', 'B', 'Y')];
      final result = PlaylistImportMerge.merge(
        existing: existing,
        existingSourceIds: {'v1': 's1', 'v2': 's2'},
        incoming: [
          ImportedSongEntry(song('v1', 'A', 'X'), 's1'),
          ImportedSongEntry(song('v9', 'B alt', 'Y'), 's2'),
          ImportedSongEntry(song('v3', 'C', 'Z'), 's3'),
          ImportedSongEntry(song('v3', 'C', 'Z'), 's3'),
        ],
      );
      expect(result.added, 1);
      expect(result.songs.map((s) => s.videoId), ['v1', 'v2', 'v3']);
      expect(result.sourceIds['v3'], 's3');
    });
  });

  group('cache', () {
    test('round trip and corrupt entries skipped', () {
      final cache = ImportMatchCache();
      cache.put(ImportSource.spotify, 't1', song('v1', 'A', 'X'), 0.9);
      final decoded = ImportMatchCache.decode(cache.encode());
      expect(decoded.get(ImportSource.spotify, 't1')!.song.videoId, 'v1');
      expect(ImportMatchCache.decode('not json').get(ImportSource.spotify, 't1'),
          isNull);
      final mixed = ImportMatchCache.decode(
        '{"spotify:bad":{"song":42},"spotify:t1":'
        '{"song":${song('v1', 'A', 'X').toJson().toString().replaceAll("'", '"')},"score":0.9}}',
      );
      // corrupt sibling does not crash decode
      expect(mixed, isA<ImportMatchCache>());
    });
  });

  group('imported playlist persistence', () {
    test('metadata round trip, legacy json still loads', () {
      final pl = LocalPlaylist(
        id: 'pl1',
        name: 'Imported',
        songs: [song('v1', 'A', 'X')],
        createdAtMs: 1,
        importSource: 'spotify',
        importSourcePlaylistId: 'abc',
        importedAtMs: 2,
        importTrackSourceIds: const {'v1': 's1'},
      );
      final back = LocalPlaylist.fromJson(pl.toJson());
      expect(back.isImported, isTrue);
      expect(back.importTrackSourceIds['v1'], 's1');

      final legacy = LocalPlaylist.fromJson({
        'id': 'old',
        'name': 'Old',
        'songs': [song('v1', 'A', 'X').toJson(), {'bogus': true}],
        'createdAtMs': 5,
      });
      expect(legacy.isImported, isFalse);
      expect(legacy.songs.length, 1);
    });
  });
}
