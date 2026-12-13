import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/themes/app_theme.dart';
import 'package:devora/src/routes.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/theme_mode.dart';
import 'package:devora/src/widgets/app_shell.dart';
import 'package:devora/src/screens/dashboard/home_screen.dart';
import 'package:devora/src/screens/dashboard/focus_clock_screen.dart';
import 'package:devora/src/screens/dashboard/task_management_screen.dart';
import 'package:devora/src/screens/dashboard/dev_track_screen.dart';
import 'package:devora/src/screens/dashboard/insights_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    child: const DevoraApp(),
  ));
}

class DevoraApp extends ConsumerStatefulWidget {
  const DevoraApp({super.key});

  @override
  ConsumerState<DevoraApp> createState() => _DevoraAppState();
}

class _DevoraAppState extends ConsumerState<DevoraApp> {
  // Created per app instance so tests (and hot restarts) get a fresh router.
  late final GoRouter _router = createRouter();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Devora',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      routerConfig: _router,
    );
  }
}

GoRouter createRouter() => GoRouter(
      initialLocation: Routes.home,
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => AppShell(navigationShell: shell),
          branches: [
            for (final (path, screen) in [
              (Routes.home, const HomeScreen()),
              (Routes.tasks, const TaskManagementScreen()),
              (Routes.focus, const FocusClockScreen()),
              (Routes.devTrack, const DevTrackScreen()),
              (Routes.insights, const InsightsScreen()),
            ])
              StatefulShellBranch(routes: [
                GoRoute(path: path, builder: (context, state) => screen),
              ]),
          ],
        ),
      ],
    );
