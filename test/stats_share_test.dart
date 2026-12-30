import 'dart:io';

import 'package:dwani_music/services/listening_stats.dart';
import 'package:dwani_music/services/stats_share.dart';
import 'package:dwani_music/widgets/stats_share_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PlayEvent event(
  String id,
  String title,
  String artist,
  DateTime at, {
  int? duration = 200,
}) =>
    PlayEvent(
      videoId: id,
      title: title,
      artist: artist,
      thumbnailUrl: '',
      timestampMs: at.millisecondsSinceEpoch,
      durationSeconds: duration,
    );

void main() {
  final events = [
    event('a', 'Alpha Song', 'Artist One', DateTime(2026, 12, 2, 9)),
    event('a', 'Alpha Song', 'Artist One', DateTime(2026, 12, 5, 21)),
    event('a', 'Alpha Song', 'Artist One', DateTime(2026, 12, 9, 21)),
    event('b', 'Beta Song', 'Artist Two', DateTime(2026, 12, 3, 10),
        duration: 100),
    event('c', 'November Song', 'Artist One', DateTime(2026, 11, 30, 10)),
  ];

  group('StatsShareData', () {
    test('derives month plays, time, top song and top artist', () {
      final data = StatsShareData.fromEvents(events, 2026, 12);
      expect(data.monthLabel, 'December 2026');
      expect(data.plays, 4);
      expect(data.listeningSeconds, 700);
      expect(data.listeningTimeLabel, '11m');
      expect(data.uniqueSongs, 2);
      expect(data.topSongTitle, 'Alpha Song');
      expect(data.topSongArtist, 'Artist One');
      expect(data.topSongPlays, 3);
      expect(data.topArtist, 'Artist One');
      expect(data.topArtistPlays, 3);
      expect(data.hasPlays, isTrue);
      expect(data.fileName, 'spotune-stats-2026-12.png');
      expect(data.shareText, contains('December 2026'));
      expect(data.shareText, contains('Alpha Song'));
      expect(data.shareText, contains('Spotune'));
    });

    test('empty month has no tops and reports no plays', () {
      final data = StatsShareData.fromEvents(events, 2026, 10);
      expect(data.plays, 0);
      expect(data.hasPlays, isFalse);
      expect(data.topSongTitle, isNull);
      expect(data.topArtist, isNull);
      expect(data.listeningTimeLabel, '0m');
      expect(data.fileName, 'spotune-stats-2026-10.png');
    });
  });

  group('card widget + capture', () {
    testWidgets('renders branding, month, stats and tops', (tester) async {
      final data = StatsShareData.fromEvents(events, 2026, 12);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: StatsShareCard(data: data)),
        ),
      );
      expect(find.text('Spotune'), findsOneWidget);
      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('11m'), findsOneWidget);
      expect(find.text('Alpha Song'), findsOneWidget);
      expect(find.text('Artist One'), findsOneWidget);
      expect(find.text('Made with Spotune'), findsOneWidget);
    });

    testWidgets('RepaintBoundary capture produces PNG bytes',
        (tester) async {
      final data = StatsShareData.fromEvents(events, 2026, 12);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: key,
              child: StatsShareCard(data: data),
            ),
          ),
        ),
      );
      await tester.pump();
      final png = await tester.runAsync(() => captureBoundaryPng(key));
      expect(png, isNotNull);
      expect(png!.length, greaterThan(1000));
      // PNG magic header.
      expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });
  });

  group('share with save fallback', () {
    late Directory tempDir;
    late Directory docsDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('spotune_share_');
      docsDir = await Directory.systemTemp.createTemp('spotune_docs_');
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
      await docsDir.delete(recursive: true);
    });

    test('successful share does not save a fallback copy', () async {
      final data = StatsShareData.fromEvents(events, 2026, 12);
      File? sharedFile;
      final result = await shareStatsCardPng(
        [1, 2, 3],
        data,
        shareOverride: (file) async => sharedFile = file,
        tempDir: tempDir,
        documentsDir: docsDir,
      );
      expect(result.outcome, StatsShareOutcome.shared);
      expect(result.savedPath, isNull);
      expect(sharedFile, isNotNull);
      expect(await sharedFile!.readAsBytes(), [1, 2, 3]);
      expect(Directory('${docsDir.path}/Spotune').existsSync(), isFalse);
    });

    test('failed share falls back to saving the PNG', () async {
      final data = StatsShareData.fromEvents(events, 2026, 12);
      final result = await shareStatsCardPng(
        [9, 8, 7],
        data,
        shareOverride: (_) async => throw StateError('no share target'),
        tempDir: tempDir,
        documentsDir: docsDir,
      );
      expect(result.outcome, StatsShareOutcome.savedFallback);
      expect(result.savedPath, isNotNull);
      expect(result.savedPath, endsWith('spotune-stats-2026-12.png'));
      expect(await File(result.savedPath!).readAsBytes(), [9, 8, 7]);
    });

    test('explicit save writes under Spotune folder', () async {
      final data = StatsShareData.fromEvents(events, 2026, 12);
      final file = await saveStatsCardPng(
        [5, 5],
        data,
        documentsDir: docsDir,
      );
      expect(file.path, contains('Spotune'));
      expect(await file.readAsBytes(), [5, 5]);
    });
  });
}
