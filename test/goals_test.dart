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
    expect(review.firstWhere((x) => x.goal.kind == GoalKind.tasksDone).value,
        1);
    expect(
        review.firstWhere((x) => x.goal.kind == GoalKind.focusMinutes).value,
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
