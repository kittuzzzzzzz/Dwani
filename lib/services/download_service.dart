import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import 'audio_metadata_tagger.dart';
import 'lossless_module_service.dart';
import 'smart_downloads.dart';
import 'ytmusic_service.dart';

export 'smart_downloads.dart' show DownloadOrigin;

/// Thrown when a download is removed/cancelled while still in flight.
class DownloadCancelledException implements Exception {
  final String videoId;
  const DownloadCancelledException(this.videoId);

  @override
  String toString() => 'Download cancelled for $videoId';
}

/// Parsed `Content-Range: bytes <start>-<end>/<total>` header.
/// [total] is null when the server sends `*`.
class ContentRange {
  final int start;
  final int end;
  final int? total;

  const ContentRange({required this.start, required this.end, this.total});

  int get length => end - start + 1;

  static ContentRange? tryParse(String? header) {
    if (header == null) return null;
    final match = RegExp(
      r'^\s*bytes\s+(\d+)-(\d+)/(\d+|\*)\s*$',
      caseSensitive: false,
    ).firstMatch(header);
    if (match == null) return null;
    final start = int.tryParse(match.group(1)!);
    final end = int.tryParse(match.group(2)!);
    if (start == null || end == null || end < start) return null;
    final totalRaw = match.group(3)!;
    final total = totalRaw == '*' ? null : int.tryParse(totalRaw);
    if (totalRaw != '*' && (total == null || total <= end)) return null;
    return ContentRange(start: start, end: end, total: total);
  }
}

/// Sanity check on the first bytes of a downloaded file.
///
/// Returns false only when the payload is clearly not audio — an HTML/JSON/
/// text error page served with a 200 status. Known audio signatures pass,
/// and unknown binary also passes: container variants are too varied to
/// reject on absence of a signature alone, and size/range validation is the
/// primary integrity gate.
bool looksLikeAudioPayload(List<int> head) {
  if (head.isEmpty) return false;
  // Skip a UTF-8 BOM and leading whitespace before sniffing for text.
  var i = 0;
  if (head.length >= 3 &&
      head[0] == 0xEF &&
      head[1] == 0xBB &&
      head[2] == 0xBF) {
    i = 3;
  }
  while (i < head.length &&
      (head[i] == 0x20 ||
          head[i] == 0x09 ||
          head[i] == 0x0A ||
          head[i] == 0x0D)) {
    i++;
  }
  if (i >= head.length) return false;
  final first = head[i];
  // '<' (HTML/XML), '{' / '[' (JSON) — an error page, not audio.
  if (first == 0x3C || first == 0x7B || first == 0x5B) return false;
  return true;
}

class DownloadedSong {
  final SongItem song;
  final String filePath;
  final int fileSizeBytes;
  final String mimeType;
  final String? codec;
  final int? bitrateBps;
  final int? sampleRateHz;
  final int? bitDepth;
  final int? channels;
  final int downloadedAtMs;

  /// Whether the user downloaded this manually or Smart Downloads added it.
  /// Legacy entries (saved before this field) decode as
  /// [DownloadOrigin.manual] and are never auto-evicted.
  final DownloadOrigin origin;

  const DownloadedSong({
    required this.song,
    required this.filePath,
    required this.fileSizeBytes,
    required this.mimeType,
    this.codec,
    this.bitrateBps,
    this.sampleRateHz,
    this.bitDepth,
    this.channels,
    required this.downloadedAtMs,
    this.origin = DownloadOrigin.manual,
  });

  DownloadedSong copyWith({int? fileSizeBytes}) => DownloadedSong(
    song: song,
    filePath: filePath,
    fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
    mimeType: mimeType,
    codec: codec,
    bitrateBps: bitrateBps,
    sampleRateHz: sampleRateHz,
    bitDepth: bitDepth,
    channels: channels,
    downloadedAtMs: downloadedAtMs,
    origin: origin,
  );

  String get formattedSize => formatByteSize(fileSizeBytes);

