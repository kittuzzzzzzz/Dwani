import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollCacheExtent, ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/audio_pipeline.dart';
import '../services/karaoke_lyrics.dart';
import '../services/lyrics_romanizer.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/background_album_art.dart';

/// Full-screen karaoke mode: synced lyrics with the current line
/// emphasized and word-by-word highlighting (real word timing when
/// the provider supplied it, length-weighted estimation on
/// line-synced lyrics), tap-a-line to seek, auto-scroll that pauses
/// while the user browses, Manglish script modes, a plain-lyrics
/// fallback, and an honestly-labelled EQ-based vocal-reduce toggle.
/// No microphone is involved.
class KaraokeScreen extends StatefulWidget {
  const KaraokeScreen({super.key, this.vocalReduceSupported});

  /// Overrides platform detection for the vocal-reduce toggle
  /// (tests, previews). Null = real platform support.
  final bool? vocalReduceSupported;

  @override
  State<KaraokeScreen> createState() => _KaraokeScreenState();
}

class _KaraokeScreenState extends State<KaraokeScreen> {
  final ScrollController _scrollController = ScrollController();
  List<GlobalKey> _lineKeys = const [];
  String? _songId;
  int _lastScrollTarget = -1;
  int _scrollTarget = 0;
  bool _autoScrollPaused = false;
  Timer? _autoScrollResumeTimer;
  double? _draggingSeekMs;

  /// Vocal reduction switched on from this screen is switched back
  /// off (restoring the previous EQ) when leaving karaoke. If it was
  /// already on before entering, it is left as the user set it.
  bool _enabledVocalReduceHere = false;
  DwaniSettingsProvider? _settings;

