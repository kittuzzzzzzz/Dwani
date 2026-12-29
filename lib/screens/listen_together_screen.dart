import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../providers/dwani_provider.dart';
import '../services/listen_together.dart';
import '../services/listen_together_lan.dart';
import '../theme/dwani_theme.dart';
import '../widgets/artwork_image.dart';
import '../widgets/aurora_glass.dart';

/// Listen Together without a backend.
///
/// Host: share a session code / QR / link that snapshots the queue,
/// current track and position. Guest: paste/scan it and playback
/// starts where the host should be by now. That syncs at join time;
/// afterwards the host shares a fresh code to re-sync — realtime
/// sync needs a server Spotune doesn't have. The one exception is
/// same-Wi-Fi broadcast (UDP), which re-syncs periodically while
/// both devices stay on the network.
class ListenTogetherScreen extends StatefulWidget {
  const ListenTogetherScreen({super.key});

  @override
  State<ListenTogetherScreen> createState() => _ListenTogetherScreenState();
}

class _ListenTogetherScreenState extends State<ListenTogetherScreen> {
  final TextEditingController _joinController = TextEditingController();
  ListenTogetherSession? _hostSession;
  String? _hostCode;
  String? _joinError;
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshHostCode());
  }

  @override
  void dispose() {
    _joinController.dispose();
    super.dispose();
  }

  void _refreshHostCode() {
    final player = context.read<DwaniPlayerProvider>();
    if (player.isLiveRadio) {
      setState(() {
        _hostSession = null;
        _hostCode = null;
      });
      return;
    }
    final session = ListenTogetherCodec.snapshot(
      queue: player.queue,
      currentIndex: player.currentIndex,
      position: player.position,
      isPlaying: player.isPlaying,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      _hostSession = session;
      _hostCode = session == null ? null : ListenTogetherCodec.encode(session);
    });
  }

  Future<void> _shareHostCode() async {
    final session = _hostSession;
    final code = _hostCode;
    if (session == null || code == null) return;
    // Fresh snapshot at share time so the position is current.
    _refreshHostCode();
    final freshSession = _hostSession!;
    final freshCode = _hostCode!;
    final text = ListenTogetherCodec.shareText(freshSession, freshCode);
    try {
      await SharePlus.instance.share(
        ShareParams(text: text, title: 'Listen Together on Spotune'),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Share sheet unavailable — invite copied instead.'),
          ),
        );
      }
    }
  }

  Future<void> _copyHostCode() async {
    _refreshHostCode();
    final code = _hostCode;
    if (code == null) return;
    await Clipboard.setData(
      ClipboardData(text: ListenTogetherCodec.shareLink(code)),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Listen Together link copied.')),
      );
    }
  }

  Future<void> _pasteIntoJoin() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _joinError = 'Clipboard is empty — copy a code first.');
      return;
    }
    _joinController.text = text;
    setState(() => _joinError = null);
  }

  Future<void> _joinFromInput(String input) async {
    final ListenTogetherSession session;
    try {
      session = ListenTogetherCodec.decode(input);
    } on FormatException catch (e) {
      setState(() => _joinError = e.message);
      return;
    }
    setState(() => _joinError = null);
    final start = ListenTogetherCodec.resolveStart(
      session,
      DateTime.now().millisecondsSinceEpoch,
    );
    final song = session.queue[start.index];
    final ageSeconds =
        (DateTime.now().millisecondsSinceEpoch - session.createdAtMs) ~/ 1000;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Join Listen Together?'),
        content: Text(
          '“${song.title}” — ${song.artistText}\n'
          '${session.queue.length} songs in the queue'
          '${session.wasTrimmed ? ' (host queue trimmed to fit the code)' : ''}\n'
          'Code made ${ageSeconds < 5 ? 'just now' : '${ageSeconds}s ago'}; '
          'you will start at ${_formatMs(start.positionMs)}'
          '${start.queueEnded
              ? ' — the host queue has already finished, so you will land paused at the end'
              : session.isPlaying
              ? ''
              : ' (host is paused)'}.'
          '\n\nYour current queue will be replaced.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Join'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _joining = true);
    // Re-resolve at the moment of joining, not dialog-open time.
    final freshStart = ListenTogetherCodec.resolveStart(
      session,
      DateTime.now().millisecondsSinceEpoch,
    );
    final player = context.read<DwaniPlayerProvider>();
    await player.playCollection(
      session.queue,
      startIndex: freshStart.index,
      startPosition: Duration(milliseconds: freshStart.positionMs),
      autoPlay: session.isPlaying && !freshStart.queueEnded,
    );
    if (!mounted) return;
    setState(() => _joining = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Joined — playing “${session.queue[freshStart.index].title}” '
          'in sync with the host.',
        ),
      ),
    );
  }

  bool get _canScan =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  Future<void> _scanQr() async {
    final scanned = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const _QrScanScreen()));
    if (scanned == null || !mounted) return;
    _joinController.text = scanned;
    await _joinFromInput(scanned);
  }

  static String _formatMs(int ms) {
    final totalSeconds = ms ~/ 1000;
    final m = totalSeconds ~/ 60;
    final s = totalSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = DwaniGlassTheme.of(context);
    final player = context.watch<DwaniPlayerProvider>();
    final lan = context.watch<ListenTogetherLan>();
    final session = _hostSession;
    final code = _hostCode;
    final qrCode = session == null
        ? null
        : ListenTogetherCodec.encodeWithin(
            session,
            ListenTogetherCodec.maxQrCodeChars,
          );
    final qrTrimmed =
        session != null &&
        ListenTogetherCodec.decode(qrCode!).queue.length < session.queue.length;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text(
          'Listen Together',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: AuroraBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 176),
            children: [
              AuroraGlassCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: glass.accentPrimary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Syncs at join; host shares a new code to re-sync. '
                        'Realtime sync needs a server — Spotune has none. '
                        'On the same Wi-Fi, broadcast below re-syncs '
                        'automatically instead.',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'HOST A SESSION',
                style: theme.textTheme.labelMedium?.copyWith(
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w800,
                  color: glass.subtleText,
                ),
              ),
              const SizedBox(height: 8),
              AuroraGlassCard(
                padding: const EdgeInsets.all(16),
                child: player.isLiveRadio
                    ? const Text(
                        'Live radio has no fixed position to sync to. '
                        'Play a song first, then host.',
                      )
                    : session == null || code == null
                    ? const Text(
                        'Play something first — your queue, current song '
                        'and position become the invite.',
                      )
                    : Column(
                        children: [
                          Row(
                            children: [
                              ArtworkImage(
                                url: session.currentSong.thumbnailUrl,
                                size: 48,
                                borderRadius: 10,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      session.currentSong.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${session.currentSong.artistText} • '
                                      '${session.queue.length} songs'
                                      '${session.wasTrimmed ? ' of ${session.originalQueueLength} (trimmed to fit)' : ''}'
                                      ' • at ${_formatMs(session.positionMs)}'
                                      '${session.isPlaying ? '' : ' • paused'}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(color: glass.subtleText),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Refresh code (new position)',
                                icon: const Icon(Icons.refresh_rounded),
                                onPressed: _refreshHostCode,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: QrImageView(
                              data: ListenTogetherCodec.shareLink(qrCode!),
                              size: 196,
                              backgroundColor: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            qrTrimmed
                                ? 'QR carries the current song and the next '
                                      'few tracks (full queue is in the '
                                      'shared link).'
                                : 'Guests scan this in Spotune → Listen '
                                      'Together.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: glass.subtleText,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _shareHostCode,
                                  icon: const Icon(Icons.share_rounded),
                                  label: const Text('Share invite'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              OutlinedButton.icon(
                                onPressed: _copyHostCode,
                                icon: const Icon(Icons.copy_rounded),
                                label: const Text('Copy link'),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 20),
              Text(
                'JOIN A SESSION',
                style: theme.textTheme.labelMedium?.copyWith(
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w800,
                  color: glass.subtleText,
                ),
              ),
              const SizedBox(height: 8),
              AuroraGlassCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _joinController,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: 'Paste a Listen Together code or link…',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    if (_joinError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _joinError!,
                        style: TextStyle(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _pasteIntoJoin,
                          icon: const Icon(Icons.content_paste_rounded),
                          label: const Text('Paste'),
                        ),
                        if (_canScan) ...[
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: _scanQr,
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                            label: const Text('Scan QR'),
                          ),
                        ],
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: _joining
                              ? null
                              : () => _joinFromInput(_joinController.text),
                          icon: _joining
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.group_rounded),
                          label: const Text('Join'),
                        ),
                      ],
                    ),
                    if (!_canScan) ...[
                      const SizedBox(height: 8),
                      Text(
                        'QR scanning is available on Android/iOS; on this '
                        'device, paste the code instead.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: glass.subtleText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (ListenTogetherLan.isSupported) ...[
                const SizedBox(height: 20),
                Text(
                  'SAME WI-FI (EXPERIMENTAL)',
                  style: theme.textTheme.labelMedium?.copyWith(
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w800,
                    color: glass.subtleText,
                  ),
                ),
                const SizedBox(height: 8),
                AuroraGlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Host broadcasts on your Wi-Fi; guests who join '
                        'keep re-syncing every few seconds. Both devices '
                        'must be on the same network, and some routers '
                        'block this — if no host appears, use a code/QR.',
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Broadcast my session'),
                        subtitle: Text(
                          lan.isHosting
                              ? 'Guests on this Wi-Fi can see and join you.'
                              : 'Off — nobody can discover you.',
                        ),
                        value: lan.isHosting,
                        onChanged: (on) {
                          if (on) {
                            unawaited(lan.startHosting(player));
                          } else {
                            unawaited(lan.stopHosting());
                          }
                        },
                      ),
                      if (lan.hostError != null)
                        Text(
                          lan.hostError!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      const Divider(),
                      if (!lan.isDiscovering)
                        OutlinedButton.icon(
                          onPressed: () => unawaited(lan.startDiscovery()),
                          icon: const Icon(Icons.wifi_find_rounded),
                          label: const Text('Find hosts on this Wi-Fi'),
                        )
                      else ...[
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Listening for hosts…',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            TextButton(
                              onPressed: () => unawaited(lan.stopDiscovery()),
                              child: const Text('Stop'),
                            ),
                          ],
                        ),
                        if (lan.hosts.isEmpty)
                          Text(
                            'No hosts yet. Ask the host to turn on '
                            '“Broadcast my session” on the same Wi-Fi.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: glass.subtleText,
                            ),
                          ),
                        for (final host in lan.hosts)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.wifi_rounded),
                            title: Text(
                              host.currentTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${host.currentArtist} • ${host.address}'
                              '${lan.followingAddress == host.address ? ' • following (auto re-sync on)' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: lan.followingAddress == host.address
                                ? TextButton(
                                    onPressed: lan.stopFollowing,
                                    child: const Text('Leave'),
                                  )
                                : FilledButton(
                                    onPressed: () =>
                                        unawaited(lan.follow(host, player)),
                                    child: const Text('Join'),
                                  ),
                          ),
                      ],
                      if (lan.guestError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          lan.guestError!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Camera QR scanner. Permission denial / no camera lands on a clear
/// message with the paste path, never a dead end.
class _QrScanScreen extends StatefulWidget {
  const _QrScanScreen();

  @override
  State<_QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<_QrScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null) continue;
      if (ListenTogetherCodec.extractCode(raw) != null) {
        _handled = true;
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan host QR')),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) {
              final denied =
                  error.errorCode == MobileScannerErrorCode.permissionDenied;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.no_photography_rounded, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        denied
                            ? 'Camera permission was denied, so QR '
                                  'scanning is off. You can allow camera '
                                  'access in system settings, or go back '
                                  'and paste the code instead.'
                            : 'Camera unavailable on this device. Go back '
                                  'and paste the code instead.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Back to paste'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 32,
            child: Text(
              'Point at the host’s Listen Together QR code.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                shadows: [Shadow(blurRadius: 8, color: Colors.black)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
