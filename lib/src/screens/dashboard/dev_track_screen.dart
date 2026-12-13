import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/themes/app_theme.dart';
import 'package:devora/src/screens/goals/goals_screen.dart';
import 'package:devora/src/state/goals.dart';
import 'package:devora/src/services/dev_stats.dart';
import 'package:devora/src/state/dev_track.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/themes/app_colors.dart';
import 'package:devora/src/widgets/common.dart';

/// Live GitHub contributions and LeetCode progress for the user's public
/// profiles.
class DevTrackScreen extends ConsumerStatefulWidget {
  const DevTrackScreen({super.key});

  @override
  ConsumerState<DevTrackScreen> createState() => _DevTrackScreenState();
}

class _DevTrackScreenState extends ConsumerState<DevTrackScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
        () => ref.read(devTrackProvider.notifier).refresh(onlyIfStale: true));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(devTrackProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dev Track'),
        actions: [
          if (s.anyConnected)
            IconButton(
              tooltip: 'Edit profiles',
              icon: const Icon(Icons.manage_accounts_outlined),
              onPressed: () => showProfilesSheet(context),
            ),
        ],
      ),
      body: !s.anyConnected
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SectionCard(
                  child: EmptyState(
                    icon: Icons.code,
                    title: 'Track your coding',
                    message: 'Add your GitHub and LeetCode usernames to see '
                        'streaks, solved problems and daily activity.',
                    action: FilledButton.icon(
                      onPressed: () => showProfilesSheet(context),
                      icon: const Icon(Icons.link),
                      label: const Text('Connect profiles'),
                    ),
                  ),
                ),
              ],
            )
          : RefreshIndicator(
              onRefresh: () => ref.read(devTrackProvider.notifier).refresh(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  const _WeekSummary(),
                  const SizedBox(height: 24),
                  const SectionHeader('Weekly coding goals'),
                  const GoalsSummaryCard(kinds: {
                    GoalKind.leetcodeSolved,
                    GoalKind.githubContributions,
                  }),
                  const SizedBox(height: 24),
                  if (s.leetcode.connected) ...[
                    _LeetcodeCard(state: s.leetcode),
                    const SizedBox(height: 16),
                  ] else ...[
                    _ConnectHint(
                        label: 'Add your LeetCode username',
                        onTap: () => showProfilesSheet(context)),
                    const SizedBox(height: 16),
                  ],
                  if (s.github.connected)
                    _GithubCard(state: s.github)
                  else
                    _ConnectHint(
                        label: 'Add your GitHub username',
                        onTap: () => showProfilesSheet(context)),
                ],
              ),
            ),
    );
  }
}

class _ConnectHint extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _ConnectHint({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.add),
        label: Text(label),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      );
}

class _WeekSummary extends ConsumerWidget {
  const _WeekSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(devTrackProvider);
    final today = ref.watch(clockProvider)();
    final week = ref.watch(weeklyCodingProvider);
    final cs = Theme.of(context).colorScheme;

    // A day counts if either source had activity.
    final combined = <DateTime, int>{};
    for (final d in [s.github.data?.days, s.leetcode.data?.days]) {
      d?.forEach((k, v) => combined[k] = (combined[k] ?? 0) + v);
    }
    final streak = currentStreak(combined, today);
    final activeDays = week.where((v) => v > 0).length;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('This week'),
          Row(
            children: [
              Expanded(
                child: StatTile(
                  value: '$streak',
                  label: 'day streak',
                  icon: Icons.local_fire_department_outlined,
                  color: AppColors.warning,
                ),
              ),
              Expanded(
                child: StatTile(
                  value: '$activeDays/7',
                  label: 'active days',
                  icon: Icons.event_available_outlined,
                  color: cs.primary,
                ),
              ),
              Expanded(
                child: StatTile(
                  value: '${week.fold(0, (a, b) => a + b)}',
                  label: 'contributions\n+ submissions',
                  icon: Icons.bolt_outlined,
                  color: cs.secondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          WeekBarChart(
            values: [for (final v in week) v.toDouble()],
            dayLabels: lastSevenDayLabels(today),
            valueLabel: (v) => '${v.round()}',
          ),
        ],
      ),
    );
  }
}

