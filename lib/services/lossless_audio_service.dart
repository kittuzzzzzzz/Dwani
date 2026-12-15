import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum AudioQualityTier {
  standard(
    label: 'Standard',
    description: 'Balanced 128 kbps AAC/Opus to save mobile data',
  ),
  high(
    label: 'High Studio',
    description: 'High-bitrate stereo stream without dynamic range squashing',
  ),
  lossless(
    label: 'Lossless / Hi-Res',
    description: 'Max master bitrate, 48 kHz+ output & local FLAC/WAV playback',
  );

  final String label;
  final String description;

  const AudioQualityTier({
    required this.label,
    required this.description,
  });
}

class AudioOutputCapabilities {
  final String deviceName;
  final String deviceType;
  final int maxSampleRateHz;
  final int maxBitDepth;
  final bool bitPerfectSupported;
  final bool bitPerfectActive;
  final bool isWiredOrUsb;

  const AudioOutputCapabilities({
    this.deviceName = 'Device Speaker',
    this.deviceType = 'speaker',
    this.maxSampleRateHz = 48000,
    this.maxBitDepth = 16,
    this.bitPerfectSupported = false,
    this.bitPerfectActive = false,
    this.isWiredOrUsb = false,
  });

  String get formattedMaxSpec {
    final khz = (maxSampleRateHz / 1000).toStringAsFixed(
      maxSampleRateHz % 1000 == 0 ? 0 : 1,
    );
    return '$maxBitDepth-bit / $khz kHz';
  }

  factory AudioOutputCapabilities.fromMap(Map<Object?, Object?> map) {
    return AudioOutputCapabilities(
      deviceName: (map['deviceName'] as String?) ?? 'Device Speaker',
      deviceType: (map['deviceType'] as String?) ?? 'speaker',
      maxSampleRateHz: (map['maxSampleRateHz'] as int?) ?? 48000,
      maxBitDepth: (map['maxBitDepth'] as int?) ?? 16,
      bitPerfectSupported: (map['bitPerfectSupported'] as bool?) ?? false,
      bitPerfectActive: (map['bitPerfectActive'] as bool?) ?? false,
      isWiredOrUsb: (map['isWiredOrUsb'] as bool?) ?? false,
    );
  }
}

class LosslessAudioSpecs {
  final String codecLabel;
  final int? bitrateKbps;
  final int? sampleRateHz;
  final int? bitDepth;
  final int channels;
  final bool isLossless;
  final bool isHiRes;
  final bool bitPerfectActive;
  final String sourceLabel;

  const LosslessAudioSpecs({
    required this.codecLabel,
    this.bitrateKbps,
    this.sampleRateHz,
    this.bitDepth,
    this.channels = 2,
    this.isLossless = false,
    this.isHiRes = false,
    this.bitPerfectActive = false,
    required this.sourceLabel,
  });

  String get shortBadge {
    if (isLossless) {
      if (bitDepth != null && bitDepth! >= 24) return 'HI-RES $codecLabel';
      return 'LOSSLESS $codecLabel';
    }
    if ((bitrateKbps ?? 0) >= 192 || bitPerfectActive) {
      return 'HI-RES';
    }
    if ((bitrateKbps ?? 0) >= 120) {
      return 'HQ';
    }
    return codecLabel;
  }

  String get detailSummary {
    final parts = <String>[codecLabel];
    if (bitDepth != null) {
      parts.add('$bitDepth-bit');
    }
    if (sampleRateHz != null && sampleRateHz! > 0) {
      final khz = (sampleRateHz! / 1000).toStringAsFixed(
        sampleRateHz! % 1000 == 0 ? 0 : 1,
      );
      parts.add('$khz kHz');
    }
    if (bitrateKbps != null && bitrateKbps! > 0) {
      parts.add('$bitrateKbps kbps');
    }
    if (bitPerfectActive) {
      parts.add('Bit-Perfect');
    }
    return parts.join(' • ');
  }
}

class LocalLosslessTrack {
  final String uri;
  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final LosslessAudioSpecs specs;

  const LocalLosslessTrack({
    required this.uri,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationSeconds,
    required this.specs,
  });
}

class SystemEqResult {
  final bool opened;
  final bool isSystemEq;

  const SystemEqResult({
    required this.opened,
    required this.isSystemEq,
  });
}

class LosslessAudioService {
  LosslessAudioService._();
  static final LosslessAudioService instance = LosslessAudioService._();

