import '../state/adaptive.dart';
import '../state/strict_focus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devora/src/state/dev_track.dart';
import 'package:devora/src/routes.dart';
import 'package:devora/src/services/sleep_alarm.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/goals.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/sleep_alarm.dart';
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
  late final SleepAlarmService _sleepAlarm;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(strictAccessProvider);
        ref.read(adaptiveProvider.notifier).catchUp();
      },
      onShow: () {
        // The timer is wall-clock based; refresh it at once on return, and
        // pick up changes made on other devices.
        ref.read(focusProvider.notifier).tick();
        ref.read(syncServiceProvider).syncAll();
        ref.read(devTrackProvider.notifier).refresh(onlyIfStale: true);
        _checkWakeAlarm();
      },
    );
    // LeetCode only reports totals: remember the count at the start of each
    // week so weekly "solved" goals can be measured.
    ref.listenManual(
      devTrackProvider.select((s) => s.leetcode.data?.solved),
      (_, solved) {
        if (solved != null) {
          ref
              .read(goalsProvider.notifier)
              .recordLeetcode(ref.read(clockProvider)(), solved);
        }
      },
      fireImmediately: true,
    );
    _sleepAlarm = ref.read(sleepAlarmServiceProvider)
      ..onOpenWake = _checkWakeAlarm;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(adaptiveProvider.notifier).catchUp();
      // Re-apply saved settings so schedules survive app updates.
      ref.read(sleepAlarmProvider.notifier).resync();
      _checkWakeAlarm();
    });
  }

  /// Opens the wake-up screen while the auto wake alarm is ringing.
  Future<void> _checkWakeAlarm() async {
    final status = await _sleepAlarm.status();
    if (!mounted) return;
    ref.invalidate(sleepAlarmStatusProvider);
    if (!status.ringing) return;
    final router = GoRouter.of(context);
    if (router.routerDelegate.currentConfiguration.uri.path != Routes.wake) {
      router.push(Routes.wake);
    }
  }

  @override
  void dispose() {
    _sleepAlarm.onOpenWake = null;
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(strictBridgeProvider);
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
