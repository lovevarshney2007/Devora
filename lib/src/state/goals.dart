import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dev_track.dart';
import 'focus.dart';
import 'quiz.dart';
import 'storage.dart';
import 'tasks.dart';

/// What a weekly goal counts.
enum GoalKind {
  focusMinutes('Focus time', 'min'),
  tasksDone('Tasks done', 'tasks'),
  leetcodeSolved('LeetCode solved', 'problems'),
  githubContributions('GitHub contributions', 'contributions');

  final String label;
  final String unit;
  const GoalKind(this.label, this.unit);

  /// Sensible starting target when the user adds this goal.
  int get defaultTarget => switch (this) {
        GoalKind.focusMinutes => 600,
        GoalKind.tasksDone => 15,
        GoalKind.leetcodeSolved => 7,
        GoalKind.githubContributions => 20,
      };
}

class Goal {
  final GoalKind kind;
  final int target;

  const Goal(this.kind, this.target);

  Map<String, dynamic> toJson() => {'kind': kind.name, 'target': target};

  static Goal? fromJson(Map<String, dynamic> j) {
    final kind = GoalKind.values.where((k) => k.name == j['kind']).firstOrNull;
    final target = j['target'];
    if (kind == null || target is! int || target <= 0) return null;
    return Goal(kind, target);
  }
}

/// Monday 00:00 of the week containing [d].
DateTime weekStart(DateTime d) {
  final day = dateOnly(d);
  return DateTime(day.year, day.month, day.day - (day.weekday - 1));
}

/// One goal per kind, kept in prefs. Also remembers the LeetCode solved
/// count at the start of each week, because LeetCode only gives totals.
class GoalsNotifier extends Notifier<List<Goal>> {
  static const _key = 'goals.v1';
  static const _baselineKey = 'goals.leetcodeBaseline.v1';

  @override
  List<Goal> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          if (Goal.fromJson(j as Map<String, dynamic>) case final g?) g,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _save() => ref
      .read(sharedPreferencesProvider)
      .setString(_key, jsonEncode([for (final g in state) g.toJson()]));

  /// Adds the goal, or changes its target if that kind already exists.
  Future<void> setGoal(GoalKind kind, int target) async {
    final g = Goal(kind, math.max(1, target));
    final i = state.indexWhere((x) => x.kind == kind);
    state =
        i < 0 ? [...state, g] : [for (final x in state) x.kind == kind ? g : x];
    await _save();
  }

  Future<void> remove(GoalKind kind) async {
    state = [
      for (final g in state)
        if (g.kind != kind) g
    ];
    await _save();
  }

  /// Solved count recorded for the week starting [week], if any.
  int? leetcodeBaseline(DateTime week) {
    final map = _baselines();
    return map[_weekKey(week)];
  }

  /// Records [solved] as this week's starting point the first time the
  /// week sees LeetCode data. Keeps the last few weeks only.
  Future<void> recordLeetcode(DateTime now, int solved) async {
    final map = _baselines();
    final key = _weekKey(weekStart(now));
    if (map.containsKey(key)) return;
    map[key] = solved;
    final keys = map.keys.toList()..sort();
    for (final k in keys.take(math.max(0, keys.length - 8))) {
      map.remove(k);
    }
    await ref
        .read(sharedPreferencesProvider)
        .setString(_baselineKey, jsonEncode(map));
    ref.invalidateSelf();
  }

  Map<String, int> _baselines() {
    final raw = ref.read(sharedPreferencesProvider).getString(_baselineKey);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, v as int));
    } catch (_) {
      return {};
    }
  }

  static String _weekKey(DateTime week) =>
      '${week.year}-${week.month.toString().padLeft(2, '0')}-'
      '${week.day.toString().padLeft(2, '0')}';
}

final goalsProvider =
    NotifierProvider<GoalsNotifier, List<Goal>>(GoalsNotifier.new);

class GoalProgress {
  final Goal goal;
  final int value;

  /// How far into the week we are, 0–1 (1 for past weeks).
  final double weekFraction;

  /// False when the source isn't connected, so progress can't be counted.
  final bool available;

  const GoalProgress({
    required this.goal,
    required this.value,
    required this.weekFraction,
    this.available = true,
  });

  double get ratio => (value / goal.target).clamp(0.0, 1.0);
  bool get done => value >= goal.target;

  /// Value expected by now at an even pace.
  int get expected => (goal.target * weekFraction).ceil();

