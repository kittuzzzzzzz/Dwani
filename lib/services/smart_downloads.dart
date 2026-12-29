import 'package:connectivity_plus/connectivity_plus.dart';

import '../models/music_models.dart';

/// How a downloaded song got onto the device.
///
/// Only [smart] downloads may be auto-deleted by storage-cap eviction.
/// Entries saved before this field existed decode as [manual], so nothing a
/// user downloaded deliberately is ever removed automatically.
enum DownloadOrigin {
  manual,
  smart;

  static DownloadOrigin fromName(String? name) =>
      name == 'smart' ? DownloadOrigin.smart : DownloadOrigin.manual;
}

/// Storage cap for downloaded songs. [bytes] is null for unlimited.
enum SmartStorageLimit {
  mb500(500 * 1024 * 1024, '500 MB'),
  gb1(1024 * 1024 * 1024, '1 GB'),
  gb2(2 * 1024 * 1024 * 1024, '2 GB'),
  gb5(5 * 1024 * 1024 * 1024, '5 GB'),
  unlimited(null, 'Unlimited');

  const SmartStorageLimit(this.bytes, this.label);

  final int? bytes;
  final String label;

  static SmartStorageLimit fromName(String? name) => SmartStorageLimit.values
      .firstWhere((e) => e.name == name, orElse: () => SmartStorageLimit.gb2);
}

/// Pure decision logic for Smart Downloads + Offline Mode.
///
/// Kept free of I/O so queue selection, eviction, and offline rules are unit
/// testable without platform channels or a file system.
abstract final class SmartDownloadsLogic {
  /// Fallback size estimate for a song that has not been downloaded yet,
  /// used only to decide whether queueing it could breach the storage cap.
  static const int defaultEstimatedSongBytes = 5 * 1024 * 1024;

  /// True when [results] contains a connection that can reach the internet.
  /// Bluetooth alone does not count.
  static bool hasInternet(List<ConnectivityResult> results) {
    return results.any(
      (r) =>
          r == ConnectivityResult.wifi ||
          r == ConnectivityResult.ethernet ||
          r == ConnectivityResult.mobile ||
          r == ConnectivityResult.vpn ||
          r == ConnectivityResult.other,
    );
  }

  /// True on an unmetered connection (Wi-Fi or ethernet).
  static bool isUnmetered(List<ConnectivityResult> results) {
    return results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
  }

  /// Effective offline state: manual toggle wins, otherwise no internet.
  static bool isOffline({
    required bool manualOffline,
    required List<ConnectivityResult> results,
  }) {
    if (manualOffline) return true;
    return !hasInternet(results);
  }

  /// Whether smart downloads may run right now.
  static bool canSmartDownload({
    required bool smartEnabled,
    required bool downloadLiked,
    required bool wifiOnly,
    required bool manualOffline,
    required List<ConnectivityResult> results,
  }) {
    if (!smartEnabled || !downloadLiked) return false;
    if (isOffline(manualOffline: manualOffline, results: results)) {
      return false;
    }
    if (wifiOnly && !isUnmetered(results)) return false;
    return true;
  }

  /// Picks liked songs to auto-download: not already downloaded, not already
  /// queued/in flight, in liked order (most recently liked first), stopping
  /// before the estimated total would exceed [capBytes] (null = unlimited).
  static List<SongItem> selectQueue({
    required List<SongItem> likedSongs,
    required Set<String> downloadedIds,
    required Set<String> activeIds,
    required int currentBytes,
    required int? capBytes,
    int estimatedSongBytes = defaultEstimatedSongBytes,
  }) {
    final queue = <SongItem>[];
    var projected = currentBytes;
    for (final song in likedSongs) {
      if (downloadedIds.contains(song.videoId)) continue;
      if (activeIds.contains(song.videoId)) continue;
      if (capBytes != null && projected + estimatedSongBytes > capBytes) {
        // A later song is not smaller in any way we can know, so stop here
        // rather than skipping ahead and growing the library past the cap.
        break;
      }
      queue.add(song);
      projected += estimatedSongBytes;
    }
    return queue;
  }

  /// Chooses smart-downloaded entries to delete so total size fits the cap.
  ///
  /// Least-recently-played first (never-played counts as oldest, then oldest
  /// download first). Manual downloads are never returned. Returns an empty
  /// list when already within the cap or the cap is unlimited. If manual
  /// downloads alone exceed the cap, every smart entry is returned and the
  /// library may still be over — that is the user's explicit choice to keep.
  static List<T> selectEvictions<T>({
    required List<T> entries,
    required int totalBytes,
    required int? capBytes,
    required DownloadOrigin Function(T entry) originOf,
    required int Function(T entry) sizeOf,
    required int Function(T entry) lastPlayedMsOf,
    required int Function(T entry) downloadedAtMsOf,
  }) {
    if (capBytes == null || totalBytes <= capBytes) return const [];
    final smart =
        entries.where((e) => originOf(e) == DownloadOrigin.smart).toList()
          ..sort((a, b) {
            final byPlayed = lastPlayedMsOf(a).compareTo(lastPlayedMsOf(b));
            if (byPlayed != 0) return byPlayed;
            return downloadedAtMsOf(a).compareTo(downloadedAtMsOf(b));
          });
    final evictions = <T>[];
    var remaining = totalBytes;
    for (final entry in smart) {
      if (remaining <= capBytes) break;
      evictions.add(entry);
      remaining -= sizeOf(entry);
    }
    return evictions;
  }
}
