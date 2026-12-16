import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devora/themes/app_theme.dart';
import 'package:devora/src/routes.dart';
import 'package:devora/src/screens/goals/goals_screen.dart';
import 'package:devora/src/screens/study/study_screen.dart' show examCountdown;
import 'package:devora/src/state/study.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/productivity.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/tasks.dart';
import 'package:devora/src/state/theme_mode.dart';
import 'package:devora/src/widgets/common.dart';
import 'package:devora/src/widgets/task_tile.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static String greeting(DateTime now) {
    final h = now.hour;
    if (h < 5) return 'Working late';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final now = ref.watch(clockProvider)();

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatDate(now),
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            Text(greeting(now), style: theme.textTheme.headlineMedium),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(theme.brightness == Brightness.dark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined),
            tooltip: theme.brightness == Brightness.dark
                ? 'Switch to light theme'
                : 'Switch to dark theme',
            onPressed: () => ref
                .read(themeModeProvider.notifier)
                .toggle(theme.brightness),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => context.push(Routes.settings),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: const [
          _ScoreCard(),
          SizedBox(height: 24),
          _QuickActions(),
          SizedBox(height: 24),
          _TodayTasks(),
          SizedBox(height: 24),
          SectionHeader('Weekly goals'),
          GoalsSummaryCard(),
          SizedBox(height: 24),
          SectionHeader('Tools'),
          _Tools(),
          SizedBox(height: 24),
          _WeeklyFocus(),
        ],
      ),
    );
  }
}

class _ScoreCard extends ConsumerWidget {
  const _ScoreCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final summary = ref.watch(dailySummaryProvider);
    final score = summary.score;

    final subtitle = summary.tasksTotal == 0
        ? 'No tasks for today yet'
        : '${summary.tasksDone} of ${summary.tasksTotal} tasks done';

