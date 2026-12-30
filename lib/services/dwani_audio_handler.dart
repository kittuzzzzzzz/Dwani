import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;

import '../models/music_models.dart';
import 'audio_pipeline.dart';
import 'lock_screen_artwork.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';

class DwaniAudioHandler extends BaseAudioHandler with SeekHandler {
  static DwaniAudioHandler? instance;

  final ja.AudioPlayer player = AudioPipelineEffects.instance.createPlayer(
    audioLoadConfiguration: const ja.AudioLoadConfiguration(
      androidLoadControl: ja.AndroidLoadControl(
        minBufferDuration: Duration(seconds: 45),
        maxBufferDuration: Duration(seconds: 90),
        bufferForPlaybackDuration: Duration(milliseconds: 250),
        bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 750),
        prioritizeTimeOverSizeThresholds: true,
        backBufferDuration: Duration(seconds: 15),
      ),
      darwinLoadControl: ja.DarwinLoadControl(
        automaticallyWaitsToMinimizeStalling: false,
        preferredForwardBufferDuration: Duration(seconds: 20),
      ),
    ),
  );

  Future<void> Function()? onPlayRequested;
  Future<void> Function()? onPauseRequested;
  Future<void> Function()? onSkipNextRequested;
  Future<void> Function()? onSkipPreviousRequested;
  Future<void> Function(int index)? onSkipToQueueItemRequested;
  Future<void> Function(Duration)? onSeekRequested;
  Future<void> Function()? onStopRequested;
  bool Function()? isBackgroundPlayEnabled;

  /// Full-size square lock-screen artwork (default). When false the
  /// remote thumbnail is handed to the OS as-is ("Standard").
  bool fullLockScreenArtwork = true;
  SongItem? _nowPlayingSong;
  Duration? _nowPlayingDuration;

  static Future<DwaniAudioHandler?> initIfSupported() async {
    if (instance != null) return instance;
    final supported = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    if (!supported) return null;

    try {
      instance = await AudioService.init(
        builder: () => DwaniAudioHandler._(),
        config: const AudioServiceConfig(
          androidNotificationChannelId:
              'com.music.dwani.dwani_music.channel.audio',
          androidNotificationChannelName: 'Spotune Playback',
          androidNotificationChannelDescription:
              'Background music playback controls',
          androidNotificationIcon: 'mipmap/ic_launcher',
          notificationColor: DwaniColors.seed,
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          androidResumeOnClick: true,
        ),
      );
      return instance;
    } catch (_) {
      return null;
    }
  }

  DwaniAudioHandler._();

  static MediaItem toMediaItem(
    SongItem song, {
    Duration? duration,
    Uri? artUriOverride,
  }) {
    final primaryArt = song.highResThumbnail;
    final resolvedArt = ArtworkImage.resolvedUrlFor(primaryArt) ??
        (primaryArt.isNotEmpty ? primaryArt : song.thumbnailUrl);
    final upgraded = LockScreenArtwork.upgradeArtworkUrl(resolvedArt);
    final artUri = artUriOverride ??
        (upgraded.isNotEmpty ? Uri.tryParse(upgraded) : null);
    return MediaItem(
      id: song.videoId,
      album: (song.album != null && song.album!.name.isNotEmpty)
          ? song.album!.name
          : 'Spotune',
      title: song.title,
      artist: song.artistText,
      genre: song.genre,
      duration: duration ??
          (song.durationSeconds != null && song.durationSeconds! > 0
              ? Duration(seconds: song.durationSeconds!)
              : null),
      artUri: artUri,
      playable: true,
    );
  }

  void updateNowPlaying(SongItem song, {Duration? duration}) {
    _nowPlayingSong = song;
    _nowPlayingDuration = duration;
    // Immediate item with the best remote artwork so controls and
    // metadata appear instantly, then swap in the cached square
    // full-size file the lock screens prefer. iOS/Android decide
    // the layout; supplying square high-res art is what makes the
    // artwork render large instead of as a small thumbnail.
    mediaItem.add(toMediaItem(song, duration: duration));
    if (!fullLockScreenArtwork) return;
    final songId = song.videoId;
    LockScreenArtwork.resolveSquareArtwork(song).then((fileUri) {
      if (fileUri == null) return;
      if (_nowPlayingSong?.videoId != songId) return;
      if (!fullLockScreenArtwork) return;
      mediaItem.add(toMediaItem(
        song,
        duration: _nowPlayingDuration ?? duration,
        artUriOverride: fileUri,
      ));
    }).catchError((_) {});
  }

  /// Apply the Lock Screen Artwork setting live to the current track.
  void setFullLockScreenArtwork(bool full) {
    fullLockScreenArtwork = full;
    final song = _nowPlayingSong;
    if (song != null) {
      updateNowPlaying(song, duration: _nowPlayingDuration);
    }
  }

  void updateQueueItems(List<SongItem> songs) {
    queue.add(songs.map((s) => toMediaItem(s)).toList(growable: false));
  }

  void broadcastPlaybackState({
    required bool playing,
    required AudioProcessingState processingState,
    required Duration position,
    required Duration bufferedPosition,
    int? queueIndex,
    bool hasNext = true,
    bool hasPrevious = true,
    bool isLive = false,
  }) {
    playbackState.add(
      PlaybackState(
        controls: [
          if (hasPrevious) MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          if (hasNext) MediaControl.skipToNext,
        ],
        // Live radio: no seek actions in the notification / lock
        // screen, and no skip-to-queue-item for the pseudo-track.
        systemActions: isLive
            ? const {MediaAction.playPause, MediaAction.stop}
            : const {
                MediaAction.seek,
                MediaAction.seekForward,
                MediaAction.seekBackward,
                MediaAction.playPause,
                MediaAction.skipToQueueItem,
              },
        androidCompactActionIndices: hasPrevious && hasNext
            ? const [0, 1, 2]
            : (hasPrevious || hasNext ? const [0, 1] : const [0]),
        processingState: processingState,
        playing: playing,
        updatePosition: position,
        bufferedPosition: bufferedPosition,
        speed: playing ? 1.0 : 0.0,
        queueIndex: queueIndex,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (onPlayRequested != null) {
      await onPlayRequested!();
    } else {
      await player.play();
    }
  }

  @override
  Future<void> pause() async {
    if (onPauseRequested != null) {
      await onPauseRequested!();
    } else {
      await player.pause();
    }
  }

  @override
  Future<void> skipToNext() async {
    if (onSkipNextRequested != null) {
      await onSkipNextRequested!();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (onSkipPreviousRequested != null) {
      await onSkipPreviousRequested!();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (onSkipToQueueItemRequested != null) {
      await onSkipToQueueItemRequested!(index);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    if (onSeekRequested != null) {
      await onSeekRequested!(position);
    } else {
      await player.seek(position);
    }
  }

  @override
  Future<void> stop() async {
    if (onStopRequested != null) {
      await onStopRequested!();
    } else {
      await player.stop();
    }
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    final allowBg = isBackgroundPlayEnabled?.call() ?? true;
    final playing = playbackState.value.playing;
    if (!allowBg || !playing) {
      await stop();
    }
  }
}
