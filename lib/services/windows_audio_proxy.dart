import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'ytmusic_service.dart';

/// Rewrites any `edts` box inside `moov -> trak` to `free` when the container is
/// a fragmented MP4 (`moov` contains `mvex`).
///
/// Windows Media Foundation's fragmented-MP4 demuxer mishandles YouTube DASH
/// `edts`/`elst` edit lists (typically a 1600-sample AAC priming delay), causing
/// playback to stall at 0:00 and jump straight to `MF_MEDIA_ENGINE_EVENT_ENDED`
/// after a couple of seconds, which triggers false auto-skipping.
/// Replacing the 4-byte box tag `edts` with `free` keeps every byte offset
/// intact while allowing Media Foundation to play the full track cleanly.
@visibleForTesting
void neutralizeFragmentedMp4Edts(Uint8List data, int startOffset) {
  if (startOffset != 0 || data.length < 32) return;
  final bd = ByteData.sublistView(data);
  var off = 0;
  while (off + 8 <= data.length) {
    final size = bd.getUint32(off);
    if (size < 8 || off + size > data.length) break;
    final type = _readBoxType(data, off + 4);
    if (type == 'moov') {
      _walkMoov(data, bd, off + 8, off + size);
      break;
    }
    off += size;
  }
}

void _walkMoov(Uint8List data, ByteData bd, int start, int end) {
  var hasMvex = false;
  var off = start;
  while (off + 8 <= end) {
    final size = bd.getUint32(off);
    if (size < 8 || off + size > end) break;
    if (_readBoxType(data, off + 4) == 'mvex') {
      hasMvex = true;
      break;
    }
    off += size;
  }
  if (!hasMvex) return;

  off = start;
  while (off + 8 <= end) {
    final size = bd.getUint32(off);
    if (size < 8 || off + size > end) break;
    if (_readBoxType(data, off + 4) == 'trak') {
      _walkTrak(data, bd, off + 8, off + size);
    }
    off += size;
  }
}

void _walkTrak(Uint8List data, ByteData bd, int start, int end) {
  var off = start;
  while (off + 8 <= end) {
    final size = bd.getUint32(off);
    if (size < 8 || off + size > end) break;
    if (_readBoxType(data, off + 4) == 'edts') {
      data[off + 4] = 0x66; // f
      data[off + 5] = 0x72; // r
      data[off + 6] = 0x65; // e
      data[off + 7] = 0x65; // e
    }
    off += size;
  }
}

String _readBoxType(Uint8List data, int offset) =>
    String.fromCharCodes(data, offset, offset + 4);

class _InitialChunkResult {
  final int statusCode;
  final Uint8List bytes;
  final int? totalLength;
  final String contentType;

  const _InitialChunkResult({
    required this.statusCode,
    required this.bytes,
    required this.totalLength,
    required this.contentType,
  });
}

class _ProxiedStreamEntry {
  final AudioStreamInfo info;
  final String contentType;
  final bool patchEdts;
  bool disposed = false;
  Future<_InitialChunkResult>? initialChunkFuture;

  _ProxiedStreamEntry({
    required this.info,
    required this.contentType,
    this.patchEdts = true,
  });
}

/// Local loopback HTTP proxy for Windows playback via Media Foundation.
///
/// Solves three Windows `IMFSourceResolver` limitations with YouTube streams:
/// 1. Forwards the per-client `User-Agent` / headers required by `googlevideo`.
/// 2. Streams in bounded 512 KB `Range` chunks so YouTube does not throttle
///    open-ended `GET` requests.
/// 3. Patches fragmented-MP4 `edts` boxes to `free` on byte-0 reads so
///    Media Foundation does not spuriously emit `MF_MEDIA_ENGINE_EVENT_ENDED`.
class WindowsAudioProxy {
  WindowsAudioProxy._();
  static final WindowsAudioProxy instance = WindowsAudioProxy._();

  static const int _chunkSize = 256 * 1024;
  static const int _maxActiveStreams = 3;

  HttpServer? _server;
  Future<HttpServer>? _startingFuture;
  http.Client? _client;
  final Map<String, _ProxiedStreamEntry> _entries = {};
  int _nextId = 0;

  http.Client get _httpClient => _client ??= http.Client();

