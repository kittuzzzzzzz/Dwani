import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../screens/detail_screens.dart';
import '../theme/dwani_theme.dart';
import 'artwork_image.dart';

class SongTile extends StatelessWidget {
  final SongItem song;
  final VoidCallback onTap;
  final Widget? leadingBadge;
  final bool showAlbum;
  final VoidCallback? onRemove;

  const SongTile({
    super.key,
    required this.song,
    required this.onTap,
    this.leadingBadge,
    this.showAlbum = false,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = context.watch<DwaniPlayerProvider>();
    final library = context.watch<DwaniLibraryProvider>();
    final isCurrent = player.currentSong?.videoId == song.videoId;
    final isLiked = library.isLiked(song.videoId);
    final isDownloaded = library.isDownloaded(song.videoId);
    final isDownloading = library.isDownloading(song.videoId);
    final downloadProgress = library.downloadProgress(song.videoId);

    final glass = DwaniGlassTheme.of(context);
    final isDark = glass.isDark;
    return InkWell(
      onTap: onTap,
      onLongPress: () => showSongActionsSheet(context, song, onRemove: onRemove),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: isCurrent
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: isDark
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          glass.accentPrimary.withValues(alpha: 0.16),
                          glass.accentSecondary.withValues(alpha: 0.12),
                        ],
                      )
                    : null,
                color:
                    isDark ? null : glass.accentPrimary.withValues(alpha: 0.14),
                border: Border.all(
                  color: glass.accentPrimary.withValues(alpha: 0.45),
                ),
              )
            : null,
        child: Row(
          children: [
            if (leadingBadge != null) ...[
              leadingBadge!,
              const SizedBox(width: 10),
            ],
            Stack(
              alignment: Alignment.center,
              children: [
                ArtworkImage(url: song.thumbnailUrl, size: 52, borderRadius: 8),
                if (isCurrent)
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.52),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      player.isPlaying
                          ? Icons.equalizer_rounded
                          : Icons.play_arrow_rounded,
                      color: glass.accentPrimary,
                      size: 26,
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                      color: isCurrent ? glass.accentPrimary : null,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (song.isExplicit) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'E',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                      if (isDownloading) ...[
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            value: (downloadProgress != null &&
                                    downloadProgress > 0)
                                ? downloadProgress
                                : null,
                            color: glass.accentPrimary,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ] else if (isDownloaded) ...[
                        Icon(
                          Icons.download_done_rounded,
                          size: 14,
                          color: glass.accentPrimary,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          [
                            song.artistText,
                            if (showAlbum && song.album != null && song.album!.name.isNotEmpty)
                              song.album!.name,
                            if (song.formattedDuration.isNotEmpty)
                              song.formattedDuration,
                          ].join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(
                isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                size: 20,
                color: isLiked
                    ? DwaniColors.favorite
                    : theme.colorScheme.onSurfaceVariant,
              ),
              onPressed: () => library.toggleLike(song),
            ),
            IconButton(
              icon: Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              onPressed: () =>
                  showSongActionsSheet(context, song, onRemove: onRemove),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showSongActionsSheet(
  BuildContext context,
  SongItem song, {
  VoidCallback? onRemove,
}) async {
  final player = context.read<DwaniPlayerProvider>();
  final messenger = ScaffoldMessenger.of(context);
  var quality = AudioQualityTier.lossless;
  var format = AudioFormatPreference.auto;
  try {
    final settings = context.read<DwaniSettingsProvider>();
    quality = settings.audioQuality;
    format = settings.audioFormat;
  } catch (_) {}

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      return Consumer<DwaniLibraryProvider>(
        builder: (ctx, library, _) {
          final isLiked = library.isLiked(song.videoId);
          final isDownloaded = library.isDownloaded(song.videoId);
          final isDownloading = library.isDownloading(song.videoId);
          final downloadProgress = library.downloadProgress(song.videoId);
          final downloadedEntry = library.downloadedEntry(song.videoId);
          final artistWithId = song.artists.firstWhere(
            (a) => a.browseId != null,
            orElse: () => ArtistRef(name: song.artistText),
          );

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: ArtworkImage(
                      url: song.thumbnailUrl,
                      size: 50,
                      borderRadius: 8,
                    ),
                    title: Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      song.artistText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.playlist_play_rounded),
                    title: const Text('Play next'),
                    onTap: () {
                      Navigator.pop(ctx);
                      player.playNextInQueue(song);
                      messenger.showSnackBar(
                        SnackBar(content: Text('Playing "${song.title}" next')),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.queue_music_rounded),
                    title: const Text('Add to queue'),
                    onTap: () {
                      Navigator.pop(ctx);
                      player.addToQueue(song);
                      messenger.showSnackBar(
                        SnackBar(content: Text('Added "${song.title}" to queue')),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.radio_rounded),
                    title: const Text('Start radio'),
                    onTap: () {
                      Navigator.pop(ctx);
                      player.startRadio(song);
                    },
                  ),
                  ListTile(
                    leading: Icon(
                      isLiked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: isLiked ? DwaniColors.favorite : null,
                    ),
                    title:
                        Text(isLiked ? 'Remove from Liked Songs' : 'Like song'),
                    onTap: () {
                      Navigator.pop(ctx);
                      library.toggleLike(song);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.playlist_add_rounded),
                    title: const Text('Add to playlist'),
                    onTap: () {
                      Navigator.pop(ctx);
                      showAddToPlaylistDialog(context, song);
                    },
                  ),
                  if (isDownloading)
                    ListTile(
                      leading: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          value: (downloadProgress != null &&
                                  downloadProgress > 0)
                              ? downloadProgress
                              : null,
                          color: DwaniGlassTheme.of(ctx).accentPrimary,
                        ),
                      ),
                      title: Text(
                        downloadProgress != null && downloadProgress > 0
                            ? 'Downloading... ${(downloadProgress * 100).round()}%'
                            : 'Downloading...',
                      ),
                    )
                  else if (isDownloaded)
                    ListTile(
                      leading: Icon(
                        Icons.download_done_rounded,
                        color: DwaniGlassTheme.of(ctx).accentPrimary,
                      ),
                      title: const Text('Downloaded'),
                      subtitle: Text(
                        [
                          if (downloadedEntry != null &&
                              downloadedEntry.fileSizeBytes > 0)
                            downloadedEntry.formattedSize,
                          'Tap to remove',
                        ].join(' • '),
                      ),
                      onTap: () async {
                        Navigator.pop(ctx);
                        await library.removeDownload(song.videoId);
                        messenger.showSnackBar(
                          SnackBar(
                            content:
                                Text('Removed "${song.title}" from downloads'),
                          ),
                        );
                      },
                    )
                  else
                    ListTile(
                      leading: const Icon(Icons.download_rounded),
                      title: const Text('Download'),
                      onTap: () {
                        Navigator.pop(ctx);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('Downloading "${song.title}"...'),
                          ),
                        );
                        unawaited(
                          library
                              .downloadSong(
                                song,
                                quality: quality,
                                format: format,
                              )
                              .then((entry) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Downloaded "${song.title}" (${entry.formattedSize})',
                                ),
                              ),
                            );
                          }).catchError((Object error) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Failed to download "${song.title}": $error',
                                ),
                              ),
                            );
                          }),
                        );
                      },
                    ),
                  if (artistWithId.browseId != null)
                    ListTile(
                      leading: const Icon(Icons.person_rounded),
                      title: Text('Go to ${artistWithId.name}'),
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ArtistDetailScreen(
                              browseId: artistWithId.browseId!,
                              artistName: artistWithId.name,
                            ),
                          ),
                        );
                      },
                    ),
                  if (song.album?.browseId != null)
                    ListTile(
                      leading: const Icon(Icons.album_rounded),
                      title: Text('Go to ${song.album!.name}'),
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CollectionDetailScreen.remote(
                              browseId: song.album!.browseId!,
                              title: song.album!.name,
                              thumbnailUrl: song.thumbnailUrl,
                              isAlbum: true,
                            ),
                          ),
                        );
                      },
                    ),
                  if (onRemove != null)
                    ListTile(
                      leading: const Icon(Icons.delete_outline_rounded,
                          color: Colors.redAccent),
                      title: const Text('Remove from playlist',
                          style: TextStyle(color: Colors.redAccent)),
                      onTap: () {
                        Navigator.pop(ctx);
                        onRemove();
                      },
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> showAddToPlaylistDialog(BuildContext context, SongItem song) async {
  final library = context.read<DwaniLibraryProvider>();
  final messenger = ScaffoldMessenger.of(context);

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: DwaniColors.seed,
                  child: Icon(Icons.add_rounded, color: Colors.black),
                ),
                title: const Text('Create new playlist',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () async {
                  Navigator.pop(ctx);
                  final controller = TextEditingController();
                  try {
                    final name = await showDialog<String>(
                      context: context,
                      builder: (dCtx) => AlertDialog(
                        title: const Text('New Playlist'),
                        content: TextField(
                          controller: controller,
                          autofocus: true,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (val) =>
                              Navigator.pop(dCtx, val.trim()),
                          decoration: const InputDecoration(
                            hintText: 'Playlist name',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dCtx),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () =>
                                Navigator.pop(dCtx, controller.text.trim()),
                            child: const Text('Create'),
                          ),
                        ],
                      ),
                    );
                    if (name != null && name.isNotEmpty) {
                      await library.createPlaylist(name, initialSong: song);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('Added "${song.title}" to $name'),
                        ),
                      );
                    }
                  } finally {
                    controller.dispose();
                  }
                },
              ),
              if (library.playlists.isNotEmpty) const Divider(),
              ...library.playlists.map(
                (pl) => ListTile(
                  leading: const Icon(Icons.queue_music_rounded),
                  title: Text(pl.name),
                  subtitle: Text('${pl.songs.length} tracks'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await library.addSongToPlaylist(pl.id, song);
                    messenger.showSnackBar(
                      SnackBar(content: Text('Added to ${pl.name}')),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