  /// Positive = ahead of pace, negative = behind.
  int get paceDelta => value - expected;
}

/// Counts each goal kind for the week starting [week].
int goalValue(Ref ref, GoalKind kind, DateTime week) {
  final end = DateTime(week.year, week.month, week.day + 7);
  bool inWeek(DateTime d) => !d.isBefore(week) && d.isBefore(end);
  switch (kind) {
    case GoalKind.focusMinutes:
      return ref
          .watch(focusProvider.select((s) => s.sessions))
          .where((s) => inWeek(s.endedAt))
          .fold(0, (a, s) => a + s.duration.inMinutes);
    case GoalKind.tasksDone:
      return ref
          .watch(tasksProvider)
          .where(
              (t) => t.done && t.completedAt != null && inWeek(t.completedAt!))
          .length;
    case GoalKind.githubContributions:
      final days = ref.watch(devTrackProvider).github.data?.days ?? const {};
      return days.entries
          .where((e) => inWeek(e.key))
          .fold(0, (a, e) => a + e.value);
    case GoalKind.leetcodeSolved:
      final solved = ref.watch(devTrackProvider).leetcode.data?.solved;
      final base = ref.watch(goalsProvider.notifier).leetcodeBaseline(week);
      if (solved == null || base == null) return 0;
      return math.max(0, solved - base);
  }
}

bool _available(Ref ref, GoalKind kind) {
  final dev = ref.watch(devTrackProvider);
  return switch (kind) {
    GoalKind.githubContributions => dev.github.data != null,
    GoalKind.leetcodeSolved => dev.leetcode.data != null,
    _ => true,
  };
}

List<GoalProgress> _progressFor(Ref ref, DateTime week, double fraction) => [
      for (final g in ref.watch(goalsProvider))
        GoalProgress(
          goal: g,
          value: goalValue(ref, g.kind, week),
          weekFraction: fraction,
          available: _available(ref, g.kind),
        ),
    ];

/// This week's progress for each goal.
final goalProgressProvider = Provider<List<GoalProgress>>((ref) {
  final now = ref.watch(clockProvider)();
  final week = weekStart(now);
  final fraction = now.difference(week).inMinutes / (7 * 24 * 60);
  return _progressFor(ref, week, fraction.clamp(0.0, 1.0));
});

/// Last week's final numbers, for the weekly review.
final lastWeekReviewProvider = Provider<List<GoalProgress>>((ref) {
  final week = weekStart(ref.watch(clockProvider)());
  final last = DateTime(week.year, week.month, week.day - 7);
  return _progressFor(ref, last, 1);
});

/// Lifetime XP and level from everything the app knows about.
class XpSummary {
  final int xp;
  const XpSummary(this.xp);

  /// Level n needs 100 * n² XP in total: 0, 100, 400, 900, …
  int get level => math.sqrt(xp / 100).floor() + 1;
  int get levelStartXp => 100 * (level - 1) * (level - 1);
  int get nextLevelXp => 100 * level * level;
  double get levelProgress =>
      (xp - levelStartXp) / (nextLevelXp - levelStartXp);
}

/// 10 XP per task done, 1 per focus minute, 15 per LeetCode problem solved,
/// 2 per GitHub contribution in the past year.
final xpProvider = Provider<XpSummary>((ref) {
  final tasks = ref.watch(tasksProvider).where((t) => t.done).length;
  final focus = ref
      .watch(focusProvider.select((s) => s.sessions))
      .fold(0, (a, s) => a + s.duration.inMinutes);
  final dev = ref.watch(devTrackProvider);
  final lc = dev.leetcode.data?.solved ?? 0;
  final gh = dev.github.data?.total ?? 0;
  return XpSummary(tasks * 10 + focus + lc * 15 + gh * 2);
});

/// Days with any activity: a task done, a focus session, or coding.
final activeDaysProvider = Provider<Set<DateTime>>((ref) {
  final active = <DateTime>{
    for (final t in ref.watch(tasksProvider))
      if (t.done && t.completedAt != null) dateOnly(t.completedAt!),
    for (final s in ref.watch(focusProvider.select((s) => s.sessions)))
      dateOnly(s.endedAt),
  };
  final dev = ref.watch(devTrackProvider);
  for (final days in [dev.github.data?.days, dev.leetcode.data?.days]) {
    days?.forEach((d, n) {
      if (n > 0) active.add(dateOnly(d));
    });
  }
  return active;
});

