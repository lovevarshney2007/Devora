import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devora/src/routes.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/goals.dart';
import 'package:devora/src/widgets/common.dart';

String formatGoalValue(GoalKind kind, int v) =>
    kind == GoalKind.focusMinutes ? formatDuration(Duration(minutes: v)) : '$v';

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(goalsProvider);
    final progress = ref.watch(goalProgressProvider);
    final review = ref.watch(lastWeekReviewProvider);
    final badges = ref.watch(achievementsProvider);
    final missing =
        GoalKind.values.where((k) => !goals.any((g) => g.kind == k)).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Goals')),
      floatingActionButton: missing.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _addGoal(context, ref, missing),
              icon: const Icon(Icons.add),
              label: const Text('Add goal'),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          const LevelCard(),
          const SizedBox(height: 24),
          const SectionHeader('This week'),
          if (progress.isEmpty)
            SectionCard(
              child: EmptyState(
                icon: Icons.flag_outlined,
                title: 'No goals yet',
                message:
                    'Set weekly targets for focus time, tasks, LeetCode or '
                    'GitHub and see if you are on pace.',
                action: FilledButton.icon(
                  onPressed: () => _addGoal(context, ref, missing),
                  icon: const Icon(Icons.add),
                  label: const Text('Add goal'),
                ),
              ),
            )
          else
            SectionCard(
              child: Column(children: [
                for (final (i, p) in progress.indexed) ...[
                  if (i > 0) const Divider(height: 24),
                  GoalRow(
                    progress: p,
                    onTap: () => _editGoal(context, ref, p.goal),
                  ),
                ],
              ]),
            ),
          if (review.isNotEmpty) ...[
            const SizedBox(height: 24),
            const SectionHeader('Last week'),
            _WeeklyReview(review: review),
          ],
          const SizedBox(height: 24),
          SectionHeader('Badges',
              trailing: Text(
                  '${badges.where((b) => b.earned).length} of ${badges.length}')),
          _Badges(badges: badges),
        ],
      ),
    );
  }

  Future<void> _addGoal(
      BuildContext context, WidgetRef ref, List<GoalKind> kinds) async {
    final kind = await showModalBottomSheet<GoalKind>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('What do you want to track?')),
            for (final k in kinds)
              ListTile(
                leading: Icon(goalIcon(k)),
                title: Text(k.label),
                subtitle: Text('Weekly target in ${k.unit}'),
                onTap: () => Navigator.pop(context, k),
              ),
          ],
        ),
      ),
    );
    if (kind == null || !context.mounted) return;
    await _editGoal(context, ref, Goal(kind, kind.defaultTarget), isNew: true);
  }

  Future<void> _editGoal(BuildContext context, WidgetRef ref, Goal goal,
      {bool isNew = false}) async {
    final result = await showDialog<_EditResult>(
      context: context,
      builder: (_) => _TargetDialog(goal: goal, isNew: isNew),
    );
    if (result == null) return;
    final n = ref.read(goalsProvider.notifier);
    if (result.remove) {
      await n.remove(goal.kind);
    } else {
      await n.setGoal(goal.kind, result.target);
    }
  }
}

IconData goalIcon(GoalKind k) => switch (k) {
      GoalKind.focusMinutes => Icons.timer_outlined,
      GoalKind.tasksDone => Icons.task_alt,
      GoalKind.leetcodeSolved => Icons.code,
      GoalKind.githubContributions => Icons.commit,
    };

class _EditResult {
  final int target;
  final bool remove;
  const _EditResult(this.target, {this.remove = false});
}

class _TargetDialog extends StatefulWidget {
  final Goal goal;
  final bool isNew;
  const _TargetDialog({required this.goal, required this.isNew});

  @override
  State<_TargetDialog> createState() => _TargetDialogState();
}

