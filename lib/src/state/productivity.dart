import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'focus.dart';
import 'storage.dart';
import 'tasks.dart';

/// Daily focus goal used for the productivity score.
const dailyFocusGoal = Duration(hours: 2);

class DailySummary {
  final int tasksDone;
  final int tasksTotal;
  final Duration focused;

  const DailySummary({
    required this.tasksDone,
    required this.tasksTotal,
    required this.focused,
  });

  /// 0–100: 60% task completion + 40% progress toward the focus goal.
  int get score {
    final taskPart = tasksTotal == 0 ? 0.0 : tasksDone / tasksTotal;
    final focusPart =
        (focused.inSeconds / dailyFocusGoal.inSeconds).clamp(0.0, 1.0);
    return ((taskPart * 0.6 + focusPart * 0.4) * 100).round();
  }
}

final dailySummaryProvider = Provider<DailySummary>((ref) {
  final today = ref.watch(todayTasksProvider);
  final week = ref.watch(weeklyFocusProvider);
  return DailySummary(
    tasksDone: today.where((t) => t.done).length,
    tasksTotal: today.length,
    focused: week.last,
  );
});

/// Number of tasks completed on each of the last 7 days, oldest first.
final weeklyTasksDoneProvider = Provider<List<int>>((ref) {
  final tasks = ref.watch(tasksProvider);
  final today = dateOnly(ref.watch(clockProvider)());
  return List.generate(7, (i) {
    final day = today.subtract(Duration(days: 6 - i));
    return tasks
        .where((t) =>
            t.done && t.completedAt != null && dateOnly(t.completedAt!) == day)
        .length;
  });
});
