import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:devora/themes/app_theme.dart';
import 'package:devora/src/config/env.dart';
import 'package:devora/src/routes.dart';
import 'package:devora/src/services/notifications.dart';
import 'package:devora/src/services/sleep_alarm.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/sync.dart';
import 'package:devora/src/state/theme_mode.dart';
import 'package:devora/src/widgets/app_shell.dart';
import 'package:devora/src/screens/dashboard/home_screen.dart';
import 'package:devora/src/screens/dashboard/planner_screen.dart';
import 'package:devora/src/screens/dashboard/sleep_screen.dart';
import 'package:devora/src/screens/dashboard/placement_screen.dart';
import 'package:devora/src/screens/dashboard/focus_clock_screen.dart';
import 'package:devora/src/screens/dashboard/task_management_screen.dart';
import 'package:devora/src/screens/dashboard/dev_track_screen.dart';
import 'package:devora/src/screens/dashboard/insights_screen.dart';
import 'package:devora/src/screens/settings/account_screen.dart';
import 'package:devora/src/screens/settings/settings_screen.dart';
import 'package:devora/src/screens/wake/wake_screen.dart';
import 'package:devora/src/screens/goals/goals_screen.dart';
import 'package:devora/src/screens/study/study_screen.dart';
import 'package:devora/src/screens/social/friends_screen.dart';
import 'package:devora/src/screens/social/study_teams_screen.dart';
import 'package:devora/src/screens/study/material_review_screen.dart';
import 'package:devora/src/screens/quiz/quiz_screen.dart';
import 'package:devora/src/screens/screen_time/screen_time_screen.dart';
import 'package:devora/src/state/screen_time.dart';

Future<void> main() async {
  if (Env.sentryDsn.isEmpty) return _start();
  await SentryFlutter.init(
    (o) {
      o.dsn = Env.sentryDsn;
      o.environment = Env.appEnv;
      // No IPs, emails or other personal data in reports.
      o.sendDefaultPii = false;
      o.tracesSampleRate = Env.isProd ? 0.1 : 1.0;
      o.debug = Env.sentrySelfTest;
    },
    appRunner: () async {
      await _start();
      if (Env.sentrySelfTest) {
        await Sentry.captureMessage('Devora Sentry self-test',
            level: SentryLevel.info);
      }
    },
  );
}

Future<void> _start() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  NotificationService notifications = NoopNotificationService();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final local = LocalNotificationService();
    try {
      await local.init();
      notifications = local;
    } catch (e) {
      // Never block app start on notifications.
      debugPrint('Notifications unavailable: $e');
    }
  }

  final SleepAlarmService sleepAlarm =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? NativeSleepAlarmService()
          : NoopSleepAlarmService();

  SupabaseClient? supabase;
  if (Env.supabaseConfigured) {
    await Supabase.initialize(
      url: Env.supabaseUrl,
      publishableKey: Env.supabasePublishableKey,
    );
    supabase = Supabase.instance.client;
  }

  runApp(SentryWidget(child: ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      notificationServiceProvider.overrideWithValue(notifications),
      sleepAlarmServiceProvider.overrideWithValue(sleepAlarm),
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        screenTimeServiceProvider
            .overrideWithValue(NativeScreenTimeService()),
      supabaseClientProvider.overrideWithValue(supabase),
    ],
    child: const DevoraApp(),
  )));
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
        GoRoute(
          path: Routes.wake,
          builder: (context, state) => const WakeScreen(),
        ),
        GoRoute(path: Routes.admin, builder: (_, __) => const MaterialReviewScreen()),
        GoRoute(path: Routes.studyTeams, builder: (_, __) => const StudyTeamsScreen()),
        GoRoute(path: Routes.friends, builder: (_, __) => const FriendsScreen()),
        GoRoute(path: Routes.planner, builder: (_, __) => const PlannerScreen()),
        GoRoute(path: Routes.sleep, builder: (_, __) => const SleepScreen()),
        GoRoute(path: Routes.placements, builder: (_, __) => const PlacementScreen()),
        // Full-screen pages above the tab bar, with a back button.
        GoRoute(
          path: Routes.goals,
          builder: (context, state) => const GoalsScreen(),
        ),
        GoRoute(
          path: Routes.study,
          builder: (context, state) => const StudyScreen(),
        ),
        GoRoute(
          path: Routes.quiz,
          builder: (context, state) => const QuizScreen(),
        ),
        GoRoute(
          path: Routes.screenTime,
          builder: (context, state) => const ScreenTimeScreen(),
        ),
        GoRoute(
          path: Routes.settings,
          builder: (context, state) => const SettingsScreen(),
          routes: [
            GoRoute(
              path: 'account',
              builder: (context, state) => const AccountScreen(),
            ),
          ],
        ),
      ],
    );
