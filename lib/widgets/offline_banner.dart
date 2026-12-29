import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../theme/dwani_theme.dart';

/// Returns the smart-downloads/offline provider when wired, else null
/// (some tests construct screens without it).
DwaniSmartDownloadsProvider? maybeWatchSmartDownloads(BuildContext context) {
  try {
    return context.watch<DwaniSmartDownloadsProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// Read (non-subscribing) variant for event callbacks, where
/// [BuildContext.watch] is not allowed.
DwaniSmartDownloadsProvider? maybeReadSmartDownloads(BuildContext context) {
  try {
    return context.read<DwaniSmartDownloadsProvider>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// Banner shown while Offline Mode is effective (manual toggle or no
/// connection). Renders nothing when online.
class OfflineBanner extends StatelessWidget {
  final String? message;

  const OfflineBanner({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    final smart = maybeWatchSmartDownloads(context);
    if (smart == null || !smart.isOffline) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    final library = context.watch<DwaniLibraryProvider>();
    final count = library.downloadedSongs.length;
    final text =
        message ??
        (smart.manualOffline
            ? 'Offline Mode is on • $count downloaded '
                  '${count == 1 ? 'song' : 'songs'} available'
            : 'You\'re offline • $count downloaded '
                  '${count == 1 ? 'song' : 'songs'} available');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Container(
        key: const ValueKey('offline_banner'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: isDark ? glass.glassControlFill : theme.cardColor,
          border: Border.all(
            color: glass.accentPrimary.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 20, color: glass.accentPrimary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : null,
                ),
              ),
            ),
            if (smart.manualOffline)
              TextButton(
                onPressed: () => smart.setManualOffline(false),
                style: TextButton.styleFrom(
                  foregroundColor: glass.accentPrimary,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text(
                  'Go online',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
