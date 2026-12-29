import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/providers/live_radio_provider.dart';
import 'package:dwani_music/screens/live_radio_screen.dart';
import 'package:dwani_music/screens/now_playing_screen.dart';
import 'package:dwani_music/services/live_radio.dart';
import 'package:dwani_music/widgets/mini_player.dart';

Map<String, dynamic> _stationJson({
  String uuid = 'uuid-1',
  String name = 'Club FM Kochi',
  String url = 'http://example.com/club.mp3',
  String resolved = 'https://example.com/club.mp3',
  String language = 'malayalam',
  String countryCode = 'IN',
  int clickCount = 100,
  int lastCheckOk = 1,
  String codec = 'MP3',
  int hls = 0,
}) =>
    {
      'stationuuid': uuid,
      'name': name,
      'url': url,
      'url_resolved': resolved,
      'homepage': 'https://example.com',
      'favicon': '',
      'tags': 'malayalam,kerala',
      'country': 'India',
      'countrycode': countryCode,
      'state': 'Kerala',
      'language': language,
      'codec': codec,
      'bitrate': 128,
      'votes': 10,
      'clickcount': clickCount,
      'hls': hls,
      'lastcheckok': lastCheckOk,
    };

const _station = RadioStation(
  uuid: 'uuid-1',
  name: 'Club FM Kochi',
  streamUrl: 'https://example.com/club.mp3',
  rawUrl: 'http://example.com/club.mp3',
  language: 'malayalam',
  country: 'India',
  state: 'Kerala',
  codec: 'MP3',
  bitrate: 128,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('station parsing', () {
    test('resolved URL preferred, raw kept as alternate', () {
      final stations = RadioBrowserClient.parseStations(
        jsonEncode([_stationJson()]),
      );
      expect(stations, hasLength(1));
      final s = stations.single;
      expect(s.streamUrl, 'https://example.com/club.mp3');
      expect(s.streamUrls, [
        'https://example.com/club.mp3',
        'http://example.com/club.mp3',
      ]);
      expect(s.subtitle, 'Malayalam · Kerala · MP3 · 128 kbps');
      expect(s.isHlsStream, isFalse);
    });

    test('broken, duplicate and unplayable entries are dropped', () {
      final stations = RadioBrowserClient.parseStations(
        jsonEncode([
          _stationJson(uuid: 'a', clickCount: 5),
          _stationJson(uuid: 'a', clickCount: 5),
          _stationJson(uuid: 'b', lastCheckOk: 0, clickCount: 999),
          _stationJson(
            uuid: 'c',
            url: 'ftp://example.com/x',
            resolved: '',
            clickCount: 50,
          ),
          _stationJson(uuid: 'd', name: 'Radio Mango', clickCount: 500),
        ]),
      );
      expect(stations.map((s) => s.uuid), ['d', 'a']);
    });

    test('HLS detected from flag, codec and .m3u8 path', () {
      final stations = RadioBrowserClient.parseStations(
        jsonEncode([
          _stationJson(
            uuid: 'h1',
            resolved: 'https://example.com/live.m3u8',
            codec: 'AAC',
          ),
          _stationJson(uuid: 'h2', codec: 'UNKNOWN', hls: 1),
        ]),
      );
      expect(stations.every((s) => s.isHlsStream), isTrue);
    });

    test('pseudo-track carries LIVE and ICY title as artist', () {
      final song = _station.toSongItem(nowPlaying: 'Artist - Song');
      expect(song.videoId, 'live-radio:uuid-1');
      expect(song.title, 'Club FM Kochi');
      expect(song.artistText, 'Artist - Song');
      expect(song.durationText, 'LIVE');
      expect(song.durationSeconds, isNull);
    });

    test('persistence round-trip keeps identity and fallback flag', () {
      final restored = RadioStation.fromJson(
        curatedFallbackStations.first.toJson(),
      );
      expect(restored.isCuratedFallback, isTrue);
      expect(restored.id, curatedFallbackStations.first.id);
      expect(restored.isHlsStream, isTrue);
    });
  });

  group('Radio Browser client', () {
    test('search URIs carry filters, hidebroken and click ordering', () {
      final malayalam = RadioBrowserClient.searchUri(
        'https://de1.api.radio-browser.info',
        language: 'Malayalam',
      );
      expect(malayalam.path, '/json/stations/search');
      expect(malayalam.queryParameters['language'], 'malayalam');
      expect(malayalam.queryParameters['hidebroken'], 'true');
      expect(malayalam.queryParameters['order'], 'clickcount');
      expect(malayalam.queryParameters['reverse'], 'true');

      final india = RadioBrowserClient.searchUri(
        'https://de1.api.radio-browser.info',
        countryCode: 'in',
      );
      expect(india.queryParameters['countrycode'], 'IN');

      final click = RadioBrowserClient.clickUri(
        'https://de1.api.radio-browser.info',
        'uuid-1',
      );
      expect(click.path, '/json/url/uuid-1');
    });

    test('mirror fallback sends descriptive User-Agent and remembers '
        'the working mirror', () async {
      final seenHosts = <String>[];
      final seenAgents = <String?>[];
      final client = RadioBrowserClient(
        mirrors: const ['https://de1.example', 'https://de2.example'],
        client: MockClient((request) async {
          seenHosts.add(request.url.host);
          seenAgents.add(request.headers['User-Agent']);
          if (request.url.host == 'de1.example') {
            return http.Response('down', 503);
          }
          return http.Response(jsonEncode([_stationJson()]), 200);
        }),
      );
      final stations = await client.malayalamStations();
      expect(stations.single.name, 'Club FM Kochi');
      expect(seenHosts, ['de1.example', 'de2.example']);
      expect(seenAgents.every((a) => a == RadioBrowserClient.userAgent),
          isTrue);
      expect(client.debugPreferredMirror, 'https://de2.example');

      // Next call tries the working mirror first.
      seenHosts.clear();
      await client.popularIndianStations();
      expect(seenHosts, ['de2.example']);
    });

    test('all mirrors down throws a clear directory error', () async {
      final client = RadioBrowserClient(
        mirrors: const ['https://de1.example'],
        client: MockClient((_) async => http.Response('down', 500)),
      );
      await expectLater(
        client.malayalamStations(),
        throwsA(isA<RadioBrowserException>()),
      );
    });

    test('click counting hits /json/url and returns resolved URL',
        () async {
      Uri? seen;
      final client = RadioBrowserClient(
        mirrors: const ['https://de1.example'],
        client: MockClient((request) async {
          seen = request.url;
          return http.Response(
            jsonEncode({
              'ok': 'true',
              'message': 'retrieved station url',
              'url': 'https://cdn.example.com/club.mp3',
            }),
            200,
          );
        }),
      );
      final resolved = await client.registerClick(_station);
      expect(seen?.path, '/json/url/uuid-1');
      expect(resolved, 'https://cdn.example.com/club.mp3');

      // Curated fallback entries have no UUID: no call is made.
      seen = null;
      final skipped =
          await client.registerClick(curatedFallbackStations.first);
      expect(skipped, isNull);
      expect(seen, isNull);
    });
  });

  group('live radio provider', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('favorites and recents persist across providers', () async {
      final radio = DwaniLiveRadioProvider(
        client: RadioBrowserClient(
          client: MockClient((_) async => http.Response('[]', 200)),
        ),
      );
      await radio.toggleFavorite(_station);
      await radio.recordRecent(_station);
      expect(radio.isFavorite(_station), isTrue);
      expect(radio.recents.single.id, _station.id);

      final reloaded = DwaniLiveRadioProvider(
        client: RadioBrowserClient(
          client: MockClient((_) async => http.Response('[]', 200)),
        ),
      );
      await reloaded.load();
      expect(reloaded.favorites.single.name, 'Club FM Kochi');
      expect(reloaded.recents.single.name, 'Club FM Kochi');

      await reloaded.toggleFavorite(_station);
      expect(reloaded.isFavorite(_station), isFalse);
      radio.dispose();
      reloaded.dispose();
    });

    test('loadHome puts Malayalam first and de-dupes India section',
        () async {
      final radio = DwaniLiveRadioProvider(
        client: RadioBrowserClient(
          mirrors: const ['https://de1.example'],
          client: MockClient((request) async {
            if (request.url.queryParameters.containsKey('language')) {
              return http.Response(jsonEncode([_stationJson()]), 200);
            }
            return http.Response(
              jsonEncode([
                _stationJson(),
                _stationJson(
                  uuid: 'uuid-2',
                  name: 'Hindi Hits',
                  language: 'hindi',
                  clickCount: 900,
                ),
              ]),
              200,
            );
          }),
        ),
      );
      await radio.loadHome();
      expect(radio.usingFallback, isFalse);
      expect(radio.malayalamStations.single.name, 'Club FM Kochi');
      expect(radio.indianStations.single.name, 'Hindi Hits');
      radio.dispose();
    });

    test('unreachable directory falls back to labeled built-in list',
        () async {
      final radio = DwaniLiveRadioProvider(
        client: RadioBrowserClient(
          mirrors: const ['https://de1.example'],
          client: MockClient((_) async => throw Exception('offline')),
        ),
      );
      await radio.loadHome();
      expect(radio.usingFallback, isTrue);
      expect(radio.homeError, isNotNull);
      expect(radio.malayalamStations, isNotEmpty);
      expect(
        radio.malayalamStations.every((s) => s.isCuratedFallback),
        isTrue,
      );
      radio.dispose();
    });

    test('search by language and country fields', () async {
      final queries = <Map<String, String>>[];
      final radio = DwaniLiveRadioProvider(
        client: RadioBrowserClient(
          mirrors: const ['https://de1.example'],
          client: MockClient((request) async {
            queries.add(request.url.queryParameters);
            return http.Response(jsonEncode([_stationJson()]), 200);
          }),
        ),
      );
      await radio.search('malayalam', field: RadioSearchField.language);
      expect(queries.last['language'], 'malayalam');
      expect(radio.searchResults, hasLength(1));
      await radio.search('India', field: RadioSearchField.country);
      expect(queries.last['country'], 'India');
      radio.clearSearch();
      expect(radio.searchResults, isEmpty);
      radio.dispose();
    });
  });

  group('player live mode', () {
    Future<
        ({
          DwaniSettingsProvider settings,
          DwaniLibraryProvider library,
          DwaniPlayerProvider player,
        })> harness() async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      final player = DwaniPlayerProvider(library: library, settings: settings);
      addTearDown(player.dispose);
      return (settings: settings, library: library, player: player);
    }

    const songA = SongItem(
      videoId: 'a',
      title: 'Song A',
      artists: [ArtistRef(name: 'Singer')],
      thumbnailUrl: '',
      durationSeconds: 180,
    );
    const songB = SongItem(
      videoId: 'b',
      title: 'Song B',
      artists: [ArtistRef(name: 'Singer')],
      thumbnailUrl: '',
      durationSeconds: 200,
    );

    test('live mode disables seek/skip/shuffle/repeat and stop '
        'restores the saved queue', () async {
      final h = await harness();
      h.player.debugSetQueue([songA, songB], currentIndex: 1);
      h.player.cycleRepeatMode(); // repeat-all would normally wrap
      h.player.debugSetLiveRadio(_station, nowPlaying: 'Artist - Song');

      expect(h.player.isLiveRadio, isTrue);
      expect(h.player.currentSong?.title, 'Club FM Kochi');
      expect(h.player.currentSong?.artistText, 'Artist - Song');
      expect(h.player.hasNext, isFalse);
      expect(h.player.hasPrevious, isFalse);

      await h.player.seekTo(const Duration(seconds: 30));
      expect(h.player.position, Duration.zero);
      await h.player.skipNext();
      await h.player.skipPrevious();
      h.player.toggleShuffle();
      expect(h.player.shuffle, isFalse);
      final repeatBefore = h.player.repeatMode;
      h.player.cycleRepeatMode();
      expect(h.player.repeatMode, repeatBefore);
      expect(h.player.currentSong?.title, 'Club FM Kochi');

      await h.player.stopLiveRadio();
      expect(h.player.isLiveRadio, isFalse);
      expect(h.player.queue.map((s) => s.videoId), ['a', 'b']);
      expect(h.player.currentIndex, 1);
      expect(h.player.isPlaying, isFalse);
    });

    test('stop with no saved queue goes idle', () async {
      final h = await harness();
      h.player.debugSetLiveRadio(_station);
      await h.player.stopLiveRadio();
      expect(h.player.currentSong, isNull);
      expect(h.player.queue, isEmpty);
    });
  });

  group('widgets', () {
    Future<Widget> app({
      required DwaniPlayerProvider player,
      required DwaniSettingsProvider settings,
      required DwaniLibraryProvider library,
      required DwaniLiveRadioProvider radio,
      required Widget home,
    }) async {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: player),
          ChangeNotifierProvider.value(value: radio),
        ],
        child: MaterialApp(home: home),
      );
    }

    Future<
        ({
          DwaniSettingsProvider settings,
          DwaniLibraryProvider library,
          DwaniPlayerProvider player,
          DwaniLiveRadioProvider radio,
        })> harness(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = DwaniSettingsProvider();
      final library = DwaniLibraryProvider();
      await settings.load();
      await library.load();
      final player = DwaniPlayerProvider(library: library, settings: settings);
      final radio = DwaniLiveRadioProvider(
        client: RadioBrowserClient(
          mirrors: const ['https://de1.example'],
          client: MockClient((request) async {
            if (request.url.queryParameters.containsKey('language')) {
              return http.Response(jsonEncode([_stationJson()]), 200);
            }
            return http.Response(
              jsonEncode([
                _stationJson(
                  uuid: 'uuid-2',
                  name: 'Hindi Hits',
                  language: 'hindi',
                ),
              ]),
              200,
            );
          }),
        ),
      );
      addTearDown(player.dispose);
      addTearDown(radio.dispose);
      return (
        settings: settings,
        library: library,
        player: player,
        radio: radio,
      );
    }

    testWidgets('radio screen shows Malayalam FM first, then India',
        (tester) async {
      final h = await harness(tester);
      await tester.pumpWidget(
        await app(
          player: h.player,
          settings: h.settings,
          library: h.library,
          radio: h.radio,
          home: const LiveRadioScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Live Radio'), findsOneWidget);
      expect(find.text('Malayalam FM'), findsOneWidget);
      expect(find.text('Club FM Kochi'), findsOneWidget);
      expect(find.text('Popular in India'), findsOneWidget);
      expect(find.text('Hindi Hits'), findsOneWidget);

      // Favorite toggle persists through the provider.
      await tester.tap(find.byTooltip('Add to favorites').first);
      await tester.pump();
      expect(h.radio.isFavorite(_station), isTrue);
      expect(find.text('Favorite stations'), findsOneWidget);
    });

    testWidgets('mini player and now playing show LIVE, no skip/seek',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final h = await harness(tester);
      h.player.debugSetLiveRadio(_station, nowPlaying: 'Artist - Song');
      h.player.debugSetPlaybackState(isPlaying: true);

      await tester.pumpWidget(
        await app(
          player: h.player,
          settings: h.settings,
          library: h.library,
          radio: h.radio,
          home: const Scaffold(body: MiniPlayer()),
        ),
      );
      await tester.pump();
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Club FM Kochi'), findsOneWidget);
      expect(find.text('Artist - Song'), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsNothing);

      await tester.pumpWidget(
        await app(
          player: h.player,
          settings: h.settings,
          library: h.library,
          radio: h.radio,
          home: const NowPlayingScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('LIVE'), findsWidgets);
      expect(find.text('Stop radio'), findsOneWidget);
      expect(find.textContaining('On air'), findsOneWidget);
    });
  });
}