  static const MethodChannel _channel =
      MethodChannel('com.music.dwani.dwani_music/lossless_audio');

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> isSystemEqAvailable() async {
    if (!_isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isSystemEqAvailable');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<SystemEqResult> openSystemEq({int? audioSessionId}) async {
    if (!_isAndroid) {
      return const SystemEqResult(opened: false, isSystemEq: false);
    }
    try {
      final map = await _channel.invokeMapMethod<Object?, Object?>(
        'openSystemEq',
        {'audioSessionId': audioSessionId},
      );
      if (map != null) {
        return SystemEqResult(
          opened: (map['opened'] as bool?) ?? false,
          isSystemEq: (map['isSystemEq'] as bool?) ?? false,
        );
      }
    } catch (_) {}
    return const SystemEqResult(opened: false, isSystemEq: false);
  }

  Future<AudioOutputCapabilities> getOutputCapabilities() async {
    if (!_isAndroid) {
      return const AudioOutputCapabilities();
    }
    try {
      final result =
          await _channel.invokeMapMethod<Object?, Object?>('getOutputCapabilities');
      if (result != null) {
        return AudioOutputCapabilities.fromMap(result);
      }
    } catch (_) {}
    return const AudioOutputCapabilities();
  }

  Future<AudioOutputCapabilities> applyBitPerfectMode({
    required bool enabled,
    int? preferredSampleRate,
  }) async {
    if (!_isAndroid) {
      return AudioOutputCapabilities(bitPerfectActive: enabled);
    }
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'applyBitPerfect',
        {
          'enabled': enabled,
          'preferredSampleRate': preferredSampleRate,
        },
      );
      if (result != null) {
        return AudioOutputCapabilities.fromMap(result);
      }
    } catch (_) {}
    return const AudioOutputCapabilities();
  }

  Future<LocalLosslessTrack?> pickLocalLosslessTrack() async {
    if (!_isAndroid) return null;
    try {
      final map =
          await _channel.invokeMapMethod<Object?, Object?>('pickLosslessFile');
      if (map == null) return null;

      final uri = map['uri'] as String? ?? '';
      if (uri.isEmpty) return null;

      final title = (map['title'] as String?)?.trim();
      final artist = (map['artist'] as String?)?.trim();
      final album = (map['album'] as String?)?.trim();
      final durationSec = (map['durationSeconds'] as int?) ?? 0;
      final mimeType = map['mimeType'] as String?;
      final bitrateBps = map['bitrateBps'] as int?;
      final sampleRateHz = map['sampleRateHz'] as int?;
      final bitDepth = map['bitDepth'] as int?;
      final channels = (map['channels'] as int?) ?? 2;

      final specs = buildStreamSpecs(
        mimeType: mimeType,
        bitrateBps: bitrateBps,
        sampleRateHz: sampleRateHz,
        bitDepth: bitDepth,
        channels: channels,
        isLocal: true,
      );

      return LocalLosslessTrack(
        uri: uri,
        title: (title != null && title.isNotEmpty) ? title : 'Local Audio Track',
        artist: (artist != null && artist.isNotEmpty) ? artist : 'Local Lossless',
        album: album ?? '',
        durationSeconds: durationSec,
        specs: specs,
      );
    } catch (_) {
      return null;
    }
  }

  static LosslessAudioSpecs buildStreamSpecs({
    String? mimeType,
    String? codec,
    int? bitrateBps,
    int? sampleRateHz,
    int? bitDepth,
    int? channels,
    bool bitPerfectActive = false,
    bool isLocal = false,
  }) {
    final mime = (mimeType ?? '').toLowerCase();
    final rawCodec = (codec ?? '').toLowerCase();

    String codecLabel = 'AAC';
    bool isLossless = false;

    if (mime.contains('flac') || rawCodec.contains('flac')) {
      codecLabel = 'FLAC';
      isLossless = true;
    } else if (mime.contains('wav') ||
        mime.contains('pcm') ||
        rawCodec.contains('pcm')) {
      codecLabel = 'WAV/PCM';
      isLossless = true;
    } else if (mime.contains('alac') || rawCodec.contains('alac')) {
      codecLabel = 'ALAC';
      isLossless = true;
    } else if (mime.contains('aiff')) {
      codecLabel = 'AIFF';
      isLossless = true;
    } else if (mime.contains('opus') || rawCodec.contains('opus')) {
      codecLabel = 'Opus';
    } else if (mime.contains('mpegurl') || mime.contains('hls')) {
      codecLabel = 'HLS AAC';
    } else if (mime.contains('mp4') ||
        mime.contains('aac') ||
        rawCodec.contains('mp4a')) {
      codecLabel = 'AAC-LC';
    } else if (mime.contains('mp3') || mime.contains('mpeg')) {
      codecLabel = 'MP3';
    }

    final kbps =
        (bitrateBps != null && bitrateBps > 0) ? (bitrateBps / 1000).round() : null;
    final effectiveBitDepth = bitDepth ?? (isLossless ? 16 : null);
    final isHiRes = isLossless &&
        (((sampleRateHz ?? 0) > 48000) || ((effectiveBitDepth ?? 16) > 16));

    final sourceLabel = isLocal
        ? (isLossless ? 'Local Lossless File' : 'Local Audio File')
        : (bitPerfectActive
            ? 'Bit-Perfect Studio Stream'
            : ((kbps ?? 0) >= 192
                ? 'Studio Master Stream'
                : 'High Quality Stream'));

    return LosslessAudioSpecs(
      codecLabel: codecLabel,
      bitrateKbps: kbps,
      sampleRateHz: sampleRateHz,
      bitDepth: effectiveBitDepth,
      channels: channels ?? 2,
      isLossless: isLossless,
      isHiRes: isHiRes,
      bitPerfectActive: bitPerfectActive,
      sourceLabel: sourceLabel,
    );
  }
}
