import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/dwani_provider.dart';
import '../services/app_update_service.dart';
import '../services/home_widget_service.dart';
import '../services/playback_guard.dart';
import '../widgets/app_update_sheet.dart';
import '../widgets/liquid_glass_nav_bar.dart';
import '../widgets/mini_player.dart';
import '../widgets/queue_sheet.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'search_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _selectedIndex = 0;

  static const List<Widget> _pages = [
    HomeScreen(),
    SearchScreen(),
    LibraryScreen(),
  ];

  static const List<LiquidGlassNavItem> _navItems = [
    LiquidGlassNavItem(
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      label: 'Home',
    ),
    LiquidGlassNavItem(
      icon: Icons.search_rounded,
      selectedIcon: Icons.search_rounded,
      label: 'Search',
    ),
    LiquidGlassNavItem(
      icon: Icons.library_music_outlined,
      selectedIcon: Icons.library_music_rounded,
      label: 'Library',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppUpdateService.instance.onOpenUpdateSheetRequested = () {
      if (!mounted) return;
      unawaited(showAppUpdateSheet(context));
    };
    HomeWidgetService.instance.onOpenQueueRequested = () async {
      if (!mounted) return;
      _showQueueSheet();
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkForAppUpdateOnLaunch());
      unawaited(_consumeWidgetQueueRequest());
    });
  }

  Future<void> _checkForAppUpdateOnLaunch() async {
    final updater = AppUpdateService.instance;
    if (await updater.consumePendingOpenUpdateSheet()) {
      if (!mounted) return;
      await showAppUpdateSheet(context);
      return;
    }
    final res = await updater.checkForUpdates(manual: false);
    if (!mounted) return;
    if (res.updateAvailable && !res.skippedByUser && res.release != null) {
      await showStartupUpdateDialog(context, res.release!);
    }
  }

  Future<void> _consumeWidgetQueueRequest() async {
    if (await HomeWidgetService.instance.consumePendingOpenQueue()) {
      if (mounted) _showQueueSheet();
    }
  }

  void _showQueueSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        expand: false,
        builder: (_, scrollController) =>
            QueueSheetContent(scrollController: scrollController),
      ),
    );
  }

  @override
  void dispose() {
    AppUpdateService.instance.onOpenUpdateSheetRequested = null;
    HomeWidgetService.instance.onOpenQueueRequested = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(AppUpdateService.instance.refreshInstallPermissionStatus());
    }
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (!isMobile) return;
    if (state == AppLifecycleState.paused) {
      final settings = context.read<DwaniSettingsProvider>();
      if (!settings.backgroundPlayEnabled) {
        final player = context.read<DwaniPlayerProvider>();
        unawaited(player.pauseIfPlaying(
          reason: PlaybackPauseReason.backgroundDisabled,
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final liquidGlassActive = context.select<DwaniSettingsProvider, bool>(
      (s) => s.isLiquidGlassActive,
    );

    return Scaffold(
      body: Stack(
        children: [
          IndexedStack(
            index: _selectedIndex,
            children: _pages,
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const MiniPlayer(),
                  LiquidGlassNavBar(
                    selectedIndex: _selectedIndex,
                    items: _navItems,
                    liquidGlassActive: liquidGlassActive,
                    onDestinationSelected: (idx) =>
                        setState(() => _selectedIndex = idx),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
