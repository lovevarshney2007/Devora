import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/src/state/tasks.dart';
import 'package:devora/src/widgets/common.dart';
import 'package:devora/src/widgets/task_tile.dart';

class TaskManagementScreen extends ConsumerWidget {
  const TaskManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final filter = ref.watch(taskFilterProvider);
    final visible = ref.watch(filteredTasksProvider);
    // Open tasks in plan order: by day, timed blocks by start time, then
    // anytime tasks for that day; undated tasks last.
    final open = visible.where((t) => !t.done).toList()..sort(comparePlanOrder);
    final done = visible.where((t) => t.done).toList();
    final allTasks = ref.watch(tasksProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Tasks'), actions: [
        IconButton(tooltip: 'Daily planner', icon: const Icon(Icons.event_available_outlined),
          onPressed: () => context.push(Routes.planner)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAddTaskSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('New task'),
      ),
      body: ListView(
        // Bottom padding keeps the last task clear of the FAB.
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Text(
            '${allTasks.where((t) => t.done).length} of ${allTasks.length} tasks completed',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          SegmentedButton<TaskFilter>(
            segments: [
              for (final f in TaskFilter.values)
                ButtonSegment(value: f, label: Text(f.label)),
            ],
            selected: {filter},
            showSelectedIcon: false,
            onSelectionChanged: (s) =>
                ref.read(taskFilterProvider.notifier).state = s.first,
          ),
          const SizedBox(height: 16),
          if (visible.isEmpty)
            EmptyState(
              icon: Icons.inbox_outlined,
              title: switch (filter) {
                TaskFilter.all => 'No tasks yet',
                TaskFilter.today => 'Nothing due today',
                TaskFilter.upcoming => 'Nothing upcoming',
              },
              message: 'Tap “New task” to add one.',
            )
          else ...[
            if (open.isNotEmpty) ...[
              SectionHeader('To do · ${open.length}'),
              for (final t in open) TaskTile(task: t),
            ],
            if (done.isNotEmpty) ...[
              const SizedBox(height: 16),
              SectionHeader('Completed · ${done.length}'),
              for (final t in done) TaskTile(task: t),
            ],
            const SizedBox(height: 8),
            Text(
              'Swipe a task left to delete it.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
