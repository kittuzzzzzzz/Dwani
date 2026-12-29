import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../providers/dwani_provider.dart';
import 'listen_together.dart';

/// Same-Wi-Fi Listen Together via UDP broadcast — the one form of
/// *ongoing* sync possible without a server.
///
/// The host broadcasts a fresh session snapshot every couple of
/// seconds to the local network. A guest who joins a discovered host
/// keeps listening and re-syncs whenever the host changes track,
/// pauses, or drifts more than a couple of seconds away.
///
/// Honest limits, also stated in the UI: both phones must be on the
/// same Wi-Fi, some routers block broadcast traffic, and Android/iOS
/// may require the local-network permission prompt to be accepted.
/// When nothing is discovered, the code/QR path still works.
class ListenTogetherLan extends ChangeNotifier {
  ListenTogetherLan._();
  static final ListenTogetherLan instance = ListenTogetherLan._();

  static const int port = 47654;
  static const String _packetPrefix = 'SPOTUNE-LAN1 ';
  static const Duration _broadcastEvery = Duration(seconds: 2);
  static const Duration _hostStaleAfter = Duration(seconds: 7);

  // ---- Host state ----
  RawDatagramSocket? _hostSocket;
  Timer? _hostTimer;
  DwaniPlayerProvider? _hostPlayer;
  String? hostError;

  bool get isHosting => _hostTimer != null;

  // ---- Guest state ----
  RawDatagramSocket? _guestSocket;
  StreamSubscription<RawSocketEvent>? _guestSub;
  Timer? _guestPruneTimer;
  final Map<String, LanHost> _hosts = {};
  String? guestError;

  /// Address of the host this device is following, if any. Following
  /// continues until [stopFollowing] — leaving the screen keeps sync.
  String? followingAddress;
  DwaniPlayerProvider? _guestPlayer;
  bool _applyingSync = false;

  bool get isDiscovering => _guestSocket != null;
  bool get isFollowing => followingAddress != null;
  List<LanHost> get hosts {
    final list = _hosts.values.toList()
      ..sort((a, b) => b.lastSeenMs.compareTo(a.lastSeenMs));
    return List.unmodifiable(list);
  }

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  // ================= Host =================

