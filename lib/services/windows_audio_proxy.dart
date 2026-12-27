import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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

class _HlsSegmentSpec {
  final String url;
  final int? byteRangeLength;
  final int? byteRangeOffset;
  final double durationSeconds;

  const _HlsSegmentSpec({
    required this.url,
    this.byteRangeLength,
    this.byteRangeOffset,
    this.durationSeconds = 6.0,
  });
}

enum _HlsStreamMode {
  packedAac,
  mpegTs,
  fmp4,
}

class _MpegTsAudioExtractor {
  int? _pmtPid;
  int? _audioPid;
  int _pesSkipBytes = 0;

  Uint8List extract(Uint8List tsBytes) {
    final out = BytesBuilder(copy: false);
    var off = 0;
    // Align to first 0x47 sync byte if needed
    while (off < tsBytes.length && tsBytes[off] != 0x47) {
      off++;
    }
    while (off + 188 <= tsBytes.length) {
      if (tsBytes[off] != 0x47) {
        off++;
        continue;
      }
      final pusi = (tsBytes[off + 1] & 0x40) != 0;
      final pid = ((tsBytes[off + 1] & 0x1F) << 8) | tsBytes[off + 2];
      final afc = (tsBytes[off + 3] >> 4) & 0x03;
      final pktEnd = off + 188;

      if ((afc & 0x01) != 0) {
        var pos = off + 4;
        if ((afc & 0x02) != 0 && pos < pktEnd) {
          final afLen = tsBytes[pos];
          pos += 1 + afLen;
        }
        if (pos < pktEnd) {
          if (pid == 0) {
            _parsePat(tsBytes, pos, pktEnd, pusi);
          } else if (_pmtPid != null && pid == _pmtPid) {
            _parsePmt(tsBytes, pos, pktEnd, pusi);
          } else if (_audioPid != null && pid == _audioPid) {
            _collectAudioPes(tsBytes, pos, pktEnd, pusi, out);
          }
        }
      }
      off = pktEnd;
    }
    return out.takeBytes();
  }

  void _parsePat(Uint8List buf, int pos, int end, bool pusi) {
    var p = pos;
    if (pusi) {
      if (p >= end) return;
      p += 1 + buf[p];
    }
    if (p + 8 > end || buf[p] != 0x00) return;
    final sectionLen = ((buf[p + 1] & 0x0F) << 8) | buf[p + 2];
    final sectionEnd = (p + 3 + sectionLen - 4).clamp(p, end);
    var i = p + 8;
    while (i + 4 <= sectionEnd) {
      final programNum = (buf[i] << 8) | buf[i + 1];
      final pid = ((buf[i + 2] & 0x1F) << 8) | buf[i + 3];
      if (programNum != 0) {
        _pmtPid = pid;
        return;
      }
      i += 4;
    }
  }

  void _parsePmt(Uint8List buf, int pos, int end, bool pusi) {
    var p = pos;
    if (pusi) {
      if (p >= end) return;
      p += 1 + buf[p];
    }
    if (p + 12 > end || buf[p] != 0x02) return;
    final sectionLen = ((buf[p + 1] & 0x0F) << 8) | buf[p + 2];
    final sectionEnd = (p + 3 + sectionLen - 4).clamp(p, end);
    final progInfoLen = ((buf[p + 10] & 0x0F) << 8) | buf[p + 11];
    var i = p + 12 + progInfoLen;
    while (i + 5 <= sectionEnd) {
      final streamType = buf[i];
      final esPid = ((buf[i + 1] & 0x1F) << 8) | buf[i + 2];
      final esInfoLen = ((buf[i + 3] & 0x0F) << 8) | buf[i + 4];
      if (streamType == 0x0F || streamType == 0x03 || streamType == 0x04) {
        _audioPid = esPid;
        return;
      }
      i += 5 + esInfoLen;
    }
  }