  static String formatByteSize(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).round()} KB';
    }
    return '$bytes B';
  }

  Map<String, dynamic> toJson() => {
    'song': song.toJson(),
    'filePath': filePath,
    'fileSizeBytes': fileSizeBytes,
    'mimeType': mimeType,
    'codec': codec,
    'bitrateBps': bitrateBps,
    'sampleRateHz': sampleRateHz,
    'bitDepth': bitDepth,
    'channels': channels,
    'downloadedAtMs': downloadedAtMs,
    'origin': origin.name,
  };

  factory DownloadedSong.fromJson(Map<String, dynamic> json) => DownloadedSong(
    song: SongItem.fromJson(json['song'] as Map<String, dynamic>),
    filePath: json['filePath'] as String? ?? '',
    fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
    mimeType: json['mimeType'] as String? ?? 'audio/mp4',
    codec: json['codec'] as String?,
    bitrateBps: (json['bitrateBps'] as num?)?.toInt(),
    sampleRateHz: (json['sampleRateHz'] as num?)?.toInt(),
    bitDepth: (json['bitDepth'] as num?)?.toInt(),
    channels: (json['channels'] as num?)?.toInt(),
    downloadedAtMs: (json['downloadedAtMs'] as num?)?.toInt() ?? 0,
    origin: DownloadOrigin.fromName(json['origin'] as String?),
  );

  /// Guarded decode: returns null for a single corrupt entry instead of
  /// throwing and wiping the whole download library.
  static DownloadedSong? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final entry = DownloadedSong.fromJson(
        raw.map((k, v) => MapEntry(k.toString(), v)),
      );
      if (entry.song.videoId.isEmpty || entry.filePath.isEmpty) return null;
      return entry;
    } catch (_) {
      return null;
    }
  }
}

/// Outcome of [DownloadService.retagExistingDownloads].
class RetagDownloadsResult {
  final int total;
  final int tagged;
  final int skipped;
  final int failed;
  final int artworkMissing;

  const RetagDownloadsResult({
    required this.total,
    required this.tagged,
    required this.skipped,
    required this.failed,
    required this.artworkMissing,
  });
}

class DownloadService {
  DownloadService._();
  static final DownloadService instance = DownloadService._();

  static const String _prefDownloads = 'dwani_downloaded_songs';

  /// SharedPreferences key for "Embed album art in downloads" (Settings).
  static const String embedAlbumArtPrefKey = 'dwani_embed_album_art';
  static const int _chunkBytes = 512 * 1024;
  static const Duration _headerTimeout = Duration(seconds: 30);

  /// Max gap between body chunks before a download is treated as stalled.
  @visibleForTesting
  Duration debugIdleTimeout = const Duration(seconds: 30);

  final http.Client _client = http.Client();
  @visibleForTesting
  http.Client? debugClient;
  @visibleForTesting
  Future<Directory> Function()? debugDirectoryProvider;
  @visibleForTesting
  Future<AudioStreamInfo> Function(SongItem song, AudioQualityTier quality)?
  debugStreamResolver;

  /// Test override for the embed-album-art setting.
  @visibleForTesting
  bool? debugEmbedMetadata;

  final Map<String, DownloadedSong> _downloads = {};
  final Map<String, double> _progress = {};
  final Map<String, Future<DownloadedSong>> _inFlight = {};

  /// videoIds whose in-flight download was removed by the user. Checked
  /// during transfer and before the entry is committed, so removing a song
  /// mid-download is not undone when the transfer finishes.
  final Set<String> _cancelled = {};

  http.Client get _http => debugClient ?? _client;

  List<DownloadedSong> get entries {
    final list = _downloads.values.toList();
    list.sort((a, b) => b.downloadedAtMs.compareTo(a.downloadedAtMs));
    return List.unmodifiable(list);
  }

  List<SongItem> get songs =>
      entries.map((e) => e.song).toList(growable: false);

  int get totalBytes =>
      _downloads.values.fold(0, (sum, e) => sum + e.fileSizeBytes);

  bool isDownloaded(String videoId) {
    final entry = _downloads[videoId];
    if (entry == null || entry.filePath.isEmpty) return false;
    return File(entry.filePath).existsSync();
  }

  bool isDownloading(String videoId) => _progress.containsKey(videoId);

  double? progressOf(String videoId) => _progress[videoId];

  DownloadedSong? getEntry(String videoId) => _downloads[videoId];

