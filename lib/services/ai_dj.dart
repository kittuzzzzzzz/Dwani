import 'dart:math';

import '../models/music_models.dart';
import 'listening_stats.dart';

/// On-device "AI DJ" mood radio logic.
///
/// There is no cloud AI and no API key: a DJ session is built from
/// (1) prompt/mood understanding below (English + Manglish + Malayalam
/// script keywords), (2) searches against the sources Dwani already
/// has (YouTube Music, JioSaavn), (3) YTM radio seeded from taste,
/// and (4) ranking against the user's own liked/played history.
/// Everything in this file is pure and unit-testable.

enum DjMood {
  chill('Chill', 'Slow down and unwind'),
  happy('Happy', 'Feel-good lifts'),
  sad('Sad', 'For the heavy heart'),
  romantic('Romantic', 'Love, all the way'),
  energy('Energy', 'Workout and power'),
  focus('Focus', 'Study and deep work'),
  devotional('Devotional', 'Bhakthi and peace'),
  oldClassics('Old Classics', 'Evergreen gold'),
  rainyDay('Rainy Day', 'Mazha mood'),
  party('Party', 'Dance floor on');

  final String label;
  final String tagline;
  const DjMood(this.label, this.tagline);

  static DjMood? fromKey(String? key) {
    for (final m in values) {
      if (m.name == key) return m;
    }
    return null;
  }
}

enum DjLanguage { malayalam, hindi, tamil, english, mixed }

enum DjEnergy { low, medium, high }

/// What the DJ understood from a mood chip and/or free-text prompt,
/// plus the concrete search queries to run.
class DjPromptPlan {
  final String prompt;
  final DjMood? mood;
  final DjLanguage language;

  /// True when [language] came from the prompt or taste data, false
  /// when it is the Malayalam-leaning default for Dwani's audience.
  final bool languageInferred;
  final String? era; // '80s', '90s', '2000s', 'latest', 'old'
  final DjEnergy energy;
  final String? genre;
  final List<String> queries;
  final List<String> keywords;

  const DjPromptPlan({
    required this.prompt,
    required this.mood,
    required this.language,
    required this.languageInferred,
    required this.era,
    required this.energy,
    required this.genre,
    required this.queries,
    required this.keywords,
  });

  String get displayLabel {
    if (prompt.trim().isNotEmpty) return prompt.trim();
    return mood?.label ?? 'AI DJ';
  }
}

class AiDjLogic {
  // Keyword dictionaries: English, Manglish, and Malayalam script.
  static const Map<DjMood, List<String>> _moodKeywords = {
    DjMood.chill: [
      'chill', 'relax', 'relaxing', 'calm', 'peaceful', 'slow', 'soothing',
      'unwind', 'samadhanam', 'സമാധാനം', 'evening vibes', 'night drive',
      'sleep', 'lofi', 'lo-fi',
    ],
    DjMood.happy: [
      'happy', 'feel good', 'feelgood', 'joyful', 'cheerful', 'santhosham',
      'സന്തോഷം', 'uplifting', 'good vibes', 'morning vibes', 'positive',
    ],
    DjMood.sad: [
      'sad', 'heartbreak', 'heartbroken', 'crying', 'melancholy', 'dukham',
      'ദുഃഖം', 'viraham', 'വിരഹം', 'pain', 'lonely', 'alone', 'tears',
      'kanneer', 'കണ്ണീർ', 'breakup', 'emotional',
    ],
    DjMood.romantic: [
      'romantic', 'romance', 'love', 'pranayam', 'പ്രണയം', 'premam',
      'പ്രേമം', 'ishq', 'sneham', 'സ്നേഹം', 'valentine', 'couple',
    ],
    DjMood.energy: [
      'workout', 'gym', 'energy', 'energetic', 'running', 'power',
      'powerful', 'mass', 'adipoli', 'അടിപൊളി', 'pump', 'training',
      'motivation', 'motivational',
    ],
    DjMood.focus: [
      'focus', 'study', 'studying', 'concentrate', 'concentration',
      'instrumental', 'background', 'work music', 'coding', 'reading',
    ],
    DjMood.devotional: [
      'devotional', 'bhakthi', 'bhakti', 'ഭക്തി', 'bhajan', 'prayer',
      'prarthana', 'പ്രാർത്ഥന', 'ayyappa', 'അയ്യപ്പ', 'krishna bhajan',
      'shiva', 'devi', 'stuthi', 'സ്തുതി', 'worship', 'spiritual',
    ],
    DjMood.oldClassics: [
      'old', 'oldies', 'classic', 'classics', 'evergreen', 'retro',
      'pazhaya', 'പഴയ', 'golden', 'nostalgia', 'nostalgic', 'vintage',
    ],
    DjMood.rainyDay: [
      'rain', 'rainy', 'mazha', 'മഴ', 'monsoon', 'rainfall', 'drizzle',
    ],
    DjMood.party: [
      'party', 'dance', 'club', 'celebration', 'wedding dance', 'dj mix',
      'festival', 'onam celebration',
    ],
  };