  void _collectAudioPes(
    Uint8List buf,
    int pos,
    int end,
    bool pusi,
    BytesBuilder out,
  ) {
    var p = pos;
    if (pusi) {
      _pesSkipBytes = 0;
      if (p + 9 <= end &&
          buf[p] == 0x00 &&
          buf[p + 1] == 0x00 &&
          buf[p + 2] == 0x01) {
        final pesHeaderDataLen = buf[p + 8];
        final hdrEnd = p + 9 + pesHeaderDataLen;
        if (hdrEnd <= end) {
          p = hdrEnd;
        } else {
          _pesSkipBytes = hdrEnd - end;
          return;
        }
      }
    } else if (_pesSkipBytes > 0) {
      final avail = end - p;
      if (_pesSkipBytes >= avail) {
        _pesSkipBytes -= avail;
        return;
      }
      p += _pesSkipBytes;
      _pesSkipBytes = 0;
    }
    if (p < end) {
      out.add(Uint8List.sublistView(buf, p, end));
    }
  }
}

class _HlsSetupResult {
  final _HlsStreamMode mode;
  final String contentType;
  final String extension;
  final List<_HlsSegmentSpec> segments;
  final Map<int, Uint8List> cachedSegments;
  final _MpegTsAudioExtractor? tsExtractor;
  final int targetDuration;
  final Uint8List? initBytes;

  _HlsSetupResult({
    required this.mode,
    required this.contentType,
    required this.extension,
    required this.segments,
    required this.cachedSegments,
    this.tsExtractor,
    this.targetDuration = 7,
    this.initBytes,
  });
}

class _ProxiedStreamEntry {
  final AudioStreamInfo info;
  final String contentType;
  final bool patchEdts;
  bool isHls;
  bool hlsAsPlaylist;
  bool disposed = false;
  Future<_InitialChunkResult>? initialChunkFuture;
  Future<_HlsSetupResult>? hlsSetupFuture;
  final Map<int, Future<Uint8List?>> _hlsInflight = {};

  _ProxiedStreamEntry({
    required this.info,
    required this.contentType,
    this.patchEdts = true,
    this.isHls = false,
    this.hlsAsPlaylist = false,
  });

  void disposeEntry() {
    disposed = true;
    _hlsInflight.clear();
  }
}

/// Local loopback HTTP proxy for Windows, Android, and Apple playback.
///
/// Solves four platform limitations with YouTube streams:
/// 1. Forwards the per-client `User-Agent` / headers required by `googlevideo`.
/// 2. Streams in bounded 256 KB `Range` chunks so YouTube does not throttle
///    open-ended `GET` requests.
/// 3. Patches fragmented-MP4 `edts` boxes to `free` on byte-0 reads so
///    Windows Media Foundation does not spuriously emit `MF_MEDIA_ENGINE_EVENT_ENDED`.
/// 4. Unwraps HLS playlists into raw streams (Windows/Android) OR re-serves HLS
///    Packed Audio / MPEG-TS / DASH fMP4 (`sidx`) as a compliant local VOD
///    `.m3u8` playlist with proper `.aac` / `.m4s` extensions & MIME types for
///    Apple `AVPlayer`.
class WindowsAudioProxy {
  WindowsAudioProxy._();
  static final WindowsAudioProxy instance = WindowsAudioProxy._();

  static const int _initialChunkSize = 64 * 1024;
  static const int _chunkSize = 256 * 1024;
  static const int _maxActiveStreams = 3;
  static const int _maxCachedPlaylistSegments = 16;

  HttpServer? _server;
  Future<HttpServer>? _startingFuture;
  http.Client? _client;
  final Map<String, _ProxiedStreamEntry> _entries = {};
  int _nextId = 0;

  http.Client get _httpClient => _client ??= http.Client();

  bool isHlsStream(AudioStreamInfo info) {
    final mime = (info.mimeType ?? '').toLowerCase();
    final uri = Uri.tryParse(info.url);
    final path = uri?.path.toLowerCase() ?? '';
    return mime.contains('mpegurl') || path.endsWith('.m3u8');
  }

