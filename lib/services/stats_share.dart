import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'listening_stats.dart';

/// Everything shown on the shareable "my month in music" card,
/// derived purely from one month's play events.
class StatsShareData {
  final int year;
  final int month;
  final int plays;
  final int listeningSeconds;
  final int uniqueSongs;
  final String? topSongTitle;
  final String? topSongArtist;
  final int topSongPlays;
  final String? topArtist;
  final int topArtistPlays;

  const StatsShareData({
    required this.year,
    required this.month,
    required this.plays,
    required this.listeningSeconds,
    required this.uniqueSongs,
    this.topSongTitle,
    this.topSongArtist,
    this.topSongPlays = 0,
    this.topArtist,
    this.topArtistPlays = 0,
  });

  static const monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  factory StatsShareData.fromEvents(
    List<PlayEvent> allEvents,
    int year,
    int month,
  ) {
    final events = ListeningStats.eventsInMonth(allEvents, year, month);
    final topSong = ListeningStats.topSongs(events, limit: 1).firstOrNull;
    final topArtist =
        ListeningStats.topArtists(events, limit: 1).firstOrNull;
    return StatsShareData(
      year: year,
      month: month,
      plays: events.length,
      listeningSeconds: ListeningStats.totalListeningSeconds(events),
      uniqueSongs: ListeningStats.uniqueSongs(events),
      topSongTitle: topSong?.title,
      topSongArtist: topSong?.artist,
      topSongPlays: topSong?.plays ?? 0,
      topArtist: topArtist?.artist,
      topArtistPlays: topArtist?.plays ?? 0,
    );
  }

  bool get hasPlays => plays > 0;
  String get monthLabel => '${monthNames[month - 1]} $year';
  String get listeningTimeLabel =>
      ListeningStats.formatListeningTime(listeningSeconds);

  String get fileName =>
      'spotune-stats-$year-${month.toString().padLeft(2, '0')}.png';

  String get shareText {
    final buffer = StringBuffer(
      'My $monthLabel on Spotune: $plays '
      '${plays == 1 ? 'play' : 'plays'} • $listeningTimeLabel of music',
    );
    if (topSongTitle != null) {
      buffer.write('\nTop song: $topSongTitle');
      if (topSongArtist != null) buffer.write(' — $topSongArtist');
    }
    if (topArtist != null) buffer.write('\nTop artist: $topArtist');
    return buffer.toString();
  }
}

enum StatsShareOutcome { shared, savedFallback }

class StatsShareResult {
  final StatsShareOutcome outcome;

  /// Where the PNG was saved when [outcome] is
  /// [StatsShareOutcome.savedFallback].
  final String? savedPath;

  const StatsShareResult(this.outcome, {this.savedPath});
}

/// Captures the widget wrapped in the [RepaintBoundary] identified by
/// [boundaryKey] as PNG bytes. Returns null if the boundary is not
/// painted yet.
Future<List<int>?> captureBoundaryPng(
  GlobalKey boundaryKey, {
  double pixelRatio = 3,
}) async {
  final context = boundaryKey.currentContext;
  if (context == null) return null;
  final boundary = context.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null || boundary.debugNeedsPaint) return null;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  return byteData?.buffer.asUint8List();
}

/// Saves card PNG bytes under `<documents>/Spotune/` and returns the
/// file. This is the fallback when the share sheet is unavailable,
/// and backs the explicit "Save image" button.
Future<File> saveStatsCardPng(
  List<int> pngBytes,
  StatsShareData data, {
  Directory? documentsDir,
}) async {
  final base = documentsDir ?? await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}${Platform.pathSeparator}Spotune');
  await dir.create(recursive: true);
  final file = File('${dir.path}${Platform.pathSeparator}${data.fileName}');
  await file.writeAsBytes(pngBytes, flush: true);
  return file;
}

/// Shares the card image through the platform share sheet. If
/// sharing throws (no share target, platform without support, …) the
/// PNG is saved to the documents folder instead so the user still
/// gets their card.
Future<StatsShareResult> shareStatsCardPng(
  List<int> pngBytes,
  StatsShareData data, {
  Rect? sharePositionOrigin,
  // Injectable for tests.
  Future<void> Function(File file)? shareOverride,
  Directory? tempDir,
  Directory? documentsDir,
}) async {
  try {
    final tmp = tempDir ?? await getTemporaryDirectory();
    final file = File('${tmp.path}${Platform.pathSeparator}${data.fileName}');
    await file.writeAsBytes(pngBytes, flush: true);
    if (shareOverride != null) {
      await shareOverride(file);
    } else {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: data.shareText,
          title: 'My ${data.monthLabel} on Spotune',
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
    }
    return const StatsShareResult(StatsShareOutcome.shared);
  } catch (_) {
    final saved = await saveStatsCardPng(
      pngBytes,
      data,
      documentsDir: documentsDir,
    );
    return StatsShareResult(
      StatsShareOutcome.savedFallback,
      savedPath: saved.path,
    );
  }
}
