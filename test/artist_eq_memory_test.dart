import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dwani_music/models/music_models.dart';
import 'package:dwani_music/providers/dwani_provider.dart';
import 'package:dwani_music/services/artist_eq_memory.dart';
import 'package:dwani_music/services/audio_pipeline.dart';

SongItem song(String id, String artist, {String? genre}) => SongItem(
      videoId: id,
      title: 'Song $id',
      artists: [ArtistRef(name: artist)],
      thumbnailUrl: '',
      genre: genre,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('eq memory store', () {
    test('names normalize for matching', () {
      expect(normalizeEqMemoryName('  A. R.   Rahman '), 'a. r. rahman');
      expect(normalizeEqMemoryName('K. J. Yesudas'),
          normalizeEqMemoryName('k. j. yesudas'));
    });

    test('primary artist is the first usable credit', () {
      expect(primaryArtistName(song('1', 'Shreya Ghoshal')),
          'Shreya Ghoshal');
      expect(primaryArtistName(song('2', 'Unknown Artist')), isNull);
      const multi = SongItem(
        videoId: '3',
        title: 'Duet',
        artists: [
          ArtistRef(name: 'K. S. Chithra'),
          ArtistRef(name: 'M. G. Sreekumar'),
        ],
        thumbnailUrl: '',
      );
      expect(primaryArtistName(multi), 'K. S. Chithra');
    });

    test('artist entry wins over genre, genre is the fallback', () {
      final entries = [
        const EqMemoryEntry(
          kind: EqMemoryKind.genre,
          displayName: 'Melody',
          preset: EqPreset.malayalamMelody,
        ),
        const EqMemoryEntry(
          kind: EqMemoryKind.artist,
          displayName: 'Shreya Ghoshal',
          preset: EqPreset.vocal,
        ),
      ];
      expect(
        EqMemoryStore.lookup(
                entries, song('1', 'shreya ghoshal', genre: 'Melody'))
            ?.preset,
        EqPreset.vocal,
      );
      expect(
        EqMemoryStore.lookup(entries, song('2', 'Someone Else',
                genre: 'melody'))
            ?.preset,
        EqPreset.malayalamMelody,
      );
      // No genre metadata and no artist entry: no memory.
      expect(EqMemoryStore.lookup(entries, song('3', 'Someone Else')),
          isNull);
    });

    test('encode/decode round-trips and corrupt data falls back', () {
      final entries = [
        const EqMemoryEntry(
          kind: EqMemoryKind.artist,
          displayName: 'A. R. Rahman',
          preset: EqPreset.custom,
          customEqGainsDb: [5, 2, 0, 1, 4],
          updatedAtMs: 123,
        ),
      ];
      final decoded = EqMemoryStore.decode(EqMemoryStore.encode(entries));
      expect(decoded.single, entries.single);
      expect(EqMemoryStore.decode('not json'), isEmpty);
      expect(EqMemoryStore.decode(null), isEmpty);
      expect(EqMemoryStore.decode('[{"name":""}]'), isEmpty);
    });

    test('upsert replaces by key and caps the list', () {
      var entries = <EqMemoryEntry>[];
      entries = EqMemoryStore.upsert(
          entries,
          const EqMemoryEntry(
              kind: EqMemoryKind.artist,
              displayName: 'Artist',
              preset: EqPreset.flat,
              updatedAtMs: 1));
      entries = EqMemoryStore.upsert(
          entries,
          const EqMemoryEntry(
              kind: EqMemoryKind.artist,
              displayName: 'artist',
              preset: EqPreset.vocal,
              updatedAtMs: 2));
      expect(entries.length, 1);
      expect(entries.single.preset, EqPreset.vocal);

      for (var i = 0; i < EqMemoryStore.maxEntries + 5; i++) {
        entries = EqMemoryStore.upsert(
            entries,
            EqMemoryEntry(
                kind: EqMemoryKind.artist,
                displayName: 'Artist $i',
                preset: EqPreset.flat,
                updatedAtMs: 100 + i));
      }
      expect(entries.length, EqMemoryStore.maxEntries);
    });

    test('song genre survives json round-trip', () {
      final original = song('1', 'Artist', genre: 'Melody');
      expect(SongItem.fromJson(original.toJson()).genre, 'Melody');
      expect(SongItem.fromJson(song('2', 'Artist').toJson()).genre,
          isNull);
    });
  });

  group('settings auto-apply', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('off by default; remembering opts in and persists', () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      expect(settings.artistEqMemoryEnabled, isFalse);
      expect(settings.eqMemoryEntries, isEmpty);

      await settings.setEqPreset(EqPreset.malayalamMelody);
      expect(await settings.rememberEqForSong(song('1', 'Shreya Ghoshal')),
          isTrue);
      expect(settings.artistEqMemoryEnabled, isTrue);
      expect(settings.eqMemoryEntries.single.displayName,
          'Shreya Ghoshal');
      expect(settings.eqMemoryEntries.single.preset,
          EqPreset.malayalamMelody);

      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.artistEqMemoryEnabled, isTrue);
      expect(reloaded.eqMemoryEntries.single.preset,
          EqPreset.malayalamMelody);
    });

    test('track change applies memory, no-memory restores previous',
        () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      // Remember Malayalam Melody for Shreya, then set a manual
      // Bass Boost baseline for everything else.
      await settings.setEqPreset(EqPreset.malayalamMelody);
      await settings.rememberEqForSong(song('1', 'Shreya Ghoshal'));
      await settings.setEqPreset(EqPreset.bassBoost);

      await settings.applyEqMemoryForSong(song('2', 'Shreya Ghoshal'));
      expect(settings.eqPreset, EqPreset.malayalamMelody);
      expect(settings.appliedEqMemoryEntry?.displayName,
          'Shreya Ghoshal');

      await settings.applyEqMemoryForSong(song('3', 'Someone Else'));
      expect(settings.eqPreset, EqPreset.bassBoost);
      expect(settings.appliedEqMemoryEntry, isNull);
    });

    test('custom bands and EQ-off memories apply', () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setCustomEqGain(0, 7);
      await settings.rememberEqForSong(song('1', 'Custom Artist'));
      await settings.setEqPreset(EqPreset.flat);
      await settings.setEqualizerEnabled(false);
      await settings.rememberEqForSong(song('2', 'Quiet Artist'));
      await settings.setEqPreset(EqPreset.electronic);

      await settings.applyEqMemoryForSong(song('3', 'Custom Artist'));
      expect(settings.eqPreset, EqPreset.custom);
      expect(settings.audioPipeline.customEqGainsDb[0], 7);
      expect(settings.equalizerEnabled, isTrue);

      await settings.applyEqMemoryForSong(song('4', 'Quiet Artist'));
      expect(settings.equalizerEnabled, isFalse);
      expect(settings.eqPreset, EqPreset.flat);

      // Back to the manual Electronic baseline.
      await settings.applyEqMemoryForSong(song('5', 'Nobody'));
      expect(settings.eqPreset, EqPreset.electronic);
      expect(settings.equalizerEnabled, isTrue);
    });

    test('genre memory applies when the song carries a genre',
        () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setEqPreset(EqPreset.classical);
      expect(
          await settings.rememberEqForSong(
              song('1', 'Anyone', genre: 'Melody'),
              kind: EqMemoryKind.genre),
          isTrue);
      // Without genre metadata there is nothing to remember.
      expect(
          await settings.rememberEqForSong(song('2', 'Anyone'),
              kind: EqMemoryKind.genre),
          isFalse);
      await settings.setEqPreset(EqPreset.bassBoost);

      await settings
          .applyEqMemoryForSong(song('3', 'Other', genre: 'melody'));
      expect(settings.eqPreset, EqPreset.classical);
      expect(settings.appliedEqMemoryEntry?.kind, EqMemoryKind.genre);
    });

    test('manual EQ change supersedes the applied memory', () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setEqPreset(EqPreset.malayalamMelody);
      await settings.rememberEqForSong(song('1', 'Shreya Ghoshal'));
      await settings.setEqPreset(EqPreset.bassBoost);
      await settings.applyEqMemoryForSong(song('2', 'Shreya Ghoshal'));
      expect(settings.eqPreset, EqPreset.malayalamMelody);

      // User overrides mid-track; the next no-memory track must
      // keep the manual choice, not restore the old baseline.
      await settings.setEqPreset(EqPreset.treble);
      await settings.applyEqMemoryForSong(song('3', 'Someone Else'));
      expect(settings.eqPreset, EqPreset.treble);
    });

    test('turning memory off and forgetting restore the baseline',
        () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setEqPreset(EqPreset.malayalamMelody);
      await settings.rememberEqForSong(song('1', 'Shreya Ghoshal'));
      await settings.setEqPreset(EqPreset.bassBoost);
      await settings.applyEqMemoryForSong(song('2', 'Shreya Ghoshal'));
      expect(settings.eqPreset, EqPreset.malayalamMelody);

      await settings.setArtistEqMemoryEnabled(false);
      expect(settings.eqPreset, EqPreset.bassBoost);

      await settings.setArtistEqMemoryEnabled(true);
      await settings.applyEqMemoryForSong(song('3', 'Shreya Ghoshal'));
      expect(settings.eqPreset, EqPreset.malayalamMelody);
      await settings
          .removeEqMemoryEntry(settings.eqMemoryEntries.single.key);
      expect(settings.eqPreset, EqPreset.bassBoost);
      expect(settings.eqMemoryEntries, isEmpty);
    });

    test('applied memory is not persisted as the new default',
        () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setEqPreset(EqPreset.malayalamMelody);
      await settings.rememberEqForSong(song('1', 'Shreya Ghoshal'));
      await settings.setEqPreset(EqPreset.bassBoost);
      await settings.applyEqMemoryForSong(song('2', 'Shreya Ghoshal'));
      expect(settings.eqPreset, EqPreset.malayalamMelody);

      // Simulate an app restart mid-track: manual baseline returns.
      final reloaded = DwaniSettingsProvider();
      await reloaded.load();
      expect(reloaded.eqPreset, EqPreset.bassBoost);
    });

    test('karaoke and live radio are never overridden', () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setEqPreset(EqPreset.malayalamMelody);
      await settings.rememberEqForSong(song('1', 'Shreya Ghoshal'));
      await settings.setVocalReduceEnabled(true);
      await settings.applyEqMemoryForSong(song('2', 'Shreya Ghoshal'));
      expect(settings.eqPreset, EqPreset.vocalReduce);
      await settings.setVocalReduceEnabled(false);

      const radio = SongItem(
        videoId: 'live-radio:abc',
        title: 'Station',
        artists: [ArtistRef(name: 'Shreya Ghoshal')],
        thumbnailUrl: '',
      );
      final before = settings.eqPreset;
      await settings.applyEqMemoryForSong(radio);
      expect(settings.eqPreset, before);
    });

    test('reset turns memory off but keeps remembered artists',
        () async {
      final settings = DwaniSettingsProvider();
      await settings.load();
      await settings.setEqPreset(EqPreset.malayalamMelody);
      await settings.rememberEqForSong(song('1', 'Shreya Ghoshal'));
      await settings.resetAudioPipeline();
      expect(settings.artistEqMemoryEnabled, isFalse);
      expect(settings.eqMemoryEntries.length, 1);
      expect(settings.eqPreset, EqPreset.flat);
    });
  });
}