/// Header row + loading bar + error banner shared by both source cards.
class _SourceFrame extends ConsumerWidget {
  final String title;
  final String username;
  final IconData icon;
  final SourceState state;
  final Widget? child;

  const _SourceFrame({
    required this.title,
    required this.username,
    required this.icon,
    required this.state,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final now = ref.watch(clockProvider)();
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: title, style: theme.textTheme.titleMedium),
                    TextSpan(
                        text: '  @$username',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (state.fetchedAt != null && !state.loading)
                Text(_ago(now, state.fetchedAt!),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 8),
          if (state.loading)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: LinearProgressIndicator(),
            ),
          if (state.error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(
                color: cs.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppTheme.borderRadiusMd),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: cs.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                      child:
                          Text(state.error!, style: theme.textTheme.bodySmall)),
                  TextButton(
                    onPressed: () =>
                        ref.read(devTrackProvider.notifier).refresh(),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          if (child != null) child!,
        ],
      ),
    );
  }
}

String _ago(DateTime now, DateTime at) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes}m ago';
  if (d.inDays < 1) return '${d.inHours}h ago';
  return '${d.inDays}d ago';
}

class _LeetcodeCard extends ConsumerWidget {
  final SourceState<LeetcodeStats> state;
  const _LeetcodeCard({required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = state.data;
    final today = ref.watch(clockProvider)();
    final theme = Theme.of(context);
    return _SourceFrame(
      title: 'LeetCode',
      username: state.username!,
      icon: Icons.terminal,
      state: state,
      child: data == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${data.solved}', style: theme.textTheme.displaySmall),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('solved',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    )),
                    const SizedBox(width: 8),
                    _StreakChip(days: currentStreak(data.days, today)),
                  ],
                ),
                const SizedBox(height: 12),
                _DifficultyBar(
                    label: 'Easy',
                    solved: data.easy,
                    total: data.totalEasy,
                    color: AppColors.success),
                const SizedBox(height: 10),
                _DifficultyBar(
                    label: 'Medium',
                    solved: data.medium,
                    total: data.totalMedium,
                    color: AppColors.warning),
                const SizedBox(height: 10),
                _DifficultyBar(
                    label: 'Hard',
                    solved: data.hard,
                    total: data.totalHard,
                    color: theme.colorScheme.error),
                const SizedBox(height: 16),
                ActivityHeatmap(
                    days: data.days, today: today, unit: 'submission'),
              ],
            ),
    );
  }
}

class _GithubCard extends ConsumerWidget {
  final SourceState<GithubStats> state;
  const _GithubCard({required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = state.data;
    final today = ref.watch(clockProvider)();
    final theme = Theme.of(context);
    return _SourceFrame(
      title: 'GitHub',
      username: state.username!,
      icon: Icons.commit,
      state: state,
      child: data == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${data.total}', style: theme.textTheme.displaySmall),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('contributions in the last year',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    )),
                    const SizedBox(width: 8),
                    _StreakChip(days: currentStreak(data.days, today)),
                  ],
                ),
                const SizedBox(height: 16),
                ActivityHeatmap(
                    days: data.days, today: today, unit: 'contribution'),
              ],
            ),
    );
  }
}

class _StreakChip extends StatelessWidget {
  final int days;
  const _StreakChip({required this.days});

