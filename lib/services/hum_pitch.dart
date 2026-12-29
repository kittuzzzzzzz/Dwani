import 'dart:math' as math;
import 'dart:typed_data';

/// On-device pitch detection for experimental Hum to Search.
///
/// Pipeline: PCM16 mic audio → overlapping frames → autocorrelation
/// pitch estimate per frame (with an RMS noise gate and a clarity
/// threshold) → median-filtered note sequence.
///
/// What this deliberately does NOT do: identify the song. Matching a
/// hummed melody against a catalog needs melody fingerprints for the
/// catalog (a backend Spotune doesn't have) — local songs carry no
/// melody data to match against. So the UI shows the detected notes
/// honestly and hands off to title search instead of fabricating a
/// match.
class PitchFrame {
  final int timeMs;

  /// Estimated fundamental frequency, null when the frame is silence
  /// or too unclear to call.
  final double? frequencyHz;

  /// Normalized autocorrelation peak (0–1); higher = more periodic.
  final double clarity;

  /// Frame RMS level, 0–1.
  final double level;

  const PitchFrame({
    required this.timeMs,
    required this.frequencyHz,
    required this.clarity,
    required this.level,
  });

  int? get midiNote =>
      frequencyHz == null ? null : HumPitch.frequencyToMidi(frequencyHz!);
}

class HumNote {
  final int midi;
  final int startMs;
  final int durationMs;

  const HumNote({
    required this.midi,
    required this.startMs,
    required this.durationMs,
  });

  String get name => HumPitch.midiName(midi);
}

class HumAnalysis {
  final List<PitchFrame> frames;
  final List<HumNote> notes;
  final int durationMs;

  const HumAnalysis({
    required this.frames,
    required this.notes,
    required this.durationMs,
  });

  /// Fraction of frames with a confident pitch (0–1).
  double get voicedRatio => frames.isEmpty
      ? 0
      : frames.where((f) => f.frequencyHz != null).length / frames.length;

  bool get hasMelody => notes.length >= 3;

  String get noteSequence => notes.map((n) => n.name).join(' ');

  /// Semitone steps between consecutive notes, e.g. `+4 −2 0 +7`.
  String get intervals => [
    for (var i = 1; i < notes.length; i++)
      _signed(notes[i].midi - notes[i - 1].midi),
  ].join(' ');

  static String _signed(int v) => v > 0 ? '+$v' : '$v';
}

class HumPitch {
  HumPitch._();

  static const int sampleRate = 16000;
  static const double minFrequencyHz = 70;
  static const double maxFrequencyHz = 1000;

  /// Frames quieter than this RMS are treated as silence.
  static const double _rmsGate = 0.012;

  /// Autocorrelation peak needed to call a frame pitched.
  static const double _clarityGate = 0.55;

