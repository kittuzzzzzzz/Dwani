import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dwani_music/services/auth_host_allowlist.dart';
import 'package:dwani_music/services/spotify_service.dart';

void main() {
  group('ytmAuthAllowlist', () {
    test('allows the Google/YouTube sign-in redirect chain', () {
      for (final url in [
        'https://accounts.google.com/ServiceLogin?service=youtube',
        'https://www.youtube.com/signin?action_handle_signin=true',
        'https://music.youtube.com/',
        'https://m.youtube.com/',
        'https://youtube.com/',
        'https://accounts.youtube.com/accounts/CheckConnection',
        'https://consent.youtube.com/m?continue=x',
        'https://consent.google.com/m?continue=x',
        'https://myaccount.google.com/',
        // Regional Google accounts hosts.
        'https://accounts.google.co.in/ServiceLogin',
        'https://accounts.google.de/ServiceLogin',
        'https://consent.google.co.in/m',
      ]) {
        expect(ytmAuthAllowlist.allowsUrl(url), isTrue, reason: url);
      }
    });

    test('rejects lookalikes, http, user-info and odd ports', () {
      for (final url in [
        'https://music.youtube.com.evil.example/',
        'https://evil.example/?next=music.youtube.com',
        'https://notmusic.youtube.com.evil.example/',
        'https://accounts.google.com.evil.example/',
        'https://accounts.google.evil.example/',
        'https://accounts.google.com@evil.example/',
        'http://music.youtube.com/',
        'https://music.youtube.com:8443/',
        'https://evil.example/',
        'javascript:alert(1)',
        '',
        null,
      ]) {
        expect(ytmAuthAllowlist.allowsUrl(url), isFalse, reason: '$url');
      }
    });

    test('does not blanket-allow *.google.com', () {
      expect(ytmAuthAllowlist.allowsUrl('https://drive.google.com/'), isFalse);
      expect(
        ytmAuthAllowlist.allowsUrl('https://sites.google.com/view/x'),
        isFalse,
      );
    });
  });

  group('jioSaavnAuthAllowlist', () {
    test('allows apex, www and true subdomains', () {
      for (final url in [
        'https://www.jiosaavn.com/login',
        'https://jiosaavn.com/',
        'https://auth.jiosaavn.com/login',
      ]) {
        expect(jioSaavnAuthAllowlist.allowsUrl(url), isTrue, reason: url);
      }
    });

    test('rejects lookalikes and http', () {
      for (final url in [
        'https://jiosaavn.com.evil.example/login',
        'https://eviljiosaavn.com/login',
        'https://www.jiosaavn.com@evil.example/',
        'http://www.jiosaavn.com/login',
      ]) {
        expect(jioSaavnAuthAllowlist.allowsUrl(url), isFalse, reason: url);
      }
    });
  });

  group('spotifyAuthAllowlist', () {
    test('allows Spotify auth hosts', () {
      for (final url in [
        'https://accounts.spotify.com/authorize?client_id=x',
        'https://open.spotify.com/',
        'https://api.spotify.com/v1/me',
        'https://www.spotify.com/signup',
        'https://spotify.com/',
      ]) {
        expect(spotifyAuthAllowlist.allowsUrl(url), isTrue, reason: url);
      }
    });

    test('rejects lookalikes and http', () {
      for (final url in [
        'https://accounts.spotify.com.evil.example/authorize',
        'https://evilspotify.com/',
        'https://accounts.spotify.com@evil.example/',
        'http://accounts.spotify.com/authorize',
      ]) {
        expect(spotifyAuthAllowlist.allowsUrl(url), isFalse, reason: url);
      }
    });
  });

  group('allowsNavigation', () {
    test('gates main frame only, allows about:blank', () {
      expect(
        ytmAuthAllowlist.allowsNavigation(
          'https://evil.example/',
          isMainFrame: true,
        ),
        isFalse,
      );
      // Subframe embeds (reCAPTCHA etc.) must not break login.
      expect(
        ytmAuthAllowlist.allowsNavigation(
          'https://www.google.com/recaptcha/api2/anchor',
          isMainFrame: false,
        ),
        isTrue,
      );
      expect(
        ytmAuthAllowlist.allowsNavigation('about:blank', isMainFrame: true),
        isTrue,
      );
      expect(
        spotifyAuthAllowlist.allowsNavigation(
          'dwani-spotify://callback?code=x',
          isMainFrame: true,
        ),
        isFalse,
        reason: 'redirect is intercepted before the allowlist check',
      );
    });
  });

  group('isExactHttpsHost (cookie capture gate)', () {
    test('exact host + https only', () {
      expect(
        isExactHttpsHost('https://music.youtube.com/', 'music.youtube.com'),
        isTrue,
      );
      expect(
        isExactHttpsHost('https://MUSIC.YOUTUBE.COM./', 'music.youtube.com'),
        isTrue,
      );
      for (final url in [
        'https://music.youtube.com.evil.example/',
        'https://evil.example/music.youtube.com',
        'https://www.youtube.com/',
        'http://music.youtube.com/',
        'https://music.youtube.com:8443/',
        null,
      ]) {
        expect(
          isExactHttpsHost(url, 'music.youtube.com'),
          isFalse,
          reason: '$url',
        );
      }
    });
  });

  group('SpotifyService.isValidCallbackState', () {
    test('requires exact non-empty match', () {
      expect(SpotifyService.isValidCallbackState('abc123', 'abc123'), isTrue);
      expect(SpotifyService.isValidCallbackState('abc124', 'abc123'), isFalse);
      expect(SpotifyService.isValidCallbackState(null, 'abc123'), isFalse);
      expect(SpotifyService.isValidCallbackState('', 'abc123'), isFalse);
      expect(SpotifyService.isValidCallbackState('abc123', ''), isFalse);
    });

    test('callback without state extracts no usable state', () {
      final params = SpotifyService.extractCallbackParams(
        'dwani-spotify://callback?code=someauthorizationcode123',
      );
      expect(
        SpotifyService.isValidCallbackState(params.state, 'expected'),
        isFalse,
      );
    });
  });

  group('SpotifyService.validatedApiNextUrl', () {
    test('accepts only https://api.spotify.com', () {
      expect(
        SpotifyService.validatedApiNextUrl(
          'https://api.spotify.com/v1/me/playlists?offset=50',
        ),
        'https://api.spotify.com/v1/me/playlists?offset=50',
      );
      for (final url in [
        'https://api.spotify.com.evil.example/v1/me/playlists',
        'https://evil.example/v1/me/playlists',
        'http://api.spotify.com/v1/me/playlists',
        'https://api.spotify.com@evil.example/v1/me',
        'https://api.spotify.com:8443/v1/me',
        'https://open.spotify.com/v1/me',
        '/v1/me/playlists?offset=50',
        '',
        null,
      ]) {
        expect(SpotifyService.validatedApiNextUrl(url), isNull, reason: '$url');
      }
    });
  });

  group('Spotify pagination / path encoding', () {
    SpotifyService serviceWith(MockClient client) {
      return SpotifyService.instance..debugClient = client;
    }

    tearDown(() => SpotifyService.instance.debugClient = null);

    test('stops pagination when next leaves api.spotify.com', () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        expect(request.headers['Authorization'], 'Bearer token');
        return http.Response(
          jsonEncode({
            'items': <dynamic>[],
            'next': 'https://api.spotify.com.evil.example/v1/me/playlists',
          }),
          200,
        );
      });
      final playlists = await serviceWith(client).fetchUserPlaylists('token');
      expect(playlists, isEmpty);
      expect(requested, hasLength(1));
      expect(requested.single.host, 'api.spotify.com');
    });

    test('follows a legitimate api.spotify.com next URL', () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        final isFirst = requested.length == 1;
        return http.Response(
          jsonEncode({
            'items': <dynamic>[],
            'next': isFirst
                ? 'https://api.spotify.com/v1/me/tracks?offset=50'
                : null,
          }),
          200,
        );
      });
      await serviceWith(client).fetchSavedTracks('token');
      expect(requested, hasLength(2));
      expect(requested.last.queryParameters['offset'], '50');
    });

    test('URL-encodes playlistId as a single path segment', () async {
      Uri? requested;
      final client = MockClient((request) async {
        requested = request.url;
        return http.Response(
          jsonEncode({'items': <dynamic>[], 'next': null}),
          200,
        );
      });
      await serviceWith(client)
          .fetchPlaylistTracks('token', 'a/b?offset=999#frag');
      expect(requested, isNotNull);
      expect(requested!.host, 'api.spotify.com');
      expect(requested!.path, contains('a%2Fb%3Foffset%3D999%23frag'));
      expect(requested!.queryParameters.containsKey('offset'), isFalse);
    });
  });
}