  bool shouldProxy(AudioStreamInfo info, {bool allowHls = false}) {
    final uri = Uri.tryParse(info.url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    if (isHlsStream(info)) {
      return allowHls;
    }
    return true;
  }

  Future<String> registerStream(
    AudioStreamInfo info, {
    bool patchEdts = true,
    bool allowHls = false,
    bool hlsAsPlaylist = false,
    bool dashAsHlsPlaylist = false,
    bool preservePrevious = false,
  }) async {
    if (!shouldProxy(info, allowHls: allowHls)) return info.url;
    final server = await _ensureServer();

    final isHls = isHlsStream(info);
    final id = 's${++_nextId}';
    final contentType = _normalizeContentType(info.mimeType);

    // Mark older entries disposed so any lingering chunk loops abort promptly,
    // unless crossfading expects the outgoing track stream to keep playing.
    if (!preservePrevious) {
      for (final existing in _entries.values) {
        existing.disposeEntry();
      }
    }
    final entry = _ProxiedStreamEntry(
      info: info,
      contentType: contentType,
      patchEdts: patchEdts,
      isHls: isHls,
      hlsAsPlaylist: isHls && hlsAsPlaylist,
    );
    _entries[id] = entry;
    while (_entries.length > _maxActiveStreams) {
      final oldestKey = _entries.keys.first;
      _entries.remove(oldestKey)?.disposeEntry();
    }

    if (isHls) {
      final setup = await _getHlsSetup(entry);
      if (hlsAsPlaylist) {
        return 'http://${server.address.address}:${server.port}/$id/index.m3u8';
      }
      return 'http://${server.address.address}:${server.port}/$id${setup.extension}';
    }

    if (dashAsHlsPlaylist && contentType.contains('mp4')) {
      final init = await _getInitialChunk(entry);
      if (init.statusCode < 400) {
        final dashSetup = _tryBuildDashSidxHlsSetup(entry.info.url, init.bytes);
        if (dashSetup != null) {
          entry.isHls = true;
          entry.hlsAsPlaylist = true;
          entry.hlsSetupFuture = Future.value(dashSetup);
          if (!dashSetup.cachedSegments.containsKey(0) &&
              dashSetup.segments.isNotEmpty) {
            unawaited(
              _getPlaylistSegment(entry, dashSetup, 0)
                  .then((_) {}, onError: (_) {}),
            );
          }
          return 'http://${server.address.address}:${server.port}/$id/index.m3u8';
        }
      }
    }

    final ext = _extensionForMime(contentType);
    // Start prefetching the initial chunk immediately while Media Foundation initializes.
    unawaited(_getInitialChunk(entry).then((_) {}, onError: (_) {}));

    return 'http://${server.address.address}:${server.port}/$id$ext';
  }

  void invalidateAll() {
    for (final entry in _entries.values) {
      entry.disposeEntry();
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
    if (mime.contains('mp4') || mime.contains('m4a') || mime.contains('alac')) {
      return '.m4a';
    }
    if (mime.contains('aac')) {
      return '.aac';
    }
    if (mime.contains('webm')) return '.webm';
    if (mime.contains('mpeg') || mime.contains('mp3')) return '.mp3';
    if (mime.contains('ogg') || mime.contains('opus')) return '.ogg';
    if (mime.contains('flac')) return '.flac';
    if (mime.contains('wav') || mime.contains('pcm')) return '.wav';
    return '.m4a';
  }

  static Uint8List _stripLeadingId3(Uint8List data) {
    var off = 0;
    while (data.length - off >= 10 &&
        data[off] == 0x49 &&
        data[off + 1] == 0x44 &&
        data[off + 2] == 0x33) {
      final flags = data[off + 5];
      final size = ((data[off + 6] & 0x7F) << 21) |
          ((data[off + 7] & 0x7F) << 14) |
          ((data[off + 8] & 0x7F) << 7) |
          (data[off + 9] & 0x7F);
      final footer = (flags & 0x10) != 0 ? 10 : 0;
      final nextOff = off + 10 + size + footer;
      if (nextOff > data.length) break;
      off = nextOff;
    }
    if (off == 0) return data;
    return Uint8List.sublistView(data, off);
  }

  Future<_HlsSetupResult> _getHlsSetup(_ProxiedStreamEntry entry) {
    final existing = entry.hlsSetupFuture;
    if (existing != null) return existing;
    final future = _prepareHlsSetup(entry).catchError((Object e, StackTrace st) {
      entry.hlsSetupFuture = null;
      Error.throwWithStackTrace(e, st);
    });
    entry.hlsSetupFuture = future;
    return future;
  }

  Future<_HlsSetupResult> _prepareHlsSetup(_ProxiedStreamEntry entry) async {
    var playlistUri = Uri.parse(entry.info.url);
    var resp = await _httpClient
        .get(playlistUri, headers: entry.info.headers)
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) {
      throw HttpException(
        'HLS playlist returned ${resp.statusCode}',
        uri: playlistUri,
      );
    }

    var body = resp.body;
    if (_looksLikeMasterPlaylist(body)) {
      final mediaUri = _pickMediaPlaylistUri(playlistUri, body);
      if (mediaUri == null) {
        throw HttpException('No audio stream found in HLS master', uri: playlistUri);
      }
      playlistUri = mediaUri;
      resp = await _httpClient
          .get(playlistUri, headers: entry.info.headers)
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        throw HttpException(
          'HLS media playlist returned ${resp.statusCode}',
          uri: playlistUri,
        );
      }
      body = resp.body;
    }

    String? initMapUrl;
    final segments = <_HlsSegmentSpec>[];
    int? nextByteLen;
    int? nextByteOffset;
    var runningOffset = 0;
    int? targetDuration;
    var nextExtInf = 6.0;
    var maxExtInf = 0.0;

    for (final rawLine in body.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-TARGETDURATION:')) {
        targetDuration = int.tryParse(
          line.substring('#EXT-X-TARGETDURATION:'.length).trim(),
        );
        continue;
      }
      if (line.startsWith('#EXTINF:')) {
        final rawDur =
            line.substring('#EXTINF:'.length).split(',').first.trim();
        final parsed = double.tryParse(rawDur);
        if (parsed != null && parsed > 0) {
          nextExtInf = parsed;
        }
        continue;
      }
      if (line.startsWith('#EXT-X-KEY:')) {
        if (!line.contains('METHOD=NONE')) {
          throw HttpException('Encrypted HLS is unsupported', uri: playlistUri);
        }
        continue;
      }
      if (line.startsWith('#EXT-X-MAP:')) {
        final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (uriMatch != null) {
          initMapUrl = playlistUri.resolve(uriMatch.group(1)!).toString();
        }
        continue;
      }
      if (line.startsWith('#EXT-X-BYTERANGE:')) {
        final spec = line.substring('#EXT-X-BYTERANGE:'.length).trim();
        final parts = spec.split('@');
        nextByteLen = int.tryParse(parts[0]);
        if (parts.length > 1) {
          nextByteOffset = int.tryParse(parts[1]);
        } else {
          nextByteOffset = runningOffset;
        }
        if (nextByteLen != null && nextByteOffset != null) {
          runningOffset = nextByteOffset + nextByteLen;
        }
        continue;
      }
      if (line.startsWith('#')) continue;

      final segUrl = playlistUri.resolve(line).toString();
      if (nextExtInf > maxExtInf) maxExtInf = nextExtInf;
      segments.add(
        _HlsSegmentSpec(
          url: segUrl,
          byteRangeLength: nextByteLen,
          byteRangeOffset: nextByteOffset,
          durationSeconds: nextExtInf,
        ),
      );
      nextByteLen = null;
      nextByteOffset = null;
      nextExtInf = 6.0;
    }