  static const Map<DjMood, List<String>> _moodPhrases = {
    DjMood.chill: ['chill melody songs', 'relaxing melody hits', 'calm songs'],
    DjMood.happy: ['feel good songs', 'happy hits', 'joyful songs'],
    DjMood.sad: ['sad songs', 'heartbreak melody songs', 'emotional sad hits'],
    DjMood.romantic: ['romantic melody songs', 'love songs', 'romantic hits'],
    DjMood.energy: ['workout songs', 'mass energetic songs', 'power songs'],
    DjMood.focus: ['instrumental focus music', 'study background music', 'lofi beats'],
    DjMood.devotional: ['devotional songs', 'bhakthi ganangal', 'devotional hits'],
    DjMood.oldClassics: ['old evergreen songs', 'classic melody hits', 'golden old songs'],
    DjMood.rainyDay: ['rainy day songs', 'rain melody songs', 'monsoon songs'],
    DjMood.party: ['party dance songs', 'dance hits', 'celebration songs'],
  };

  static const Map<DjMood, DjEnergy> _moodEnergy = {
    DjMood.chill: DjEnergy.low,
    DjMood.happy: DjEnergy.medium,
    DjMood.sad: DjEnergy.low,
    DjMood.romantic: DjEnergy.low,
    DjMood.energy: DjEnergy.high,
    DjMood.focus: DjEnergy.low,
    DjMood.devotional: DjEnergy.low,
    DjMood.oldClassics: DjEnergy.low,
    DjMood.rainyDay: DjEnergy.low,
    DjMood.party: DjEnergy.high,
  };

  static const List<String> _genres = [
    'melody', 'rock', 'rap', 'hip hop', 'carnatic', 'classical', 'folk',
    'nadan', 'ghazal', 'sufi', 'indie', 'mappila', 'christmas', 'qawwali',
  ];

  /// Mood suggested for the time of day (highlighted chip on entry).
  static DjMood suggestedMoodForHour(int hour) {
    if (hour >= 5 && hour < 8) return DjMood.devotional;
    if (hour >= 8 && hour < 12) return DjMood.happy;
    if (hour >= 12 && hour < 17) return DjMood.focus;
    if (hour >= 17 && hour < 21) return DjMood.romantic;
    return DjMood.chill;
  }

  static String _languageWord(DjLanguage language) => switch (language) {
        DjLanguage.malayalam => 'malayalam',
        DjLanguage.hindi => 'hindi',
        DjLanguage.tamil => 'tamil',
        DjLanguage.english => 'english',
        DjLanguage.mixed => 'malayalam',
      };

