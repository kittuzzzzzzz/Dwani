import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/music_models.dart';
import '../providers/dwani_provider.dart';
import '../theme/dwani_theme.dart';
import 'artwork_image.dart';

/// The AutoPlay row at the top of the queue: ∞ icon, "AutoPlay",
/// "Similar music, selected to play next", and a playlist-add
/// control on the right. Tapping toggles the existing AutoPlay
/// setting (persisted by [DwaniSettingsProvider]).
///
/// While an AI DJ session is active the DJ owns queue refills, so
/// the row shows the DJ state and is disabled instead of offering a
/// second, competing append mechanism.
class QueueAutoPlayRow extends StatelessWidget {
  const QueueAutoPlayRow({super.key, this.compact = false});

  /// Tighter padding for the Windows side panel.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Consumer2<DwaniPlayerProvider, DwaniSettingsProvider>(
      builder: (context, player, settings, _) {
        final djActive = player.isDjActive;
        final on = settings.autoplayEnabled;
        final active = djActive || on;
        final accent = DwaniColors.seed;
        final muted = Theme.of(context).colorScheme.onSurface
            .withValues(alpha: 0.45);
        final queued = player.autoplayQueuedCount;

        final subtitle = djActive
            ? 'AI DJ · ${player.djSession!.label} is selecting music'
            : on && queued > 0
            ? 'Similar music, selected to play next • $queued queued'
            : 'Similar music, selected to play next';

        void toggle() {
          if (djActive) return;
          settings.setAutoplayEnabled(!on);
        }

        return Semantics(
          toggled: active,
          button: !djActive,
          label: djActive
              ? 'AutoPlay, AI DJ active'
              : 'AutoPlay ${on ? 'on' : 'off'}',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('queue_autoplay_row'),
              borderRadius: BorderRadius.circular(16),
              onTap: djActive ? null : toggle,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 12 : 16,
                  vertical: compact ? 10 : 14,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: active
                      ? accent.withValues(alpha: 0.10)
                      : Colors.white.withValues(alpha: 0.04),
                  border: Border.all(
                    color: active
                        ? accent.withValues(alpha: 0.45)
                        : Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.all_inclusive_rounded,
                      size: compact ? 24 : 28,
                      color: active ? accent : muted,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                'AutoPlay',
                                style: TextStyle(
                                  fontSize: compact ? 14.5 : 16,
                                  fontWeight: FontWeight.w700,
                                  color: active ? null : muted,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(999),
                                  color: active
                                      ? accent.withValues(alpha: 0.18)
                                      : Colors.white.withValues(alpha: 0.07),
                                ),
                                child: Text(
                                  djActive
                                      ? 'AI DJ'
                                      : on
                                      ? 'ON'
                                      : 'OFF',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: active ? accent : muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: compact ? 12 : 13,
                              color: Theme.of(context).colorScheme.onSurface
                                  .withValues(alpha: active ? 0.65 : 0.45),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      key: const ValueKey('queue_autoplay_toggle'),
                      tooltip: djActive
                          ? 'AI DJ is selecting music'
                          : on
                          ? 'Turn AutoPlay off'
                          : 'Turn AutoPlay on',
                      onPressed: djActive ? null : toggle,
                      icon: Icon(
                        Icons.playlist_add_rounded,
                        size: compact ? 22 : 26,
                        color: active ? accent : muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Queue sheet body: "Queue" header with a Select action, the
/// AutoPlay row, and the reorderable queue. Select mode adds
/// checkboxes with bulk remove / play next / add to playlist.
/// AutoPlay-appended tracks carry a small ∞ badge.
class QueueSheetContent extends StatefulWidget {
  const QueueSheetContent({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  State<QueueSheetContent> createState() => _QueueSheetContentState();
}

class _QueueSheetContentState extends State<QueueSheetContent> {
  bool _selecting = false;
  final Set<int> _selected = {};

  void _exitSelect() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  List<SongItem> _selectedSongs(DwaniPlayerProvider p) {
    final indexes =
        _selected
            .where((i) => i >= 0 && i < p.queue.length && i != p.currentIndex)
            .toList()
          ..sort();
    return [for (final i in indexes) p.queue[i]];
  }

  Future<void> _addSelectedToPlaylist(DwaniPlayerProvider p) async {
    final songs = _selectedSongs(p);
    if (songs.isEmpty) return;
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
                  title: const Text(
                    'Create new playlist',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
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
                        final pl = await library.createPlaylist(name);
                        final added = await library.addSongsToPlaylist(
                          pl.id,
                          songs,
                        );
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('Added $added songs to $name'),
                          ),
                        );
                        _exitSelect();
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
                      final added = await library.addSongsToPlaylist(
                        pl.id,
                        songs,
                      );
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            added == 0
                                ? 'Already in ${pl.name}'
                                : 'Added $added songs to ${pl.name}',
                          ),
                        ),
                      );
                      _exitSelect();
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

  @override
  Widget build(BuildContext context) {
    return Consumer<DwaniPlayerProvider>(
      builder: (context, p, _) {
        // Keep the selection valid if the queue changed underneath
        // us (AutoPlay appends, track removal, new collection).
        _selected.removeWhere(
          (i) => i < 0 || i >= p.queue.length || i == p.currentIndex,
        );
        final selectableCount = p.queue.length - (p.currentIndex >= 0 ? 1 : 0);

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _selecting ? '${_selected.length} selected' : 'Queue',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (_selecting)
                    TextButton(
                      key: const ValueKey('queue_select_done'),
                      onPressed: _exitSelect,
                      child: const Text('Done'),
                    )
                  else
                    TextButton(
                      key: const ValueKey('queue_select'),
                      onPressed: selectableCount > 0
                          ? () => setState(() => _selecting = true)
                          : null,
                      child: const Text('Select'),
                    ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: QueueAutoPlayRow(),
            ),
            const Divider(height: 1),
            Expanded(
              child: p.queue.isEmpty
                  ? const Center(child: Text('Queue is empty'))
                  : ReorderableListView.builder(
                      scrollController: widget.scrollController,
                      buildDefaultDragHandles: false,
                      itemCount: p.queue.length,
                      onReorderItem: _selecting ? (_, _) {} : p.reorderQueue,
                      itemBuilder: (_, idx) {
                        final s = p.queue[idx];
                        final isCurr = idx == p.currentIndex;
                        final isAutoplay = p.isAutoplayQueueItem(s);
                        final checked = _selected.contains(idx);
                        return ReorderableDelayedDragStartListener(
                          key: ValueKey('${s.videoId}_$idx'),
                          index: idx,
                          enabled: !_selecting,
                          child: ListTile(
                            selected: isCurr,
                            leading: _selecting
                                ? Checkbox(
                                    key: ValueKey('queue_check_$idx'),
                                    value: isCurr ? false : checked,
                                    onChanged: isCurr
                                        ? null
                                        : (v) => setState(() {
                                            if (v ?? false) {
                                              _selected.add(idx);
                                            } else {
                                              _selected.remove(idx);
                                            }
                                          }),
                                  )
                                : ArtworkImage(
                                    url: s.thumbnailUrl,
                                    size: 46,
                                    borderRadius: 8,
                                  ),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    s.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: isCurr
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: isCurr ? DwaniColors.seed : null,
                                    ),
                                  ),
                                ),
                                if (isAutoplay && !isCurr) ...[
                                  const SizedBox(width: 6),
                                  Tooltip(
                                    message: 'Added by AutoPlay',
                                    child: Icon(
                                      Icons.all_inclusive_rounded,
                                      size: 15,
                                      color: DwaniColors.seed.withValues(
                                        alpha: 0.85,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Text(
                              isCurr
                                  ? 'Now playing • ${s.artistText}'
                                  : s.artistText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: _selecting
                                ? null
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (!isCurr)
                                        IconButton(
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                          onPressed: () =>
                                              p.removeFromQueue(idx),
                                        ),
                                      ReorderableDragStartListener(
                                        index: idx,
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Icon(
                                            Icons.drag_handle_rounded,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                            onTap: _selecting
                                ? (isCurr
                                      ? null
                                      : () => setState(() {
                                          if (checked) {
                                            _selected.remove(idx);
                                          } else {
                                            _selected.add(idx);
                                          }
                                        }))
                                : () => p.isDjActive
                                      ? p.jumpToQueueIndex(idx)
                                      : p.playCollection(
                                          p.queue,
                                          startIndex: idx,
                                        ),
                          ),
                        );
                      },
                    ),
            ),
            if (_selecting)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('queue_bulk_remove'),
                          onPressed: _selected.isEmpty
                              ? null
                              : () {
                                  final removed = p.removeQueueItems({
                                    ..._selected,
                                  });
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Removed $removed from queue',
                                      ),
                                    ),
                                  );
                                  _exitSelect();
                                },
                          icon: const Icon(Icons.delete_outline_rounded),
                          label: const Text('Remove'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('queue_bulk_play_next'),
                          onPressed: _selected.isEmpty
                              ? null
                              : () {
                                  p.moveQueueItemsToPlayNext({..._selected});
                                  _exitSelect();
                                },
                          icon: const Icon(Icons.skip_next_rounded),
                          label: const Text('Play next'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('queue_bulk_add_playlist'),
                          onPressed: _selected.isEmpty
                              ? null
                              : () => _addSelectedToPlaylist(p),
                          icon: const Icon(Icons.playlist_add_rounded),
                          label: const Text('Playlist'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