  Future<void> startHosting(DwaniPlayerProvider player) async {
    if (isHosting) return;
    hostError = null;
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      _hostSocket = socket;
      _hostPlayer = player;
      _broadcastOnce();
      _hostTimer = Timer.periodic(_broadcastEvery, (_) => _broadcastOnce());
      notifyListeners();
    } catch (_) {
      hostError =
          'Could not start Wi-Fi broadcast on this device/network. '
          'Share a code or QR instead.';
      await stopHosting();
      notifyListeners();
    }
  }

  void _broadcastOnce() {
    final socket = _hostSocket;
    final player = _hostPlayer;
    if (socket == null || player == null) return;
    if (player.isLiveRadio) return; // live streams have no position
    final session = ListenTogetherCodec.snapshot(
      queue: player.queue,
      currentIndex: player.currentIndex,
      position: player.position,
      isPlaying: player.isPlaying,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (session == null) return;
    final code = ListenTogetherCodec.encodeWithin(
      session,
      ListenTogetherCodec.maxLanCodeChars,
    );
    try {
      socket.send(
        utf8.encode('$_packetPrefix$code'),
        InternetAddress('255.255.255.255'),
        port,
      );
    } catch (_) {
      // A transient send failure (Wi-Fi switch etc.) is retried on
      // the next tick; surfacing it would just flap the UI.
    }
  }

  Future<void> stopHosting() async {
    _hostTimer?.cancel();
    _hostTimer = null;
    _hostSocket?.close();
    _hostSocket = null;
    _hostPlayer = null;
    notifyListeners();
  }

  // ================= Guest =================

  Future<void> startDiscovery() async {
    if (isDiscovering) return;
    guestError = null;
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      socket.broadcastEnabled = true;
      _guestSocket = socket;
      _guestSub = socket.listen(
        _onSocketEvent,
        onError: (_) {
          guestError =
              'Wi-Fi discovery stopped unexpectedly. Paste a code instead.';
          unawaited(stopDiscovery());
        },
      );
      _guestPruneTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        final cutoff =
            DateTime.now().millisecondsSinceEpoch -
            _hostStaleAfter.inMilliseconds;
        final before = _hosts.length;
        _hosts.removeWhere(
          (address, host) =>
              host.lastSeenMs < cutoff && address != followingAddress,
        );
        if (_hosts.length != before) notifyListeners();
      });
      notifyListeners();
    } catch (_) {
      guestError =
          'Could not listen for hosts on this Wi-Fi (the network or '
          'system may block it). Paste a code or scan the QR instead.';
      _guestSocket = null;
      notifyListeners();
    }
  }

  void _onSocketEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final datagram = _guestSocket?.receive();
    if (datagram == null) return;
    final ListenTogetherSession session;
    try {
      final text = utf8.decode(datagram.data);
      if (!text.startsWith(_packetPrefix)) return;
      session = ListenTogetherCodec.decode(
        text.substring(_packetPrefix.length),
      );
    } catch (_) {
      return; // not ours / damaged packet — ignore silently
    }
    final address = datagram.address.address;
    final isNew = !_hosts.containsKey(address);
    _hosts[address] = LanHost(
      address: address,
      session: session,
      lastSeenMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (isNew) notifyListeners();
    if (address == followingAddress) {
      unawaited(_applyGuestSync(session));
    }
  }

  /// Join [host] now and keep following its broadcasts.
  Future<void> follow(LanHost host, DwaniPlayerProvider player) async {
    followingAddress = host.address;
    _guestPlayer = player;
    notifyListeners();
    await _applyGuestSync(host.session, forceReload: true);
  }

  void stopFollowing() {
    followingAddress = null;
    _guestPlayer = null;
    notifyListeners();
  }

  Future<void> stopDiscovery() async {
    stopFollowing();
    _guestPruneTimer?.cancel();
    _guestPruneTimer = null;
    await _guestSub?.cancel();
    _guestSub = null;
    _guestSocket?.close();
    _guestSocket = null;
    _hosts.clear();
    notifyListeners();
  }

  Future<void> _applyGuestSync(
    ListenTogetherSession session, {
    bool forceReload = false,
  }) async {
    final player = _guestPlayer;
    if (player == null || _applyingSync) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final action = forceReload
        ? LanSyncAction.reload
        : decideLanSync(
            session: session,
            nowMs: nowMs,
            guestCurrentVideoId: player.currentSong?.videoId,
            guestPosition: player.position,
            guestIsPlaying: player.isPlaying,
            guestHasQueue: player.queue.isNotEmpty && !player.isLiveRadio,
          );
    if (action == LanSyncAction.none) return;
    final start = ListenTogetherCodec.resolveStart(session, nowMs);
    _applyingSync = true;
    try {
      if (action == LanSyncAction.reload) {
        await player.playCollection(
          session.queue,
          startIndex: start.index,
          startPosition: Duration(milliseconds: start.positionMs),
          autoPlay: session.isPlaying && !start.queueEnded,
        );
      } else {
        await player.seekTo(Duration(milliseconds: start.positionMs));
        final shouldPlay = session.isPlaying && !start.queueEnded;
        if (shouldPlay != player.isPlaying) {
          await player.togglePlayPause();
        }
      }
    } catch (_) {
      // Playback errors surface through the player's own error state.
    } finally {
      _applyingSync = false;
    }
  }
}

class LanHost {
  final String address;
  final ListenTogetherSession session;
  final int lastSeenMs;

  const LanHost({
    required this.address,
    required this.session,
    required this.lastSeenMs,
  });

  String get currentTitle => session.currentSong.title;
  String get currentArtist => session.currentSong.artistText;
}