  /// Understand a free-text prompt (and/or a chosen mood chip).
  ///
  /// [tasteLanguage] is the language inferred from the user's library
  /// when the prompt itself doesn't name one.
  static DjPromptPlan parsePrompt(
    String prompt, {
    DjMood? mood,
    DjLanguage? tasteLanguage,
  }) {
    final raw = prompt.trim();
    final lower = ' ${raw.toLowerCase()} ';

    // Mood: explicit chip wins; otherwise strongest keyword match.
    var detectedMood = mood;
    final matchedKeywords = <String>[];
    if (detectedMood == null) {
      // Specific moods (rainy, devotional) beat generic ones (old,
      // chill) on ties: "rainy evening Malayalam oldies" is a rainy
      // session with an old era, not an oldies session.
      const priority = {
        DjMood.rainyDay: 9,
        DjMood.devotional: 8,
        DjMood.energy: 7,
        DjMood.party: 7,
        DjMood.romantic: 6,
        DjMood.sad: 6,
        DjMood.focus: 5,
        DjMood.oldClassics: 4,
        DjMood.happy: 3,
        DjMood.chill: 2,
      };
      var bestScore = 0;
      for (final entry in _moodKeywords.entries) {
        var score = 0;
        for (final kw in entry.value) {
          if (lower.contains(kw)) {
            score += kw.contains(' ') ? 2 : 1;
            matchedKeywords.add(kw);
          }
        }
        final weighted = score * 10 + (priority[entry.key] ?? 0);
        if (score > 0 && weighted > bestScore) {
          bestScore = weighted;
          detectedMood = entry.key;
        }
      }
    } else {
      for (final kw in _moodKeywords[detectedMood]!) {
        if (lower.contains(kw)) matchedKeywords.add(kw);
      }
    }

    // Language.
    DjLanguage? language;
    if (lower.contains('malayalam') ||
        lower.contains('mallu') ||
        lower.contains('kerala') ||
        RegExp(r'[\u0D00-\u0D7F]').hasMatch(raw)) {
      language = DjLanguage.malayalam;
    } else if (lower.contains('hindi') || lower.contains('bollywood')) {
      language = DjLanguage.hindi;
    } else if (lower.contains('tamil') || lower.contains('kollywood')) {
      language = DjLanguage.tamil;
    } else if (lower.contains('english') ||
        lower.contains('western') ||
        lower.contains('hollywood')) {
      language = DjLanguage.english;
    }
    final languageInferred = language != null || tasteLanguage != null;
    language ??= tasteLanguage ?? DjLanguage.malayalam;

    // Era.
    String? era;
    if (RegExp(r'\b80s\b').hasMatch(lower)) {
      era = '80s';
    } else if (RegExp(r'\b90s\b').hasMatch(lower)) {
      era = '90s';
    } else if (RegExp(r'\b2000s\b').hasMatch(lower)) {
      era = '2000s';
    } else if (lower.contains('latest') ||
        lower.contains('new songs') ||
        lower.contains('trending') ||
        RegExp(r'\b202[4-9]\b').hasMatch(lower)) {
      era = 'latest';
    } else if (detectedMood == DjMood.oldClassics ||
        lower.contains('oldies') ||
        lower.contains('pazhaya')) {
      era = 'old';
    }

    // Genre.
    String? genre;
    for (final g in _genres) {
      if (lower.contains(g)) {
        genre = g;
        break;
      }
    }

    final energy = detectedMood != null
        ? _moodEnergy[detectedMood]!
        : DjEnergy.medium;

    // Queries: the user's own words first (best relevance signal),
    // then generated language+mood phrases.
    final queries = <String>[];
    void addQuery(String q) {
      final cleaned = q.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleaned.isNotEmpty && !queries.contains(cleaned)) {
        queries.add(cleaned);
      }
    }