class _TargetDialogState extends State<_TargetDialog> {
  late final bool _hours = widget.goal.kind == GoalKind.focusMinutes;
  late final _ctrl = TextEditingController(
      text: _hours ? _trim(widget.goal.target / 60) : '${widget.goal.target}');
  String? _error;

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final v = double.tryParse(_ctrl.text.trim());
    final target = v == null ? 0 : (_hours ? v * 60 : v).round();
    if (target <= 0) {
      setState(() => _error = 'Enter a number above 0');
      return;
    }
    Navigator.pop(context, _EditResult(target));
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.goal.kind;
    return AlertDialog(
      title: Text(kind.label),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(
          labelText: 'Weekly target',
          suffixText: _hours ? 'hours' : kind.unit,
          errorText: _error,
          helperText: kind == GoalKind.leetcodeSolved
              ? 'Counted from your solved total at the start of the week'
              : null,
          helperMaxLines: 2,
        ),
        onChanged: (_) => setState(() => _error = null),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        if (!widget.isNew)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, const _EditResult(0, remove: true)),
            child: const Text('Remove'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// Progress ring with the value inside.
class GoalRing extends StatelessWidget {
  final double ratio;
  final Color color;
  final Widget child;
  final double size;

  const GoalRing({
    super.key,
    required this.ratio,
    required this.color,
    required this.child,
    this.size = 52,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Stack(alignment: Alignment.center, children: [
        SizedBox.expand(
          child: CircularProgressIndicator(
            value: ratio,
            strokeWidth: 5,
            strokeCap: StrokeCap.round,
            color: color,
            backgroundColor: color.withValues(alpha: 0.15),
          ),
        ),
        child,
      ]),
    );
  }
}

class GoalRow extends StatelessWidget {
  final GoalProgress progress;
  final VoidCallback? onTap;

  const GoalRow({super.key, required this.progress, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final p = progress;
    final kind = p.goal.kind;

    final String status;
    final Color statusColor;
    if (!p.available) {
      status = kind == GoalKind.leetcodeSolved
          ? 'Connect LeetCode in Dev Track'
          : 'Connect GitHub in Dev Track';
      statusColor = cs.onSurfaceVariant;
    } else if (p.done) {
      status = 'Goal reached';
      statusColor = Colors.green.shade600;
    } else if (p.paceDelta >= 0) {
      status = 'On pace';
      statusColor = Colors.green.shade600;
    } else {
      status = '${formatGoalValue(kind, -p.paceDelta)} behind pace';
      statusColor = cs.error;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Row(children: [
        GoalRing(
          ratio: p.available ? p.ratio : 0,
          color: p.done ? Colors.green.shade600 : cs.primary,
          child: Icon(goalIcon(kind), size: 20, color: cs.onSurfaceVariant),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(kind.label, style: theme.textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(
                '${formatGoalValue(kind, p.value)} of '
                '${formatGoalValue(kind, p.goal.target)}',
                style: theme.textTheme.bodyMedium,
              ),
              Text(status,
                  style:
                      theme.textTheme.bodySmall?.copyWith(color: statusColor)),
            ],
          ),
        ),
        if (onTap != null)
          Icon(Icons.edit_outlined, size: 18, color: cs.onSurfaceVariant),
      ]),
    );
  }
}

class LevelCard extends ConsumerWidget {
  const LevelCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final xp = ref.watch(xpProvider);
    final info = ref.watch(streakProvider);
    final streak = info.current;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('Level ${xp.level}',
                  style: theme.textTheme.headlineMedium),
            ),
            Icon(Icons.local_fire_department,
                color: streak > 0 ? Colors.deepOrange : cs.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(streak == 1 ? '1 day streak' : '$streak day streak',
                style: theme.textTheme.titleSmall),
          ]),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
                value: xp.levelProgress.clamp(0.0, 1.0), minHeight: 8),
          ),
          const SizedBox(height: 6),
          Text(
            '${xp.xp} XP • ${xp.nextLevelXp - xp.xp} XP to level '
            '${xp.level + 1}',
            style:
                theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const Divider(height: 24),
          Row(children: [
            Icon(Icons.ac_unit,
                size: 20,
                color:
                    info.freezes > 0 ? Colors.lightBlue : cs.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                info.freezes == 1
                    ? '1 streak freeze ready'
                    : '${info.freezes} streak freezes ready',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text('Best ${info.best} days', style: theme.textTheme.bodySmall),
          ]),
          const SizedBox(height: 4),
          Text(
            info.frozenDays > 0
                ? 'A freeze saved your streak on ${info.frozenDays == 1 ? '1 missed day' : '${info.frozenDays} missed days'}. '
                    'Earn 1 for every 7 active days (up to 2).'
                : 'A freeze covers a missed day. Earn 1 for every 7 active '
                    'days (up to 2).',
            style:
                theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

IconData _badgeIcon(String id) => switch (id.split('_').first) {
      'task' => Icons.task_alt,
      'focus' => Icons.timer_outlined,
      'streak' => Icons.local_fire_department,
      'lc' => Icons.code,
      'gh' => Icons.commit,
      'quiz' => Icons.quiz_outlined,
      _ => Icons.military_tech_outlined,
    };

class _Badges extends StatelessWidget {
  final List<Achievement> badges;
  const _Badges({required this.badges});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SectionCard(
      child: Column(children: [
        for (final (i, b) in badges.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          Row(children: [
            CircleAvatar(
              radius: 20,
              backgroundColor:
                  b.earned ? cs.primaryContainer : cs.surfaceContainerHighest,
              child: Icon(_badgeIcon(b.id),
                  size: 20,
                  color:
                      b.earned ? cs.onPrimaryContainer : cs.onSurfaceVariant),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(b.title, style: theme.textTheme.titleSmall),
                  Text(b.detail,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant)),
                  if (!b.earned) ...[
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                          value: b.progress, minHeight: 4),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            b.earned
                ? Icon(Icons.check_circle, color: Colors.green.shade600)
                : Text('${b.current} / ${b.target}',
                    style: theme.textTheme.bodySmall),
          ]),
        ],
      ]),
    );
  }
}

class _WeeklyReview extends StatelessWidget {
  final List<GoalProgress> review;
  const _WeeklyReview({required this.review});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hit = review.where((p) => p.done).length;
    final headline = hit == review.length
        ? 'You hit every goal last week.'
        : hit == 0
            ? 'No goals reached last week. Try a smaller target this week.'
            : 'You hit $hit of ${review.length} goals last week.';
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(headline, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final p in review)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Icon(
                  p.done ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 20,
                  color: p.done
                      ? Colors.green.shade600
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(p.goal.kind.label)),
                Text(
                  '${formatGoalValue(p.goal.kind, p.value)} / '
                  '${formatGoalValue(p.goal.kind, p.goal.target)}',
                  style: theme.textTheme.bodyMedium,
                ),
              ]),
            ),
        ],
      ),
    );
  }
}

/// Compact goals card for Home / Dev Track. [kinds] limits which goals show.
class GoalsSummaryCard extends ConsumerWidget {
  final Set<GoalKind>? kinds;
  const GoalsSummaryCard({super.key, this.kinds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final all = ref.watch(goalProgressProvider);
    final shown =
        kinds == null ? all : all.where((p) => kinds!.contains(p.goal.kind));
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(Routes.goals),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: shown.isEmpty
              ? Row(children: [
                  Icon(Icons.flag_outlined, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('Set a weekly goal and track your pace'),
                  ),
                  const Icon(Icons.chevron_right),
                ])
              : Column(children: [
                  for (final (i, p) in shown.indexed) ...[
                    if (i > 0) const SizedBox(height: 12),
                    GoalRow(progress: p),
                  ],
                ]),
        ),
      ),
    );
  }
}