  bool get _vocalReduceSupported =>
      widget.vocalReduceSupported ??
      AudioPipelineEffects.instance.isAndroidEffectsSupported;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = context.read<DwaniSettingsProvider>();
  }

  @override
  void dispose() {
    _autoScrollResumeTimer?.cancel();
    _scrollController.dispose();
    if (_enabledVocalReduceHere && (_settings?.vocalReduceEnabled ?? false)) {
      unawaited(_settings!.setVocalReduceEnabled(false));
    }
    super.dispose();
  }

  void _pauseAutoScroll() {
    _autoScrollResumeTimer?.cancel();
    _autoScrollResumeTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() => _autoScrollPaused = false);
      _scrollToTarget(_scrollTarget, force: true);
    });
    if (!_autoScrollPaused) {
      setState(() => _autoScrollPaused = true);
    }
  }

  void _resumeAutoScroll() {
    _autoScrollResumeTimer?.cancel();
    setState(() => _autoScrollPaused = false);
    _scrollToTarget(_scrollTarget, force: true);
  }

  void _scrollToTarget(int index, {bool force = false}) {
    if (!force && (index == _lastScrollTarget || _autoScrollPaused)) return;
    _lastScrollTarget = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _autoScrollPaused) return;
      if (index >= 0 && index < _lineKeys.length) {
        final lineContext = _lineKeys[index].currentContext;
        if (lineContext != null) {
          Scrollable.ensureVisible(
            lineContext,
            alignment: 0.42,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
          );
          return;
        }
      }
      if (_scrollController.hasClients) {
        final target = (index * 84.0).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  String _formatDuration(Duration d) {
    final totalSecs = d.inSeconds.clamp(0, 86400);
    final mins = totalSecs ~/ 60;
    final secs = totalSecs % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<DwaniPlayerProvider>();
    final settings = context.watch<DwaniSettingsProvider>();
    final song = player.currentSong;
    final lyrics = player.lyrics;
    final dominant = player.dominantColor;

    return Scaffold(
      key: const ValueKey('karaoke_screen'),
      backgroundColor: const Color(0xFF060710),
      body: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(const Color(0xFF0A0B18), dominant, 0.38)!,
                  const Color(0xFF060710),
                ],
              ),
            ),
          ),
          if (settings.backgroundAlbumArtEnabled && song != null)
            Positioned.fill(
              child: BackgroundAlbumArt(
                song: song,
                blurSigma: settings.backgroundAlbumArtBlur,
                scrimOpacity: 0.68,
              ),
            ),
          SafeArea(
          child: song == null
              ? _buildNothingPlaying(context)
              : Column(
                  children: [
                    _buildHeader(context, song),
                    _buildStatusRow(player, settings, lyrics),
                    Expanded(child: _buildBody(player, settings, lyrics)),
                    _buildVocalReduceRow(settings),
                    _buildControls(player),
                  ],
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildNothingPlaying(BuildContext context) {
    return Center(
      key: const ValueKey('karaoke_empty'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.mic_rounded,
            size: 48,
            color: Colors.white.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 12),
          Text(
            'Nothing playing right now.',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('Back'),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, SongItem song) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('karaoke_close'),
            tooltip: 'Close karaoke',
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 30,
            ),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          ArtworkImage(
            url: song.highResThumbnail,
            previewUrl: song.thumbnailUrl,
            fallbackUrls: song.thumbnailFallbacks,
            size: 44,
            borderRadius: 10,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  song.artistText.isEmpty
                      ? 'Karaoke'
                      : '${song.artistText} • Karaoke',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.mic_rounded, color: DwaniColors.seed, size: 22),
        ],
      ),
    );
  }

  bool _hasMalayalam(LyricsResult? lyrics) =>
      lyrics != null &&
      (lyrics.syncedLines.any(
            (l) => LyricsRomanizer.containsMalayalam(l.text),
          ) ||
          LyricsRomanizer.containsMalayalam(lyrics.plainLyrics ?? ''));

  Widget _buildStatusRow(
    DwaniPlayerProvider player,
    DwaniSettingsProvider settings,
    LyricsResult? lyrics,
  ) {
    final String status;
    if (player.isLoadingLyrics) {
      status = 'Finding lyrics…';
    } else if (lyrics != null && lyrics.hasWordSynced) {
      status = '${lyrics.source} • Word-synced';
    } else if (lyrics != null && lyrics.hasSynced) {
      status = '${lyrics.source} • Synced';
    } else if (lyrics != null && lyrics.hasAny) {
      status = '${lyrics.source} • Plain lyrics (no timing)';
    } else {
      status = 'No lyrics';
    }

    final cue = (lyrics != null && lyrics.hasSynced)
        ? lyrics.resolveCueAt(
            player.position.inMilliseconds,
            totalMs: player.duration.inMilliseconds,
            leadMs: 120,
          )
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _chip(status),
          if (cue != null && cue.isInstrumental)
            _chip(
              cue.isWaitingForWords ? '♪ Waiting for words' : '♪ Instrumental',
              accent: true,
            ),
          if (_hasMalayalam(lyrics) && !player.isLoadingLyrics)
            for (final mode in LyricsScriptMode.values)
              ChoiceChip(
                key: ValueKey('karaoke_script_${mode.name}'),
                label: Text(mode.label),
                visualDensity: VisualDensity.compact,
                selected: settings.lyricsScriptMode == mode,
                onSelected: (_) => settings.setLyricsScriptMode(mode),
              ),
          if (_autoScrollPaused)
            ActionChip(
              key: const ValueKey('karaoke_resume_autoscroll'),
              avatar: const Icon(Icons.my_location_rounded, size: 16),
              label: const Text('Follow lyrics'),
              visualDensity: VisualDensity.compact,
              onPressed: _resumeAutoScroll,
            ),
        ],
      ),
    );
  }

  Widget _chip(String label, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: accent
            ? const Color(0xFF4EE8FF).withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: accent
            ? Border.all(color: const Color(0xFF66EAFF).withValues(alpha: 0.45))
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent
              ? const Color(0xFF8EF1FF)
              : Colors.white.withValues(alpha: 0.85),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildBody(
    DwaniPlayerProvider player,
    DwaniSettingsProvider settings,
    LyricsResult? lyrics,
  ) {
    if (player.isLoadingLyrics) {
      return const Center(
        key: ValueKey('karaoke_loading'),
        child: CircularProgressIndicator(color: DwaniColors.seed),
      );
    }
    if (lyrics == null || !lyrics.hasAny) {
      return Center(
        key: const ValueKey('karaoke_empty'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lyrics_outlined,
                size: 52,
                color: Colors.white.withValues(alpha: 0.4),
              ),
              const SizedBox(height: 14),
              Text(
                'Lyrics not available for this track,\nso there is nothing to sing along to yet.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => player.reloadLyrics(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (!lyrics.hasSynced) {
      return _buildPlainLyrics(lyrics, settings.lyricsScriptMode);
    }
    return _buildSyncedLyrics(player, settings, lyrics);
  }

  Widget _buildPlainLyrics(LyricsResult lyrics, LyricsScriptMode mode) {
    final lines = KaraokeLyrics.plainLines(lyrics.plainLyrics);
    return ListView.builder(
      key: const ValueKey('karaoke_plain'),
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      itemCount: lines.length + 1,
      itemBuilder: (context, idx) {
        if (idx == lines.length) {
          return _credit(lyrics);
        }
        final line = lines[idx];
        if (line.isEmpty) return const SizedBox(height: 18);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: _scriptText(
            line,
            mode,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: Colors.white.withValues(alpha: 0.9),
            textAlign: TextAlign.center,
          ),
        );
      },
    );
  }

  Widget _credit(LyricsResult lyrics) {
    final credit = (lyrics.attribution?.isNotEmpty == true)
        ? lyrics.attribution!
        : 'Credit: ${lyrics.source}';
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 12),
      child: Text(
        credit,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: Colors.white.withValues(alpha: 0.42),
        ),
      ),
    );
  }

  Widget _buildSyncedLyrics(
    DwaniPlayerProvider player,
    DwaniSettingsProvider settings,
    LyricsResult lyrics,
  ) {
    final songId = player.currentSong?.videoId;
    if (_songId != songId || _lineKeys.length != lyrics.syncedLines.length) {
      _songId = songId;
      _lineKeys = List.generate(lyrics.syncedLines.length, (_) => GlobalKey());
      _lastScrollTarget = -1;
    }

    final posMs = player.position.inMilliseconds;
    final totalMs = player.duration.inMilliseconds;
    final cue = lyrics.resolveCueAt(posMs, totalMs: totalMs, leadMs: 120);
    final activeIdx = cue?.activeIndex ?? -1;
    final targetIdx = (cue?.displayIndex ?? 0).clamp(
      0,
      lyrics.syncedLines.length - 1,
    );
    _scrollTarget = targetIdx;
    _scrollToTarget(targetIdx);

    return LayoutBuilder(
      builder: (context, constraints) {
        final edgePadding = constraints.maxHeight * 0.36;
        return NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            if (notification.direction != ScrollDirection.idle) {
              _pauseAutoScroll();
            }
            return false;
          },
          child: ListView.builder(
            key: const ValueKey('karaoke_synced'),
            controller: _scrollController,
            scrollCacheExtent: const ScrollCacheExtent.pixels(1800),
            padding: EdgeInsets.fromLTRB(28, edgePadding, 28, edgePadding),
            itemCount: lyrics.syncedLines.length + 1,
            itemBuilder: (context, idx) {
              if (idx == lyrics.syncedLines.length) {
                return _credit(lyrics);
              }
              final line = lyrics.syncedLines[idx];
              final isCurrent =
                  idx == activeIdx &&
                  (!(cue?.isInstrumental ?? false) || line.isInstrumental);
              return _buildLine(
                player: player,
                settings: settings,
                lyrics: lyrics,
                index: idx,
                isCurrent: isCurrent,
                isPast: activeIdx >= 0 && idx < activeIdx,
                posMs: posMs,
                totalMs: totalMs,
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildLine({
    required DwaniPlayerProvider player,
    required DwaniSettingsProvider settings,
    required LyricsResult lyrics,
    required int index,
    required bool isCurrent,
    required bool isPast,
    required int posMs,
    required int totalMs,
  }) {
    final line = lyrics.syncedLines[index];
    final mode = settings.lyricsScriptMode;
    final isIntroMarker =
        line.isInstrumental &&
        !lyrics.syncedLines.take(index).any((l) => !l.isInstrumental);
    final displayText = line.isInstrumental
        ? (isIntroMarker ? '♪ Waiting for words' : '♪ Instrumental')
        : line.text;

    final Widget content;
    if (isCurrent && !line.isInstrumental) {
      content = _buildCurrentLine(
        lyrics: lyrics,
        index: index,
        mode: mode,
        posMs: posMs,
        totalMs: totalMs,
      );
    } else {
      content = _scriptText(
        displayText,
        line.isInstrumental ? LyricsScriptMode.original : mode,
        fontSize: isCurrent ? 26 : 21,
        fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w700,
        fontStyle: line.isInstrumental ? FontStyle.italic : null,
        color: Colors.white.withValues(
          alpha: isCurrent ? 0.95 : (isPast ? 0.5 : 0.34),
        ),
        textAlign: TextAlign.center,
      );
    }

    return Semantics(
      button: true,
      label: 'Seek to $displayText',
      child: GestureDetector(
        key: ValueKey('karaoke_line_$index'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _autoScrollResumeTimer?.cancel();
          if (_autoScrollPaused) {
            setState(() => _autoScrollPaused = false);
          }
          _lastScrollTarget = -1;
          player.seekTo(Duration(milliseconds: line.timeMs));
        },
        child: Container(
          key: _lineKeys[index],
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: AnimatedScale(
            key: isCurrent ? const ValueKey('karaoke_active_line') : null,
            scale: isCurrent ? 1.0 : 0.97,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            child: content,
          ),
        ),
      ),
    );
  }

  /// The emphasized current line: word-by-word highlight in the
  /// original script, and a progress sweep for the Manglish rendering
  /// (romanized text has different word boundaries, so the sweep —
  /// driven by the same word timing — is the honest mapping).
  Widget _buildCurrentLine({
    required LyricsResult lyrics,
    required int index,
    required LyricsScriptMode mode,
    required int posMs,
    required int totalMs,
  }) {
    final line = lyrics.syncedLines[index];
    final hasMalayalam = LyricsRomanizer.containsMalayalam(line.text);
    final progress = KaraokeLyrics.lineProgress(
      lyrics.syncedLines,
      index,
      posMs,
      totalMs: totalMs,
    );

    Widget wordRichText() {
      final words = KaraokeLyrics.estimatedWords(
        lyrics.syncedLines,
        index,
        totalMs: totalMs,
      );
      final activeWord = KaraokeLyrics.activeWordIndex(
        LyricLine(timeMs: line.timeMs, text: line.text, words: words),
        posMs,
      );
      return RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            height: 1.35,
          ),
          children: [
            for (var i = 0; i < words.length; i++)
              TextSpan(
                text: words[i].text + (words[i].spaceAfter ? ' ' : ''),
                style: TextStyle(
                  color: i < activeWord
                      ? Colors.white
                      : i == activeWord
                      ? DwaniColors.seed
                      : Colors.white.withValues(alpha: 0.45),
                  backgroundColor: i == activeWord
                      ? DwaniColors.seed.withValues(alpha: 0.16)
                      : null,
                ),
              ),
          ],
        ),
      );
    }

    Widget sweepText(String text, double fontSize) {
      return TweenAnimationBuilder<double>(
        tween: Tween<double>(end: progress),
        duration: const Duration(milliseconds: 180),
        builder: (context, value, _) {
          final stopA = (value - 0.06).clamp(0.0, 1.0);
          final stopB = (value + 0.06).clamp(0.0, 1.0);
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              stops: [stopA, stopB],
              colors: [DwaniColors.seed, Colors.white.withValues(alpha: 0.5)],
            ).createShader(bounds),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                height: 1.35,
              ),
            ),
          );
        },
      );
    }

    if (!hasMalayalam || mode == LyricsScriptMode.original) {
      return wordRichText();
    }
    final romanized = LyricsRomanizer.romanize(line.text);
    if (mode == LyricsScriptMode.romanized) {
      return sweepText(romanized, 30);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        wordRichText(),
        const SizedBox(height: 4),
        sweepText(romanized, 20),
      ],
    );
  }

  /// One line rendered per [LyricsScriptMode] (non-current lines and
  /// plain lyrics).
  Widget _scriptText(
    String text,
    LyricsScriptMode mode, {
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
    FontStyle? fontStyle,
    TextAlign textAlign = TextAlign.start,
  }) {
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      color: color,
      height: 1.35,
    );
    if (mode == LyricsScriptMode.original ||
        !LyricsRomanizer.containsMalayalam(text)) {
      return Text(text, style: style, textAlign: textAlign);
    }
    final romanized = LyricsRomanizer.romanize(text);
    if (mode == LyricsScriptMode.romanized) {
      return Text(romanized, style: style, textAlign: textAlign);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: style, textAlign: textAlign),
        Text(
          romanized,
          style: style.copyWith(
            fontSize: fontSize * 0.72,
            fontWeight: FontWeight.w600,
            color: color.withValues(alpha: color.a * 0.75),
          ),
          textAlign: textAlign,
        ),
      ],
    );
  }

  Widget _buildVocalReduceRow(DwaniSettingsProvider settings) {
    final supported = _vocalReduceSupported;
    final enabled = settings.vocalReduceEnabled;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
      child: Row(
        children: [
          Icon(
            Icons.graphic_eq_rounded,
            size: 20,
            color: enabled && supported
                ? DwaniColors.seed
                : Colors.white.withValues(alpha: 0.55),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Vocal Reduce (EQ)',
                  style: TextStyle(
                    color: Colors.white.withValues(
                      alpha: supported ? 0.95 : 0.45,
                    ),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  supported
                      ? 'EQ-based: cuts the vocal mids so you can sing '
                            'over the track. Not true vocal removal.'
                      : 'Unavailable on this platform — in-app EQ is '
                            'Android only.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 11.5,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            key: const ValueKey('karaoke_vocal_reduce_switch'),
            value: enabled && supported,
            activeThumbColor: DwaniColors.seed,
            onChanged: supported
                ? (value) {
                    _enabledVocalReduceHere = value;
                    settings.setVocalReduceEnabled(value);
                  }
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildControls(DwaniPlayerProvider player) {
    final durationMs = player.duration.inMilliseconds;
    final positionMs = (_draggingSeekMs ?? player.position.inMilliseconds)
        .clamp(0, durationMs > 0 ? durationMs : 0)
        .toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: DwaniColors.seed,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
              thumbColor: Colors.white,
              overlayColor: DwaniColors.seed.withValues(alpha: 0.15),
            ),
            child: Slider(
              key: const ValueKey('karaoke_seek_slider'),
              value: durationMs > 0 ? positionMs : 0,
              min: 0,
              max: durationMs > 0 ? durationMs.toDouble() : 1,
              onChanged: durationMs > 0
                  ? (v) => setState(() => _draggingSeekMs = v)
                  : null,
              onChangeEnd: durationMs > 0
                  ? (v) {
                      setState(() => _draggingSeekMs = null);
                      _lastScrollTarget = -1;
                      player.seekTo(Duration(milliseconds: v.round()));
                    }
                  : null,
            ),
          ),
          Row(
            children: [
              Text(
                _formatDuration(Duration(milliseconds: positionMs.round())),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              IconButton(
                key: const ValueKey('karaoke_previous'),
                tooltip: 'Previous',
                icon: const Icon(
                  Icons.skip_previous_rounded,
                  color: Colors.white,
                  size: 30,
                ),
                onPressed: player.skipPrevious,
              ),
              IconButton(
                key: const ValueKey('karaoke_play_pause'),
                tooltip: player.isPlaying ? 'Pause' : 'Play',
                iconSize: 44,
                icon: Icon(
                  player.isPlaying
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_filled_rounded,
                  color: Colors.white,
                ),
                onPressed: player.togglePlayPause,
              ),
              IconButton(
                key: const ValueKey('karaoke_next'),
                tooltip: 'Next',
                icon: const Icon(
                  Icons.skip_next_rounded,
                  color: Colors.white,
                  size: 30,
                ),
                onPressed: player.hasNext ? () => player.skipNext() : null,
              ),
              const Spacer(),
              Text(
                _formatDuration(player.duration),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
