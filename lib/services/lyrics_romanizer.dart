/// Offline Malayalam -> Manglish (Latin) transliteration for lyrics.
///
/// Pure Dart, no network: lyrics providers often return Malayalam script,
/// which many listeners can understand when sung but cannot read. This
/// converts it to the Latin spelling Malayalis actually type (Manglish),
/// e.g. സ്നേഹം -> "sneham", മഴ -> "mazha", പാട്ട് -> "paattu".
///
/// Spelling choices where Manglish varies (documented, consistent):
/// - Long vowels double: ആ aa, ഈ ee, ഊ oo. ഏ/േ and ഓ/ോ stay single
///   e/o (ഏകം ekam, ഓണം onam), matching everyday typing.
/// - ഴ is "zh" (മഴ mazha), ള/ല are both "l", ണ/ന both "n",
///   ശ/ഷ both "sh", ഫ is "f" (ഫോൺ fon), ഛ is "ch".
/// - ജ്ഞ is "jnja" (ജ്ഞാനം jnjaanam), ക്ഷ is "ksha".
/// - Geminates double for k/t/p/m/n/l/v/y/ss (ക്ക kka, ട്ട tta, പ്പ ppa,
///   മ്മ mma, ന്ന/ണ്ണ nna, ല്ല/ള്ള lla, സ്സ ssa) but stay single for
///   ച്ഛ-type clusters typed single: ച്ച ch (കൊച്ചി kochi), ത്ത th
///   (പത്തു pathu), ദ്ധ dh (ബുദ്ധി budhi). ച്ഛ keeps "cch" (അച്ഛൻ acchan).
/// - ങ്ങ nga (അങ്ങനെ angane), ഞ്ച ncha (പഞ്ചം pancham),
///   ഞ്ജ nja (അഞ്ജലി anjali), ന്റ/ൻ്റ nta (എന്റെ ente), റ്റ tta (കുറ്റം kuttam).
/// - Word-final consonant + virama takes the spoken "u" (പാട്ട് paattu,
///   മനസ്സ് manassu, ഇത് ithu); final ട് is "du" (നാട് naadu, വീട് veedu),
///   and medial single ട is "d" (പാടി paadi) while initial ട is "t".
/// - Anusvara ം is "m", becoming "n" before velar/palatal consonants
///   (സംഗീതം sangeetham, അംഗം angam). Visarga ഃ is "h" only word-finally
///   (നമഃ namah) and drops before a consonant (ദുഃഖം dukham).
/// - Chillu letters: ൻ n, ൽ l, ർ r, ൾ l, ൺ n, ൿ k. The old
///   consonant + virama + ZWJ spelling is treated the same way.
///
/// Only Malayalam (U+0D00–U+0D7F) is converted. Latin and every other
/// script pass through untouched, so mixed English/Malayalam lines and
/// punctuation survive. Devanagari/Hindi is intentionally not attempted:
/// Hindi schwa deletion makes a naive table produce wrong spellings
/// (राम would become "raama"), so it is left as-is rather than shipped
/// broken.
library;

/// How lyrics are displayed with respect to romanization.
enum LyricsScriptMode {
  original('Original', 'Lyrics exactly as the provider returns them'),
  romanized('Manglish', 'Malayalam lyrics shown in Latin letters'),
  both('Both', 'Original line with Manglish underneath');

  final String label;
  final String description;
  const LyricsScriptMode(this.label, this.description);

  static LyricsScriptMode fromName(String? name) =>
      LyricsScriptMode.values.firstWhere(
        (e) => e.name == name,
        orElse: () => LyricsScriptMode.original,
      );
}

abstract final class LyricsRomanizer {
  static const int _virama = 0x0D4D;
  static const int _anusvara = 0x0D02;
  static const int _visarga = 0x0D03;
  static const int _candrabindu = 0x0D01;
  static const int _zwj = 0x200D;
  static const int _zwnj = 0x200C;

  /// Independent vowels.
  static const Map<int, String> _vowels = {
    0x0D05: 'a', // അ
    0x0D06: 'aa', // ആ
    0x0D07: 'i', // ഇ
    0x0D08: 'ee', // ഈ
    0x0D09: 'u', // ഉ
    0x0D0A: 'oo', // ഊ
    0x0D0B: 'ri', // ഋ
    0x0D0C: 'li', // ഌ
    0x0D0E: 'e', // എ
    0x0D0F: 'e', // ഏ
    0x0D10: 'ai', // ഐ
    0x0D12: 'o', // ഒ
    0x0D13: 'o', // ഓ
    0x0D14: 'au', // ഔ
    0x0D60: 'ree', // ൠ
    0x0D61: 'lee', // ൡ
  };