    if (raw.isNotEmpty) addQuery(raw);
    final langWord = _languageWord(language);
    final phrases = detectedMood != null
        ? _moodPhrases[detectedMood]!
        : const ['melody hits', 'top songs'];
    for (final phrase in phrases) {
      final eraPart = switch (era) {
        '80s' || '90s' || '2000s' => '$era ',
        'latest' => 'latest ',
        'old' => 'old ',
        _ => '',
      };
      final genrePart = genre != null && !phrase.contains(genre)
          ? '$genre '
          : '';
      // Devotional Malayalam searches work better without forcing
      // "malayalam" in front of bhakthi ganangal.
      if (phrase == 'bhakthi ganangal' && language == DjLanguage.malayalam) {
        addQuery(phrase);
      } else {
        addQuery('$langWord $eraPart$genrePart$phrase');
      }
    }
    if (language == DjLanguage.mixed) {
      addQuery('english ${phrases.first}');
    }
    // A plain language+genre/era fallback keeps results flowing when
    // mood phrases are too specific.
    if (queries.length < 3) {
      addQuery('$langWord ${genre ?? 'melody'} songs');
    }

    return DjPromptPlan(
      prompt: raw,
      mood: detectedMood,
      language: language,
      languageInferred: languageInferred,
      era: era,
      energy: energy,
      genre: genre,
      queries: queries.take(4).toList(),
      keywords: matchedKeywords,
    );
  }
}

/// The user's taste, distilled from liked songs, history, play counts
/// and play events. No skip data is recorded by the app today, so
/// freshness uses play recency instead.
class DjTasteProfile {
  /// Normalized artist name -> weight (higher = more loved).
  final Map<String, double> artistWeights;
  final Set<String> likedIds;
  final Map<String, int> playCounts;

  /// videoId -> last played epoch ms (from play events; history order
  /// is used as a fallback approximation by the builder).
  final Map<String, int> lastPlayedMs;
  final DjLanguage? languageHint;
  final List<String> topArtists;

  const DjTasteProfile({
    this.artistWeights = const {},
    this.likedIds = const {},
    this.playCounts = const {},
    this.lastPlayedMs = const {},
    this.languageHint,
    this.topArtists = const [],
  });

  static String normalizeArtist(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0D00-\u0D7F ]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

  factory DjTasteProfile.fromLibrary({
    required List<SongItem> likedSongs,
    required List<SongItem> history,
    required Map<String, int> playCounts,
    required List<PlayEvent> playEvents,
    required Map<String, SongItem> knownSongs,
  }) {
    final weights = <String, double>{};
    void bump(String artist, double amount) {
      for (final part in artist.split(',')) {
        final key = normalizeArtist(part);
        if (key.isEmpty || key == 'unknown artist') continue;
        weights[key] = (weights[key] ?? 0) + amount;
      }
    }

    for (final s in likedSongs) {
      bump(s.artistText, 3);
    }
    playCounts.forEach((videoId, plays) {
      final song = knownSongs[videoId];
      if (song != null && plays > 0) {
        bump(song.artistText, log(1 + plays) * 2);
      }
    });
    for (var i = 0; i < history.length; i++) {
      bump(history[i].artistText, max(0.2, 1.5 - i * 0.05));
    }

    final lastPlayed = <String, int>{};
    for (final e in playEvents) {
      final prev = lastPlayed[e.videoId] ?? 0;
      if (e.timestampMs > prev) lastPlayed[e.videoId] = e.timestampMs;
    }

    // Language hint: Malayalam script share across known titles.
    var malayalam = 0;
    var total = 0;
    final script = RegExp(r'[\u0D00-\u0D7F]');
    for (final s in knownSongs.values) {
      total++;
      if (script.hasMatch(s.title) || script.hasMatch(s.artistText)) {
        malayalam++;
      }
    }
    DjLanguage? hint;
    if (total >= 5 && malayalam / total >= 0.25) {
      hint = DjLanguage.malayalam;
    }

    final sortedArtists = weights.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return DjTasteProfile(
      artistWeights: weights,
      likedIds: likedSongs.map((s) => s.videoId).toSet(),
      playCounts: playCounts,
      lastPlayedMs: lastPlayed,
      languageHint: hint,
      topArtists: sortedArtists.take(8).map((e) => e.key).toList(),
    );
  }

