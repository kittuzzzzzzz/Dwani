import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/services/dwani_audio_handler.dart';
import 'package:dwani_music/services/lock_screen_artwork.dart';
import 'package:flutter_test/flutter_test.dart';

SongItem song(String thumb) => SongItem(
      videoId: 'abc123',
      title: 'Tu Mil Jaaye',
      artists: const [ArtistRef(name: 'Arijit Singh')],
      album: const AlbumRef(name: 'KING'),
      durationSeconds: 315,
      thumbnailUrl: thumb,
      genre: 'Romantic',
    );

void main() {
  group('upgradeArtworkUrl', () {
    test('jiosaavn 150 to 500', () {
      expect(
        LockScreenArtwork.upgradeArtworkUrl(
            'https://c.saavncdn.com/123/abc-150x150.jpg'),
        'https://c.saavncdn.com/123/abc-500x500.jpg',
      );
    });
    test('spotify 64/300 to 640', () {
      expect(
        LockScreenArtwork.upgradeArtworkUrl(
            'https://i.scdn.co/image/ab67616d00001e02xyz'),
        'https://i.scdn.co/image/ab67616d0000b273xyz',
      );
      expect(
        LockScreenArtwork.upgradeArtworkUrl(
            'https://i.scdn.co/image/ab67616d00004851xyz'),
        'https://i.scdn.co/image/ab67616d0000b273xyz',
      );
    });
    test('unknown and empty unchanged', () {
      expect(LockScreenArtwork.upgradeArtworkUrl(''), '');
      expect(LockScreenArtwork.upgradeArtworkUrl('https://x/y.jpg'),
          'https://x/y.jpg');
    });
  });

  group('squareCrop', () {
    test('16:9 center crop capped at 1024', () {
      final c = LockScreenArtwork.squareCrop(1280, 720);
      expect(c.srcSide, 720);
      expect(c.srcX, 280);
      expect(c.srcY, 0);
      expect(c.outSide, 720);
    });
    test('large square capped', () {
      final c = LockScreenArtwork.squareCrop(3000, 3000);
      expect(c.outSide, 1024);
    });
    test('portrait crop', () {
      final c = LockScreenArtwork.squareCrop(600, 900);
      expect(c.srcY, 150);
      expect(c.outSide, 600);
    });
  });

  group('candidatesFor', () {
    test('google thumb upgraded to 1200 first', () {
      final c = LockScreenArtwork.candidatesFor(
          song('https://lh3.googleusercontent.com/abc=w120-h120'));
      expect(c.first, contains('=w1200-h1200'));
    });
    test('ytimg maxres first with fallbacks', () {
      final c = LockScreenArtwork.candidatesFor(
          song('https://i.ytimg.com/vi/abc123/hqdefault.jpg'));
      expect(c.first, contains('maxresdefault'));
      expect(c.length, greaterThan(1));
    });
  });

  group('toMediaItem completeness', () {
    test('title artist album genre duration art', () {
      final item = DwaniAudioHandler.toMediaItem(
          song('https://c.saavncdn.com/1/a-150x150.jpg'));
      expect(item.title, 'Tu Mil Jaaye');
      expect(item.artist, 'Arijit Singh');
      expect(item.album, 'KING');
      expect(item.genre, 'Romantic');
      expect(item.duration, const Duration(seconds: 315));
      expect(item.artUri.toString(), contains('-500x500.jpg'));
      expect(item.playable, isTrue);
    });
    test('art override wins (cached square file)', () {
      final file = Uri.file('/tmp/lock/art.png');
      final item = DwaniAudioHandler.toMediaItem(
        song('https://i.ytimg.com/vi/abc123/hqdefault.jpg'),
        artUriOverride: file,
      );
      expect(item.artUri, file);
    });
  });
}