class StreakInfo {
  /// Active days in the current streak (frozen days are not counted).
  final int current;

  /// Longest streak in the period looked at.
  final int best;

  /// Freezes in stock, ready to cover a missed day.
  final int freezes;

  /// Missed days covered by a freeze in the current streak.
  final int frozenDays;

  const StreakInfo({
    this.current = 0,
    this.best = 0,
    this.freezes = 0,
    this.frozenDays = 0,
  });
}

/// Walks the days from the oldest activity (at most [lookbackDays] ago) to
/// [today]. Every [earnEvery] active days in a streak earn a freeze (at most
/// [maxFreezes] in stock); a missed day uses one, otherwise the streak ends.
/// Today never breaks a streak because it is not over yet. Nothing is
/// stored, so the result is the same however late GitHub/LeetCode load.
StreakInfo computeStreak(
  Set<DateTime> active,
  DateTime today, {
  int earnEvery = 7,
  int maxFreezes = 2,
  int lookbackDays = 365,
}) {
  today = dateOnly(today);
  final from = DateTime(today.year, today.month, today.day - lookbackDays);
  final days = active
      .map(dateOnly)
      .where((d) => !d.isBefore(from) && !d.isAfter(today))
      .toSet();
  if (days.isEmpty) return const StreakInfo();
  var d = days.reduce((a, b) => a.isBefore(b) ? a : b);
  var current = 0, best = 0, freezes = 0, frozen = 0, sinceEarn = 0;
  while (!d.isAfter(today)) {
    if (days.contains(d)) {
      current++;
      if (current > best) best = current;
      if (++sinceEarn == earnEvery) {
        sinceEarn = 0;
        if (freezes < maxFreezes) freezes++;
      }
    } else if (d != today) {
      if (current > 0 && freezes > 0) {
        freezes--;
        frozen++;
      } else {
        current = 0;
        frozen = 0;
        sinceEarn = 0;
      }
    }
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return StreakInfo(
      current: current, best: best, freezes: freezes, frozenDays: frozen);
}

final streakProvider = Provider<StreakInfo>((ref) =>
    computeStreak(ref.watch(activeDaysProvider), ref.watch(clockProvider)()));

/// Current streak in days.
final activityStreakProvider =
    Provider<int>((ref) => ref.watch(streakProvider).current);

/// A badge earned once [current] reaches [target].
class Achievement {
  final String id;
  final String title;
  final String detail;
  final int current;
  final int target;

  const Achievement(
      this.id, this.title, this.detail, this.current, this.target);

  bool get earned => current >= target;
  double get progress => (current / target).clamp(0.0, 1.0);
}

final achievementsProvider = Provider<List<Achievement>>((ref) {
  final tasks = ref.watch(tasksProvider).where((t) => t.done).length;
  final focusMin = ref
      .watch(focusProvider.select((s) => s.sessions))
      .fold(0, (a, s) => a + s.duration.inMinutes);
  final best = ref.watch(streakProvider).best;
  final dev = ref.watch(devTrackProvider);
  final lc = dev.leetcode.data?.solved ?? 0;
  final gh = dev.github.data?.total ?? 0;
  final level = ref.watch(xpProvider).level;
  final perfect = ref
      .watch(quizHistoryProvider)
      .attempts
      .where((a) => a.total >= 5 && a.score == a.total)
      .length;
  return [
    Achievement('task_1', 'First step', 'Finish a task', tasks, 1),
    Achievement('task_100', 'Finisher', 'Finish 100 tasks', tasks, 100),
    Achievement(
        'focus_10h', 'Deep work', '10 hours of focus', focusMin ~/ 60, 10),
    Achievement(
        'focus_100h', 'Monk mode', '100 hours of focus', focusMin ~/ 60, 100),
    Achievement('streak_7', 'One week', 'A 7 day streak', best, 7),
    Achievement('streak_30', 'Unstoppable', 'A 30 day streak', best, 30),
    Achievement('lc_100', 'Problem solver', '100 LeetCode problems', lc, 100),
    Achievement('lc_500', 'Grinder', '500 LeetCode problems', lc, 500),
    Achievement(
        'gh_365', 'Shipper', '365 GitHub contributions in a year', gh, 365),
    Achievement(
        'quiz_full', 'Full marks', 'All right in a quiz of 5+', perfect, 1),
    Achievement('level_10', 'Level 10', 'Reach level 10', level, 10),
  ];
});
