import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/src/screens/goals/goals_screen.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/goals.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/tasks.dart';

// Wednesday noon.
final _now = DateTime(2026, 12, 16, 12);

Future<ProviderContainer> _container(
    [Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [
    sharedPreferencesProvider.overrideWithValue(p),
    clockProvider.overrideWithValue(() => _now),
  ]);
  addTearDown(c.dispose);
  return c;
}

Task _doneTask(String id, DateTime at) =>
    Task(id: id, title: id, createdAt: at, done: true, completedAt: at);

void main() {
  test('weekStart is Monday midnight', () {
    expect(weekStart(_now), DateTime(2026, 12, 14));
    expect(weekStart(DateTime(2026, 12, 14)), DateTime(2026, 12, 14));
    expect(weekStart(DateTime(2026, 12, 20, 23, 59)), DateTime(2026, 12, 14));
  });

  test('XP levels: 100 * n² per level', () {
    expect(const XpSummary(0).level, 1);
    expect(const XpSummary(99).level, 1);
    expect(const XpSummary(100).level, 2);
    expect(const XpSummary(400).level, 3);
    expect(const XpSummary(250).levelProgress, closeTo(0.5, 1e-9));
  });

  test('goals persist, update and remove', () async {
    final c = await _container();
    final n = c.read(goalsProvider.notifier);
    await n.setGoal(GoalKind.tasksDone, 10);
    await n.setGoal(GoalKind.focusMinutes, 300);
    await n.setGoal(GoalKind.tasksDone, 12);
    expect(c.read(goalsProvider).map((g) => (g.kind, g.target)),
        [(GoalKind.tasksDone, 12), (GoalKind.focusMinutes, 300)]);
    await n.remove(GoalKind.focusMinutes);

    final prefs = c.read(sharedPreferencesProvider);
    final c2 = ProviderContainer(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
    ]);
    addTearDown(c2.dispose);
    expect(c2.read(goalsProvider).single.target, 12);
  });

  test('corrupt goal data is ignored', () async {
    final c = await _container({
      'goals.v1': jsonEncode([
        {'kind': 'nope', 'target': 3},
        {'kind': 'tasksDone', 'target': -1},
        {'kind': 'tasksDone', 'target': 4},
      ])
    });
    expect(c.read(goalsProvider).single.target, 4);
  });

  test('progress counts only this week and reports pace', () async {
    final c = await _container();
    c.read(tasksProvider.notifier).replaceAll([
      _doneTask('a', DateTime(2026, 12, 14, 9)), // Monday: this week
      _doneTask('b', DateTime(2026, 12, 16, 8)), // today
      _doneTask('c', DateTime(2026, 12, 13, 20)), // last Sunday
    ]);
    c.read(focusProvider.notifier).replaceSessions([
      FocusSession(
          endedAt: DateTime(2026, 12, 15, 10),
          duration: const Duration(minutes: 50)),
      FocusSession(
          endedAt: DateTime(2026, 12, 10, 10),
          duration: const Duration(minutes: 30)),
    ]);
    await c.read(goalsProvider.notifier).setGoal(GoalKind.tasksDone, 14);
    await c.read(goalsProvider.notifier).setGoal(GoalKind.focusMinutes, 60);

    final p = c.read(goalProgressProvider);
    final tasks = p.firstWhere((x) => x.goal.kind == GoalKind.tasksDone);
    final focus = p.firstWhere((x) => x.goal.kind == GoalKind.focusMinutes);
    expect(tasks.value, 2);
    // 2.5 of 7 days gone → 5 expected of 14.
    expect(tasks.expected, 5);
    expect(tasks.paceDelta, -3);
    expect(focus.value, 50);
    expect(focus.done, isFalse);

    final review = c.read(lastWeekReviewProvider);
    expect(
        review.firstWhere((x) => x.goal.kind == GoalKind.tasksDone).value, 1);
    expect(review.firstWhere((x) => x.goal.kind == GoalKind.focusMinutes).value,
        30);
  });

  test('LeetCode baseline is recorded once per week', () async {
    final c = await _container();
    final n = c.read(goalsProvider.notifier);
    await n.recordLeetcode(_now, 360);
    await n.recordLeetcode(_now, 364); // later fetch, same week: ignored
    expect(n.leetcodeBaseline(weekStart(_now)), 360);
    expect(n.leetcodeBaseline(DateTime(2026, 12, 7)), isNull);
  });

  test('streak counts consecutive active days', () async {
    final c = await _container();
    c.read(tasksProvider.notifier).replaceAll([
      _doneTask('a', DateTime(2026, 12, 15, 9)),
      _doneTask('b', DateTime(2026, 12, 14, 9)),
      _doneTask('c', DateTime(2026, 12, 12, 9)), // gap on the 13th
    ]);
    // Nothing yet today: the streak still counts up to yesterday.
    expect(c.read(activityStreakProvider), 2);
  });

  group('computeStreak', () {
    DateTime day(int d) => DateTime(2026, 11, d);
    Set<DateTime> range(int from, int to) =>
        {for (var d = from; d <= to; d++) day(d)};

    test('a gap without freezes ends the streak', () {
      final s = computeStreak({...range(1, 3), ...range(5, 6)}, day(6));
      expect(s.current, 2);
      expect(s.best, 3);
      expect(s.freezes, 0);
    });

    test('7 active days earn a freeze that covers a missed day', () {
      final s = computeStreak({...range(1, 7), ...range(9, 10)}, day(10));
      expect(s.current, 9);
      expect(s.frozenDays, 1);
      expect(s.freezes, 0);
    });

    test('stock is capped at 2 and two missed days in a row break it', () {
      final long = computeStreak(range(1, 21), day(21));
      expect(long.freezes, 2);
      final saved = computeStreak({...range(1, 21), day(24)}, day(24));
      expect(saved.current, 22);
      expect(saved.frozenDays, 2);
      final broken = computeStreak({...range(1, 21), day(25)}, day(25));
      expect(broken.current, 1);
      expect(broken.best, 21);
    });

    test('today without activity does not use a freeze', () {
      final s = computeStreak(range(1, 7), day(8));
      expect(s.current, 7);
      expect(s.freezes, 1);
      expect(s.frozenDays, 0);
    });

    test('no activity gives an empty streak', () {
      expect(computeStreak({}, day(8)).current, 0);
    });
  });

  test('badges come from tasks done', () async {
    final c = await _container();
    expect(
        c.read(achievementsProvider).firstWhere((a) => a.id == 'task_1').earned,
        isFalse);
    c.read(tasksProvider.notifier).replaceAll([_doneTask('a', _now)]);
    final first =
        c.read(achievementsProvider).firstWhere((a) => a.id == 'task_1');
    expect(first.earned, isTrue);
    final hundred =
        c.read(achievementsProvider).firstWhere((a) => a.id == 'task_100');
    expect(hundred.progress, closeTo(0.01, 1e-9));
  });

  testWidgets('add a goal from the empty screen and edit it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        clockProvider.overrideWithValue(() => _now),
      ],
      child: const MaterialApp(home: GoalsScreen()),
    ));
    expect(find.text('No goals yet'), findsOneWidget);
    expect(find.text('Level 1'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Add goal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Focus time'));
    await tester.pumpAndSettle();
    // Focus goals are entered in hours.
    expect(find.text('hours'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Enter a number above 0'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('0m of 5h'), findsOneWidget);
    expect(prefs.getString('goals.v1'), contains('300'));

    await tester.tap(find.widgetWithText(GoalRow, 'Focus time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('No goals yet'), findsOneWidget);
  });
}
