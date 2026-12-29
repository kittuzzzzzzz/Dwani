import 'dart:convert';

import '../models/music_models.dart';

/// Listen Together session codes.
///
/// There is no Spotune backend, so a session is a self-contained,
/// shareable snapshot: the host's queue, current track, playback
/// position and the wall-clock time the snapshot was taken. A guest
/// who joins loads that queue and seeks to where the host should be
/// *now* (position + elapsed time while playing). That is sync at
/// join time only — keeping two devices in step afterwards needs
/// either a fresh code from the host or the same-Wi-Fi broadcast in
/// `listen_together_lan.dart`. Nothing here pretends otherwise.
///
/// Wire format: `SPOTUNE1.<base64url(json)>.<crc32 hex>`.
/// A shareable link wraps the same code: `spotune://listen?code=…`
/// (a custom scheme, since there is no Spotune domain to host an
/// https link). Decoding accepts a bare code, the link, or a whole
/// pasted share message containing either.
class ListenTogetherSession {
  final List<SongItem> queue;
  final int currentIndex;

  /// Host playback position within [currentSong] at [createdAtMs].
  final int positionMs;
  final bool isPlaying;
  final int createdAtMs;

  /// How many tracks the host's queue had before windowing for size
  /// (equal to `queue.length` when nothing was trimmed).
  final int originalQueueLength;

  const ListenTogetherSession({
    required this.queue,
    required this.currentIndex,
    required this.positionMs,
    required this.isPlaying,
    required this.createdAtMs,
    int? originalQueueLength,
  }) : originalQueueLength = originalQueueLength ?? queue.length;

  SongItem get currentSong => queue[currentIndex];
  bool get wasTrimmed => originalQueueLength > queue.length;
}

/// Where a guest should start when joining [session] at [nowMs].
class ListenTogetherStart {
  final int index;
  final int positionMs;

  /// True when the host's queue has (by the clock) already finished;
  /// the guest lands paused at the end of the last track.
  final bool queueEnded;

  const ListenTogetherStart({
    required this.index,
    required this.positionMs,
    required this.queueEnded,
  });
}

class ListenTogetherCodec {
  ListenTogetherCodec._();

  static const String codePrefix = 'SPOTUNE1.';
  static const String linkScheme = 'spotune://listen?code=';

  /// Full share code: at most this many tracks (windowed around the
  /// current track, favouring upcoming songs).
  static const int maxShareTracks = 50;

  /// QR codes get unreadable/unscannable when dense; keep the QR
  /// payload comfortably inside version-40 capacity.
  static const int maxQrCodeChars = 1800;

  /// Same-Wi-Fi UDP broadcast payload budget (avoid fragmentation).
  static const int maxLanCodeChars = 1200;

  static const int _maxDecodedTracks = 100;
  static const int _maxCodeChars = 65536;

  /// Builds a session snapshot from the host's player state.
  /// Returns null when there is nothing playing to share.
  static ListenTogetherSession? snapshot({
    required List<SongItem> queue,
    required int currentIndex,
    required Duration position,
    required bool isPlaying,
    required int nowMs,
    int maxTracks = maxShareTracks,
  }) {
    if (queue.isEmpty || currentIndex < 0 || currentIndex >= queue.length) {
      return null;
    }
    var start = 0;
    var tracks = queue;
    var index = currentIndex;
    if (queue.length > maxTracks) {
      // Keep a few already-played tracks, favour what's coming next.
      start = (currentIndex - 5).clamp(0, queue.length - maxTracks);
      tracks = queue.sublist(start, start + maxTracks);
      index = currentIndex - start;
    }
    return ListenTogetherSession(
      queue: List.unmodifiable(tracks),
      currentIndex: index,
      positionMs: position.inMilliseconds.clamp(0, 24 * 60 * 60 * 1000),
      isPlaying: isPlaying,
      createdAtMs: nowMs,
      originalQueueLength: queue.length,
    );
  }