  static const List<String> _noteNames = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];

  static int frequencyToMidi(double hz) =>
      (69 + 12 * (math.log(hz / 440) / math.ln2)).round();

  static double midiToFrequency(int midi) =>
      440 * math.pow(2, (midi - 69) / 12).toDouble();

  static String midiName(int midi) =>
      '${_noteNames[midi % 12]}${midi ~/ 12 - 1}';

  /// Decodes little-endian PCM16 mono bytes to normalized samples.
  static Float64List decodePcm16(Uint8List bytes) {
    final count = bytes.length ~/ 2;
    final samples = Float64List(count);
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < count; i++) {
      samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return samples;
  }

  /// Autocorrelation pitch estimate for one frame of samples.
  /// Returns (frequencyHz or null, clarity, rmsLevel).
  static (double?, double, double) estimatePitch(
    Float64List samples, {
    int rate = sampleRate,
  }) {
    final n = samples.length;
    if (n < 256) return (null, 0, 0);
    var sumSquares = 0.0;
    var mean = 0.0;
    for (final s in samples) {
      mean += s;
    }
    mean /= n;
    final x = Float64List(n);
    for (var i = 0; i < n; i++) {
      x[i] = samples[i] - mean;
      sumSquares += x[i] * x[i];
    }
    final rms = math.sqrt(sumSquares / n);
    if (rms < _rmsGate) return (null, 0, rms);

    final minLag = (rate / maxFrequencyHz).floor().clamp(2, n - 2);
    final maxLag = (rate / minFrequencyHz).ceil().clamp(minLag + 1, n - 2);

    // Normalized autocorrelation for each lag in the hum range.
    final correlations = Float64List(maxLag + 2);
    var bestLag = -1;
    var bestValue = -1.0;
    for (var lag = minLag; lag <= maxLag; lag++) {
      var numerator = 0.0;
      var energyA = 0.0;
      var energyB = 0.0;
      for (var i = 0; i + lag < n; i++) {
        numerator += x[i] * x[i + lag];
        energyA += x[i] * x[i];
        energyB += x[i + lag] * x[i + lag];
      }
      final denom = math.sqrt(energyA * energyB);
      final value = denom == 0 ? 0.0 : numerator / denom;
      correlations[lag] = value;
      if (value > bestValue) {
        bestValue = value;
        bestLag = lag;
      }
    }
    if (bestLag < 0 || bestValue < _clarityGate) return (null, bestValue, rms);

    // Prefer the earliest strong peak: autocorrelation also peaks at
    // multiples of the true period, which reads an octave (or more)
    // too low. Take the first local peak within 90% of the best.
    var lag = bestLag;
    for (var candidate = minLag + 1; candidate < bestLag; candidate++) {
      if (correlations[candidate] >= bestValue * 0.9 &&
          correlations[candidate] >= correlations[candidate - 1] &&
          correlations[candidate] >= correlations[candidate + 1]) {
        lag = candidate;
        break;
      }
    }

    // Parabolic interpolation around the peak for sub-sample lag.
    var refinedLag = lag.toDouble();
    if (lag > minLag && lag < maxLag) {
      final a = correlations[lag - 1];
      final b = correlations[lag];
      final c = correlations[lag + 1];
      final denom = a - 2 * b + c;
      if (denom != 0) {
        refinedLag = lag + 0.5 * (a - c) / denom;
      }
    }
    final hz = rate / refinedLag;
    if (hz < minFrequencyHz * 0.9 || hz > maxFrequencyHz * 1.1) {
      return (null, bestValue, rms);
    }
    return (hz, bestValue, rms);
  }

  /// Full analysis of a recorded hum (PCM16 mono at [sampleRate]).
  static HumAnalysis analyzePcm16(Uint8List bytes, {int rate = sampleRate}) {
    final samples = decodePcm16(bytes);
    const frameSize = 2048; // 128 ms at 16 kHz
    const hop = 1024; // 64 ms
    final frames = <PitchFrame>[];
    for (var start = 0; start + frameSize <= samples.length; start += hop) {
      final frame = Float64List.sublistView(samples, start, start + frameSize);
      final (hz, clarity, level) = estimatePitch(frame, rate: rate);
      frames.add(
        PitchFrame(
          timeMs: start * 1000 ~/ rate,
          frequencyHz: hz,
          clarity: clarity,
          level: level,
        ),
      );
    }
    return HumAnalysis(
      frames: frames,
      notes: segmentNotes(frames, hopMs: hop * 1000 ~/ rate),
      durationMs: samples.length * 1000 ~/ rate,
    );
  }

  /// Turns per-frame pitches into a note sequence: median filter
  /// (kills single-frame octave blips), merge runs of the same note
  /// allowing a one-frame gap, drop notes shorter than ~150 ms.
  static List<HumNote> segmentNotes(
    List<PitchFrame> frames, {
    required int hopMs,
    int minNoteMs = 150,
  }) {
    if (frames.isEmpty) return const [];
    final midis = [for (final f in frames) f.midiNote];
    final filtered = List<int?>.of(midis);
    for (var i = 1; i + 1 < midis.length; i++) {
      final window = [
        midis[i - 1],
        midis[i],
        midis[i + 1],
      ].whereType<int>().toList()..sort();
      if (window.length == 3) filtered[i] = window[1];
    }

    final notes = <HumNote>[];
    var i = 0;
    while (i < filtered.length) {
      final midi = filtered[i];
      if (midi == null) {
        i++;
        continue;
      }
      var end = i;
      var gap = 0;
      for (var j = i + 1; j < filtered.length; j++) {
        if (filtered[j] == midi) {
          end = j;
          gap = 0;
        } else if (filtered[j] == null && gap == 0) {
          gap = 1; // tolerate a single unvoiced frame inside a note
        } else {
          break;
        }
      }
      final durationMs = (end - i + 1) * hopMs;
      if (durationMs >= minNoteMs) {
        notes.add(
          HumNote(
            midi: midi,
            startMs: frames[i].timeMs,
            durationMs: durationMs,
          ),
        );
      }
      i = end + 1;
    }
    // Merge neighbours that ended up the same note after filtering.
    final merged = <HumNote>[];
    for (final note in notes) {
      if (merged.isNotEmpty && merged.last.midi == note.midi) {
        final last = merged.removeLast();
        merged.add(
          HumNote(
            midi: last.midi,
            startMs: last.startMs,
            durationMs: note.startMs + note.durationMs - last.startMs,
          ),
        );
      } else {
        merged.add(note);
      }
    }
    return merged;
  }
}
