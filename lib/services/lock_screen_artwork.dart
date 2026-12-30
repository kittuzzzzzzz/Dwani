import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/music_models.dart';

/// Full-size lock-screen artwork.
///
/// iOS and Android render the lock-screen / media-notification layout
/// themselves; the app only supplies metadata and artwork through the
/// media session. The big square artwork in Apple's Now Playing (and
/// the large Android media notification) appears when the supplied
/// artwork is high-resolution and square. Source thumbnails often
/// violate one of those: YouTube video thumbs are 16:9, JioSaavn
/// defaults to 150x150, Spotify search results to 64/300px. This
/// service upgrades the URL to the largest variant the source offers,
/// downloads it once, center-crops it to a square (max 1024px) and
/// caches it as a local file, so the lock screen shows full-size art
/// even offline or for downloaded tracks. Any failure falls back to
/// the remote URL — artwork must never block playback.
class LockScreenArtwork {
  LockScreenArtwork._();

  static const int maxArtworkPx = 1024;
  static const int _maxCachedFiles = 60;
  static const int _maxDownloadBytes = 8 * 1024 * 1024;

  /// Largest-variant URL for known artwork CDNs. Pure; unit-tested.
  static String upgradeArtworkUrl(String url) {
    if (url.isEmpty) return url;
    // JioSaavn: 500x500 is the largest published variant.
    var upgraded = url
        .replaceAll('-50x50.jpg', '-500x500.jpg')
        .replaceAll('-150x150.jpg', '-500x500.jpg')
        .replaceAll('_50x50.jpg', '_500x500.jpg')
        .replaceAll('_150x150.jpg', '_500x500.jpg');
    // Spotify image CDN size codes: 00001e02=64px, 00004851=300px,
    // 0000b273=640px (largest for album art).
    upgraded = upgraded
        .replaceAll('ab67616d00001e02', 'ab67616d0000b273')
        .replaceAll('ab67616d00004851', 'ab67616d0000b273');
    return upgraded;
  }

  /// Ordered artwork candidates for a song, best first.
  static List<String> candidatesFor(SongItem song) {
    final seen = <String>{};
    final out = <String>[];
    void add(String? url) {
      if (url == null || url.isEmpty) return;
      final upgraded = upgradeArtworkUrl(url);
      if (seen.add(upgraded)) out.add(upgraded);
    }

    add(song.highResThumbnail);
    for (final fallback in song.thumbnailFallbacks) {
      add(fallback);
    }
    add(song.thumbnailUrl);
    return out;
  }

  /// Center-crop geometry: the square inside a [width]x[height]
  /// image, scaled so its side is at most [maxArtworkPx]. Pure.
  static ({double srcX, double srcY, double srcSide, int outSide})
      squareCrop(int width, int height) {
    final side = width < height ? width : height;
    return (
      srcX: (width - side) / 2,
      srcY: (height - side) / 2,
      srcSide: side.toDouble(),
      outSide: side > maxArtworkPx ? maxArtworkPx : side,
    );
  }

  static String _cacheKey(String url) {
    // FNV-1a; stable across runs, no crypto dependency needed.
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(url)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static Future<Directory?> _cacheDir() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/lock_screen_art');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Resolve a local square-artwork file URI for [song], or null when
  /// every candidate failed (caller keeps the remote artUri).
  static Future<Uri?> resolveSquareArtwork(SongItem song) async {
    if (kIsWeb) return null;
    final candidates = candidatesFor(song);
    if (candidates.isEmpty) return null;
    final dir = await _cacheDir();
    if (dir == null) return null;

    for (final url in candidates) {
      final file = File('${dir.path}/${_cacheKey(url)}.png');
      try {
        if (await file.exists() && await file.length() > 0) {
          return file.uri;
        }
      } catch (_) {}
      final bytes = await _download(url);
      if (bytes == null) continue;
      final png = await squareCropPng(bytes);
      if (png == null) continue;
      try {
        await file.writeAsBytes(png, flush: true);
        unawaited(_prune(dir));
        return file.uri;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static Future<Uint8List?> _download(String url) async {
    try {
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final bytes = response.bodyBytes;
      if (bytes.isEmpty || bytes.length > _maxDownloadBytes) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Decode [bytes], center-crop to a square capped at
  /// [maxArtworkPx], re-encode as PNG. Null when undecodable.
  static Future<Uint8List?> squareCropPng(Uint8List bytes) async {
    ui.Image? image;
    ui.Image? cropped;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final crop = squareCrop(image.width, image.height);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(crop.srcX, crop.srcY, crop.srcSide, crop.srcSide),
        ui.Rect.fromLTWH(
            0, 0, crop.outSide.toDouble(), crop.outSide.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
      final picture = recorder.endRecording();
      cropped = await picture.toImage(crop.outSide, crop.outSide);
      picture.dispose();
      final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      cropped?.dispose();
    }
  }

  static Future<void> _prune(Directory dir) async {
    try {
      final files = await dir
          .list()
          .where((e) => e is File)
          .cast<File>()
          .toList();
      if (files.length <= _maxCachedFiles) return;
      final stats = <File, DateTime>{};
      for (final file in files) {
        stats[file] = (await file.stat()).modified;
      }
      files.sort((a, b) => stats[a]!.compareTo(stats[b]!));
      for (final file in files.take(files.length - _maxCachedFiles)) {
        try {
          await file.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }
}