  static String encode(ListenTogetherSession session) {
    final payload = <String, dynamic>{
      'v': 1,
      't': session.createdAtMs,
      'i': session.currentIndex,
      'p': session.positionMs,
      'pl': session.isPlaying ? 1 : 0,
      'n': session.originalQueueLength,
      'q': [
        for (final s in session.queue)
          <String, dynamic>{
            'i': s.videoId,
            't': _clip(s.title, 120),
            'a': _clip(s.artistText, 80),
            if (s.durationSeconds != null && s.durationSeconds! > 0)
              'd': s.durationSeconds,
            if (s.album != null && s.album!.name.isNotEmpty)
              'al': _clip(s.album!.name, 80),
          },
      ],
    };
    // Padding stripped: '=' would break the link and the extractor.
    final body = base64Url
        .encode(utf8.encode(jsonEncode(payload)))
        .replaceAll('=', '');
    return '$codePrefix$body.${_crc32Hex(body)}';
  }

  /// Encodes a size-budgeted variant (QR / LAN): shrinks the queue
  /// window — current track first, then upcoming — until the code
  /// fits [maxChars]. The current track is always included, even if
  /// a single very long title still busts the budget.
  static String encodeWithin(ListenTogetherSession session, int maxChars) {
    var code = encode(session);
    if (code.length <= maxChars) return code;
    // Window: [current .. current+keep) — upcoming matter most.
    for (
      var keep = session.queue.length - session.currentIndex - 1;
      keep >= 1;
      keep--
    ) {
      final window = ListenTogetherSession(
        queue: session.queue.sublist(
          session.currentIndex,
          session.currentIndex + keep,
        ),
        currentIndex: 0,
        positionMs: session.positionMs,
        isPlaying: session.isPlaying,
        createdAtMs: session.createdAtMs,
        originalQueueLength: session.originalQueueLength,
      );
      code = encode(window);
      if (code.length <= maxChars) return code;
    }
    return code; // single current track; best possible
  }

  static String shareLink(String code) => '$linkScheme$code';

  static String shareText(ListenTogetherSession session, String code) {
    final song = session.currentSong;
    return 'Listen with me on Spotune: ${song.title} — ${song.artistText}\n'
        'Open Spotune → Library → Listen Together → Join, and paste this:\n'
        '${shareLink(code)}';
  }

  /// Extracts a code from a bare code, a `spotune://listen` link, or
  /// arbitrary pasted text containing one. Null when none is present.
  static String? extractCode(String input) {
    final match = RegExp(r'SPOTUNE1\.[A-Za-z0-9_-]+\.[0-9a-fA-F]{8}')
        .firstMatch(input.trim());
    return match?.group(0);
  }

  /// Decodes and validates a code/link/pasted message.
  /// Throws [FormatException] with a user-readable reason.
  static ListenTogetherSession decode(String input, {int? nowMs}) {
    final code = extractCode(input);
    if (code == null) {
      throw const FormatException(
        'That does not look like a Spotune Listen Together code.',
      );
    }
    if (code.length > _maxCodeChars) {
      throw const FormatException('That code is too large to be valid.');
    }
    final parts = code.split('.');
    final body = parts[1];
    if (_crc32Hex(body) != parts[2].toLowerCase()) {
      throw const FormatException(
        'That code looks incomplete or damaged — ask the host to '
        'share a fresh one.',
      );
    }
    final Object? decoded;
    try {
      final padded = body.padRight((body.length + 3) ~/ 4 * 4, '=');
      decoded = jsonDecode(utf8.decode(base64Url.decode(padded)));
    } catch (_) {
      throw const FormatException('That code could not be read.');
    }
    if (decoded is! Map<String, dynamic> || decoded['v'] != 1) {
      throw const FormatException(
        'That code was made by a newer version of Spotune.',
      );
    }
    final rawQueue = decoded['q'];
    if (rawQueue is! List || rawQueue.isEmpty) {
      throw const FormatException('That session has no songs in it.');
    }
    if (rawQueue.length > _maxDecodedTracks) {
      throw const FormatException('That session queue is too large.');
    }
    final queue = <SongItem>[];
    for (final entry in rawQueue) {
      if (entry is! Map) continue;
      final id = entry['i'];
      if (id is! String || id.isEmpty || id.length > 64) continue;
      final title = entry['t'];
      final artist = entry['a'];
      final album = entry['al'];
      final duration = entry['d'];
      queue.add(
        SongItem(
          videoId: id,
          title: title is String && title.isNotEmpty ? title : 'Untitled',
          artists: [
            ArtistRef(
              name: artist is String && artist.isNotEmpty
                  ? artist
                  : 'Unknown Artist',
            ),
          ],
          album: album is String && album.isNotEmpty
              ? AlbumRef(name: album)
              : null,
          durationSeconds: duration is num && duration > 0
              ? duration.toInt()
              : null,
          // Thumbnails are omitted from the code to keep QRs small;
          // YouTube ids rebuild theirs, others show the placeholder.
          thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
        ),
      );
    }
    if (queue.isEmpty) {
      throw const FormatException('That session has no playable songs.');
    }
    final rawIndex = decoded['i'];
    final index = rawIndex is num ? rawIndex.toInt() : 0;
    if (index < 0 || index >= queue.length) {
      throw const FormatException('That session code is damaged.');
    }
    final rawCreated = decoded['t'];
    final createdAtMs = rawCreated is num ? rawCreated.toInt() : 0;
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (createdAtMs <= 0 || createdAtMs > now + 5 * 60 * 1000) {
      throw const FormatException(
        'That code has an invalid timestamp — ask for a fresh one.',
      );
    }
    final rawPos = decoded['p'];
    final rawTotal = decoded['n'];
    return ListenTogetherSession(
      queue: List.unmodifiable(queue),
      currentIndex: index,
      positionMs: rawPos is num
          ? rawPos.toInt().clamp(0, 24 * 60 * 60 * 1000)
          : 0,
      isPlaying: decoded['pl'] == 1,
      createdAtMs: createdAtMs,
      originalQueueLength: rawTotal is num && rawTotal >= queue.length
          ? rawTotal.toInt()
          : queue.length,
    );
  }