  double artistWeight(String artistText) {
    var best = 0.0;
    for (final part in artistText.split(',')) {
      final w = artistWeights[normalizeArtist(part)] ?? 0;
      if (w > best) best = w;
    }
    return best;
  }

  bool isFamiliar(SongItem song) =>
      likedIds.contains(song.videoId) ||
      (playCounts[song.videoId] ?? 0) > 0 ||
      artistWeight(song.artistText) >= 3;
}

/// A candidate track from one search/radio fetch.
class DjCandidate {
  final SongItem song;

  /// 'ytm-search', 'jiosaavn', 'ytm-radio', 'download'
  final String source;
  final int queryIndex;
  final int rankInQuery;

  const DjCandidate({
    required this.song,
    required this.source,
    this.queryIndex = 0,
    this.rankInQuery = 0,
  });
}

/// Session feedback the user gives while the DJ plays.
class DjFeedback {
  final Set<String> moreArtists;
  final Set<String> lessArtists;
  final Set<String> skippedIds;

  DjFeedback({
    Set<String>? moreArtists,
    Set<String>? lessArtists,
    Set<String>? skippedIds,
  })  : moreArtists = moreArtists ?? {},
        lessArtists = lessArtists ?? {},
        skippedIds = skippedIds ?? {};

  void moreLikeThis(String artistText) {
    for (final part in artistText.split(',')) {
      final key = DjTasteProfile.normalizeArtist(part);
      if (key.isEmpty) continue;
      moreArtists.add(key);
      lessArtists.remove(key);
    }
  }

  void lessLikeThis(String artistText) {
    for (final part in artistText.split(',')) {
      final key = DjTasteProfile.normalizeArtist(part);
      if (key.isEmpty) continue;
      lessArtists.add(key);
      moreArtists.remove(key);
    }
  }

  bool wantsMore(String artistText) => artistText
      .split(',')
      .any((p) => moreArtists.contains(DjTasteProfile.normalizeArtist(p)));

  bool wantsLess(String artistText) => artistText
      .split(',')
      .any((p) => lessArtists.contains(DjTasteProfile.normalizeArtist(p)));
}

class DjRanker {
  /// Score one candidate. Higher is better; roughly 0..10.
  static double score(
    DjCandidate candidate, {
    required DjPromptPlan plan,
    required DjTasteProfile taste,
    required DjFeedback feedback,
    required int nowMs,
  }) {
    final song = candidate.song;
    var score = 0.0;

    // Relevance: earlier queries and higher ranks matter most.
    score += max(0, 3.0 - candidate.queryIndex * 0.7);
    score += max(0, 2.0 - candidate.rankInQuery * 0.12);
    if (candidate.source == 'ytm-radio') score += 0.8;
    if (candidate.source == 'jiosaavn') score += 0.3;

    // Mood keyword in the title is a strong fit signal.
    final titleLower = song.title.toLowerCase();
    for (final kw in plan.keywords) {
      if (titleLower.contains(kw)) {
        score += 0.8;
        break;
      }
    }
    // Malayalam script title when the plan is Malayalam.
    if (plan.language == DjLanguage.malayalam &&
        RegExp(r'[\u0D00-\u0D7F]').hasMatch(song.title)) {
      score += 0.5;
    }

    // Duration sanity: full songs, not clips or hour-long mixes.
    final dur = song.durationSeconds;
    if (dur != null && dur > 0) {
      if (dur < 60) {
        score -= 3;
      } else if (dur < 90) {
        score -= 1;
      } else if (dur > 900) {
        score -= 2;
      } else if (dur > 600) {
        score -= 0.7;
      } else {
        score += 0.4;
      }
    }

    // Taste: liked songs and loved artists rise.
    if (taste.likedIds.contains(song.videoId)) score += 1.6;
    score += min(1.8, taste.artistWeight(song.artistText) * 0.22);
    final plays = taste.playCounts[song.videoId] ?? 0;
    if (plays > 0) score += min(0.8, log(1 + plays) * 0.3);

    // Freshness: don't replay what was just played.
    final lastPlayed = taste.lastPlayedMs[song.videoId];
    if (lastPlayed != null) {
      final ageMs = nowMs - lastPlayed;
      const day = 24 * 60 * 60 * 1000;
      if (ageMs < day) {
        score -= 2.2;
      } else if (ageMs < 7 * day) {
        score -= 1.1;
      } else if (ageMs < 30 * day) {
        score -= 0.4;
      }
    }

    // Live feedback.
    if (feedback.wantsMore(song.artistText)) score += 2.0;
    if (feedback.wantsLess(song.artistText)) score -= 3.0;
    if (feedback.skippedIds.contains(song.videoId)) score -= 4.0;

    return score;
  }

