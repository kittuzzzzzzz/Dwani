import 'dart:convert';

import 'package:dwani_music/services/spotify_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  SpotifyService serviceWith(MockClient client) =>
      SpotifyService.instance..debugClient = client;
  tearDown(() => SpotifyService.instance.debugClient = null);

  String errBody(String message, [int status = 403]) =>
      jsonEncode({
        'error': {'status': status, 'message': message},
      });

  group('classifyApiError', () {
    test('dev-mode allowlist', () {
      final e = SpotifyService.classifyApiError(
        403,
        '/v1/me/playlists',
        errBody('User not registered in the Developer Dashboard'),
      );
      expect(e.kind, SpotifyApiErrorKind.notAllowlisted);
      expect(e.userMessage, contains('User Management'));
      expect(e.toString(), isNot(contains('Exception')));
    });

    test('insufficient scope needs reconnect', () {
      final e = SpotifyService.classifyApiError(
        403,
        '/v1/me/tracks',
        errBody('Insufficient client scope'),
      );
      expect(e.kind, SpotifyApiErrorKind.insufficientScope);
      expect(e.needsReconnect, isTrue);
      expect(e.userMessage, contains('Reconnect'));
    });

    test('playlist items 403 is contents-restricted', () {
      final e = SpotifyService.classifyApiError(
        403,
        '/v1/playlists/abc/items',
        errBody('Forbidden'),
      );
      expect(e.kind, SpotifyApiErrorKind.playlistContentsRestricted);
      expect(e.userMessage, contains('own or collaborate'));
    });

    test('playlist 404 is private/not found', () {
      final e = SpotifyService.classifyApiError(
        404,
        '/v1/playlists/abc',
        errBody('Not found', 404),
      );
      expect(e.kind, SpotifyApiErrorKind.privateOrNotFound);
    });

    test('429 rate limited', () {
      final e = SpotifyService.classifyApiError(
        429,
        '/v1/search',
        errBody('API rate limit exceeded', 429),
      );
      expect(e.kind, SpotifyApiErrorKind.rateLimited);
    });
  });

  test('fetchPlaylistTracks uses /items and parses item rows', () async {
    Uri? requested;
    final client = MockClient((req) async {
      requested = req.url;
      return http.Response(
        jsonEncode({
          'items': [
            {
              'item': {
                'id': 't1',
                'uri': 'spotify:track:t1',
                'name': 'Song One',
                'type': 'track',
                'duration_ms': 1000,
                'artists': [
                  {'name': 'Artist'},
                ],
                'album': {'name': 'Album', 'images': []},
              },
              // Feb 2026: legacy `track` may be a boolean.
              'track': true,
            },
            {
              'item': {
                'id': 'ep1',
                'name': 'Podcast ep',
                'type': 'episode',
              },
            },
          ],
          'next': null,
        }),
        200,
      );
    });
    final tracks =
        await serviceWith(client).fetchPlaylistTracks('tok', 'pl1');
    expect(requested!.path, '/v1/playlists/pl1/items');
    expect(tracks.map((t) => t.title), ['Song One']);
  });

  test('items 403 falls back to embedded metadata items', () async {
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/items')) {
        return http.Response(errBody('Forbidden'), 403);
      }
      return http.Response(
        jsonEncode({
          'id': 'pl1',
          'name': 'Mine',
          'items': {
            'total': 1,
            'items': [
              {
                'item': {
                  'id': 't1',
                  'name': 'Embedded Song',
                  'type': 'track',
                  'artists': [
                    {'name': 'A'},
                  ],
                  'album': {'name': 'Al', 'images': []},
                },
              },
            ],
          },
        }),
        200,
      );
    });
    final tracks =
        await serviceWith(client).fetchPlaylistTracks('tok', 'pl1');
    expect(tracks.single.title, 'Embedded Song');
  });

  test('items 403 without embedded items throws friendly typed error',
      () async {
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/items')) {
        return http.Response(errBody('Forbidden'), 403);
      }
      return http.Response(
        jsonEncode({'id': 'pl1', 'name': 'Editorial', 'items': {'total': 50}}),
        200,
      );
    });
    await expectLater(
      serviceWith(client).fetchPlaylistTracks('tok', 'pl1'),
      throwsA(
        isA<SpotifyApiException>()
            .having((e) => e.kind, 'kind',
                SpotifyApiErrorKind.playlistContentsRestricted)
            .having((e) => e.toString(), 'msg',
                isNot(contains('Exception:'))),
      ),
    );
  });

  test('search limit clamped to 10', () async {
    Uri? requested;
    final client = MockClient((req) async {
      requested = req.url;
      return http.Response(
        jsonEncode({
          'tracks': {'items': []},
        }),
        200,
      );
    });
    await serviceWith(client).searchTracks('tok', 'x', limit: 20);
    expect(requested!.queryParameters['limit'], '10');
  });

  test('token response scopes parsed', () async {
    final client = MockClient((req) async {
      return http.Response(
        jsonEncode({
          'access_token': 'a',
          'refresh_token': 'r',
          'expires_in': 3600,
          'scope': 'playlist-read-private user-library-read',
        }),
        200,
      );
    });
    final tokens = await serviceWith(client).exchangeCodeForToken(
      code: 'c',
      codeVerifier: 'v',
    );
    expect(tokens.scopes, ['playlist-read-private', 'user-library-read']);
  });

  test('spotifyFriendlyError strips Exception prefix', () {
    expect(spotifyFriendlyError(Exception('boom')), 'boom');
  });
}