  /// Dependent vowel signs (replace the inherent "a").
  static const Map<int, String> _vowelSigns = {
    0x0D3E: 'aa', // ാ
    0x0D3F: 'i', // ി
    0x0D40: 'ee', // ീ
    0x0D41: 'u', // ു
    0x0D42: 'oo', // ൂ
    0x0D43: 'ri', // ൃ
    0x0D44: 'ree', // ൄ
    0x0D46: 'e', // െ
    0x0D47: 'e', // േ
    0x0D48: 'ai', // ൈ
    0x0D4A: 'o', // ൊ
    0x0D4B: 'o', // ോ
    0x0D4C: 'au', // ൗ
    0x0D57: 'au', // ൗ (au length mark, as in കൗ)
    0x0D62: 'li', // ൢ
    0x0D63: 'lee', // ൣ
  };

  /// Consonant stems (without the inherent vowel).
  static const Map<int, String> _consonants = {
    0x0D15: 'k', // ക
    0x0D16: 'kh', // ഖ
    0x0D17: 'g', // ഗ
    0x0D18: 'gh', // ഘ
    0x0D19: 'ng', // ങ
    0x0D1A: 'ch', // ച
    0x0D1B: 'ch', // ഛ
    0x0D1C: 'j', // ജ
    0x0D1D: 'jh', // ഝ
    0x0D1E: 'nj', // ഞ
    0x0D1F: 't', // ട (medial/final handled specially)
    0x0D20: 'th', // ഠ
    0x0D21: 'd', // ഡ
    0x0D22: 'dh', // ഢ
    0x0D23: 'n', // ണ
    0x0D24: 'th', // ത
    0x0D25: 'th', // ഥ
    0x0D26: 'd', // ദ
    0x0D27: 'dh', // ധ
    0x0D28: 'n', // ന
    0x0D2A: 'p', // പ
    0x0D2B: 'f', // ഫ
    0x0D2C: 'b', // ബ
    0x0D2D: 'bh', // ഭ
    0x0D2E: 'm', // മ
    0x0D2F: 'y', // യ
    0x0D30: 'r', // ര
    0x0D31: 'r', // റ (cluster forms handled specially)
    0x0D32: 'l', // ല
    0x0D33: 'l', // ള
    0x0D34: 'zh', // ഴ
    0x0D35: 'v', // വ
    0x0D36: 'sh', // ശ
    0x0D37: 'sh', // ഷ
    0x0D38: 's', // സ
    0x0D39: 'h', // ഹ
  };

  /// Chillu (pure consonant) letters.
  static const Map<int, String> _chillu = {
    0x0D7A: 'n', // ൺ
    0x0D7B: 'n', // ൻ
    0x0D7C: 'r', // ർ
    0x0D7D: 'l', // ൽ
    0x0D7E: 'l', // ൾ
    0x0D7F: 'k', // ൿ
  };

  /// Two-consonant clusters whose Manglish spelling is not the sum of
  /// their parts. Keyed by (first, second); the value is the cluster
  /// stem, and the vowel sign / inherent vowel of the second consonant
  /// still applies after it.
  static const Map<(int, int), String> _clusters = {
    (0x0D19, 0x0D19): 'ng', // ങ്ങ -> nga (അങ്ങനെ angane)
    (0x0D1E, 0x0D1A): 'nch', // ഞ്ച -> ncha (പഞ്ചം pancham)
    (0x0D1E, 0x0D1C): 'nj', // ഞ്ജ -> nja (അഞ്ജലി anjali)
    (0x0D1E, 0x0D1E): 'nj', // ഞ്ഞ -> nja (പറഞ്ഞു paranju)
    (0x0D1A, 0x0D1A): 'ch', // ച്ച -> cha (കൊച്ചി kochi)
    (0x0D1A, 0x0D1B): 'cch', // ച്ഛ -> ccha (അച്ഛൻ acchan)
    (0x0D24, 0x0D24): 'th', // ത്ത -> tha (പത്തു pathu)
    (0x0D26, 0x0D27): 'dh', // ദ്ധ -> dha (ബുദ്ധി budhi)
    (0x0D28, 0x0D31): 'nt', // ന്റ -> nta (എന്റെ ente)
    (0x0D31, 0x0D31): 'tt', // റ്റ -> tta (കുറ്റം kuttam)
    (0x0D24, 0x0D25): 'th', // ത്ഥ -> tha (അർത്ഥം artham)
    (0x0D36, 0x0D36): 'sh', // ശ്ശ -> sha (തൃശ്ശൂർ thrishoor)
    (0x0D37, 0x0D37): 'sh', // ഷ്ഷ -> sha
  };

