import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/services/playlist_auto_sync.dart';
import 'package:dwani_music/services/playlist_import.dart';
import 'package:flutter_test/flutter_test.dart';

SongItem song(String id, [String title = 'Song']) => SongItem(
  videoId: id,
  title: title,
  artists: const [ArtistRef(name: 'Artist')],
  thumbnailUrl: '',
);

LocalPlaylist imported({
  bool autoSync = true,
  int? importedAtMs,
  int? lastSyncedAtMs,
  List<SongItem> songs = const [],
  Map<String, String> sourceIds = const {},
}) => LocalPlaylist(
  id: 'pl1',
  name: 'Imported Mix',
  songs: songs,
  createdAtMs: 0,
  importSource: 'spotify',
  importSourcePlaylistId: 'sp123',
  importedAtMs: importedAtMs,
  importTrackSourceIds: sourceIds,
  autoSyncEnabled: autoSync,
  lastSyncedAtMs: lastSyncedAtMs,
);

ImportSourceTrack track(String id) =>
    ImportSourceTrack(sourceId: id, title: 'T$id', artists: 'Artist');

void main() {
  final now = DateTime.fromMillisecondsSinceEpoch(
    const Duration(days: 100).inMilliseconds,
  );
  int daysAgo(int d) =>
      now.millisecondsSinceEpoch - Duration(days: d).inMilliseconds;

  group('due check', () {
    test('due after 7 days, not before', () {
      expect(
        PlaylistAutoSync.isDue(imported(lastSyncedAtMs: daysAgo(6)), now),
        isFalse,
      );
      expect(
        PlaylistAutoSync.isDue(imported(lastSyncedAtMs: daysAgo(7)), now),
        isTrue,
      );
      expect(
        PlaylistAutoSync.isDue(imported(lastSyncedAtMs: daysAgo(30)), now),
        isTrue,
      );
    });

    test('falls back to importedAtMs for older playlists', () {
      expect(
        PlaylistAutoSync.isDue(imported(importedAtMs: daysAgo(8)), now),
        isTrue,
      );
      expect(
        PlaylistAutoSync.isDue(imported(importedAtMs: daysAgo(1)), now),
        isFalse,
      );
    });

    test('toggle off or hand-made playlist is never due', () {
      expect(
        PlaylistAutoSync.isDue(
          imported(autoSync: false, lastSyncedAtMs: daysAgo(30)),
          now,
        ),
        isFalse,
      );
      const handmade = LocalPlaylist(id: 'h', name: 'Mine', createdAtMs: 0);
      expect(PlaylistAutoSync.isDue(handmade, now), isFalse);
      expect(handmade.effectiveAutoSync, isFalse);
    });

    test('unknown last sync counts as due', () {
      expect(PlaylistAutoSync.isDue(imported(), now), isTrue);
    });
  });

  group('last synced label', () {
    test('today / days / weeks / never', () {
      expect(
        PlaylistAutoSync.lastSyncedLabel(
          imported(lastSyncedAtMs: daysAgo(0)),
          now,
        ),
        'Last synced today',
      );
      expect(
        PlaylistAutoSync.lastSyncedLabel(
          imported(lastSyncedAtMs: daysAgo(3)),
          now,
        ),
        'Last synced 3d ago',
      );
      expect(
        PlaylistAutoSync.lastSyncedLabel(
          imported(lastSyncedAtMs: daysAgo(14)),
          now,
        ),
        'Last synced 2w ago',
      );
      expect(PlaylistAutoSync.lastSyncedLabel(imported(), now), 'Never synced');
    });
  });

  group('model json', () {
    test('auto-sync defaults on for imported, round-trips off', () {
      final legacy = LocalPlaylist.fromJson({
        'id': 'x',
        'name': 'Old',
        'songs': [],
        'createdAtMs': 0,
        'importSource': 'spotify',
        'importSourcePlaylistId': 'sp1',
        'importedAtMs': 123,
      });
      expect(legacy.autoSyncEnabled, isTrue);
      expect(legacy.effectiveAutoSync, isTrue);
      expect(legacy.lastSyncMs, 123);

      final off = imported(autoSync: false, lastSyncedAtMs: 456);
      final restored = LocalPlaylist.fromJson(off.toJson());
      expect(restored.autoSyncEnabled, isFalse);
      expect(restored.lastSyncedAtMs, 456);
    });
  });

  group('engine sync', () {
    test('only new songs matched and added, existing deduped', () async {
      final playlist = imported(
        songs: [song('v1')],
        sourceIds: {'v1': 's1'},
        lastSyncedAtMs: daysAgo(10),
      );
      final matched = <String>[];
      final engine = PlaylistAutoSyncEngine(
        fetchSource: (_) async => PlaylistSyncSource(
          tracks: [track('s1'), track('s2'), track('s2'), track('s3')],
        ),
        matchTrack: (source, t) async {
          matched.add(t.sourceId);
          return t.sourceId == 's2' ? song('v2') : null;
        },
      );
      final outcome = await engine.syncOne(playlist, now: now);
      expect(outcome.success, isTrue);
      expect(matched, ['s2', 's3']); // s1 already known, never re-matched
      expect(outcome.added, 1);
      expect(outcome.unmatched, 1);
      final updated = outcome.updatedPlaylist!;
      expect(updated.songs.map((s) => s.videoId), ['v1', 'v2']);
      expect(updated.importTrackSourceIds, {'v1': 's1', 'v2': 's2'});
      expect(updated.lastSyncedAtMs, now.millisecondsSinceEpoch);
      expect(outcome.message, contains('1 new song added'));
    });

    test('direct (YouTube Music) songs need no matching', () async {
      final playlist = imported(songs: [song('v1')], sourceIds: {'v1': 'v1'});
      var matchCalls = 0;
      final engine = PlaylistAutoSyncEngine(
        fetchSource: (_) async => PlaylistSyncSource(
          tracks: [track('v1'), track('v9')],
          directSongs: {'v1': song('v1'), 'v9': song('v9')},
        ),
        matchTrack: (source, t) async {
          matchCalls++;
          return null;
        },
      );
      final outcome = await engine.syncOne(playlist, now: now);
      expect(outcome.success, isTrue);
      expect(matchCalls, 0);
      expect(outcome.added, 1);
      expect(outcome.updatedPlaylist!.songs.map((s) => s.videoId), [
        'v1',
        'v9',
      ]);
    });

    test('removed source tracks are never deleted locally', () async {
      final playlist = imported(
        songs: [song('v1'), song('v2')],
        sourceIds: {'v1': 's1', 'v2': 's2'},
      );
      final engine = PlaylistAutoSyncEngine(
        fetchSource: (_) async => PlaylistSyncSource(tracks: [track('s1')]),
        matchTrack: (source, t) async => null,
      );
      final outcome = await engine.syncOne(playlist, now: now);
      expect(outcome.success, isTrue);
      expect(outcome.added, 0);
      expect(outcome.updatedPlaylist!.songs.length, 2);
      expect(outcome.message, contains('no new songs'));
    });

    test('fetch failure leaves playlist untouched with message', () async {
      final playlist = imported(
        songs: [song('v1')],
        sourceIds: {'v1': 's1'},
        lastSyncedAtMs: daysAgo(10),
      );
      final engine = PlaylistAutoSyncEngine(
        fetchSource: (_) async => throw Exception('Sign in with Spotify'),
        matchTrack: (source, t) async => null,
      );
      final outcome = await engine.syncOne(playlist, now: now);
      expect(outcome.success, isFalse);
      expect(outcome.updatedPlaylist, isNull);
      expect(outcome.message, contains('left unchanged'));
      expect(outcome.message, contains('Sign in with Spotify'));
      // Original object unchanged: still due, so next launch retries.
      expect(playlist.lastSyncedAtMs, daysAgo(10));
      expect(PlaylistAutoSync.isDue(playlist, now), isTrue);
    });

    test('empty source playlist is a failure, not a wipe', () async {
      final playlist = imported(songs: [song('v1')]);
      final engine = PlaylistAutoSyncEngine(
        fetchSource: (_) async => const PlaylistSyncSource(tracks: []),
        matchTrack: (source, t) async => null,
      );
      final outcome = await engine.syncOne(playlist, now: now);
      expect(outcome.success, isFalse);
      expect(outcome.updatedPlaylist, isNull);
    });

    test('hand-made playlist cannot sync', () async {
      const handmade = LocalPlaylist(id: 'h', name: 'Mine', createdAtMs: 0);
      final engine = PlaylistAutoSyncEngine(
        fetchSource: (_) async => const PlaylistSyncSource(tracks: []),
        matchTrack: (source, t) async => null,
      );
      final outcome = await engine.syncOne(handmade, now: now);
      expect(outcome.success, isFalse);
      expect(outcome.message, contains('not an imported playlist'));
    });
  });
}
