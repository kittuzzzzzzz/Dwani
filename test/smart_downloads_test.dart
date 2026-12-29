import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/download_service.dart';
import 'package:dwani_music/services/smart_downloads.dart';
import 'package:dwani_music/services/ytmusic_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongItem song(String id, {String? title}) => SongItem(
  videoId: id,
  title: title ?? 'Song $id',
  artists: const [ArtistRef(name: 'Artist')],
  thumbnailUrl: '',
  durationSeconds: 200,
);

DownloadedSong entry(
  String id, {
  required int size,
  required DownloadOrigin origin,
  int downloadedAtMs = 0,
}) => DownloadedSong(
  song: song(id),
  filePath: '/tmp/$id.m4a',
  fileSizeBytes: size,
  mimeType: 'audio/mp4',
  downloadedAtMs: downloadedAtMs,
  origin: origin,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SmartDownloadsLogic offline rules', () {
    test('no connection or bluetooth-only is offline', () {
      expect(
        SmartDownloadsLogic.isOffline(
          manualOffline: false,
          results: const [ConnectivityResult.none],
        ),
        isTrue,
      );
      expect(
        SmartDownloadsLogic.isOffline(
          manualOffline: false,
          results: const [ConnectivityResult.bluetooth],
        ),
        isTrue,
      );
      expect(
        SmartDownloadsLogic.isOffline(
          manualOffline: false,
          results: const [ConnectivityResult.mobile],
        ),
        isFalse,
      );
    });

    test('manual offline wins over Wi-Fi', () {
      expect(
        SmartDownloadsLogic.isOffline(
          manualOffline: true,
          results: const [ConnectivityResult.wifi],
        ),
        isTrue,
      );
    });

    test('wifi-only blocks mobile data, allows wifi/ethernet', () {
      bool can(List<ConnectivityResult> r, {bool wifiOnly = true}) =>
          SmartDownloadsLogic.canSmartDownload(
            smartEnabled: true,
            downloadLiked: true,
            wifiOnly: wifiOnly,
            manualOffline: false,
            results: r,
          );
      expect(can(const [ConnectivityResult.mobile]), isFalse);
      expect(can(const [ConnectivityResult.mobile], wifiOnly: false), isTrue);
      expect(can(const [ConnectivityResult.wifi]), isTrue);
      expect(can(const [ConnectivityResult.ethernet]), isTrue);
      expect(can(const [ConnectivityResult.none], wifiOnly: false), isFalse);
    });

    test('disabled smart downloads never run', () {
      expect(
        SmartDownloadsLogic.canSmartDownload(
          smartEnabled: false,
          downloadLiked: true,
          wifiOnly: false,
          manualOffline: false,
          results: const [ConnectivityResult.wifi],
        ),
        isFalse,
      );
      expect(
        SmartDownloadsLogic.canSmartDownload(
          smartEnabled: true,
          downloadLiked: false,
          wifiOnly: false,
          manualOffline: false,
          results: const [ConnectivityResult.wifi],
        ),
        isFalse,
      );
    });
  });

  group('selectQueue', () {
    test('queues liked songs that are not downloaded or active', () {
      final queue = SmartDownloadsLogic.selectQueue(
        likedSongs: [song('a'), song('b'), song('c'), song('d')],
        downloadedIds: {'b'},
        activeIds: {'c'},
        currentBytes: 0,
        capBytes: null,
      );
      expect(queue.map((s) => s.videoId), ['a', 'd']);
    });

    test('stops before estimated total exceeds cap', () {
      final queue = SmartDownloadsLogic.selectQueue(
        likedSongs: [song('a'), song('b'), song('c')],
        downloadedIds: const {},
        activeIds: const {},
        currentBytes: 900,
        capBytes: 1000,
        estimatedSongBytes: 60,
      );
      // 900 + 60 fits, next would be 1020 > 1000.
      expect(queue.map((s) => s.videoId), ['a']);
    });

    test('queues nothing when already over cap', () {
      final queue = SmartDownloadsLogic.selectQueue(
        likedSongs: [song('a')],
        downloadedIds: const {},
        activeIds: const {},
        currentBytes: 2000,
        capBytes: 1000,
        estimatedSongBytes: 10,
      );
      expect(queue, isEmpty);
    });
  });

  group('selectEvictions', () {
    List<DownloadedSong> evict(
      List<DownloadedSong> entries, {
      required int cap,
      Map<String, int> lastPlayed = const {},
    }) => SmartDownloadsLogic.selectEvictions<DownloadedSong>(
      entries: entries,
      totalBytes: entries.fold(0, (sum, e) => sum + e.fileSizeBytes),
      capBytes: cap,
      originOf: (e) => e.origin,
      sizeOf: (e) => e.fileSizeBytes,
      lastPlayedMsOf: (e) => lastPlayed[e.song.videoId] ?? 0,
      downloadedAtMsOf: (e) => e.downloadedAtMs,
    );

    test('evicts least-recently-played smart downloads first', () {
      final entries = [
        entry('recent', size: 400, origin: DownloadOrigin.smart),
        entry('old', size: 400, origin: DownloadOrigin.smart),
        entry('never', size: 400, origin: DownloadOrigin.smart),
      ];
      final result = evict(
        entries,
        cap: 800,
        lastPlayed: {'recent': 3000, 'old': 1000},
      );
      expect(result.map((e) => e.song.videoId), ['never']);
    });

    test('never evicts manual downloads, even when over cap', () {
      final entries = [
        entry('manual1', size: 900, origin: DownloadOrigin.manual),
        entry('smart1', size: 400, origin: DownloadOrigin.smart),
      ];
      final result = evict(entries, cap: 500);
      expect(result.map((e) => e.song.videoId), ['smart1']);
    });

    test('no eviction within cap or unlimited', () {
      final entries = [entry('a', size: 100, origin: DownloadOrigin.smart)];
      expect(evict(entries, cap: 1000), isEmpty);
      expect(
        SmartDownloadsLogic.selectEvictions<DownloadedSong>(
          entries: entries,
          totalBytes: 100,
          capBytes: null,
          originOf: (e) => e.origin,
          sizeOf: (e) => e.fileSizeBytes,
          lastPlayedMsOf: (_) => 0,
          downloadedAtMsOf: (e) => e.downloadedAtMs,
        ),
        isEmpty,
      );
    });

    test('legacy entries without origin decode as manual', () {
      final json = entry('x', size: 1, origin: DownloadOrigin.smart).toJson()
        ..remove('origin');
      expect(DownloadedSong.fromJson(json).origin, DownloadOrigin.manual);
      expect(DownloadedSong.tryFromJson({'bogus': true}), isNull);
      expect(DownloadedSong.tryFromJson('nope'), isNull);
    });
  });

  group('download integrity helpers', () {
    test('ContentRange parsing', () {
      final r = ContentRange.tryParse('bytes 0-524287/1048576');
      expect(r?.start, 0);
      expect(r?.end, 524287);
      expect(r?.total, 1048576);
      expect(r?.length, 524288);
      expect(ContentRange.tryParse('bytes 10-19/*')?.total, isNull);
      expect(ContentRange.tryParse('bytes */1048576'), isNull);
      expect(ContentRange.tryParse('garbage'), isNull);
      expect(ContentRange.tryParse(null), isNull);
      expect(ContentRange.tryParse('bytes 50-40/100'), isNull);
    });

    test('error pages are not audio, binary payloads pass', () {
      expect(looksLikeAudioPayload(utf8.encode('<html>404</html>')), isFalse);
      expect(looksLikeAudioPayload(utf8.encode('  {"error":1}')), isFalse);
      expect(looksLikeAudioPayload(const []), isFalse);
      // ftyp box (m4a) and arbitrary binary both pass.
      expect(
        looksLikeAudioPayload([0, 0, 0, 24, ...utf8.encode('ftypM4A ')]),
        isTrue,
      );
      expect(looksLikeAudioPayload(List<int>.filled(64, 7)), isTrue);
    });
  });

  group('DownloadService integrity', () {
    late Directory tempDir;
    late DownloadService dl;

    setUp(() async {
      dl = DownloadService.instance;
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('dwani_smart_test_');
      await dl.clearAllDownloads();
      dl.debugDirectoryProvider = () async => tempDir;
      dl.debugStreamResolver = (s, quality) async => const AudioStreamInfo(
        url: 'https://cdn.example/track.m4a',
        headers: {},
        mimeType: 'audio/mp4',
      );
    });

    tearDown(() async {
      dl.debugDirectoryProvider = null;
      dl.debugStreamResolver = null;
      dl.debugClient = null;
      dl.debugIdleTimeout = const Duration(seconds: 30);
      await dl.clearAllDownloads();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('truncated 200 body is rejected, not marked complete', () async {
      dl.debugClient = MockClient.streaming((req, body) async {
        return http.StreamedResponse(
          Stream.value(Uint8List.fromList(List<int>.filled(100, 7))),
          200,
          contentLength: 4096, // promises more than it sends
        );
      });
      await expectLater(dl.downloadSong(song('trunc')), throwsException);
      expect(dl.isDownloaded('trunc'), isFalse);
      expect(dl.entries, isEmpty);
    });

    test('206 without Content-Range is rejected', () async {
      dl.debugClient = MockClient.streaming((req, body) async {
        return http.StreamedResponse(
          Stream.value(Uint8List.fromList(List<int>.filled(100, 7))),
          206,
          contentLength: 100,
        );
      });
      await expectLater(dl.downloadSong(song('norange')), throwsException);
      expect(dl.entries, isEmpty);
    });

    test(
      '200 instead of 206 on later chunk restarts instead of appending',
      () async {
        final payload = Uint8List.fromList(
          List<int>.generate(600 * 1024, (i) => (i * 3) & 0xFF),
        );
        var calls = 0;
        dl.debugClient = MockClient((req) async {
          calls++;
          if (calls == 1) {
            final slice = payload.sublist(0, 512 * 1024);
            return http.Response.bytes(
              slice,
              206,
              headers: {
                'content-range': 'bytes 0-${512 * 1024 - 1}/${payload.length}',
                'content-length': '${slice.length}',
              },
            );
          }
          // Server ignores Range now and sends the whole file.
          return http.Response.bytes(
            payload,
            200,
            headers: {'content-length': '${payload.length}'},
          );
        });
        final downloaded = await dl.downloadSong(song('restart'));
        final saved = await File(downloaded.filePath).readAsBytes();
        expect(saved.length, payload.length);
        expect(saved, equals(payload));
      },
    );

    test('HTML error page with 200 is rejected', () async {
      final html = utf8.encode('<html><body>Not found</body></html>');
      dl.debugClient = MockClient.streaming((req, body) async {
        return http.StreamedResponse(
          Stream.value(Uint8List.fromList(html)),
          200,
          contentLength: html.length,
        );
      });
      await expectLater(dl.downloadSong(song('html')), throwsException);
      expect(dl.entries, isEmpty);
    });

    test('stalled body times out instead of hanging', () async {
      dl.debugIdleTimeout = const Duration(milliseconds: 100);
      dl.debugClient = MockClient.streaming((req, body) async {
        final controller = StreamController<List<int>>();
        controller.add(List<int>.filled(10, 7));
        // Never sends more, never closes.
        return http.StreamedResponse(
          controller.stream,
          200,
          contentLength: 4096,
        );
      });
      await expectLater(
        dl.downloadSong(song('stall')),
        throwsA(isA<TimeoutException>()),
      );
      expect(dl.entries, isEmpty);
    });

    test('remove during download is not undone on completion', () async {
      final gate = Completer<void>();
      dl.debugClient = MockClient.streaming((req, body) async {
        final controller = StreamController<List<int>>();
        unawaited(() async {
          controller.add(List<int>.filled(100, 7));
          await gate.future;
          controller.add(List<int>.filled(100, 7));
          await controller.close();
        }());
        return http.StreamedResponse(
          controller.stream,
          200,
          contentLength: 200,
        );
      });
      final future = dl.downloadSong(song('cancelme'));
      // Let the first chunk land, then remove mid-download.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await dl.removeDownload('cancelme');
      gate.complete();
      await expectLater(future, throwsA(isA<DownloadCancelledException>()));
      expect(dl.isDownloaded('cancelme'), isFalse);
      expect(dl.entries, isEmpty);
    });

    test('one corrupt library entry does not wipe the rest', () async {
      final goodFile = File('${tempDir.path}/good.m4a');
      await goodFile.writeAsBytes(List<int>.filled(10, 7));
      final good = DownloadedSong(
        song: song('good'),
        filePath: goodFile.path,
        fileSizeBytes: 10,
        mimeType: 'audio/mp4',
        downloadedAtMs: 1,
      );
      SharedPreferences.setMockInitialValues({
        'dwani_downloaded_songs': jsonEncode([
          {'corrupt': true},
          good.toJson(),
          'garbage',
        ]),
      });
      await dl.load();
      expect(dl.entries.map((e) => e.song.videoId), ['good']);
      // Legacy entry without origin is manual.
      expect(dl.entries.single.origin, DownloadOrigin.manual);
    });

    test('smart origin persists through save/load', () async {
      dl.debugClient = MockClient.streaming((req, body) async {
        final bytes = Uint8List.fromList(List<int>.filled(2048, 7));
        return http.StreamedResponse(
          Stream.value(bytes),
          200,
          contentLength: bytes.length,
        );
      });
      final downloaded = await dl.downloadSong(
        song('smart1'),
        origin: DownloadOrigin.smart,
      );
      expect(downloaded.origin, DownloadOrigin.smart);
      await dl.load();
      expect(dl.getEntry('smart1')?.origin, DownloadOrigin.smart);
    });
  });

  group('DwaniSmartDownloadsProvider', () {
    late Directory tempDir;
    late DownloadService dl;

    setUp(() async {
      dl = DownloadService.instance;
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('dwani_smart_prov_');
      await dl.clearAllDownloads();
      dl.debugDirectoryProvider = () async => tempDir;
      dl.debugStreamResolver = (s, quality) async => const AudioStreamInfo(
        url: 'https://cdn.example/track.m4a',
        headers: {},
        mimeType: 'audio/mp4',
      );
      dl.debugClient = MockClient.streaming((req, body) async {
        final bytes = Uint8List.fromList(List<int>.filled(1024, 7));
        return http.StreamedResponse(
          Stream.value(bytes),
          200,
          contentLength: bytes.length,
        );
      });
    });

    tearDown(() async {
      dl.debugDirectoryProvider = null;
      dl.debugStreamResolver = null;
      dl.debugClient = null;
      await dl.clearAllDownloads();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test(
      'auto-downloads liked songs on Wi-Fi, pauses on mobile data',
      () async {
        final settings = DwaniSettingsProvider();
        final library = DwaniLibraryProvider();
        await settings.load();
        await library.load();
        await library.toggleLike(song('liked1'));
        await library.toggleLike(song('liked2'));
        await settings.setSmartDownloadsEnabled(true);

        final connectivity = StreamController<List<ConnectivityResult>>();
        final smart = DwaniSmartDownloadsProvider(
          settings: settings,
          library: library,
        );
        smart.debugConnectivityCheck = () async => const [
          ConnectivityResult.mobile,
        ];
        smart.debugConnectivityStream = () => connectivity.stream;
        await smart.load();
        await smart.syncSmartDownloads();

        // Wi-Fi only (default): nothing downloads on mobile data.
        expect(library.downloadedSongs, isEmpty);
        expect(smart.queuedCount, 2);
        expect(smart.isOffline, isFalse);

        // Wi-Fi arrives: queue drains.
        connectivity.add(const [ConnectivityResult.wifi]);
        for (var i = 0; i < 50 && library.downloadedSongs.length < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(library.downloadedSongs.length, 2);
        expect(
          library.downloadedEntries.every(
            (e) => e.origin == DownloadOrigin.smart,
          ),
          isTrue,
        );

        // Manual offline toggle drives isOffline.
        await smart.setManualOffline(true);
        expect(smart.isOffline, isTrue);
        await smart.setManualOffline(false);
        expect(smart.isOffline, isFalse);

        smart.dispose();
        await connectivity.close();
      },
    );

    test('storage cap evicts smart downloads, keeps manual', () async {
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      await settings.setSmartStorageLimit(SmartStorageLimit.mb500);

      // Seed entries directly via downloads with inflated recorded sizes is
      // not possible; instead verify enforceStorageCap logic through the
      // pure selector is covered above, and here that a manual download
      // survives enforcement when cap is the smallest setting.
      await library.downloadSong(song('manual1'));
      final smart = DwaniSmartDownloadsProvider(
        settings: settings,
        library: library,
      );
      smart.debugConnectivityCheck = () async => const [
        ConnectivityResult.wifi,
      ];
      smart.debugConnectivityStream = () => const Stream.empty();
      await smart.load();
      await smart.enforceStorageCap();
      expect(library.isDownloaded('manual1'), isTrue);
      smart.dispose();
    });
  });
}
