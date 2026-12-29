import 'package:material_ui/material_ui.dart';

import '../services/app_update_service.dart';
import '../services/download_service.dart';
import '../theme/dwani_theme.dart';

Future<void> showAppUpdateSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const AppUpdateSheet(),
  );
}

Future<void> showStartupUpdateDialog(
  BuildContext context,
  AppReleaseInfo release,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final isDark = theme.brightness == Brightness.dark;
      final glass = DwaniGlassTheme.of(ctx);

      return AlertDialog(
        backgroundColor: isDark ? glass.sheetBackground : theme.cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isDark
                ? glass.glassBorder
                : theme.colorScheme.outline.withValues(alpha: 0.2),
          ),
        ),
        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: glass.activePillGradient),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.system_update_rounded,
                color: Colors.black,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Update Available',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${release.displayVersion}${release.formattedSize.isNotEmpty ? ' • ${release.formattedSize}' : ''}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: glass.accentPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (release.title.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      release.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                Text(
                  release.releaseNotes.isNotEmpty
                      ? release.releaseNotes
                      : 'A newer version of Spotune is ready to install.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    height: 1.45,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.78)
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (!release.mandatory)
            TextButton(
              onPressed: () async {
                await AppUpdateService.instance.skipVersion(release.versionName);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Skip'),
            ),
          if (!release.mandatory)
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: glass.accentPrimary,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              showAppUpdateSheet(context);
            },
            child: const Text(
              'Update',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      );
    },
  );
}

