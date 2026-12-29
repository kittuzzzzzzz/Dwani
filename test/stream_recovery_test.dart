import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/stream_recovery.dart';
import 'package:dwani_music/services/ytmusic_service.dart';

SongItem _song(String id, String title) => SongItem(
      videoId: id,
      title: title,
      artists: const [ArtistRef(name: 'ARJN')],
      durationSeconds: 210,
      thumbnailUrl: '',
    );

void main() {
  group('StreamRecoveryPolicy.classify', () {
    test('expired / 403 / 410', () {
      expect(StreamRecoveryPolicy.classify('HTTP 403 Forbidden'),
          StreamFailureKind.expired);
      expect(StreamRecoveryPolicy.classify('410 Gone'),
          StreamFailureKind.expired);
    });
    test('network', () {
      expect(StreamRecoveryPolicy.classify('SocketException: failed'),
          StreamFailureKind.network);
      expect(StreamRecoveryPolicy.classify('TimeoutException'),
          StreamFailureKind.network);
    });
    test('unplayable', () {
      expect(
          StreamRecoveryPolicy.classify(
              'No playable audio stream found for abc'),
          StreamFailureKind.unplayable);
      expect(StreamRecoveryPolicy.classify('Sign in to confirm your age'),
          StreamFailureKind.unplayable);
    });
    test('offline wins, unknown otherwise', () {
      expect(StreamRecoveryPolicy.classify('403', offline: true),
          StreamFailureKind.offline);
      expect(StreamRecoveryPolicy.classify('weird'),
          StreamFailureKind.unknown);
      expect(StreamRecoveryPolicy.classify(null), StreamFailureKind.unknown);
    });
  });

  group('messages and auto-skip policy', () {
    test('distinct messages per kind', () {
      expect(
        StreamRecoveryPolicy.failureMessage(
            'KALYANI (Remix)', StreamFailureKind.unknown),
        'Unable to stream "KALYANI (Remix)". Tap retry or skip.',
      );
      expect(
        StreamRecoveryPolicy.failureMessage(
            'X', StreamFailureKind.network),
        contains('Network problem'),
      );
      expect(
        StreamRecoveryPolicy.failureMessage(
            'X', StreamFailureKind.unplayable),
        contains('not available'),
      );
      expect(
        StreamRecoveryPolicy.failureMessage('X', StreamFailureKind.unknown,
            autoSkipping: true),
        contains('Skipping to the next song'),
      );
    });

    test('auto-skip cap and guards', () {
      bool skip({
        bool hasNext = true,
        int failures = 0,
        bool wants = true,
        bool sleep = false,
        StreamFailureKind kind = StreamFailureKind.unplayable,
      }) =>
          StreamRecoveryPolicy.shouldAutoSkip(
            hasNext: hasNext,
            consecutiveFailures: failures,
            wantsPlayback: wants,
            sleepEndOfSong: sleep,
            kind: kind,
          );
      expect(skip(), isTrue);
      expect(skip(hasNext: false), isFalse);
      expect(skip(wants: false), isFalse);
      expect(skip(sleep: true), isFalse);
      expect(skip(kind: StreamFailureKind.offline), isFalse);
      expect(
          skip(failures: StreamRecoveryPolicy.maxConsecutiveAutoSkips - 1),
          isTrue);
      expect(skip(failures: StreamRecoveryPolicy.maxConsecutiveAutoSkips),
          isFalse);
    });

    test('resume position only when meaningfully into the track', () {
      expect(
          StreamRecoveryPolicy.resumePosition(
              const Duration(seconds: 2), const Duration(minutes: 3)),
          Duration.zero);
      expect(
          StreamRecoveryPolicy.resumePosition(
              const Duration(seconds: 65), const Duration(minutes: 3)),
          const Duration(seconds: 65));
      expect(
          StreamRecoveryPolicy.resumePosition(
              const Duration(minutes: 2, seconds: 58),
              const Duration(minutes: 3)),
          Duration.zero);
    });

    test('redacts signed urls from logs', () {
      final out = StreamRecoveryPolicy.redactForLog(
          'failed https://rr1---sn.googlevideo.com/videoplayback?expire=1&sig=secret');
      expect(out, isNot(contains('sig=')));
      expect(out, contains('<url>'));
    });
  });

  group('pickAlternateCandidate', () {
    test('picks same song, different upload', () {
      final song = _song('orig', 'KALYANI (Remix)');
      final pick = StreamRecoveryPolicy.pickAlternateCandidate(
        song,
        [
          _song('orig', 'KALYANI (Remix)'),
          _song('alt1', 'KALYANI (Remix)'),
          _song('other', 'Totally Different Song'),
        ],
        triedVideoIds: const {},
      );
      expect(pick?.videoId, 'alt1');
    });

    test('rejects tried ids and weak matches', () {
      final song = _song('orig', 'KALYANI (Remix)');
      expect(
        StreamRecoveryPolicy.pickAlternateCandidate(
          song,
          [_song('alt1', 'KALYANI (Remix)')],
          triedVideoIds: const {'alt1'},
        ),
        isNull,
      );
      expect(
        StreamRecoveryPolicy.pickAlternateCandidate(
          song,
          [_song('x', 'Unrelated Track Name')],
          triedVideoIds: const {},
        ),
        isNull,
      );
    });
  });

  group('provider recovery', () {
    late DwaniPlayerProvider player;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      AudioPlayer.preparationTimeout = const Duration(milliseconds: 50);
      const apGlobal = MethodChannel('xyz.luan/audioplayers.global');
      const apMain = MethodChannel('xyz.luan/audioplayers');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(apGlobal, (_) async => null);
      messenger.setMockMethodCallHandler(apMain, (call) async {
        final args = call.arguments as Map<Object?, Object?>?;
        final playerId = args?['playerId'] as String?;
        if (call.method == 'setSourceUrl') {
          final url = args?['url'] as String? ?? '';
          if (url.contains('bad')) {
            throw PlatformException(
                code: '403', message: 'HTTP 403 Forbidden');
          }
          if (playerId != null) {
            Future<void>.microtask(() {
              messenger.handlePlatformMessage(
                'xyz.luan/audioplayers/events/$playerId',
                const StandardMethodCodec().encodeSuccessEnvelope(
                  <String, Object?>{
                    'event': 'audio.onPrepared',
                    'value': true,
                  },
                ),
                (_) {},
              );
            });
          }
        } else if (call.method == 'getCurrentPosition' ||
            call.method == 'getDuration') {
          return 0;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(apGlobal, null);
        messenger.setMockMethodCallHandler(apMain, null);
        debugDefaultTargetPlatformOverride = null;
      });
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      player = DwaniPlayerProvider(library: library, settings: settings);
    });

    test('resolver failure recovers via alternate upload', () async {
      final resolvedIds = <String>[];
      player.debugStreamResolver = (
        vid, {
        required quality,
        required forceRefresh,
        required excludeClients,
      }) async {
        resolvedIds.add(vid);
        if (vid == 'orig') {
          throw Exception('No playable audio stream found for orig');
        }
        return const AudioStreamInfo(
          url: 'https://example.com/good.m4a',
          headers: {},
          mimeType: 'audio/mp4',
          clientTag: 'ANDROID_SDKLESS',
        );
      };
      player.debugAlternateFinder = (song, tried) async =>
          _song('alt1', song.title);

      await player.playSong(_song('orig', 'KALYANI (Remix)'),
          autoFetchRadio: false);
      expect(resolvedIds, ['orig', 'alt1']);
      expect(player.errorMessage, isNull);
      expect(player.currentSong?.videoId, 'orig');
      player.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });

    test('unplayable track auto-skips to next in queue', () async {
      player.debugAutoSkipDelay = const Duration(milliseconds: 30);
      player.debugStreamResolver = (
        vid, {
        required quality,
        required forceRefresh,
        required excludeClients,
      }) async {
        if (vid == 'bad1') {
          throw Exception('No playable audio stream found for bad1');
        }
        return const AudioStreamInfo(
          url: 'https://example.com/good.m4a',
          headers: {},
          mimeType: 'audio/mp4',
          clientTag: 'ANDROID_SDKLESS',
        );
      };
      player.debugAlternateFinder = (song, tried) async => null;

      await player.playCollection(
        [_song('bad1', 'Broken Song'), _song('good1', 'Good Song')],
        startIndex: 0,
      );
      // Recovery retries are bounded, then the auto-skip timer fires.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(player.currentSong?.videoId, 'good1');
      expect(player.errorMessage, isNull);
      player.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });

    test('last track failure stays with honest message', () async {
      player.debugStreamResolver = (
        vid, {
        required quality,
        required forceRefresh,
        required excludeClients,
      }) async =>
          throw Exception('No playable audio stream found for $vid');
      player.debugAlternateFinder = (song, tried) async => null;

      await player.playSong(_song('only', 'KALYANI (Remix)'),
          autoFetchRadio: false);
      expect(player.currentSong?.videoId, 'only');
      expect(player.errorMessage, contains('not available to stream'));
      expect(player.isLoading, isFalse);
      player.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
  });
}
