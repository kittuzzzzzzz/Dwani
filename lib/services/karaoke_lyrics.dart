import '../models/music_models.dart';

/// Pure karaoke timing logic: which word of the active line is being
/// sung and how far through the line playback is. Kept separate from
/// the karaoke screen so it is unit-testable without widgets.
///
/// Word timing is used when the provider supplied it; otherwise the
/// line interval is divided across its words in proportion to word
/// length, which tracks singing pace far better than an even split.
abstract final class KaraokeLyrics {
  /// End of [line] given the following line and total duration.
  static int lineEndMs(List<LyricLine> lines, int index, {int totalMs = 0}) {
    final line = lines[index];
    if (line.endTimeMs != null && line.endTimeMs! > line.timeMs) {
      return line.endTimeMs!;
    }
    if (index + 1 < lines.length && lines[index + 1].timeMs > line.timeMs) {
      return lines[index + 1].timeMs;
    }
    if (totalMs > line.timeMs) return totalMs;
    return line.timeMs + 4000;
  }

  /// Index of the word being sung at [posMs], or -1 before the first
  /// word / when the line has no usable words.
  static int activeWordIndex(LyricLine line, int posMs) {
    if (line.words.isEmpty) return -1;
    var active = -1;
    for (var i = 0; i < line.words.length; i++) {
      if (line.words[i].timeMs <= posMs) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  /// Fraction (0–1) of [line] sung at [posMs].
  ///
  /// With word timing this is character-weighted: fully sung words
  /// count in full and the current word interpolates across its own
  /// interval, so a highlight sweep driven by this value follows the
  /// voice instead of the clock. Without word timing it is the plain
  /// line-interval fraction.
  static double lineProgress(
    List<LyricLine> lines,
    int index,
    int posMs, {
    int totalMs = 0,
  }) {
    final line = lines[index];
    final endMs = lineEndMs(lines, index, totalMs: totalMs);
    if (posMs <= line.timeMs) return 0;
    if (posMs >= endMs) return 1;

    if (!line.hasWordTiming) {
      final dur = (endMs - line.timeMs).clamp(1, 1 << 30);
      return ((posMs - line.timeMs) / dur).clamp(0.0, 1.0);
    }

    final totalChars = line.words.fold<int>(
      0,
      (sum, w) => sum + w.text.length + (w.spaceAfter ? 1 : 0),
    );
    if (totalChars <= 0) return 0;

    var sungChars = 0.0;
    for (var i = 0; i < line.words.length; i++) {
      final word = line.words[i];
      final wordChars = word.text.length + (word.spaceAfter ? 1 : 0);
      final wordEnd = (word.endTimeMs != null && word.endTimeMs! > word.timeMs)
          ? word.endTimeMs!
          : (i + 1 < line.words.length ? line.words[i + 1].timeMs : endMs);
      if (posMs >= wordEnd) {
        sungChars += wordChars;
      } else if (posMs > word.timeMs) {
        final dur = (wordEnd - word.timeMs).clamp(1, 1 << 30);
        sungChars += wordChars * ((posMs - word.timeMs) / dur);
        break;
      } else {
        break;
      }
    }
    return (sungChars / totalChars).clamp(0.0, 1.0);
  }

  /// Display words for a line without provider word timing: the line
  /// text split on whitespace, each word's interval estimated by
  /// length share of the line interval. Used so the karaoke highlight
  /// still moves word by word on line-synced lyrics.
  static List<LyricWord> estimatedWords(
    List<LyricLine> lines,
    int index, {
    int totalMs = 0,
  }) {
    final line = lines[index];
    if (line.hasWordTiming) return line.words;
    final parts = line.text
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return const [];
    final endMs = lineEndMs(lines, index, totalMs: totalMs);
    // Cap the sung span: a long gap before the next line is mostly
    // instrumental, so words should not crawl across all of it.
    final sungEndMs = endMs > line.timeMs + 9000 ? line.timeMs + 9000 : endMs;
    final totalChars = parts.fold<int>(0, (sum, p) => sum + p.length + 1);
    final words = <LyricWord>[];
    var cursorChars = 0;
    for (var i = 0; i < parts.length; i++) {
      final startMs =
          line.timeMs +
          ((sungEndMs - line.timeMs) * cursorChars / totalChars).round();
      cursorChars += parts[i].length + 1;
      final wordEndMs = i + 1 == parts.length
          ? sungEndMs
          : line.timeMs +
                ((sungEndMs - line.timeMs) * cursorChars / totalChars).round();
      words.add(
        LyricWord(
          timeMs: startMs,
          endTimeMs: wordEndMs,
          text: parts[i],
          spaceAfter: i + 1 < parts.length,
        ),
      );
    }
    return words;
  }

  /// Plain-lyrics fallback lines: trimmed, blank runs collapsed to a
  /// single blank separator.
  static List<String> plainLines(String? plainLyrics) {
    if (plainLyrics == null || plainLyrics.trim().isEmpty) return const [];
    final out = <String>[];
    for (final raw in plainLyrics.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) {
        if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
      } else {
        out.add(line);
      }
    }
    while (out.isNotEmpty && out.last.isEmpty) {
      out.removeLast();
    }
    return out;
  }
}