    if (segments.isEmpty) {
      throw HttpException('HLS playlist contained 0 segments', uri: playlistUri);
    }
    final resolvedTargetDur =
        math.max(1, targetDuration ?? math.max(1, maxExtInf.ceil()));

    if (initMapUrl != null) {
      final initBytes = await _fetchRawSegment(
        entry,
        _HlsSegmentSpec(url: initMapUrl),
      );
      if (initBytes == null || initBytes.isEmpty) {
        throw HttpException('Failed to fetch HLS init segment', uri: playlistUri);
      }
      final patchedInit = Uint8List.fromList(initBytes);
      if (entry.patchEdts) {
        neutralizeFragmentedMp4Edts(patchedInit, 0);
      }
      final seg0Bytes = await _fetchRawSegment(entry, segments.first);
      if (seg0Bytes == null) {
        throw HttpException('Failed to fetch HLS segment 0', uri: playlistUri);
      }
      if (entry.hlsAsPlaylist) {
        return _HlsSetupResult(
          mode: _HlsStreamMode.fmp4,
          contentType: 'audio/mp4',
          extension: '.m4s',
          segments: segments,
          cachedSegments: {0: seg0Bytes},
          targetDuration: resolvedTargetDur,
          initBytes: patchedInit,
        );
      }
      final cached = <int, Uint8List>{
        0: Uint8List.fromList([...patchedInit, ...seg0Bytes]),
      };
      return _HlsSetupResult(
        mode: _HlsStreamMode.fmp4,
        contentType: 'audio/mp4',
        extension: '.m4a',
        segments: segments,
        cachedSegments: cached,
        targetDuration: resolvedTargetDur,
      );
    }