  static String _dedupeKey(SongItem song) {
    final title = song.title
        .toLowerCase()
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), ' ')
        .replaceAll(RegExp(r'[^a-z0-9\u0D00-\u0D7F ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final artist = DjTasteProfile.normalizeArtist(
      song.artistText.split(',').first,
    );
    return '$title|$artist';
  }

  /// Rank + select up to [limit] songs: deduped, per-artist capped,
  /// with a familiar/discovery mix (about 35% familiar anchors, the
  /// rest discovery) when both kinds are available.
  static List<SongItem> select(
    List<DjCandidate> candidates, {
    required DjPromptPlan plan,
    required DjTasteProfile taste,
    required DjFeedback feedback,
    required int nowMs,
    Set<String> excludeIds = const {},
    int limit = 25,
    int artistCap = 2,
    double familiarTarget = 0.35,
    int? jitterSeed,
  }) {
    final rng = jitterSeed != null ? Random(jitterSeed) : null;
    final scored = <({DjCandidate c, double s})>[];
    final seenIds = <String>{};
    final seenKeys = <String>{};
    for (final c in candidates) {
      if (excludeIds.contains(c.song.videoId)) continue;
      if (!seenIds.add(c.song.videoId)) continue;
      if (!seenKeys.add(_dedupeKey(c.song))) continue;
      var s = score(c, plan: plan, taste: taste, feedback: feedback, nowMs: nowMs);
      if (rng != null) s += rng.nextDouble() * 0.35;
      scored.add((c: c, s: s));
    }
    scored.sort((a, b) => b.s.compareTo(a.s));

    final selected = <SongItem>[];
    final artistCounts = <String, int>{};
    var familiarCount = 0;

    bool tryTake(({DjCandidate c, double s}) item, int cap, bool mixGuard) {
      if (selected.length >= limit) return false;
      final artist =
          DjTasteProfile.normalizeArtist(item.c.song.artistText.split(',').first);
      if ((artistCounts[artist] ?? 0) >= cap) return false;
      final familiar = taste.isFamiliar(item.c.song);
      if (mixGuard && familiar && selected.isNotEmpty) {
        final projected = (familiarCount + 1) / (selected.length + 1);
        if (projected > familiarTarget + 0.15) return false;
      }
      selected.add(item.c.song);
      artistCounts[artist] = (artistCounts[artist] ?? 0) + 1;
      if (familiar) familiarCount++;
      return true;
    }

    // Pass 1: strict cap + mix guard. Pass 2: relax mix. Pass 3: relax cap.
    final taken = <String>{};
    for (final pass in [0, 1, 2]) {
      for (final item in scored) {
        if (taken.contains(item.c.song.videoId)) continue;
        final ok = switch (pass) {
          0 => tryTake(item, artistCap, true),
          1 => tryTake(item, artistCap, false),
          _ => tryTake(item, artistCap + 2, false),
        };
        if (ok) taken.add(item.c.song.videoId);
        if (selected.length >= limit) break;
      }
      if (selected.length >= limit) break;
    }
    return selected;
  }

  /// Offline DJ: rank downloads by mood-keyword fit + taste. Returns
  /// the songs and whether any actually matched the mood (when none
  /// match, the best taste-ranked downloads are still returned so
  /// playback can start, and the UI can say so honestly).
  static ({List<SongItem> songs, bool moodMatched}) rankDownloads(
    List<SongItem> downloads, {
    required DjPromptPlan plan,
    required DjTasteProfile taste,
    required DjFeedback feedback,
    required int nowMs,
    int limit = 25,
  }) {
    bool matchesMood(SongItem s) {
      final hay =
          '${s.title} ${s.artistText} ${s.album?.name ?? ''}'.toLowerCase();
      return plan.keywords.any(hay.contains) ||
          (plan.genre != null && hay.contains(plan.genre!)) ||
          (plan.mood != null &&
              _moodTitleWords(plan.mood!).any(hay.contains));
    }

    final matched = downloads.where(matchesMood).toList();
    final pool = matched.isNotEmpty ? matched : downloads;
    final songs = select(
      pool
          .map((s) => DjCandidate(song: s, source: 'download'))
          .toList(),
      plan: plan,
      taste: taste,
      feedback: feedback,
      nowMs: nowMs,
      limit: limit,
    );
    return (songs: songs, moodMatched: matched.isNotEmpty);
  }

  static List<String> _moodTitleWords(DjMood mood) => switch (mood) {
        DjMood.rainyDay => ['mazha', 'rain', 'മഴ'],
        DjMood.romantic => ['pranayam', 'love', 'premam', 'പ്രണയം'],
        DjMood.sad => ['sad', 'viraham', 'dukham'],
        DjMood.devotional => ['bhakthi', 'bhajan', 'devotional', 'stuthi'],
        DjMood.energy => ['mass', 'workout', 'power'],
        DjMood.party => ['dance', 'party'],
        DjMood.oldClassics => ['old', 'evergreen', 'classic'],
        DjMood.happy => ['happy', 'feel good'],
        DjMood.chill => ['chill', 'melody', 'relax'],
        DjMood.focus => ['instrumental', 'lofi'],
      };
}

