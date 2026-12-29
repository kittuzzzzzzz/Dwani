import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/services/listen_together.dart';
import 'package:flutter_test/flutter_test.dart';

SongItem song(String id, {int? duration = 180, String? title}) => SongItem(
  videoId: id,
  title: title ?? 'Song $id',
  artists: [ArtistRef(name: 'Artist $id')],
  album: const AlbumRef(name: 'Album'),
  durationSeconds: duration,
  thumbnailUrl: 'https://example.com/$id.jpg',
);

void main() {
  const now = 1700000000000;

  group('ListenTogetherCodec', () {
    test('round-trips queue, index, position and playing state', () {
      final session = ListenTogetherCodec.snapshot(
        queue: [song('a'), song('b'), song('c')],
        currentIndex: 1,
        position: const Duration(seconds: 42),
        isPlaying: true,
        nowMs: now,
      )!;
      final decoded = ListenTogetherCodec.decode(
        ListenTogetherCodec.encode(session),
        nowMs: now,
      );
      expect(decoded.queue.map((s) => s.videoId), ['a', 'b', 'c']);
      expect(decoded.currentIndex, 1);
      expect(decoded.currentSong.title, 'Song b');
      expect(decoded.currentSong.artistText, 'Artist b');
      expect(decoded.currentSong.durationSeconds, 180);
      expect(decoded.positionMs, 42000);
      expect(decoded.isPlaying, isTrue);
      expect(decoded.createdAtMs, now);
      expect(decoded.wasTrimmed, isFalse);
    });

    test('decodes link and pasted share text', () {
      final session = ListenTogetherCodec.snapshot(
        queue: [song('x')],
        currentIndex: 0,
        position: Duration.zero,
        isPlaying: false,
        nowMs: now,
      )!;
      final code = ListenTogetherCodec.encode(session);
      expect(
        ListenTogetherCodec.decode(
          ListenTogetherCodec.shareLink(code),
          nowMs: now,
        ).currentSong.videoId,
        'x',
      );
      expect(
        ListenTogetherCodec.decode(
          ListenTogetherCodec.shareText(session, code),
          nowMs: now,
        ).currentSong.videoId,
        'x',
      );
    });

    test('rejects garbage, truncated and tampered codes', () {
      expect(
        () => ListenTogetherCodec.decode('hello world', nowMs: now),
        throwsFormatException,
      );
      final session = ListenTogetherCodec.snapshot(
        queue: [song('x')],
        currentIndex: 0,
        position: Duration.zero,
        isPlaying: true,
        nowMs: now,
      )!;
      final code = ListenTogetherCodec.encode(session);
      expect(
        () => ListenTogetherCodec.decode(
          code.substring(0, code.length - 12),
          nowMs: now,
        ),
        throwsFormatException,
      );
      final tampered = code.replaceRange(12, 13, code[12] == 'A' ? 'B' : 'A');
      expect(
        () => ListenTogetherCodec.decode(tampered, nowMs: now),
        throwsFormatException,
      );
    });

    test('rejects future timestamps', () {
      final session = ListenTogetherCodec.snapshot(
        queue: [song('x')],
        currentIndex: 0,
        position: Duration.zero,
        isPlaying: true,
        nowMs: now + 60 * 60 * 1000,
      )!;
      expect(
        () => ListenTogetherCodec.decode(
          ListenTogetherCodec.encode(session),
          nowMs: now,
        ),
        throwsFormatException,
      );
    });

    test('snapshot windows long queues around the current track', () {
      final queue = [for (var i = 0; i < 200; i++) song('s$i')];
      final session = ListenTogetherCodec.snapshot(
        queue: queue,
        currentIndex: 100,
        position: Duration.zero,
        isPlaying: true,
        nowMs: now,
      )!;
      expect(session.queue.length, ListenTogetherCodec.maxShareTracks);
      expect(session.currentSong.videoId, 's100');
      expect(session.wasTrimmed, isTrue);
      expect(session.originalQueueLength, 200);
      // A few played tracks kept, most of the window is upcoming.
      expect(session.currentIndex, 5);
    });

    test('snapshot is null with nothing playing', () {
      expect(
        ListenTogetherCodec.snapshot(
          queue: const [],
          currentIndex: -1,
          position: Duration.zero,
          isPlaying: false,
          nowMs: now,
        ),
        isNull,
      );
    });

    test('encodeWithin fits QR budget keeping current track first', () {
      final queue = [
        for (var i = 0; i < 50; i++)
          song('video$i', title: 'A fairly long song title number $i here'),
      ];
      final session = ListenTogetherCodec.snapshot(
        queue: queue,
        currentIndex: 10,
        position: const Duration(seconds: 30),
        isPlaying: true,
        nowMs: now,
      )!;
      final code = ListenTogetherCodec.encodeWithin(
        session,
        ListenTogetherCodec.maxQrCodeChars,
      );
      expect(
        code.length,
        lessThanOrEqualTo(ListenTogetherCodec.maxQrCodeChars),
      );
      final decoded = ListenTogetherCodec.decode(code, nowMs: now);
      expect(decoded.currentSong.videoId, 'video10');
      expect(decoded.currentIndex, 0);
    });
  });

  group('resolveStart', () {
    ListenTogetherSession sessionAt({
      required bool playing,
      int positionMs = 60000,
      List<SongItem>? queue,
      int index = 0,
    }) => ListenTogetherSession(
      queue: queue ?? [song('a'), song('b'), song('c')],
      currentIndex: index,
      positionMs: positionMs,
      isPlaying: playing,
      createdAtMs: now,
    );

    test('paused host: guest starts exactly at host position', () {
      final start = ListenTogetherCodec.resolveStart(
        sessionAt(playing: false),
        now + 10 * 60 * 1000,
      );
      expect(start.index, 0);
      expect(start.positionMs, 60000);
      expect(start.queueEnded, isFalse);
    });

    test('playing host: elapsed time is added', () {
      final start = ListenTogetherCodec.resolveStart(
        sessionAt(playing: true),
        now + 30000,
      );
      expect(start.index, 0);
      expect(start.positionMs, 90000);
    });

    test('old code walks forward through finished tracks', () {
      // 60s into a 180s track + 200s elapsed = 80s into next track.
      final start = ListenTogetherCodec.resolveStart(
        sessionAt(playing: true),
        now + 200000,
      );
      expect(start.index, 1);
      expect(start.positionMs, 80000);
    });

    test('queue finished while code was in transit', () {
      final start = ListenTogetherCodec.resolveStart(
        sessionAt(playing: true),
        now + 60 * 60 * 1000,
      );
      expect(start.index, 2);
      expect(start.positionMs, 180000);
      expect(start.queueEnded, isTrue);
    });

    test('unknown duration stays on the track', () {
      final start = ListenTogetherCodec.resolveStart(
        sessionAt(playing: true, queue: [song('a', duration: null), song('b')]),
        now + 60 * 60 * 1000,
      );
      expect(start.index, 0);
      expect(start.queueEnded, isFalse);
    });
  });

  group('decideLanSync', () {
    final session = ListenTogetherSession(
      queue: [song('a'), song('b')],
      currentIndex: 0,
      positionMs: 60000,
      isPlaying: true,
      createdAtMs: now,
    );

    test('in step -> none', () {
      expect(
        decideLanSync(
          session: session,
          nowMs: now,
          guestCurrentVideoId: 'a',
          guestPosition: const Duration(seconds: 61),
          guestIsPlaying: true,
          guestHasQueue: true,
        ),
        LanSyncAction.none,
      );
    });

    test('drifted -> adjust', () {
      expect(
        decideLanSync(
          session: session,
          nowMs: now,
          guestCurrentVideoId: 'a',
          guestPosition: const Duration(seconds: 30),
          guestIsPlaying: true,
          guestHasQueue: true,
        ),
        LanSyncAction.adjust,
      );
    });

    test('host paused but guest playing -> adjust', () {
      final paused = ListenTogetherSession(
        queue: session.queue,
        currentIndex: 0,
        positionMs: 60000,
        isPlaying: false,
        createdAtMs: now,
      );
      expect(
        decideLanSync(
          session: paused,
          nowMs: now,
          guestCurrentVideoId: 'a',
          guestPosition: const Duration(seconds: 60),
          guestIsPlaying: true,
          guestHasQueue: true,
        ),
        LanSyncAction.adjust,
      );
    });

    test('different track -> reload', () {
      expect(
        decideLanSync(
          session: session,
          nowMs: now,
          guestCurrentVideoId: 'zzz',
          guestPosition: Duration.zero,
          guestIsPlaying: true,
          guestHasQueue: true,
        ),
        LanSyncAction.reload,
      );
      expect(
        decideLanSync(
          session: session,
          nowMs: now,
          guestCurrentVideoId: null,
          guestPosition: Duration.zero,
          guestIsPlaying: false,
          guestHasQueue: false,
        ),
        LanSyncAction.reload,
      );
    });
  });
}