  String? getLocalFilePath(String videoId) {
    final entry = _downloads[videoId];
    if (entry == null || entry.filePath.isEmpty) return null;
    return File(entry.filePath).existsSync() ? entry.filePath : null;
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefDownloads);
    _downloads.clear();
    if (raw == null || raw.isEmpty) return;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! List) return;
    var changed = false;
    for (final item in decoded) {
      // Per-entry guard: one corrupt entry must not wipe the library.
      final entry = DownloadedSong.tryFromJson(item);
      if (entry == null) {
        changed = true;
        continue;
      }
      if (File(entry.filePath).existsSync()) {
        _downloads[entry.song.videoId] = entry;
      } else {
        changed = true;
      }
    }
    if (changed) {
      await _persist();
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(entries.map((e) => e.toJson()).toList());
    await prefs.setString(_prefDownloads, encoded);
  }

  Future<Directory> _resolveDownloadDirectory() async {
    if (debugDirectoryProvider != null) {
      final dir = await debugDirectoryProvider!();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }
    final base = await getApplicationSupportDirectory();
    final dir = Directory(
      '${base.path}${Platform.pathSeparator}dwani_downloads',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<AudioStreamInfo> _resolveStream(
    SongItem song,
    AudioQualityTier quality,
    AudioFormatPreference format,
  ) async {
    if (debugStreamResolver != null) {
      return debugStreamResolver!(song, quality);
    }
    if (LosslessModuleService.instance.isConfigured) {
      final moduleStream = await LosslessModuleService.instance.resolveStream(
        song,
        quality: quality,
        format: format,
      );
      if (moduleStream != null) {
        return moduleStream;
      }
    }
    return YtMusicService.instance.getAudioStreamInfo(
      song.videoId,
      quality: quality,
      format: format,
    );
  }

  static String _extensionFor(AudioStreamInfo info) {
    final mime = (info.mimeType ?? '').toLowerCase();
    final codec = (info.codec ?? '').toLowerCase();
    if (mime.contains('webm')) return 'webm';
    if (mime.contains('ogg') || mime.contains('opus')) return 'ogg';
    if (mime.contains('mpeg') || mime.contains('mp3')) return 'mp3';
    if (mime.contains('flac') || codec.contains('flac')) return 'flac';
    if (mime.contains('wav') || mime.contains('pcm') || codec.contains('pcm')) {
      return 'wav';
    }
    if (mime.contains('alac') ||
        codec.contains('alac') ||
        mime.contains('mp4') ||
        mime.contains('m4a') ||
        mime.contains('aac')) {
      return 'm4a';
    }
    final path = Uri.tryParse(info.url)?.path.toLowerCase() ?? '';
    for (final ext in const [
      'm4a',
      'mp4',
      'webm',
      'mp3',
      'flac',
      'wav',
      'ogg',
    ]) {
      if (path.endsWith('.$ext')) return ext == 'mp4' ? 'm4a' : ext;
    }
    return 'm4a';
  }

  static String _safeFileStem(String videoId) {
    final cleaned = videoId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return cleaned.isEmpty ? 'track' : cleaned;
  }

  Future<DownloadedSong> downloadSong(
    SongItem song, {
    AudioQualityTier quality = AudioQualityTier.lossless,
    AudioFormatPreference format = AudioFormatPreference.auto,
    DownloadOrigin origin = DownloadOrigin.manual,
    void Function(double progress)? onProgress,
  }) {
    final existingFuture = _inFlight[song.videoId];
    if (existingFuture != null) return existingFuture;

    _cancelled.remove(song.videoId);
    final future = _performDownload(
      song,
      quality: quality,
      format: format,
      origin: origin,
      onProgress: onProgress,
    );
    _inFlight[song.videoId] = future;
    // Listen for cleanup without creating an unhandled-error future:
    // whenComplete() alone derives a future nobody listens to, so every
    // failed download used to surface as an unhandled async error.
    unawaited(
      future.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
        if (identical(_inFlight[song.videoId], future)) {
          _inFlight.remove(song.videoId);
        }
      }),
    );
    return future;
  }

  void _throwIfCancelled(String videoId) {
    if (_cancelled.contains(videoId)) {
      throw DownloadCancelledException(videoId);
    }
  }

  Future<DownloadedSong> _performDownload(
    SongItem song, {
    required AudioQualityTier quality,
    required AudioFormatPreference format,
    required DownloadOrigin origin,
    void Function(double progress)? onProgress,
  }) async {
    _progress[song.videoId] = 0.0;
    onProgress?.call(0.0);

    File? partFile;
    String? committedPath;
    try {
      final info = await _resolveStream(song, quality, format);
      _throwIfCancelled(song.videoId);
      final dir = await _resolveDownloadDirectory();
      final ext = _extensionFor(info);
      final stem = _safeFileStem(song.videoId);
      final finalPath = '${dir.path}${Platform.pathSeparator}$stem.$ext';
      partFile = File('$finalPath.part');
      if (await partFile.exists()) {
        await partFile.delete();
      }

      var receivedBytes = 0;
      int? totalBytes;
      IOSink? sink;

      void reportProgress() {
        final total = totalBytes;
        if (total != null && total > 0) {
          final p = (receivedBytes / total).clamp(0.0, 1.0);
          _progress[song.videoId] = p;
          onProgress?.call(p);
        }
      }

      /// Streams one response body into the part file. When [restart] is
      /// true the part file is truncated first (server ignored our Range
      /// request and sent the whole file with 200).
      Future<int> consumeBody(
        http.StreamedResponse resp, {
        required bool restart,
      }) async {
        if (restart) {
          await sink?.flush();
          await sink?.close();
          sink = null;
          if (await partFile!.exists()) await partFile!.delete();
          receivedBytes = 0;
        }
        sink ??= partFile!.openWrite(mode: FileMode.append);
        var bodyBytes = 0;
        await for (final chunk in resp.stream.timeout(debugIdleTimeout)) {
          _throwIfCancelled(song.videoId);
          sink!.add(chunk);
          bodyBytes += chunk.length;
          receivedBytes += chunk.length;
          reportProgress();
        }
        return bodyBytes;
      }

      Future<http.StreamedResponse> requestRange(int start, int end) async {
        final req = http.Request('GET', Uri.parse(info.url))
          ..headers.addAll(info.headers)
          ..headers['Range'] = 'bytes=$start-$end';
        final resp = await _http.send(req).timeout(_headerTimeout);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          final sub = resp.stream.listen((_) {});
          await sub.cancel();
          throw Exception('Download failed (HTTP ${resp.statusCode})');
        }
        return resp;
      }

      try {
        // First chunk: establishes whether the server honours Range and,
        // for 206, the authoritative total from Content-Range.
        var resp = await requestRange(0, _chunkBytes - 1);
        if (resp.statusCode == 200) {
          // Range ignored: this body is the whole file.
          totalBytes = resp.contentLength;
          await consumeBody(resp, restart: false);
        } else if (resp.statusCode == 206) {
          final range = ContentRange.tryParse(resp.headers['content-range']);
          if (range == null || range.start != 0) {
            final sub = resp.stream.listen((_) {});
            await sub.cancel();
            throw Exception('Download failed (invalid Content-Range)');
          }
          totalBytes = range.total;
          final bodyBytes = await consumeBody(resp, restart: false);
          if (bodyBytes != range.length) {
            throw Exception(
              'Download truncated ($bodyBytes of ${range.length} bytes)',
            );
          }

          // Remaining chunks until the file is complete. With an unknown
          // total (`bytes 0-524287/*`) keep going until a short chunk.
          while (totalBytes == null || receivedBytes < totalBytes) {
            _throwIfCancelled(song.videoId);
            final start = receivedBytes;
            final end = totalBytes == null
                ? start + _chunkBytes - 1
                : (start + _chunkBytes - 1).clamp(start, totalBytes - 1);
            resp = await requestRange(start, end);
            if (resp.statusCode == 200) {
              // Server stopped honouring Range mid-download: restart from
              // this whole-file body instead of appending it (which used
              // to produce a corrupt, doubled file).
              totalBytes = resp.contentLength;
              await consumeBody(resp, restart: true);
              break;
            }
            if (resp.statusCode != 206) {
              final sub = resp.stream.listen((_) {});
              await sub.cancel();
              throw Exception(
                'Download chunk failed (HTTP ${resp.statusCode})',
              );
            }
            final chunkRange = ContentRange.tryParse(
              resp.headers['content-range'],
            );
            if (chunkRange == null || chunkRange.start != start) {
              final sub = resp.stream.listen((_) {});
              await sub.cancel();
              throw Exception('Download failed (invalid Content-Range)');
            }
            if (chunkRange.total != null) {
              if (totalBytes != null && chunkRange.total != totalBytes) {
                final sub = resp.stream.listen((_) {});
                await sub.cancel();
                throw Exception('Download failed (size changed mid-download)');
              }
              totalBytes = chunkRange.total;
            }
            final chunkBytes = await consumeBody(resp, restart: false);
            if (chunkBytes != chunkRange.length) {
              throw Exception(
                'Download truncated ($chunkBytes of ${chunkRange.length} bytes)',
              );
            }
            if (chunkBytes == 0) break;
            if (totalBytes == null && chunkBytes < _chunkBytes) break;
          }
        } else {
          final sub = resp.stream.listen((_) {});
          await sub.cancel();
          throw Exception('Download failed (HTTP ${resp.statusCode})');
        }
        await sink?.flush();
      } finally {
        await sink?.close();
        sink = null;
      }

      _throwIfCancelled(song.videoId);

      if (receivedBytes <= 0) {
        throw Exception('Downloaded audio file is empty');
      }
      if (totalBytes != null && receivedBytes != totalBytes) {
        throw Exception(
          'Download incomplete ($receivedBytes of $totalBytes bytes)',
        );
      }

      // Reject HTML/JSON error pages served with a 200 status.
      final head = await partFile
          .openRead(0, 64)
          .fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk));
      if (!looksLikeAudioPayload(head)) {
        throw Exception('Downloaded file is not audio (server error page?)');
      }

      final finalFile = File(finalPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);
      partFile = null;
      committedPath = finalPath;

      // Embed title/artist/album + cover art so the file carries its
      // artwork in other players too. Best-effort: any tagging failure
      // keeps the untouched download.
      if (await _embedMetadataEnabled()) {
        try {
          final tagged = await _tagDownloadedFile(
            finalPath,
            song,
            info.mimeType ?? 'audio/mp4',
          );
          if (tagged != null) receivedBytes = tagged.$1;
        } catch (_) {}
      }
      _throwIfCancelled(song.videoId);

      final entry = DownloadedSong(
        song: song,
        filePath: finalPath,
        fileSizeBytes: receivedBytes,
        mimeType: info.mimeType ?? 'audio/mp4',
        codec: info.codec,
        bitrateBps: info.bitrateBps,
        sampleRateHz: info.sampleRateHz,
        bitDepth: info.bitDepth,
        channels: info.channels,
        downloadedAtMs: DateTime.now().millisecondsSinceEpoch,
        origin: origin,
      );
      _downloads[song.videoId] = entry;
      _progress.remove(song.videoId);
      onProgress?.call(1.0);
      await _persist();
      return entry;
    } catch (e) {
      _progress.remove(song.videoId);
      if (e is DownloadCancelledException && committedPath != null) {
        try {
          final f = File(committedPath);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      if (partFile != null) {
        try {
          if (await partFile.exists()) {
            await partFile.delete();
          }
        } catch (_) {}
      }
      rethrow;
    } finally {
      _cancelled.remove(song.videoId);
    }
  }


  Future<bool> _embedMetadataEnabled() async {
    if (debugEmbedMetadata != null) return debugEmbedMetadata!;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(embedAlbumArtPrefKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Fetches cover artwork (JPEG/PNG/WebP/GIF, capped at 5 MB).
  /// Returns null when unavailable — tagging then writes text only.
  Future<(Uint8List, String)?> _fetchArtwork(SongItem song) async {
    final urls = <String>[
      if (song.highResThumbnail.isNotEmpty) song.highResThumbnail,
      ...song.thumbnailFallbacks,
      if (song.thumbnailUrl.isNotEmpty) song.thumbnailUrl,
    ];
    final seen = <String>{};
    for (final url in urls) {
      if (!seen.add(url)) continue;
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) continue;
      try {
        final resp = await _http
            .get(uri, headers: const {'User-Agent': 'Spotune/1.2'})
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode != 200) continue;
        final bytes = resp.bodyBytes;
        if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) continue;
        final mime = _imageMimeType(bytes);
        if (mime == null) continue;
        return (bytes, mime);
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static String? _imageMimeType(Uint8List b) {
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (b.length >= 8 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47) {
      return 'image/png';
    }
    if (b.length >= 12 &&
        String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    if (b.length >= 6 && String.fromCharCodes(b.sublist(0, 3)) == 'GIF') {
      return 'image/gif';
    }
    return null;
  }

  /// Embeds title/artist/album + cover art into the file at [path].
  ///
  /// Returns (newSize, artworkEmbedded), or null when the format cannot
  /// be tagged safely. The write is atomic (temp file, then swap with a
  /// backup), so the original survives any failure. Never throws for
  /// tagging problems — callers treat null as "keep the download as-is".
  Future<(int, bool)?> _tagDownloadedFile(
    String path,
    SongItem song,
    String mimeType,
  ) async {
    final file = File(path);
    final artwork = await _fetchArtwork(song);
    final metadata = AudioFileMetadata(
      title: song.title,
      artist: song.artistText,
      album: song.album?.name,
      artworkBytes: artwork?.$1,
      artworkMimeType: artwork?.$2,
    );
    final original = await file.readAsBytes();
    final ext = path.contains('.') ? path.split('.').last : null;
    final tagged = await compute(tagAudioBytesIsolate, (
      original,
      metadata,
      ext,
      mimeType,
    ));
    if (tagged == null) return null;
    if (tagged.length == original.length && _bytesEqual(tagged, original)) {
      // Already tagged (e.g. WebM with Tags+Attachments): nothing to do,
      // but report success so "fix existing" counts it as done.
      return (original.length, artwork != null);
    }
    final tmpFile = File('$path.tagtmp');
    final bakFile = File('$path.tagbak');
    try {
      await tmpFile.writeAsBytes(tagged, flush: true);
      if (await bakFile.exists()) await bakFile.delete();
      await file.rename(bakFile.path);
      try {
        await tmpFile.rename(path);
      } catch (_) {
        // Roll back so the download is never lost.
        await bakFile.rename(path);
        rethrow;
      }
      try {
        await bakFile.delete();
      } catch (_) {}
    } catch (_) {
      try {
        if (await tmpFile.exists()) await tmpFile.delete();
      } catch (_) {}
      return null;
    }
    return (tagged.length, artwork != null);
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Re-tags every existing download with embedded metadata/artwork,
  /// using the stored song info. Unsupported formats are skipped and
  /// left byte-for-byte untouched.
  Future<RetagDownloadsResult> retagExistingDownloads({
    void Function(int done, int total)? onProgress,
  }) async {
    final all = entries;
    var tagged = 0;
    var skipped = 0;
    var failed = 0;
    var artworkMissing = 0;
    for (var i = 0; i < all.length; i++) {
      final entry = all[i];
      try {
        if (!File(entry.filePath).existsSync()) {
          failed++;
        } else {
          final result = await _tagDownloadedFile(
            entry.filePath,
            entry.song,
            entry.mimeType,
          );
          if (result == null) {
            skipped++;
          } else {
            tagged++;
            if (!result.$2) artworkMissing++;
            if (result.$1 != entry.fileSizeBytes) {
              _downloads[entry.song.videoId] = entry.copyWith(
                fileSizeBytes: result.$1,
              );
            }
          }
        }
      } catch (_) {
        failed++;
      }
      onProgress?.call(i + 1, all.length);
    }
    await _persist();
    return RetagDownloadsResult(
      total: all.length,
      tagged: tagged,
      skipped: skipped,
      failed: failed,
      artworkMissing: artworkMissing,
    );
  }

  Future<void> removeDownload(String videoId) async {
    // If a transfer is in flight, flag it so completion does not resurrect
    // the entry the user just removed.
    if (_inFlight.containsKey(videoId)) {
      _cancelled.add(videoId);
    }
    final removed = _downloads.remove(videoId);
    if (removed != null && removed.filePath.isNotEmpty) {
      try {
        final f = File(removed.filePath);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    }
    await _persist();
  }

  Future<void> clearAllDownloads() async {
    _cancelled.addAll(_inFlight.keys);
    final all = _downloads.values.toList();
    _downloads.clear();
    for (final entry in all) {
      if (entry.filePath.isEmpty) continue;
      try {
        final f = File(entry.filePath);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    }
    await _persist();
  }
}