    final seg0Bytes = await _fetchRawSegment(entry, segments.first);
    if (seg0Bytes == null || seg0Bytes.isEmpty) {
      throw HttpException('Failed to fetch HLS segment 0', uri: playlistUri);
    }

    final isMpegTs = seg0Bytes.length >= 188 &&
        seg0Bytes[0] == 0x47 &&
        (seg0Bytes.length < 376 || seg0Bytes[188] == 0x47);

    if (isMpegTs) {
      if (entry.hlsAsPlaylist) {
        return _HlsSetupResult(
          mode: _HlsStreamMode.mpegTs,
          contentType: 'video/mp2t',
          extension: '.ts',
          segments: segments,
          cachedSegments: {0: seg0Bytes},
          targetDuration: resolvedTargetDur,
        );
      }
      final extractor = _MpegTsAudioExtractor();
      final extracted = extractor.extract(seg0Bytes);
      return _HlsSetupResult(
        mode: _HlsStreamMode.mpegTs,
        contentType: 'audio/aac',
        extension: '.aac',
        segments: segments,
        cachedSegments: {0: extracted},
        tsExtractor: extractor,
        targetDuration: resolvedTargetDur,
      );
    }

    return _HlsSetupResult(
      mode: _HlsStreamMode.packedAac,
      contentType: 'audio/aac',
      extension: '.aac',
      segments: segments,
      // Keep YouTube's ID3 transportStreamTimestamp header intact for Apple
      // Packed Audio HLS playlists; strip it only when unwrapping to raw ADTS.
      cachedSegments: {
        0: entry.hlsAsPlaylist ? seg0Bytes : _stripLeadingId3(seg0Bytes),
      },
      targetDuration: resolvedTargetDur,
    );
  }

  _HlsSetupResult? _tryBuildDashSidxHlsSetup(
    String streamUrl,
    Uint8List initBytes,
  ) {
    if (initBytes.length < 32) return null;
    final bd = ByteData.sublistView(initBytes);
    var off = 0;
    var hasMvex = false;
    int? moovEnd;
    int? sidxOff;
    int? sidxSize;

    while (off + 8 <= initBytes.length) {
      final size = bd.getUint32(off);
      if (size < 8 || off + size > initBytes.length) break;
      final type = _readBoxType(initBytes, off + 4);
      if (type == 'moov') {
        var subOff = off + 8;
        final curMoovEnd = off + size;
        moovEnd = curMoovEnd;
        while (subOff + 8 <= curMoovEnd) {
          final subSize = bd.getUint32(subOff);
          if (subSize < 8 || subOff + subSize > curMoovEnd) break;
          if (_readBoxType(initBytes, subOff + 4) == 'mvex') {
            hasMvex = true;
            break;
          }
          subOff += subSize;
        }
      } else if (type == 'sidx') {
        sidxOff = off;
        sidxSize = size;
        break;
      }
      off += size;
    }

    if (!hasMvex || sidxOff == null || sidxSize == null || sidxSize < 32) {
      return null;
    }

    final version = initBytes[sidxOff + 8];
    if (version != 0 && version != 1) return null;
    final timescale = bd.getUint32(sidxOff + 16);
    if (timescale == 0) return null;

    var p = sidxOff + 20;
    final offsetFieldBytes = version == 0 ? 4 : 8;
    if (p + offsetFieldBytes * 2 + 4 > sidxOff + sidxSize) return null;
    p += offsetFieldBytes; // skip earliest_presentation_time
    final firstOffset =
        version == 0 ? bd.getUint32(p) : bd.getUint64(p);
    p += offsetFieldBytes;
    p += 2; // reserved
    final refCount = bd.getUint16(p);
    p += 2;
    if (refCount <= 0 || p + refCount * 12 > sidxOff + sidxSize) {
      return null;
    }

    final sidxEnd = sidxOff + sidxSize;
    var curOffset = sidxEnd + firstOffset;
    final segments = <_HlsSegmentSpec>[];
    var maxDur = 0.0;
    for (var i = 0; i < refCount; i++) {
      final w0 = bd.getUint32(p);
      final refType = (w0 >> 31) & 1;
      if (refType != 0) return null;
      final refSize = w0 & 0x7FFFFFFF;
      final durTicks = bd.getUint32(p + 4);
      final durSec = durTicks / timescale;
      if (durSec > maxDur) maxDur = durSec;
      segments.add(
        _HlsSegmentSpec(
          url: streamUrl,
          byteRangeLength: refSize,
          byteRangeOffset: curOffset,
          durationSeconds: durSec > 0 ? durSec : 6.0,
        ),
      );
      curOffset += refSize;
      p += 12;
    }

    final initEnd =
        (moovEnd != null && moovEnd <= sidxOff) ? moovEnd : sidxEnd;
    final headerInit = Uint8List.fromList(initBytes.sublist(0, initEnd));
    final cached = <int, Uint8List>{};
    final firstSeg = segments.first;
    final seg0End =
        (firstSeg.byteRangeOffset ?? 0) + (firstSeg.byteRangeLength ?? 0);
    if (seg0End > 0 && seg0End <= initBytes.length) {
      cached[0] = Uint8List.fromList(
        initBytes.sublist(firstSeg.byteRangeOffset!, seg0End),
      );
    }

    return _HlsSetupResult(
      mode: _HlsStreamMode.fmp4,
      contentType: 'audio/mp4',
      extension: '.m4s',
      segments: segments,
      cachedSegments: cached,
      targetDuration: math.max(1, maxDur.ceil()),
      initBytes: headerInit,
    );
  }

  static bool _looksLikeMasterPlaylist(String body) {
    return body.contains('#EXT-X-STREAM-INF:') ||
        body.contains('#EXT-X-MEDIA:');
  }

  static Uri? _pickMediaPlaylistUri(Uri baseUri, String masterBody) {
    final audioCandidates = <({int groupId, String uri})>[];
    final lines = masterBody.split(RegExp(r'\r?\n'));
    for (final raw in lines) {
      final line = raw.trim();
      if (!line.startsWith('#EXT-X-MEDIA:') || !line.contains('TYPE=AUDIO')) {
        continue;
      }
      final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
      if (uriMatch == null) continue;
      final groupMatch = RegExp(r'GROUP-ID="(\d+)"').firstMatch(line);
      final groupId = int.tryParse(groupMatch?.group(1) ?? '') ?? 0;
      audioCandidates.add((groupId: groupId, uri: uriMatch.group(1)!));
    }
    if (audioCandidates.isNotEmpty) {
      audioCandidates.sort((a, b) => a.groupId.compareTo(b.groupId));
      return baseUri.resolve(audioCandidates.last.uri);
    }

    String? bestUri;
    var bestBw = -1;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
      final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
      final bw = int.tryParse(bwMatch?.group(1) ?? '') ?? 0;
      for (var j = i + 1; j < lines.length; j++) {
        final next = lines[j].trim();
        if (next.isEmpty || next.startsWith('#')) continue;
        if (bestUri == null || bw > bestBw) {
          bestBw = bw;
          bestUri = next;
        }
        break;
      }
    }
    return bestUri != null ? baseUri.resolve(bestUri) : null;
  }

  Future<Uint8List?> _fetchRawSegment(
    _ProxiedStreamEntry entry,
    _HlsSegmentSpec spec,
  ) async {
    final headers = <String, String>{...entry.info.headers};
    if (spec.byteRangeLength != null && spec.byteRangeOffset != null) {
      final end = spec.byteRangeOffset! + spec.byteRangeLength! - 1;
      headers['Range'] = 'bytes=${spec.byteRangeOffset}-$end';
    }
    final resp = await _httpClient
        .get(Uri.parse(spec.url), headers: headers)
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200 && resp.statusCode != 206) {
      return null;
    }
    return Uint8List.fromList(resp.bodyBytes);
  }

  Future<Uint8List?> _getTransformedHlsSegment(
    _ProxiedStreamEntry entry,
    _HlsSetupResult setup,
    int index,
  ) {
    final cached = setup.cachedSegments[index];
    if (cached != null) return Future.value(cached);
    final inflight = entry._hlsInflight[index];
    if (inflight != null) return inflight;

    final future = () async {
      final raw = await _fetchRawSegment(entry, setup.segments[index]);
      if (raw == null || entry.disposed) return null;
      final Uint8List transformed;
      switch (setup.mode) {
        case _HlsStreamMode.packedAac:
          transformed = _stripLeadingId3(raw);
        case _HlsStreamMode.mpegTs:
          transformed = setup.tsExtractor!.extract(raw);
        case _HlsStreamMode.fmp4:
          transformed = raw;
      }
      if (!entry.disposed) {
        setup.cachedSegments[index] = transformed;
      }
      return transformed;
    }().whenComplete(() {
      // Block body avoids returning Future<Uint8List?>? (the future itself),
      // which would cause Future.whenComplete to await itself indefinitely.
      entry._hlsInflight.remove(index);
    });

    entry._hlsInflight[index] = future;
    return future;
  }

  Future<Uint8List?> _getPlaylistSegment(
    _ProxiedStreamEntry entry,
    _HlsSetupResult setup,
    int index,
  ) {
    if (index < 0 || index >= setup.segments.length) {
      return Future.value(null);
    }
    final cached = setup.cachedSegments[index];
    if (cached != null) return Future.value(cached);
    final inflight = entry._hlsInflight[index];
    if (inflight != null) return inflight;

    final future = () async {
      final raw = await _fetchRawSegment(entry, setup.segments[index]);
      if (raw == null || entry.disposed) return null;
      if (!entry.disposed) {
        setup.cachedSegments[index] = raw;
        while (setup.cachedSegments.length > _maxCachedPlaylistSegments) {
          final evictKey = setup.cachedSegments.keys
              .firstWhere((k) => k != 0 && k != index, orElse: () => -1);
          if (evictKey < 0) break;
          setup.cachedSegments.remove(evictKey);
        }
      }
      return raw;
    }().whenComplete(() {
      entry._hlsInflight.remove(index);
    });

    entry._hlsInflight[index] = future;
    return future;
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
            'Range': 'bytes=0-${_initialChunkSize - 1}',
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
    final key = segments.first.split('.').first;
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

    if (entry.isHls) {
      if (entry.hlsAsPlaylist) {
        final subPath = segments.length > 1 ? segments.last : 'index.m3u8';
        await _handleHlsPlaylistRequest(
          req,
          entry,
          entryKey: key,
          subPath: subPath,
          isClientClosed: () => clientClosed || entry.disposed,
        );
        return;
      }
      await _handleHlsRequest(
        req,
        entry,
        isClientClosed: () => clientClosed || entry.disposed,
      );
      return;
    }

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

  Future<void> _handleHlsPlaylistRequest(
    HttpRequest req,
    _ProxiedStreamEntry entry, {
    required String entryKey,
    required String subPath,
    required bool Function() isClientClosed,
  }) async {
    try {
      final setup = await _getHlsSetup(entry);
      if (isClientClosed()) {
        await _safeClose(req.response);
        return;
      }

      final server = _server;
      final baseUrl =
          'http://${server?.address.address ?? '127.0.0.1'}:${server?.port ?? req.requestedUri.port}/$entryKey';

      if (subPath == 'index.m3u8') {
        final buf = StringBuffer()
          ..writeln('#EXTM3U')
          ..writeln(
            setup.mode == _HlsStreamMode.fmp4
                ? '#EXT-X-VERSION:7'
                : '#EXT-X-VERSION:3',
          )
          ..writeln('#EXT-X-TARGETDURATION:${setup.targetDuration}')
          ..writeln('#EXT-X-MEDIA-SEQUENCE:0')
          ..writeln('#EXT-X-PLAYLIST-TYPE:VOD');
        if (setup.mode == _HlsStreamMode.fmp4 && setup.initBytes != null) {
          buf.writeln('#EXT-X-MAP:URI="$baseUrl/init.mp4"');
        }
        final ext = setup.extension;
        for (var i = 0; i < setup.segments.length; i++) {
          final dur = setup.segments[i].durationSeconds.toStringAsFixed(6);
          buf.writeln('#EXTINF:$dur,');
          buf.writeln('$baseUrl/seg_$i$ext');
        }
        buf.writeln('#EXT-X-ENDLIST');
        final bytes = Uint8List.fromList(utf8.encode(buf.toString()));
        await _serveBytesResponse(
          req,
          bytes,
          contentType: 'application/vnd.apple.mpegurl',
        );
        return;
      }

      if (subPath == 'init.mp4' && setup.initBytes != null) {
        await _serveBytesResponse(
          req,
          setup.initBytes!,
          contentType: 'audio/mp4',
        );
        return;
      }

      final segMatch = RegExp(r'^seg_(\d+)\.(aac|ts|m4s)$').firstMatch(subPath);
      if (segMatch != null) {
        final index = int.parse(segMatch.group(1)!);
        final segBytes = await _getPlaylistSegment(entry, setup, index);
        if (isClientClosed()) {
          await _safeClose(req.response);
          return;
        }
        if (segBytes == null) {
          req.response.statusCode = HttpStatus.badGateway;
          await _safeClose(req.response);
          return;
        }
        if (index + 1 < setup.segments.length) {
          unawaited(
            _getPlaylistSegment(entry, setup, index + 1)
                .then((_) {}, onError: (_) {}),
          );
        }
        await _serveBytesResponse(
          req,
          segBytes,
          contentType: setup.contentType,
        );
        return;
      }

      req.response.statusCode = HttpStatus.notFound;
      await _safeClose(req.response);
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
      await _safeClose(req.response);
    }
  }

  Future<void> _serveBytesResponse(
    HttpRequest req,
    Uint8List bytes, {
    required String contentType,
  }) async {
    if (req.method == 'HEAD') {
      req.response.statusCode = HttpStatus.ok;
      req.response.headers.set('Accept-Ranges', 'bytes');
      req.response.headers.set('Content-Type', contentType);
      req.response.contentLength = bytes.length;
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
      if (start >= bytes.length) {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers.set('Content-Range', 'bytes */${bytes.length}');
        await _safeClose(req.response);
        return;
      }
      final requestedEnd =
          endStr.isNotEmpty ? int.parse(endStr) : bytes.length - 1;
      final end = requestedEnd.clamp(start, bytes.length - 1);
      final slice = Uint8List.sublistView(bytes, start, end + 1);
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set('Accept-Ranges', 'bytes');
      req.response.headers.set('Content-Type', contentType);
      req.response.headers.set('Content-Range', 'bytes $start-$end/${bytes.length}');
      req.response.contentLength = slice.length;
      req.response.add(slice);
      await _safeClose(req.response);
      return;
    }

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.set('Accept-Ranges', 'bytes');
    req.response.headers.set('Content-Type', contentType);
    req.response.contentLength = bytes.length;
    req.response.add(bytes);
    await _safeClose(req.response);
  }

  Future<void> _handleHlsRequest(
    HttpRequest req,
    _ProxiedStreamEntry entry, {
    required bool Function() isClientClosed,
  }) async {
    try {
      final setup = await _getHlsSetup(entry);
      if (isClientClosed()) {
        await _safeClose(req.response);
        return;
      }

      if (req.method == 'HEAD') {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.set('Accept-Ranges', 'none');
        req.response.headers.set('Content-Type', setup.contentType);
        await _safeClose(req.response);
        return;
      }

      final rangeHeader = req.headers.value('range');
      if (rangeHeader != null) {
        final match = RegExp(r'bytes=(\d+)-').firstMatch(rangeHeader);
        if (match != null && int.parse(match.group(1)!) > 0) {
          req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          req.response.headers.set('Accept-Ranges', 'none');
          await _safeClose(req.response);
          return;
        }
      }

      req.response.statusCode = HttpStatus.ok;
      req.response.bufferOutput = false;
      req.response.headers.set('Accept-Ranges', 'none');
      req.response.headers.set('Content-Type', setup.contentType);

      for (var i = 0; i < setup.segments.length; i++) {
        if (isClientClosed()) break;
        final segBytes = await _getTransformedHlsSegment(entry, setup, i);
        if (segBytes == null || isClientClosed()) break;
        // Prefetch the next segment in the background for stateless modes so
        // playback does not stall between HLS segment boundaries.
        if (setup.mode != _HlsStreamMode.mpegTs &&
            i + 1 < setup.segments.length) {
          unawaited(
            _getTransformedHlsSegment(entry, setup, i + 1)
                .then((_) {}, onError: (_) {}),
          );
        }
        if (segBytes.isNotEmpty) {
          try {
            req.response.add(segBytes);
            await req.response.flush();
          } catch (_) {
            break;
          }
        }
      }
      await _safeClose(req.response);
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
