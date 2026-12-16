import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import 'jiosaavn_service.dart';
import 'lossless_module_service.dart';
import 'ytmusic_service.dart';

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
  });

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
      );
}

class DownloadService {
  DownloadService._();
  static final DownloadService instance = DownloadService._();

  static const String _prefDownloads = 'dwani_downloaded_songs';

  final http.Client _client = http.Client();
  @visibleForTesting
  http.Client? debugClient;
  @visibleForTesting
  Future<Directory> Function()? debugDirectoryProvider;
  @visibleForTesting
  Future<AudioStreamInfo> Function(SongItem song, AudioQualityTier quality)?
      debugStreamResolver;

  final Map<String, DownloadedSong> _downloads = {};
  final Map<String, double> _progress = {};
  final Map<String, Future<DownloadedSong>> _inFlight = {};

  http.Client get _http => debugClient ?? _client;

  List<DownloadedSong> get entries {
    final list = _downloads.values.toList();
    list.sort((a, b) => b.downloadedAtMs.compareTo(a.downloadedAtMs));
    return List.unmodifiable(list);
  }

  List<SongItem> get songs => entries.map((e) => e.song).toList(growable: false);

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
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      var changed = false;
      for (final item in list) {
        final entry = DownloadedSong.fromJson(item as Map<String, dynamic>);
        if (entry.filePath.isNotEmpty && File(entry.filePath).existsSync()) {
          _downloads[entry.song.videoId] = entry;
        } else {
          changed = true;
        }
      }
      if (changed) {
        await _persist();
      }
    } catch (_) {
      _downloads.clear();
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
    if (JioSaavnService.isSaavnSongId(song.videoId)) {
      try {
        return await JioSaavnService.instance.getAudioStreamInfo(
          song.videoId,
          quality: quality,
        );
      } catch (_) {
        final query = '${song.title} ${song.artistText}'.trim();
        final ytResults = await YtMusicService.instance.search(
          query,
          filter: SearchFilter.songs,
        );
        if (ytResults.songs.isNotEmpty) {
          return YtMusicService.instance.getAudioStreamInfo(
            ytResults.songs.first.videoId,
            quality: quality,
            format: format,
          );
        }
        rethrow;
      }
    }
    try {
      return await YtMusicService.instance.getAudioStreamInfo(
        song.videoId,
        quality: quality,
        format: format,
      );
    } catch (_) {
      final query = '${song.title} ${song.artistText}'.trim();
      final saavnResults = await JioSaavnService.instance.searchSongs(
        query,
        limit: 3,
      );
      if (saavnResults.isNotEmpty) {
        return JioSaavnService.instance.getAudioStreamInfo(
          saavnResults.first.videoId,
          quality: quality,
        );
      }
      rethrow;
    }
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
    for (final ext in const ['m4a', 'mp4', 'webm', 'mp3', 'flac', 'wav', 'ogg']) {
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
    void Function(double progress)? onProgress,
  }) {
    final existingFuture = _inFlight[song.videoId];
    if (existingFuture != null) return existingFuture;

    final future = _performDownload(
      song,
      quality: quality,
      format: format,
      onProgress: onProgress,
    );
    _inFlight[song.videoId] = future;
    future.whenComplete(() => _inFlight.remove(song.videoId));
    return future;
  }

  static int? _parseTotalFromContentRange(String? contentRange) {
    if (contentRange == null) return null;
    final slash = contentRange.lastIndexOf('/');
    if (slash < 0 || slash + 1 >= contentRange.length) return null;
    final tail = contentRange.substring(slash + 1).trim();
    if (tail == '*') return null;
    return int.tryParse(tail);
  }

  Future<DownloadedSong> _performDownload(
    SongItem song, {
    required AudioQualityTier quality,
    required AudioFormatPreference format,
    void Function(double progress)? onProgress,
  }) async {
    _progress[song.videoId] = 0.0;
    onProgress?.call(0.0);

    File? partFile;
    try {
      final info = await _resolveStream(song, quality, format);
      final dir = await _resolveDownloadDirectory();
      final ext = _extensionFor(info);
      final stem = _safeFileStem(song.videoId);
      final finalPath = '${dir.path}${Platform.pathSeparator}$stem.$ext';
      partFile = File('$finalPath.part');
      if (await partFile.exists()) {
        await partFile.delete();
      }

      const chunkBytes = 512 * 1024;
      final firstReq = http.Request('GET', Uri.parse(info.url))
        ..headers.addAll(info.headers)
        ..headers['Range'] = 'bytes=0-${chunkBytes - 1}';

      final firstResp = await _http
          .send(firstReq)
          .timeout(const Duration(seconds: 30));

      if (firstResp.statusCode < 200 || firstResp.statusCode >= 300) {
        final sub = firstResp.stream.listen((_) {});
        await sub.cancel();
        throw Exception('Download failed (HTTP ${firstResp.statusCode})');
      }

      final totalFromRange =
          _parseTotalFromContentRange(firstResp.headers['content-range']);
      final totalBytes = totalFromRange ?? firstResp.contentLength ?? 0;
      var receivedBytes = 0;
      final sink = partFile.openWrite();
      try {
        await for (final chunk in firstResp.stream) {
          sink.add(chunk);
          receivedBytes += chunk.length;
          if (totalBytes > 0) {
            final p = (receivedBytes / totalBytes).clamp(0.0, 1.0);
            _progress[song.videoId] = p;
            onProgress?.call(p);
          }
        }

        if (firstResp.statusCode == 206 &&
            totalBytes > 0 &&
            receivedBytes > 0 &&
            receivedBytes < totalBytes) {
          while (receivedBytes < totalBytes) {
            final end =
                (receivedBytes + chunkBytes - 1).clamp(receivedBytes, totalBytes - 1);
            final chunkReq = http.Request('GET', Uri.parse(info.url))
              ..headers.addAll(info.headers)
              ..headers['Range'] = 'bytes=$receivedBytes-$end';
            final chunkResp = await _http
                .send(chunkReq)
                .timeout(const Duration(seconds: 30));
            if (chunkResp.statusCode < 200 || chunkResp.statusCode >= 300) {
              final sub = chunkResp.stream.listen((_) {});
              await sub.cancel();
              throw Exception(
                  'Download chunk failed (HTTP ${chunkResp.statusCode})');
            }
            var chunkReceived = 0;
            await for (final chunk in chunkResp.stream) {
              sink.add(chunk);
              receivedBytes += chunk.length;
              chunkReceived += chunk.length;
              final p = (receivedBytes / totalBytes).clamp(0.0, 1.0);
              _progress[song.videoId] = p;
              onProgress?.call(p);
            }
            if (chunkReceived == 0) break;
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (receivedBytes <= 0) {
        throw Exception('Downloaded audio file is empty');
      }

      final finalFile = File(finalPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);
      partFile = null;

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
      );
      _downloads[song.videoId] = entry;
      _progress.remove(song.videoId);
      onProgress?.call(1.0);
      await _persist();
      return entry;
    } catch (_) {
      _progress.remove(song.videoId);
      if (partFile != null) {
        try {
          if (await partFile.exists()) {
            await partFile.delete();
          }
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<void> removeDownload(String videoId) async {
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