/// A live DJ session.
class DjSession {
  final String id;
  final DjPromptPlan plan;
  final int startedAtMs;
  final List<String> seedArtists;
  final DjFeedback feedback;
  final List<String> playedIds;
  bool active;

  DjSession({
    required this.id,
    required this.plan,
    required this.startedAtMs,
    this.seedArtists = const [],
    DjFeedback? feedback,
    List<String>? playedIds,
    this.active = true,
  })  : feedback = feedback ?? DjFeedback(),
        playedIds = playedIds ?? [];

  String get label => plan.displayLabel;
  DjMood? get mood => plan.mood;
}

/// A past session, for the "recent" list. Guarded decode.
class DjSessionRecord {
  final String prompt;
  final String? moodKey;
  final int startedAtMs;

  const DjSessionRecord({
    required this.prompt,
    required this.moodKey,
    required this.startedAtMs,
  });

  String get label =>
      prompt.trim().isNotEmpty ? prompt.trim() : (DjMood.fromKey(moodKey)?.label ?? 'AI DJ');

  Map<String, dynamic> toJson() => {
        'prompt': prompt,
        'moodKey': moodKey,
        'startedAtMs': startedAtMs,
      };

  static DjSessionRecord? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final prompt = raw['prompt'];
    final startedAtMs = raw['startedAtMs'];
    if (prompt is! String) return null;
    if (startedAtMs is! num || startedAtMs <= 0) return null;
    final moodKey = raw['moodKey'];
    return DjSessionRecord(
      prompt: prompt,
      moodKey: moodKey is String ? moodKey : null,
      startedAtMs: startedAtMs.toInt(),
    );
  }

  static List<DjSessionRecord> decodeList(Object? raw, {int max = 10}) {
    if (raw is! List) return const [];
    return raw
        .map(tryFromJson)
        .whereType<DjSessionRecord>()
        .take(max)
        .toList();
  }
}
