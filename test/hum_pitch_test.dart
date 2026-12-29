import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dwani_music/services/hum_pitch.dart';
import 'package:flutter_test/flutter_test.dart';

/// Synthesizes a hum: sine tones (with a soft 2nd harmonic, like a
/// voice) for each midi note, separated by short gaps.
Uint8List synthHum(
  List<int> midis, {
  int noteMs = 400,
  int gapMs = 80,
  double amplitude = 0.5,
}) {
  final samples = <double>[];
  for (final midi in midis) {
    final hz = HumPitch.midiToFrequency(midi);
    final count = HumPitch.sampleRate * noteMs ~/ 1000;
    for (var i = 0; i < count; i++) {
      final t = i / HumPitch.sampleRate;
      // Gentle attack/release so frames at the edges still read.
      final envelope = math.min(1.0, math.min(i, count - i) / 400);
      samples.add(
        amplitude *
            envelope *
            (math.sin(2 * math.pi * hz * t) +
                0.3 * math.sin(4 * math.pi * hz * t)),
      );
    }
    samples.addAll(List.filled(HumPitch.sampleRate * gapMs ~/ 1000, 0.0));
  }
  final bytes = Uint8List(samples.length * 2);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(
      i * 2,
      (samples[i].clamp(-1.0, 1.0) * 32767).round(),
      Endian.little,
    );
  }
  return bytes;
}

void main() {
  group('HumPitch.estimatePitch', () {
    test('detects A4 (440 Hz)', () {
      final analysis = HumPitch.analyzePcm16(synthHum([69]));
      final voiced = analysis.frames
          .where((f) => f.frequencyHz != null)
          .toList();
      expect(voiced, isNotEmpty);
      for (final frame in voiced) {
        expect(frame.frequencyHz, closeTo(440, 8));
      }
    });

    test('silence has no pitch', () {
      final analysis = HumPitch.analyzePcm16(Uint8List(16000 * 2));
      expect(analysis.notes, isEmpty);
      expect(analysis.voicedRatio, 0);
    });

    test('white noise is not a melody', () {
      final rng = math.Random(42);
      final bytes = Uint8List(16000 * 2);
      final data = ByteData.sublistView(bytes);
      for (var i = 0; i < 16000; i++) {
        data.setInt16(
          i * 2,
          ((rng.nextDouble() * 2 - 1) * 12000).round(),
          Endian.little,
        );
      }
      final analysis = HumPitch.analyzePcm16(bytes);
      expect(analysis.hasMelody, isFalse);
    });
  });

  group('HumPitch.analyzePcm16', () {
    test('recovers a C E G C melody', () {
      final analysis = HumPitch.analyzePcm16(synthHum([60, 64, 67, 72]));
      expect(analysis.notes.map((n) => n.midi), [60, 64, 67, 72]);
      expect(analysis.noteSequence, 'C4 E4 G4 C5');
      expect(analysis.intervals, '+4 +3 +5');
      expect(analysis.hasMelody, isTrue);
      expect(analysis.voicedRatio, greaterThan(0.6));
    });

    test('recovers a descending line without octave errors', () {
      final analysis = HumPitch.analyzePcm16(synthHum([69, 67, 65, 64, 62]));
      expect(analysis.notes.map((n) => n.midi), [69, 67, 65, 64, 62]);
    });

    test('repeated note stays one note', () {
      final analysis = HumPitch.analyzePcm16(
        synthHum([64, 64], noteMs: 500, gapMs: 40),
      );
      expect(analysis.notes.map((n) => n.midi), [64]);
    });

    test('very quiet hum below the gate yields no notes', () {
      final analysis = HumPitch.analyzePcm16(
        synthHum([60, 64, 67], amplitude: 0.004),
      );
      expect(analysis.notes, isEmpty);
    });
  });

  group('note naming', () {
    test('midi <-> frequency <-> name', () {
      expect(HumPitch.frequencyToMidi(440), 69);
      expect(HumPitch.midiName(69), 'A4');
      expect(HumPitch.midiName(60), 'C4');
      expect(HumPitch.midiName(61), 'C#4');
      expect(HumPitch.midiToFrequency(69), closeTo(440, 0.001));
    });
  });
}
