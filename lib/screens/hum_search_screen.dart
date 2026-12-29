import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../services/hum_pitch.dart';
import '../theme/dwani_theme.dart';
import '../widgets/aurora_glass.dart';
import '../widgets/song_tile.dart';

/// Experimental Hum to Search.
///
/// Records up to 12 seconds of humming, detects the pitch contour
/// on-device (autocorrelation → note sequence) and shows it. It does
/// NOT identify the song: catalog melody matching needs a backend
/// with melody fingerprints, which Spotune doesn't have, and local
/// songs carry no melody data to match against. Rather than fake a
/// result, it says so and hands off to title search (the returned
/// query runs in the Search screen) plus a clearly-labelled list of
/// library songs to pick from if one of them is the tune.
///
/// Pops with a `String` search query, or null.
class HumSearchScreen extends StatefulWidget {
  const HumSearchScreen({super.key});

  @override
  State<HumSearchScreen> createState() => _HumSearchScreenState();
}

enum _HumState { idle, recording, done, permissionDenied, error }

class _HumSearchScreenState extends State<HumSearchScreen> {
  static const int _maxSeconds = 12;
  static const int _minSeconds = 2;

  final AudioRecorder _recorder = AudioRecorder();
  final TextEditingController _searchController = TextEditingController();
  final BytesBuilder _audio = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? _sub;
  Timer? _tick;