  @override
  Widget build(BuildContext context) {
    final active = days > 0;
    final color = active
        ? AppColors.warning
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: '$days day streak',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.local_fire_department, color: color, size: 20),
          const SizedBox(width: 2),
          Text('$days',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _DifficultyBar extends StatelessWidget {
  final String label;
  final int solved;
  final int total;
  final Color color;

  const _DifficultyBar({
    required this.label,
    required this.solved,
    required this.total,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final frac = total == 0 ? 0.0 : (solved / total).clamp(0.0, 1.0);
    return Semantics(
      label: '$label: $solved of $total solved',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: theme.textTheme.labelLarge)),
              Text(total == 0 ? '$solved' : '$solved / $total',
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 8,
              color: color,
              backgroundColor: color.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }
}

/// GitHub-style grid: one column per week (Mon–Sun), newest on the right,
/// as many weeks as fit the width.
class ActivityHeatmap extends StatelessWidget {
  final DayCounts days;
  final DateTime today;
  final String unit;

  const ActivityHeatmap({
    super.key,
    required this.days,
    required this.today,
    required this.unit,
  });

  static const _cell = 12.0;
  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = dateOnly(today);
    return LayoutBuilder(builder: (context, c) {
      final weeks = math.max(1, ((c.maxWidth + _gap) / (_cell + _gap)).floor());
      // Monday of the oldest visible week.
      final thisMonday = DateTime(t.year, t.month, t.day - (t.weekday - 1));
      final start = DateTime(
          thisMonday.year, thisMonday.month, thisMonday.day - 7 * (weeks - 1));
      var max = 0;
      var total = 0;
      var active = 0;
      for (var i = 0; i < weeks * 7; i++) {
        final d = DateTime(start.year, start.month, start.day + i);
        if (d.isAfter(t)) break;
        final v = days[d] ?? 0;
        max = math.max(max, v);
        total += v;
        if (v > 0) active++;
      }
      Color colorFor(int v) {
        if (v <= 0) return cs.surfaceContainerHighest;
        final level = max <= 1 ? 4 : (1 + (3 * (v - 1) / (max - 1))).round();
        return cs.primary.withValues(alpha: 0.25 + 0.1875 * (level - 1));
      }

      return Semantics(
        label: '$total ${unit}s on $active days in the last $weeks weeks',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var w = 0; w < weeks; w++)
                  Column(
                    children: [
                      for (var dow = 0; dow < 7; dow++)
                        Builder(builder: (_) {
                          final d = DateTime(
                              start.year, start.month, start.day + w * 7 + dow);
                          final future = d.isAfter(t);
                          return Container(
                            width: _cell,
                            height: _cell,
                            margin: EdgeInsets.only(bottom: dow < 6 ? _gap : 0),
                            decoration: BoxDecoration(
                              color: future
                                  ? Colors.transparent
                                  : colorFor(days[d] ?? 0),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          );
                        }),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '$active active days in the last $weeks weeks',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    });
  }
}

/// Bottom sheet to set or clear the GitHub and LeetCode usernames.
Future<void> showProfilesSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ProfilesSheet(),
    );

class _ProfilesSheet extends ConsumerStatefulWidget {
  const _ProfilesSheet();

  @override
  ConsumerState<_ProfilesSheet> createState() => _ProfilesSheetState();
}

class _ProfilesSheetState extends ConsumerState<_ProfilesSheet> {
  late final TextEditingController _gh;
  late final TextEditingController _lc;
  String? _ghError;
  String? _lcError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(devTrackProvider);
    _gh = TextEditingController(text: s.github.username ?? '');
    _lc = TextEditingController(text: s.leetcode.username ?? '');
  }

  @override
  void dispose() {
    _gh.dispose();
    _lc.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final n = ref.read(devTrackProvider.notifier);
    final s = ref.read(devTrackProvider);
    setState(() {
      _saving = true;
      _ghError = null;
      _lcError = null;
    });
    // Only refetch what changed.
    final gh = DevTrackNotifier.cleanUsername(_gh.text);
    final lc = DevTrackNotifier.cleanUsername(_lc.text);
    final results = await Future.wait([
      gh == s.github.username
          ? Future.value(null)
          : n.setUsername(DevSource.github, gh),
      lc == s.leetcode.username
          ? Future.value(null)
          : n.setUsername(DevSource.leetcode, lc),
    ]);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _ghError = results[0];
      _lcError = results[1];
    });
    if (results.every((e) => e == null)) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    InputDecoration deco(String label, String hint, String? error) =>
        InputDecoration(
          labelText: label,
          hintText: hint,
          errorText: error,
          border: const OutlineInputBorder(),
        );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Coding profiles', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Public profile data only. No password or token needed. '
            'Leave a field empty to disconnect it.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _lc,
            onChanged: (_) {
              if (_lcError != null) setState(() => _lcError = null);
            },
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: deco('LeetCode username', 'e.g. john_doe', _lcError),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _gh,
            onChanged: (_) {
              if (_ghError != null) setState(() => _ghError = null);
            },
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            decoration: deco('GitHub username', 'e.g. octocat', _ghError),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: _saving
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5))
                : const Text('Save'),
          ),
        ],
      ),
    );
  }
}