  bool shouldProxy(AudioStreamInfo info) {
    final uri = Uri.tryParse(info.url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    final mime = (info.mimeType ?? '').toLowerCase();
    if (mime.contains('mpegurl') || uri.path.toLowerCase().endsWith('.m3u8')) {
      return false;
    }
    return true;
  }

  Future<String> registerStream(
    AudioStreamInfo info, {
    bool patchEdts = true,
  }) async {
    if (!shouldProxy(info)) return info.url;
    final server = await _ensureServer();

    final id = 's${++_nextId}';
    final contentType = _normalizeContentType(info.mimeType);
    final ext = _extensionForMime(contentType);

    // Mark older entries disposed so any lingering chunk loops abort promptly.
    for (final existing in _entries.values) {
      existing.disposed = true;
    }
    final entry = _ProxiedStreamEntry(
      info: info,
      contentType: contentType,
      patchEdts: patchEdts,
    );
    _entries[id] = entry;
    while (_entries.length > _maxActiveStreams) {
      final oldestKey = _entries.keys.first;
      _entries.remove(oldestKey)?.disposed = true;
    }

    // Start prefetching the initial chunk immediately while Media Foundation initializes.
    unawaited(_getInitialChunk(entry).then((_) {}, onError: (_) {}));

    return 'http://${server.address.address}:${server.port}/$id$ext';
  }

  void invalidateAll() {
    for (final entry in _entries.values) {
      entry.disposed = true;
    }
  }

  Future<HttpServer> _ensureServer() async {
    final existing = _server;
    if (existing != null) return existing;
    final inflight = _startingFuture;
    if (inflight != null) return inflight;

    final future = HttpServer.bind(InternetAddress.loopbackIPv4, 0).then((srv) {
      _server = srv;
      _startingFuture = null;
      srv.listen(_handleRequest);
      return srv;
    }).catchError((Object error, StackTrace stack) {
      _startingFuture = null;
      Error.throwWithStackTrace(error, stack);
    });
    _startingFuture = future;
    return future;
  }

  String _normalizeContentType(String? mimeType) {
    final raw = (mimeType ?? '').split(';').first.trim().toLowerCase();
    if (raw.isEmpty) return 'audio/mp4';
    return raw;
  }

  String _extensionForMime(String mime) {
    if (mime.contains('mp4') || mime.contains('aac') || mime.contains('m4a')) {
      return '.m4a';
    }
    if (mime.contains('webm')) return '.webm';
    if (mime.contains('mpeg') || mime.contains('mp3')) return '.mp3';
    if (mime.contains('ogg') || mime.contains('opus')) return '.ogg';
    if (mime.contains('flac')) return '.flac';
    if (mime.contains('wav')) return '.wav';
    return '.m4a';
  }

  Future<_InitialChunkResult> _getInitialChunk(_ProxiedStreamEntry entry) {
    final existing = entry.initialChunkFuture;
    if (existing != null) return existing;

    final future = _fetchInitialChunk(entry).catchError((Object e, StackTrace st) {
      entry.initialChunkFuture = null;
      Error.throwWithStackTrace(e, st);
    });
    entry.initialChunkFuture = future;
    return future;
  }

  Future<_InitialChunkResult> _fetchInitialChunk(_ProxiedStreamEntry entry) async {
    final resp = await _httpClient
        .get(
          Uri.parse(entry.info.url),
          headers: {
            ...entry.info.headers,
            'Range': 'bytes=0-${_chunkSize - 1}',
          },
        )
        .timeout(const Duration(seconds: 12));

    final bytes = Uint8List.fromList(resp.bodyBytes);
    if (entry.patchEdts && (resp.statusCode == 200 || resp.statusCode == 206)) {
      neutralizeFragmentedMp4Edts(bytes, 0);
    }

    int? totalLen = _parseTotalFromContentRange(resp.headers['content-range']);
    if (totalLen == null && resp.statusCode == 200) {
      totalLen = int.tryParse(resp.headers['content-length'] ?? '') ??
          bytes.length;
    }

    return _InitialChunkResult(
      statusCode: resp.statusCode,
      bytes: bytes,
      totalLength: totalLen,
      contentType: entry.contentType,
    );
  }

  int? _parseTotalFromContentRange(String? contentRange) {
    if (contentRange == null) return null;
    final slash = contentRange.lastIndexOf('/');
    if (slash < 0 || slash + 1 >= contentRange.length) return null;
    final tail = contentRange.substring(slash + 1).trim();
    if (tail == '*') return null;
    return int.tryParse(tail);
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final segments = req.uri.pathSegments;
    if (segments.isEmpty) {
      req.response.statusCode = HttpStatus.notFound;
      await _safeClose(req.response);
      return;
    }
    final key = segments.last.split('.').first;
    final entry = _entries[key];
    if (entry == null || entry.disposed) {
      req.response.statusCode = HttpStatus.notFound;
      await _safeClose(req.response);
      return;
    }

    var clientClosed = false;
    unawaited(
      req.response.done.then(
        (_) => clientClosed = true,
        onError: (_) => clientClosed = true,
      ),
    );

    try {
      final init = await _getInitialChunk(entry);
      if (clientClosed || entry.disposed) {
        await _safeClose(req.response);
        return;
      }

      if (init.statusCode >= 400) {
        req.response.statusCode = init.statusCode;
        await _safeClose(req.response);
        return;
      }

      if (req.method == 'HEAD') {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.set('Accept-Ranges', 'bytes');
        req.response.headers.set('Content-Type', init.contentType);
        if (init.totalLength != null) {
          req.response.contentLength = init.totalLength!;
        }
        await _safeClose(req.response);
        return;
      }

      final rangeHeader = req.headers.value('range');
      final rangeMatch = rangeHeader != null
          ? RegExp(r'bytes=(\d+)-(\d*)').firstMatch(rangeHeader)
          : null;

      if (rangeMatch != null) {
        final start = int.parse(rangeMatch.group(1)!);
        final endStr = rangeMatch.group(2)!;
        final totalLen = init.totalLength;

        if (endStr.isNotEmpty) {
          final requestedEnd = int.parse(endStr);
          final clampedEnd = totalLen != null
              ? requestedEnd.clamp(start, totalLen - 1)
              : requestedEnd;
          await _serveBoundedRange(
            req,
            entry,
            init,
            start: start,
            end: clampedEnd,
            isClientClosed: () => clientClosed || entry.disposed,
          );
          return;
        }

        // Open-ended range `bytes=start-`
        await _serveStreamFrom(
          req,
          entry,
          init,
          start: start,
          sendPartialStatus: true,
          isClientClosed: () => clientClosed || entry.disposed,
        );
        return;
      }

      // Unranged GET: stream from byte 0
      await _serveStreamFrom(
        req,
        entry,
        init,
        start: 0,
        sendPartialStatus: false,
        isClientClosed: () => clientClosed || entry.disposed,
      );
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
      await _safeClose(req.response);
    }
  }

  Future<void> _serveBoundedRange(
    HttpRequest req,
    _ProxiedStreamEntry entry,
    _InitialChunkResult init, {
    required int start,
    required int end,
    required bool Function() isClientClosed,
  }) async {
    if (end < start) {
      req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      await _safeClose(req.response);
      return;
    }

    final totalLen = init.totalLength;
    if (end < init.bytes.length) {
      final slice = Uint8List.sublistView(init.bytes, start, end + 1);
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set('Accept-Ranges', 'bytes');
      req.response.headers.set('Content-Type', init.contentType);
      if (totalLen != null) {
        req.response.headers.set(
          'Content-Range',
          'bytes $start-$end/$totalLen',
        );
      }
      req.response.contentLength = slice.length;
      req.response.add(slice);
      await _safeClose(req.response);
      return;
    }

    final length = end - start + 1;
    req.response.statusCode = HttpStatus.partialContent;
    req.response.headers.set('Accept-Ranges', 'bytes');
    req.response.headers.set('Content-Type', init.contentType);
    if (totalLen != null) {
      req.response.headers.set(
        'Content-Range',
        'bytes $start-$end/$totalLen',
      );
    }
    req.response.contentLength = length;

    var pos = start;
    if (pos < init.bytes.length) {
      final slice = Uint8List.sublistView(init.bytes, pos);
      req.response.add(slice);
      await _safeFlush(req.response);
      pos += slice.length;
    }

    while (pos <= end && !isClientClosed()) {
      final chunkEnd = (pos + _chunkSize - 1).clamp(pos, end);
      final resp = await _httpClient
          .get(
            Uri.parse(entry.info.url),
            headers: {
              ...entry.info.headers,
              'Range': 'bytes=$pos-$chunkEnd',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 206 && resp.statusCode != 200) break;
      if (resp.bodyBytes.isEmpty || isClientClosed()) break;
      req.response.add(resp.bodyBytes);
      await _safeFlush(req.response);
      pos += resp.bodyBytes.length;
    }
    await _safeClose(req.response);
  }

  Future<void> _serveStreamFrom(
    HttpRequest req,
    _ProxiedStreamEntry entry,
    _InitialChunkResult init, {
    required int start,
    required bool sendPartialStatus,
    required bool Function() isClientClosed,
  }) async {
    final totalLen = init.totalLength;
    if (totalLen == null) {
      // Upstream did not report total length; serve the initial payload.
      req.response.statusCode =
          sendPartialStatus ? HttpStatus.partialContent : HttpStatus.ok;
      req.response.headers.set('Accept-Ranges', 'bytes');
      req.response.headers.set('Content-Type', init.contentType);
      if (start < init.bytes.length) {
        final slice = Uint8List.sublistView(init.bytes, start);
        req.response.contentLength = slice.length;
        req.response.add(slice);
      } else {
        req.response.contentLength = 0;
      }
      await _safeClose(req.response);
      return;
    }

    if (start >= totalLen) {
      req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      await _safeClose(req.response);
      return;
    }

    req.response.statusCode =
        sendPartialStatus ? HttpStatus.partialContent : HttpStatus.ok;
    req.response.headers.set('Accept-Ranges', 'bytes');
    req.response.headers.set('Content-Type', init.contentType);
    if (sendPartialStatus) {
      req.response.headers.set(
        'Content-Range',
        'bytes $start-${totalLen - 1}/$totalLen',
      );
    }
    req.response.contentLength = totalLen - start;

    var pos = start;
    if (pos < init.bytes.length) {
      final slice = Uint8List.sublistView(init.bytes, pos);
      req.response.add(slice);
      await _safeFlush(req.response);
      pos += slice.length;
    }

    while (pos < totalLen && !isClientClosed()) {
      final upstreamReq = http.Request('GET', Uri.parse(entry.info.url));
      upstreamReq.headers.addAll(entry.info.headers);
      upstreamReq.headers['Range'] = 'bytes=$pos-${totalLen - 1}';
      final streamed = await _httpClient
          .send(upstreamReq)
          .timeout(const Duration(seconds: 12));
      if (streamed.statusCode != 206 && streamed.statusCode != 200) {
        final sub = streamed.stream.listen((_) {});
        await sub.cancel();
        break;
      }
      var receivedAny = false;
      final subCompleter = Completer<void>();
      late final StreamSubscription<List<int>> sub;
      sub = streamed.stream.listen(
        (chunk) {
          if (chunk.isEmpty || isClientClosed()) {
            unawaited(sub.cancel().then((_) {
              if (!subCompleter.isCompleted) subCompleter.complete();
            }));
            return;
          }
          receivedAny = true;
          final remaining = totalLen - pos;
          if (remaining <= 0) {
            unawaited(sub.cancel().then((_) {
              if (!subCompleter.isCompleted) subCompleter.complete();
            }));
            return;
          }
          final toWrite = chunk.length > remaining
              ? chunk.sublist(0, remaining)
              : chunk;
          req.response.add(toWrite);
          pos += toWrite.length;
          if (pos >= totalLen) {
            unawaited(sub.cancel().then((_) {
              if (!subCompleter.isCompleted) subCompleter.complete();
            }));
          }
        },
        onDone: () {
          if (!subCompleter.isCompleted) subCompleter.complete();
        },
        onError: (_) {
          if (!subCompleter.isCompleted) subCompleter.complete();
        },
        cancelOnError: true,
      );
      await subCompleter.future;
      await _safeFlush(req.response);
      if (!receivedAny) break;
    }

    await _safeClose(req.response);
  }

  Future<void> _safeFlush(HttpResponse response) async {
    try {
      await response.flush();
    } catch (_) {}
  }

  Future<void> _safeClose(HttpResponse response) async {
    try {
      await response.close();
    } catch (_) {}
  }

  Future<void> dispose() async {
    invalidateAll();
    _entries.clear();
    _startingFuture = null;
    final srv = _server;
    _server = null;
    if (srv != null) {
      await srv.close(force: true);
    }
    _client?.close();
    _client = null;
  }
}