  /// Where the host should be at [nowMs], walking forward through
  /// tracks with known durations when the snapshot is old. When a
  /// duration is unknown we cannot know if the host moved on, so we
  /// stay on that track (clamped to its end if that becomes known).
  static ListenTogetherStart resolveStart(
    ListenTogetherSession session,
    int nowMs,
  ) {
    var index = session.currentIndex;
    var positionMs = session.positionMs;
    if (session.isPlaying && nowMs > session.createdAtMs) {
      positionMs += nowMs - session.createdAtMs;
    }
    while (true) {
      final durationSec = session.queue[index].durationSeconds;
      if (durationSec == null || durationSec <= 0) {
        return ListenTogetherStart(
          index: index,
          positionMs: positionMs,
          queueEnded: false,
        );
      }
      final durationMs = durationSec * 1000;
      if (positionMs < durationMs) {
        return ListenTogetherStart(
          index: index,
          positionMs: positionMs,
          queueEnded: false,
        );
      }
      if (index >= session.queue.length - 1) {
        return ListenTogetherStart(
          index: index,
          positionMs: durationMs,
          queueEnded: true,
        );
      }
      positionMs -= durationMs;
      index++;
    }
  }

  static String _clip(String value, int max) =>
      value.length <= max ? value : value.substring(0, max);

  /// CRC-32 (IEEE) of the base64 body — catches truncated pastes and
  /// OCR/scan damage. Not a security signature; codes are not secret.
  static String _crc32Hex(String body) {
    var crc = 0xFFFFFFFF;
    for (final byte in utf8.encode(body)) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
      }
    }
    return (crc ^ 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  }
}

/// What a same-Wi-Fi guest should do with a fresh host broadcast.
enum LanSyncAction {
  /// Already in step; do nothing.
  none,

  /// Same track, small drift or play/pause change: seek/toggle only.
  adjust,

  /// Different track or queue: load the host queue at the host spot.
  reload,
}

/// Pure decision for LAN re-sync, kept separate from the socket code
/// so it is unit-testable.
LanSyncAction decideLanSync({
  required ListenTogetherSession session,
  required int nowMs,
  required String? guestCurrentVideoId,
  required Duration guestPosition,
  required bool guestIsPlaying,
  required bool guestHasQueue,
  Duration driftTolerance = const Duration(milliseconds: 2500),
}) {
  final start = ListenTogetherCodec.resolveStart(session, nowMs);
  final hostSong = session.queue[start.index];
  if (!guestHasQueue || guestCurrentVideoId != hostSong.videoId) {
    return LanSyncAction.reload;
  }
  final driftMs = (guestPosition.inMilliseconds - start.positionMs).abs();
  if (driftMs > driftTolerance.inMilliseconds ||
      guestIsPlaying != (session.isPlaying && !start.queueEnded)) {
    return LanSyncAction.adjust;
  }
  return LanSyncAction.none;
}