    return SectionCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Daily productivity',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: '$score',
                      style: theme.textTheme.displayLarge
                          ?.copyWith(fontSize: 40, color: cs.onSurface),
                    ),
                    TextSpan(
                      text: ' / 100',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ]),
                ),
                const SizedBox(height: 4),
                Text(
                  '$subtitle • ${formatDuration(summary.focused)} focused',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Semantics(
            label: 'Productivity score $score percent',
            excludeSemantics: true,
            child: SizedBox.square(
              dimension: 72,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: score / 100,
                    strokeWidth: 7,
                    strokeCap: StrokeCap.round,
                    backgroundColor: cs.primary.withValues(alpha: 0.12),
                  ),
                  Center(
                    child: Text('$score%', style: theme.textTheme.labelLarge),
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

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        _ActionCard(
          icon: Icons.play_arrow_rounded,
          label: 'Start focus',
          color: cs.primary,
          onTap: () => context.go(Routes.focus),
        ),
        const SizedBox(width: 12),
        _ActionCard(
          icon: Icons.add_task,
          label: 'New task',
          color: cs.secondary,
          onTap: () => showAddTaskSheet(context),
        ),
      ],
    );
  }
}

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.borderRadiusMd);
    return Expanded(
      child: Material(
        color: color.withValues(alpha: 0.12),
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            child: Column(
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayTasks extends ConsumerWidget {
  const _TodayTasks();

  static const _previewCount = 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(todayTasksProvider);
    final now = ref.watch(clockProvider)();
    // Timed blocks first in time order, then anytime tasks, then done ones,
    // so the preview reads as the day's plan.
    final open = tasks.where((t) => !t.done).toList()
      ..sort((a, b) {
        if (a.isScheduled != b.isScheduled) return a.isScheduled ? -1 : 1;
        if (a.isScheduled) return a.startAt!.compareTo(b.startAt!);
        return 0;
      });
    final sorted = [...open, ...tasks.where((t) => t.done)];
    final preview = sorted.take(_previewCount).toList();
    final current = open.where((t) =>
        t.isScheduled && !t.startAt!.isAfter(now) && t.endAt!.isAfter(now));
    final upcoming =
        open.where((t) => t.isScheduled && t.startAt!.isAfter(now));
    final spotlight = current.isNotEmpty
        ? (label: 'Now', task: current.first)
        : upcoming.isNotEmpty
            ? (label: 'Next', task: upcoming.first)
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          "Today's plan",
          trailing: TextButton(
            onPressed: () {
              ref.read(taskFilterProvider.notifier).state = TaskFilter.today;
              context.go(Routes.tasks);
            },
            child: const Text('View all'),
          ),
        ),
        if (spotlight != null)
          _Spotlight(label: spotlight.label, task: spotlight.task),
        if (preview.isEmpty)
          SectionCard(
            child: EmptyState(
              icon: Icons.task_alt,
              title: 'Nothing planned for today',
              message: 'Add a task to start building your score.',
              action: FilledButton.tonalIcon(
                onPressed: () => showAddTaskSheet(context),
                icon: const Icon(Icons.add),
                label: const Text('Add task'),
              ),
            ),
          )
        else
          for (final t in preview) TaskTile(task: t, dismissible: false),
        if (sorted.length > _previewCount)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '+${sorted.length - _previewCount} more',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// "Now" / "Next" card for the time-blocked task in progress or coming up.
class _Spotlight extends StatelessWidget {
  final String label;
  final Task task;

  const _Spotlight({required this.label, required this.task});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isNow = label == 'Now';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isNow ? cs.primaryContainer : cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppTheme.borderRadiusLg),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.borderRadiusLg),
          onTap: () => showEditTaskSheet(context, task),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(isNow ? Icons.play_circle_fill : Icons.schedule,
                    color: isNow ? cs.onPrimaryContainer : cs.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: theme.textTheme.labelMedium?.copyWith(
                              color: isNow
                                  ? cs.onPrimaryContainer
                                  : cs.onSurfaceVariant)),
                      Text(task.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                              color: isNow ? cs.onPrimaryContainer : null)),
                      Text(formatBlock(context, task),
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: isNow
                                  ? cs.onPrimaryContainer
                                  : cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (isNow)
                  IconButton.filledTonal(
                    tooltip: 'Start focus',
                    icon: const Icon(Icons.timer_outlined),
                    onPressed: () => context.go(Routes.focus),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WeeklyFocus extends ConsumerWidget {
  const _WeeklyFocus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = ref.watch(weeklyFocusProvider);
    final today = ref.watch(clockProvider)();
    final total = week.fold(Duration.zero, (a, b) => a + b);
    final tasksDone = ref.watch(weeklyTasksDoneProvider).fold(0, (a, b) => a + b);
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('This week'),
        SectionCard(
          child: Column(
            children: [
              WeekBarChart(
                values: [for (final d in week) d.inMinutes.toDouble()],
                dayLabels: lastSevenDayLabels(today),
                valueLabel: (v) => formatDuration(Duration(minutes: v.round())),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      value: formatDuration(total),
                      label: 'Focus time',
                      color: cs.primary,
                    ),
                  ),
                  Expanded(
                    child: StatTile(
                      value: '$tasksDone',
                      label: 'Tasks done',
                      color: cs.secondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Tools extends ConsumerWidget {
  const _Tools();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exams = ref.watch(upcomingExamsProvider);
    final now = ref.watch(clockProvider)();
    final studySubtitle = exams.isEmpty
        ? 'Sheets, subjects, attendance, playlists'
        : '${exams.first.name}: ${examCountdown(exams.first.examAt!, now)}';
    final tools = [
      (Icons.event_available_outlined, 'Daily planner', 'Fit tasks into free time', Routes.planner),
      (Icons.work_outline, 'Placements', 'Applications, rounds and offers', Routes.placements),
      (Icons.bedtime_outlined, 'Sleep analytics', 'Weekly estimates and sleep history', Routes.sleep),
      (Icons.menu_book_outlined, 'Study', studySubtitle, Routes.study),
      (Icons.people_outline, 'Friends', 'Compare focus time with friends', Routes.friends),
      (Icons.auto_awesome_outlined, 'AI quiz',
          'Quiz yourself on any topic', Routes.quiz),
      (Icons.flag_outlined, 'Goals & level', 'Weekly targets, XP, review',
          Routes.goals),
      (Icons.hourglass_bottom, 'Screen time',
          'Time per app, distracting apps', Routes.screenTime),
    ];
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final (i, (icon, title, subtitle, route)) in tools.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 72),
          ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(subtitle,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(route),
          ),
        ],
      ]),
    );
  }
}