  static bool _isMalayalam(int rune) => rune >= 0x0D00 && rune <= 0x0D7F;

  /// True when [text] contains Malayalam script worth romanizing.
  static bool containsMalayalam(String text) =>
      text.runes.any(_isMalayalam);

  /// Romanize one lyric line (or any text). Non-Malayalam characters,
  /// including line breaks and punctuation, pass through unchanged.
  static String romanize(String text) {
    if (!containsMalayalam(text)) return text;
    final runes = text.runes.toList(growable: false);
    final out = StringBuffer();
    var i = 0;

    bool isConsonantAt(int idx) =>
        idx < runes.length && _consonants.containsKey(runes[idx]);

    // After chillu ൻ (or ന്‍) a following റ is pronounced "t":
    // അവന്റെ avante. Set when we emit that chillu.
    var nextRaIsTa = false;

    while (i < runes.length) {
      final rune = runes[i];

      if (rune == _zwj || rune == _zwnj) {
        i++;
        continue;
      }

      final vowel = _vowels[rune];
      if (vowel != null) {
        out.write(vowel);
        nextRaIsTa = false;
        i++;
        continue;
      }

      final chillu = _chillu[rune];
      if (chillu != null) {
        out.write(chillu);
        nextRaIsTa = rune == 0x0D7B; // ൻ
        i++;
        continue;
      }

      if (rune == _anusvara || rune == _candrabindu) {
        // ം assimilates to "n" before velar/palatal consonants:
        // സംഗീതം sangeetham, അംഗം angam, ശംഖ് shankhu.
        final next = i + 1 < runes.length ? runes[i + 1] : -1;
        const assimilateBefore = {
          0x0D15, 0x0D16, 0x0D17, 0x0D18, 0x0D19, // ക ഖ ഗ ഘ ങ
          0x0D1A, 0x0D1B, 0x0D1C, 0x0D1D, 0x0D1E, // ച ഛ ജ ഝ ഞ
        };
        out.write(assimilateBefore.contains(next) ? 'n' : 'm');
        nextRaIsTa = false;
        i++;
        continue;
      }

      if (rune == _visarga) {
        // ദുഃഖം dukham (drops before a consonant), നമഃ namah (final).
        final next = i + 1 < runes.length ? runes[i + 1] : -1;
        if (!_isMalayalam(next)) out.write('h');
        nextRaIsTa = false;
        i++;
        continue;
      }

      final consonant = _consonants[rune];
      if (consonant != null) {
        final wordInitial = i == 0 ||
            (!_isMalayalam(runes[i - 1]) &&
                runes[i - 1] != _zwj &&
                runes[i - 1] != _zwnj);
        var stem = consonant;
        if (rune == 0x0D31 && nextRaIsTa) stem = 't'; // ൻ്റ -> nt
        // Medial single ട is "d" (പാടി paadi); in a cluster it stays
        // "t" (പാട്ട് paattu), handled by the virama check below.
        if (rune == 0x0D1F &&
            !wordInitial &&
            (i + 1 >= runes.length || runes[i + 1] != _virama) &&
            // In clusters ട stays "t" (കഷ്ടം kashtam) except after ണ
            // (വണ്ടി vandi).
            (runes[i - 1] != _virama ||
                (i >= 2 && runes[i - 2] == 0x0D23))) {
          stem = 'd';
        }
        // വ as the second member of a cluster is "w":
        // സ്വപ്നം swapnam, വിശ്വാസം vishwaasam, അന്വേഷണം anweshanam.
        if (rune == 0x0D35 && i > 0 && runes[i - 1] == _virama) {
          stem = 'w';
        }
        nextRaIsTa = false;

        final next = i + 1 < runes.length ? runes[i + 1] : -1;

        if (next == _virama) {
          final after = i + 2 < runes.length ? runes[i + 2] : -1;
          if (after == _zwj) {
            // Old chillu spelling: അവന്‍ avan, അവന്‍റെ avante.
            out.write(stem);
            nextRaIsTa = rune == 0x0D28; // ന്‍
            i += 3;
            continue;
          }
          if (isConsonantAt(i + 2)) {
            // റ്റ after another cluster is single "t" in loanwords:
            // സ്റ്റേഷൻ steshan, ലിഫ്റ്റ് lift (not stteshan/lifttu).
            if (rune == 0x0D31 &&
                after == 0x0D31 &&
                i > 0 &&
                runes[i - 1] == _virama) {
              i += 3;
              final sign =
                  i < runes.length ? _vowelSigns[runes[i]] : null;
              if (sign != null) {
                out.write('t$sign');
                i++;
              } else if (i < runes.length && runes[i] == _virama) {
                out.write('t');
                i++;
              } else {
                out.write('ta');
              }
              continue;
            }
            final cluster = _clusters[(rune, after)];
            if (cluster != null) {
              out.write(cluster);
              i += 3; // first + virama + second; vowel handled below
              // Vowel sign / inherent vowel of the second consonant.
              final sign =
                  i < runes.length ? _vowelSigns[runes[i]] : null;
              if (sign != null) {
                out.write(sign);
                i++;
              } else if (i < runes.length && runes[i] == _virama) {
                // Cluster itself killed, e.g. word-final ച്ച് -> chu.
                final afterVirama =
                    i + 1 < runes.length ? runes[i + 1] : -1;
                if (afterVirama == _zwj) {
                  i += 2;
                } else if (!isConsonantAt(i + 1)) {
                  out.write('u');
                  i++;
                }
                // Else: virama joins the next consonant; leave it for
                // the next iteration to... it would be stray, so eat it
                // and let the next consonant carry its own vowel.
                else {
                  i++;
                }
              } else {
                out.write('a');
              }
              continue;
            }
            // Ordinary conjunct: stem only, next consonant carries vowel.
            out.write(stem);
            i += 2;
            continue;
          }
          // Word-final virama: spoken "u" (പാട്ട് paattu, ഇത് ithu);
          // final ട് is "du" (നാട് naadu). The chillu consonants in
          // old spelling stay bare: പേര് per, അവന് avan, മുതല് muthal.
          const bareFinal = {0x0D30, 0x0D28, 0x0D32, 0x0D33}; // ര ന ല ള
          if (bareFinal.contains(rune)) {
            out.write(stem);
            nextRaIsTa = rune == 0x0D28;
          } else {
            // Geminate ട്ട് is "ttu" (പാട്ട് paattu), single ട് is "du".
            final geminateTa = rune == 0x0D1F &&
                i > 0 &&
                runes[i - 1] == _virama &&
                // ണ്ട് is "ndu" (ഉണ്ട് undu), not geminate.
                !(i >= 2 && runes[i - 2] == 0x0D23);
            out.write(rune == 0x0D1F
                ? (geminateTa ? 'tu' : 'du')
                : '${stem}u');
          }
          i += 2;
          continue;
        }

        final sign = _vowelSigns[next];
        if (sign != null) {
          out.write('$stem$sign');
          i += 2;
        } else {
          out.write('${stem}a');
          i++;
        }
        continue;
      }

      final sign = _vowelSigns[rune];
      if (sign != null) {
        // Stray vowel sign (malformed input): emit its sound.
        out.write(sign);
        i++;
        continue;
      }

      if (rune >= 0x0D66 && rune <= 0x0D6F) {
        out.writeCharCode(0x30 + rune - 0x0D66); // Malayalam digits
        i++;
        continue;
      }

      if (_isMalayalam(rune)) {
        // Remaining Malayalam marks (avagraha, dot reph, length marks…)
        // carry no sound of their own in Manglish.
        i++;
        continue;
      }

      out.writeCharCode(rune);
      nextRaIsTa = false;
      i++;
    }
    return out.toString();
  }

  /// Display text for one line under [mode]. For
  /// [LyricsScriptMode.both] the caller renders original and romanized
  /// separately; this returns the romanized half.
  static String displayLine(String text, LyricsScriptMode mode) =>
      mode == LyricsScriptMode.original ? text : romanize(text);
}