class AppUpdateSheet extends StatelessWidget {
  const AppUpdateSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final updater = AppUpdateService.instance;
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final glass = DwaniGlassTheme.of(context);
        final status = updater.status;
        final release = updater.availableRelease;

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: updater.hasUpdate
                              ? glass.activePillGradient
                              : [
                                  theme.colorScheme.surfaceContainerHighest,
                                  theme.colorScheme.surfaceContainerHighest,
                                ],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        _headerIcon(status),
                        color: updater.hasUpdate
                            ? Colors.black
                            : glass.accentPrimary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'In-App Updates',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Installed ${updater.currentVersion.displayVersion}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: glass.accentPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _StatusBadge(status: status, glass: glass, isDark: isDark),
                  ],
                ),
                const SizedBox(height: 16),

                // Main status / release card
                _GlassCard(
                  isDark: isDark,
                  glass: glass,
                  child: _buildStatusContent(
                    context,
                    updater: updater,
                    release: release,
                    glass: glass,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(height: 14),

                // Preferences & Update Source card
                _GlassCard(
                  isDark: isDark,
                  glass: glass,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      SwitchListTile(
                        dense: true,
                        title: const Text(
                          'Auto-check on launch',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          'Check silently for new releases once every 12 hours',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.6)
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        value: updater.autoCheckEnabled,
                        activeThumbColor: Colors.white,
                        activeTrackColor: glass.accentPrimary,
                        onChanged: (val) => updater.setAutoCheckEnabled(val),
                      ),
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.1)
                            : theme.dividerColor.withValues(alpha: 0.4),
                      ),
                      ListTile(
                        dense: true,
                        title: const Text(
                          'Update Source',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          updater.hasConfiguredSource
                              ? '${updater.rawSourceInput} (${updater.sourceType == AppUpdateSourceType.githubReleases ? 'GitHub Releases' : 'JSON Manifest'})'
                              : 'Not configured — tap to add GitHub repo or JSON URL',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.62)
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: Icon(
                          Icons.edit_rounded,
                          size: 18,
                          color: glass.accentPrimary,
                        ),
                        onTap: () => _showSourceConfigDialog(context, updater),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  IconData _headerIcon(AppUpdateStatus status) {
    return switch (status) {
      AppUpdateStatus.checking => Icons.sync_rounded,
      AppUpdateStatus.upToDate => Icons.verified_rounded,
      AppUpdateStatus.available => Icons.system_update_rounded,
      AppUpdateStatus.downloading => Icons.downloading_rounded,
      AppUpdateStatus.readyToInstall => Icons.install_mobile_rounded,
      AppUpdateStatus.installing => Icons.settings_suggest_rounded,
      AppUpdateStatus.needsInstallPermission => Icons.admin_panel_settings_rounded,
      AppUpdateStatus.error => Icons.error_outline_rounded,
      AppUpdateStatus.idle => Icons.system_update_alt_rounded,
    };
  }

  Widget _buildStatusContent(
    BuildContext context, {
    required AppUpdateService updater,
    required AppReleaseInfo? release,
    required DwaniGlassTheme glass,
    required bool isDark,
  }) {
    final theme = Theme.of(context);

    if (!updater.hasConfiguredSource) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Configure an Update Source',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            'Point Spotune to a GitHub repository (e.g. owner/dwani-music) or a JSON update manifest URL to check, download, and install updates right inside the app.',
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.4,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.72)
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: glass.accentPrimary,
                foregroundColor: Colors.black,
              ),
              onPressed: () => _showSourceConfigDialog(context, updater),
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text(
                'Set Update Source',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      );
    }

    if (updater.status == AppUpdateStatus.checking) {
      return Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: glass.accentPrimary,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Text(
              'Checking for the latest Spotune release...',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );
    }

    if (updater.status == AppUpdateStatus.error) {
      final isSigMismatch = updater.incompatibleSignature;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFFF7A85),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isSigMismatch
                      ? 'Cannot Install Over Current Build'
                      : 'Update Check Failed',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            updater.errorMessage ?? 'Unable to check for updates right now.',
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.4,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.78)
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (isSigMismatch && updater.availableRelease != null) ...[
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: glass.accentPrimary,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => updater.openReleasePage(),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text(
                      'Open Release Page',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => updater.checkForUpdates(manual: true),
                  child: const Text('Recheck'),
                ),
              ] else
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: glass.accentPrimary,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => updater.checkForUpdates(manual: true),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text(
                      'Retry',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    }

    if (updater.status == AppUpdateStatus.downloading) {
      final pct = (updater.downloadProgress * 100).round();
      final downloaded =
          DownloadedSong.formatByteSize(updater.downloadedBytes);
      final total = updater.totalBytes > 0
          ? DownloadedSong.formatByteSize(updater.totalBytes)
          : '';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Downloading ${release?.displayVersion ?? 'update'}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                updater.totalBytes > 0 ? '$pct%' : downloaded,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: glass.accentPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 7,
              value: updater.totalBytes > 0 ? updater.downloadProgress : null,
              backgroundColor: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : theme.colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(glass.accentPrimary),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                total.isNotEmpty ? '$downloaded / $total' : downloaded,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.65)
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              TextButton(
                onPressed: updater.cancelDownload,
                child: const Text('Cancel'),
              ),
            ],
          ),
        ],
      );
    }

    if (release != null && updater.hasUpdate) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  release.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: LinearGradient(colors: glass.activePillGradient),
                ),
                child: Text(
                  release.displayVersion,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              if (release.formattedSize.isNotEmpty)
                _MetaChip(
                  icon: Icons.sd_storage_rounded,
                  label: release.formattedSize,
                  isDark: isDark,
                ),
              if (release.sha256 != null && release.sha256!.isNotEmpty)
                _MetaChip(
                  icon: Icons.verified_user_rounded,
                  label: 'SHA-256 verified',
                  isDark: isDark,
                ),
              if (release.publishedAt != null)
                _MetaChip(
                  icon: Icons.calendar_today_rounded,
                  label:
                      '${release.publishedAt!.year}-${release.publishedAt!.month.toString().padLeft(2, '0')}-${release.publishedAt!.day.toString().padLeft(2, '0')}',
                  isDark: isDark,
                ),
            ],
          ),
          if (release.releaseNotes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 150),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: isDark
                    ? Colors.black.withValues(alpha: 0.28)
                    : theme.colorScheme.surfaceContainerLow,
              ),
              child: SingleChildScrollView(
                child: Text(
                  release.releaseNotes,
                  style: theme.textTheme.bodySmall?.copyWith(
                    height: 1.45,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.82)
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
          if (updater.status == AppUpdateStatus.needsInstallPermission) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: const Color(0xFFFFB74D).withValues(alpha: 0.14),
                border: Border.all(
                  color: const Color(0xFFFFB74D).withValues(alpha: 0.4),
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.security_rounded,
                    size: 18,
                    color: Color(0xFFFFB74D),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Allow "Install unknown apps" for Spotune in Android Settings to finish installing.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (updater.status == AppUpdateStatus.needsInstallPermission)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFFB74D),
                  foregroundColor: Colors.black,
                ),
                onPressed: () => updater.openInstallPermissionSettings(),
                icon: const Icon(Icons.settings_rounded, size: 18),
                label: const Text(
                  'Allow Install Permission',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            )
          else if (updater.status == AppUpdateStatus.readyToInstall)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: glass.accentPrimary,
                  foregroundColor: Colors.black,
                ),
                onPressed: () => updater.installDownloadedUpdate(),
                icon: const Icon(Icons.install_mobile_rounded, size: 18),
                label: const Text(
                  'Install Update Now',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            )
          else if (updater.isSelfInstallSupported &&
              release.downloadUrl != null &&
              release.downloadUrl!.isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: glass.accentPrimary,
                  foregroundColor: Colors.black,
                ),
                onPressed: () async {
                  final ok = await updater.downloadUpdate();
                  if (ok &&
                      updater.status == AppUpdateStatus.readyToInstall) {
                    await updater.installDownloadedUpdate();
                  }
                },
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text(
                  'Download & Install',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: glass.accentPrimary,
                  foregroundColor: Colors.black,
                ),
                onPressed: () => updater.openReleasePage(),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text(
                  'Open Release Page',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          if (updater.isSelfInstallSupported &&
              release.releasePageUrl != null &&
              release.releasePageUrl!.isNotEmpty &&
              release.downloadUrl != null) ...[
            const SizedBox(height: 6),
            Center(
              child: TextButton.icon(
                onPressed: () => updater.openReleasePage(),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text('View Release on Web'),
              ),
            ),
          ],
        ],
      );
    }

    // Idle or Up to Date
    final lastChecked = updater.lastCheckedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          updater.status == AppUpdateStatus.upToDate
              ? 'Spotune is up to date'
              : 'Ready to check for updates',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          lastChecked != null
              ? 'Last checked: ${_formatTimestamp(lastChecked)}'
              : 'Tap below to check ${updater.rawSourceInput} for a newer version.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: isDark
                ? Colors.white.withValues(alpha: 0.65)
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: glass.accentPrimary,
              foregroundColor: Colors.black,
            ),
            onPressed: () => updater.checkForUpdates(manual: true),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text(
              'Check for Updates',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  String _formatTimestamp(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  Future<void> _showSourceConfigDialog(
    BuildContext context,
    AppUpdateService updater,
  ) async {
    final controller = TextEditingController(text: updater.rawSourceInput);
    final messenger = ScaffoldMessenger.of(context);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final isDark = theme.brightness == Brightness.dark;
        final glass = DwaniGlassTheme.of(ctx);
        String? validationError;

        return StatefulBuilder(
          builder: (ctx, setLocalState) => AlertDialog(
            backgroundColor: isDark ? glass.sheetBackground : theme.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            title: const Text(
              'Configure Update Source',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'GitHub Repo or Manifest URL',
                    hintText: 'owner/dwani-music or https://.../version.json',
                    errorText: validationError,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Supports:\n• GitHub shorthand: owner/repo\n• GitHub URL: https://github.com/owner/repo\n• Custom JSON: {"version":"1.1.0","apkUrl":"https://..."}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    height: 1.4,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.65)
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              if (updater.hasConfiguredSource)
                TextButton(
                  onPressed: () async {
                    await updater.setSourceUrl('');
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                  child: const Text('Clear'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: glass.accentPrimary,
                  foregroundColor: Colors.black,
                ),
                onPressed: () async {
                  final ok = await updater.setSourceUrl(controller.text);
                  if (!ok) {
                    setLocalState(() {
                      validationError =
                          'Enter a valid owner/repo or https:// URL';
                    });
                    return;
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                },
                child: const Text(
                  'Save',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();

    if (saved == true && updater.hasConfiguredSource) {
      await updater.checkForUpdates(manual: true);
    } else if (saved == true) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Update source cleared')),
      );
    }
  }
}

class _GlassCard extends StatelessWidget {
  final bool isDark;
  final DwaniGlassTheme glass;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _GlassCard({
    required this.isDark,
    required this.glass,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: isDark
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [glass.glassTopTint, glass.glassBottomTint],
              )
            : null,
        color: isDark ? null : theme.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark
              ? glass.glassBorder
              : theme.colorScheme.outline.withValues(alpha: 0.14),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final AppUpdateStatus status;
  final DwaniGlassTheme glass;
  final bool isDark;

  const _StatusBadge({
    required this.status,
    required this.glass,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      AppUpdateStatus.checking => ('Checking', glass.accentPrimary),
      AppUpdateStatus.upToDate => ('Up to date', const Color(0xFF4ADE80)),
      AppUpdateStatus.available => ('Available', glass.accentPrimary),
      AppUpdateStatus.downloading => ('Downloading', glass.accentPrimary),
      AppUpdateStatus.readyToInstall => ('Ready', const Color(0xFF4ADE80)),
      AppUpdateStatus.installing => ('Installing', glass.accentPrimary),
      AppUpdateStatus.needsInstallPermission =>
        ('Permission', const Color(0xFFFFB74D)),
      AppUpdateStatus.error => ('Error', const Color(0xFFFF7A85)),
      AppUpdateStatus.idle => ('Idle', Colors.grey),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: color.withValues(alpha: isDark ? 0.18 : 0.14),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isDark;

  const _MetaChip({
    required this.icon,
    required this.label,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final color = isDark
        ? Colors.white.withValues(alpha: 0.7)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}
