import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devora/src/state/dev_track.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/sync.dart';

/// Bottom-navigation shell shared by all top-level screens.
class AppShell extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const AppShell({super.key, required this.navigationShell});

  static const destinations = [
    NavigationDestination(
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.checklist_outlined),
      selectedIcon: Icon(Icons.checklist),
      label: 'Tasks',
    ),
    NavigationDestination(
      icon: Icon(Icons.timer_outlined),
      selectedIcon: Icon(Icons.timer),
      label: 'Focus',
    ),
    NavigationDestination(
      icon: Icon(Icons.code_outlined),
      selectedIcon: Icon(Icons.code),
      label: 'Dev',
    ),
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights),
      label: 'Insights',
    ),
  ];

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onShow: () {
        // The timer is wall-clock based; refresh it at once on return, and
        // pick up changes made on other devices.
        ref.read(focusProvider.notifier).tick();
        ref.read(syncServiceProvider).syncAll();
        ref.read(devTrackProvider.notifier).refresh(onlyIfStale: true);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sync whenever someone signs in (including a restored session at start).
    ref.listen(authUserProvider, (prev, next) {
      final before = prev?.valueOrNull?.id;
      final now = next.valueOrNull?.id;
      if (now != null && now != before) {
        ref.read(syncServiceProvider).syncAll();
      }
    });
    final shell = widget.navigationShell;
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        destinations: AppShell.destinations,
        onDestinationSelected: (i) => shell.goBranch(
          i,
          // Tapping the active tab returns to its root.
          initialLocation: i == shell.currentIndex,
        ),
      ),
    );
  }
}