  _HumState _state = _HumState.idle;
  String? _error;
  HumAnalysis? _analysis;
  int _elapsedMs = 0;
  double _level = 0;
  String? _liveNote;

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_sub?.cancel());
    unawaited(_recorder.dispose());
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _analysis = null;
    });
    final bool granted;
    try {
      granted = await _recorder.hasPermission();
    } catch (_) {
      setState(() {
        _state = _HumState.error;
        _error = 'Microphone is unavailable on this device.';
      });
      return;
    }
    if (!granted) {
      setState(() => _state = _HumState.permissionDenied);
      return;
    }
    if (!mounted) return;
    // Don't record the song that's playing over the hum.
    final player = context.read<DwaniPlayerProvider>();
    if (player.isPlaying) {
      unawaited(player.pauseIfPlaying());
    }
    _audio.clear();
    try {
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: HumPitch.sampleRate,
          numChannels: 1,
          autoGain: true,
          noiseSuppress: true,
        ),
      );
      _sub = stream.listen(
        _onAudio,
        onError: (_) {
          if (mounted) {
            setState(() {
              _state = _HumState.error;
              _error = 'Recording failed. Please try again.';
            });
          }
        },
      );
    } catch (_) {
      setState(() {
        _state = _HumState.error;
        _error =
            'Could not start recording (another app may be using the '
            'microphone).';
      });
      return;
    }
    setState(() {
      _state = _HumState.recording;
      _elapsedMs = 0;
      _level = 0;
      _liveNote = null;
    });
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      setState(() => _elapsedMs += 100);
      if (_elapsedMs >= _maxSeconds * 1000) {
        unawaited(_stop());
      }
    });
  }

  void _onAudio(Uint8List chunk) {
    _audio.add(chunk);
    // Live level + note from the most recent ~128 ms.
    final samples = HumPitch.decodePcm16(chunk);
    if (samples.isEmpty) return;
    var sum = 0.0;
    for (final s in samples) {
      sum += s * s;
    }
    final level = (sum / samples.length);
    final frame = samples.length >= 2048
        ? Float64List.sublistView(samples, samples.length - 2048)
        : samples;
    final (hz, _, _) = HumPitch.estimatePitch(frame);
    if (!mounted) return;
    setState(() {
      _level = level <= 0 ? 0 : (level * 40).clamp(0.0, 1.0);
      _liveNote = hz == null
          ? _liveNote
          : HumPitch.midiName(HumPitch.frequencyToMidi(hz));
    });
  }

  Future<void> _stop() async {
    _tick?.cancel();
    await _sub?.cancel();
    _sub = null;
    try {
      await _recorder.stop();
    } catch (_) {}
    final bytes = _audio.toBytes();
    final analysis = HumPitch.analyzePcm16(bytes);
    if (!mounted) return;
    setState(() {
      _state = _HumState.done;
      _analysis = analysis;
      _level = 0;
    });
  }

  Future<void> _cancel() async {
    _tick?.cancel();
    await _sub?.cancel();
    _sub = null;
    try {
      await _recorder.cancel();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _state = _HumState.idle);
  }

  List<SongItem> _librarySongs(DwaniLibraryProvider library) {
    final seen = <String>{};
    final songs = <SongItem>[];
    for (final song in [
      ...library.likedSongs,
      ...library.downloadedSongs,
      ...library.history,
    ]) {
      if (seen.add(song.videoId)) songs.add(song);
      if (songs.length >= 8) break;
    }
    return songs;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final library = context.watch<DwaniLibraryProvider>();
    final player = context.read<DwaniPlayerProvider>();
    final analysis = _analysis;
    final recording = _state == _HumState.recording;
    final tooShort = recording && _elapsedMs < _minSeconds * 1000;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text(
          'Hum to Search',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: AuroraBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 176),
            children: [
              AuroraGlassCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.science_rounded,
                      color: glass.accentPrimary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Experimental: Spotune listens to your hum and '
                        'detects the notes on this device. It cannot '
                        'identify the song yet — that needs a melody '
                        'database server Spotune doesn’t have — so it '
                        'will show what it heard and help you search '
                        'by title instead of guessing.',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Center(
                child: GestureDetector(
                  onTap: recording
                      ? (tooShort ? null : () => unawaited(_stop()))
                      : () => unawaited(_start()),
                  child: Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: recording
                            ? const [Color(0xFFE5484D), Color(0xFFB4232A)]
                            : glass.activePillGradient,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color:
                              (recording
                                      ? const Color(0xFFE5484D)
                                      : glass.accentPrimary)
                                  .withValues(alpha: 0.35 + _level * 0.4),
                          blurRadius: 24 + _level * 36,
                          spreadRadius: _level * 10,
                        ),
                      ],
                    ),
                    child: Icon(
                      recording ? Icons.stop_rounded : Icons.mic_rounded,
                      size: 52,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  switch (_state) {
                    _HumState.recording =>
                      'Listening… ${(_elapsedMs / 1000).toStringAsFixed(1)}s'
                          '${_liveNote != null ? ' • $_liveNote' : ''}'
                          '${tooShort ? ' • keep humming' : ' • tap to stop'}',
                    _HumState.done => 'Here’s what I heard:',
                    _HumState.permissionDenied =>
                      'Microphone permission denied.',
                    _HumState.error => 'Something went wrong.',
                    _HumState.idle =>
                      'Tap and hum the tune for $_minSeconds–$_maxSeconds '
                          'seconds.',
                  },
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (recording) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: _elapsedMs / (_maxSeconds * 1000),
                  color: const Color(0xFFE5484D),
                ),
                Center(
                  child: TextButton(
                    onPressed: () => unawaited(_cancel()),
                    child: const Text('Cancel'),
                  ),
                ),
              ],
              if (_state == _HumState.permissionDenied) ...[
                const SizedBox(height: 12),
                const Text(
                  'Hum to Search needs the microphone to hear you. '
                  'Allow microphone access for Spotune in system '
                  'settings, or search by title instead.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Center(
                  child: FilledButton.icon(
                    onPressed: () => unawaited(_start()),
                    icon: const Icon(Icons.mic_rounded),
                    label: const Text('Try again'),
                  ),
                ),
              ],
              if (_state == _HumState.error && _error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              if (_state == _HumState.done && analysis != null) ...[
                const SizedBox(height: 16),
                AuroraGlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (analysis.notes.isEmpty)
                        const Text(
                          'No clear melody detected — it may have been '
                          'too quiet or too short. Try humming louder, '
                          'closer to the mic, in a quieter place.',
                        )
                      else ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final note in analysis.notes)
                              Chip(
                                label: Text(note.name),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Notes: ${analysis.noteSequence}\n'
                          'Steps: ${analysis.intervals} semitones\n'
                          'Clear pitch in '
                          '${(analysis.voicedRatio * 100).round()}% of the '
                          '${(analysis.durationMs / 1000).toStringAsFixed(1)}s '
                          'recording.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: glass.subtleText,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      const Text(
                        'Experimental: couldn’t match — try searching '
                        'by title.',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (value) {
                                if (value.trim().isNotEmpty) {
                                  Navigator.of(context).pop(value.trim());
                                }
                              },
                              decoration: InputDecoration(
                                hintText:
                                    'Song title or a lyric you '
                                    'remember…',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton.icon(
                            onPressed: () {
                              final query = _searchController.text.trim();
                              if (query.isNotEmpty) {
                                Navigator.of(context).pop(query);
                              }
                            },
                            icon: const Icon(Icons.search_rounded),
                            label: const Text('Search'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: TextButton.icon(
                          onPressed: () => unawaited(_start()),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Hum again'),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_librarySongs(library).isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(
                    'NOT A MATCH — FROM YOUR LIBRARY',
                    style: theme.textTheme.labelMedium?.copyWith(
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w800,
                      color: glass.subtleText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Spotune can’t tell if one of these is your tune, '
                    'but if you recognise it here, tap to play.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: glass.subtleText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._librarySongs(library).asMap().entries.map(
                    (entry) => SongTile(
                      song: entry.value,
                      showAlbum: true,
                      onTap: () {
                        final songs = _librarySongs(library);
                        unawaited(
                          player.playCollection(songs, startIndex: entry.key),
                        );
                        Navigator.of(context).pop();
                      },
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
