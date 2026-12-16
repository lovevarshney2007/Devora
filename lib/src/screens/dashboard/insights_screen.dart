import '../../state/weekly_report.dart';
import '../../state/quiz.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/themes/app_theme.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/productivity.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/tasks.dart';
import 'package:devora/src/themes/app_colors.dart';
import 'package:devora/src/widgets/common.dart';

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final today = ref.watch(clockProvider)();
    final tasks = ref.watch(tasksProvider);
    final sessions = ref.watch(focusProvider.select((s) => s.sessions));
    final weekFocus = ref.watch(weeklyFocusProvider);
    final weekTasks = ref.watch(weeklyTasksDoneProvider);

    final weekFocusTotal = weekFocus.fold(Duration.zero, (a, b) => a + b);
    final weekTasksTotal = weekTasks.fold(0, (a, b) => a + b);
    final report = WeeklyReport(
        today, tasks, sessions, ref.watch(quizHistoryProvider).attempts);
    final avgSession = report.sessionCount == 0
        ? Duration.zero
        : report.focus ~/ report.sessionCount;
    String delta(int n) => n > 0 ? '+$n' : '$n';
    final doneCount = tasks.where((t) => t.done).length;
    final completion =
        tasks.isEmpty ? 0 : (doneCount / tasks.length * 100).round();
    final labels = lastSevenDayLabels(today);

    return Scaffold(
      appBar: AppBar(title: const Text('Insights'), actions: [
        IconButton(
            tooltip: 'Sleep analytics',
            icon: const Icon(Icons.bedtime_outlined),
            onPressed: () => context.push(Routes.sleep)),
      ]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Last 7 days'),
                Row(
                  children: [
                    Expanded(
                        child: StatTile(
                            value: formatDuration(weekFocusTotal),
                            label: 'Focus time',
                            icon: Icons.timer_outlined,
                            color: cs.primary)),
                    Expanded(
                        child: StatTile(
                            value: '$weekTasksTotal',
                            label: 'Tasks done',
                            icon: Icons.task_alt,
                            color: cs.secondary)),
                    Expanded(
                        child: StatTile(
                            value: formatDuration(avgSession),
                            label: 'Avg session',
                            icon: Icons.av_timer,
                            color: cs.primary)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Weekly performance'),
                Text('Compared with the previous 7 days',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                Text(
                    '${delta(report.focus.inMinutes - report.previousFocus.inMinutes)} min of focus  •  ${delta(report.completed - report.previousCompleted)} tasks done'),
                const Divider(height: 24),
                Text(report.answered == 0
                    ? 'Take a quiz to see your accuracy.'
                    : 'Quiz accuracy  ${(100 * report.correct / report.answered).round()}%  •  ${report.correct}/${report.answered} correct'),
                const SizedBox(height: 6),
                Text(report.weakest != null
                    ? 'Lowest accuracy in ${report.weakest}. Schedule a review in Daily planner.'
                    : report.focus < report.previousFocus
                        ? 'Try one more focus block in your next free slot.'
                        : report.completed == 0
                            ? 'Plan one small task for today.'
                            : 'Keep the momentum with a revision session.'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Focus per day'),
                WeekBarChart(
                  values: [for (final d in weekFocus) d.inMinutes.toDouble()],
                  dayLabels: labels,
                  valueLabel: (v) =>
                      formatDuration(Duration(minutes: v.round())),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Tasks completed per day'),
                WeekBarChart(
                  values: [for (final n in weekTasks) n.toDouble()],
                  dayLabels: labels,
                  valueLabel: (v) => '${v.round()} tasks',
                ),
                const SizedBox(height: 12),
                Text(
                  tasks.isEmpty
                      ? 'Add tasks to see your completion rate.'
                      : '$completion% of all tasks completed ($doneCount of ${tasks.length})',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Achievements'),
                _Achievement(
                  title: 'First step',
                  description: 'Complete your first task',
                  unlocked: doneCount >= 1,
                ),
                _Achievement(
                  title: 'Deep work',
                  description: 'Finish a 45-minute focus session',
                  unlocked: sessions
                      .any((s) => s.duration >= const Duration(minutes: 45)),
                ),
                _Achievement(
                  title: 'Week warrior',
                  description: 'Focus on 5 of the last 7 days',
                  unlocked:
                      weekFocus.where((d) => d > Duration.zero).length >= 5,
                ),
                _Achievement(
                  title: 'Productivity pro',
                  description: 'Reach a daily score of 85',
                  unlocked: ref.watch(dailySummaryProvider).score >= 85,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Achievement extends StatelessWidget {
  final String title;
  final String description;
  final bool unlocked;

  const _Achievement({
    required this.title,
    required this.description,
    required this.unlocked,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = unlocked ? AppColors.warning : cs.onSurfaceVariant;

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(AppTheme.borderRadiusMd),
        ),
        child: Icon(
          unlocked ? Icons.emoji_events : Icons.lock_outline,
          color: color,
        ),
      ),
      title: Text(title,
          style: theme.textTheme.titleMedium
              ?.copyWith(color: unlocked ? cs.onSurface : cs.onSurfaceVariant)),
      subtitle: Text(description),
      trailing:
          unlocked ? const Icon(Icons.check, color: AppColors.success) : null,
    );
  }
}
