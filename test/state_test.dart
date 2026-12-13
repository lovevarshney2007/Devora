import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/productivity.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/tasks.dart';

final fixedNow = DateTime(2026, 12, 13, 10, 0);

Future<ProviderContainer> makeContainer([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [
    sharedPreferencesProvider.overrideWithValue(sp),
    clockProvider.overrideWithValue(() => fixedNow),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('TasksNotifier', () {
    test('add rejects blank titles and trims', () async {
      final c = await makeContainer();
      final n = c.read(tasksProvider.notifier);
      expect(n.add('   '), isFalse);
      expect(n.add('  Write docs  '), isTrue);
      expect(c.read(tasksProvider).single.title, 'Write docs');
    });

    test('toggle sets and clears completedAt', () async {
      final c = await makeContainer();
      final n = c.read(tasksProvider.notifier)..add('A');
      final id = c.read(tasksProvider).single.id;
      n.toggle(id);
      expect(c.read(tasksProvider).single.done, isTrue);
      expect(c.read(tasksProvider).single.completedAt, fixedNow);
      n.toggle(id);
      expect(c.read(tasksProvider).single.done, isFalse);
      expect(c.read(tasksProvider).single.completedAt, isNull);
    });

    test('remove + restore puts the task back in place', () async {
      final c = await makeContainer();
      final n = c.read(tasksProvider.notifier);
      n.add('C');
      // Distinct ids: clock is fixed, so override ids by adding in sequence
      // via restore of a hand-built task.
      final first = c.read(tasksProvider).single;
      n.restore(
          Task(id: 'b', title: 'B', createdAt: fixedNow), 0);
      expect(c.read(tasksProvider).map((t) => t.title), ['B', 'C']);
      final removed = n.remove(first.id)!;
      expect(c.read(tasksProvider).map((t) => t.title), ['B']);
      n.restore(removed.$1, removed.$2);
      expect(c.read(tasksProvider).map((t) => t.title), ['B', 'C']);
    });

    test('persists across containers', () async {
      final c = await makeContainer();
      c.read(tasksProvider.notifier).add('Persist me');
      final sp = c.read(sharedPreferencesProvider);
      final c2 = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
      ]);
      addTearDown(c2.dispose);
      expect(c2.read(tasksProvider).single.title, 'Persist me');
    });

    test('corrupt storage yields empty list instead of crashing', () async {
      final c = await makeContainer({'tasks.v1': 'not json'});
      expect(c.read(tasksProvider), isEmpty);
    });

    test('filters: today includes overdue, upcoming is future only', () async {
      final c = await makeContainer();
      final n = c.read(tasksProvider.notifier);
      final today = dateOnly(fixedNow);
      n.restore(Task(id: '1', title: 'overdue', createdAt: fixedNow,
          due: today.subtract(const Duration(days: 1))), 0);
      n.restore(Task(id: '2', title: 'today', createdAt: fixedNow, due: today), 0);
      n.restore(Task(id: '3', title: 'later', createdAt: fixedNow,
          due: today.add(const Duration(days: 3))), 0);
      n.restore(Task(id: '4', title: 'undated', createdAt: fixedNow), 0);

      c.read(taskFilterProvider.notifier).state = TaskFilter.today;
      expect(c.read(filteredTasksProvider).map((t) => t.title).toSet(),
          {'overdue', 'today'});
      c.read(taskFilterProvider.notifier).state = TaskFilter.upcoming;
      expect(c.read(filteredTasksProvider).map((t) => t.title), ['later']);
      c.read(taskFilterProvider.notifier).state = TaskFilter.all;
      expect(c.read(filteredTasksProvider), hasLength(4));
      // Home "today" view: due today/overdue/undated, not future.
      expect(c.read(todayTasksProvider).map((t) => t.title).toSet(),
          {'overdue', 'today', 'undated'});
    });
  });

  group('FocusNotifier', () {
    test('counts down and records a completed session', () async {
      final c = await makeContainer();
      final n = c.read(focusProvider.notifier);
      n.setTarget(const Duration(seconds: 3));
      n.start();
      n.tick();
      expect(c.read(focusProvider).remaining, const Duration(seconds: 2));
      n.tick();
      n.tick();
      final s = c.read(focusProvider);
      expect(s.status, FocusStatus.idle);
      expect(s.sessions.single.duration, const Duration(seconds: 3));
      expect(s.remaining, const Duration(seconds: 3));
    });

    test('pause stops ticking; duration locked while active', () async {
      final c = await makeContainer();
      final n = c.read(focusProvider.notifier)..start();
      n.pause();
      final before = c.read(focusProvider).remaining;
      n.tick();
      expect(c.read(focusProvider).remaining, before);
      n.setTarget(const Duration(minutes: 45));
      expect(c.read(focusProvider).target, const Duration(minutes: 25));
      n.stop();
    });

    test('catchUp applies background time and can complete a session',
        () async {
      final c = await makeContainer();
      final n = c.read(focusProvider.notifier)
        ..setTarget(const Duration(minutes: 15))
        ..start();
      n.catchUp(const Duration(minutes: 5));
      expect(c.read(focusProvider).remaining, const Duration(minutes: 10));
      n.catchUp(const Duration(minutes: 30));
      expect(c.read(focusProvider).status, FocusStatus.idle);
      expect(c.read(focusProvider).sessions.single.duration,
          const Duration(minutes: 15));
    });

    test('stop records only meaningful partial sessions', () async {
      final c = await makeContainer();
      final n = c.read(focusProvider.notifier)..start();
      for (var i = 0; i < 30; i++) {
        n.tick();
      }
      n.stop();
      expect(c.read(focusProvider).sessions, isEmpty);
      n.start();
      for (var i = 0; i < 90; i++) {
        n.tick();
      }
      n.stop();
      expect(c.read(focusProvider).sessions.single.duration,
          const Duration(seconds: 90));
    });
  });

  group('DailySummary', () {
    test('score blends tasks (60%) and focus goal (40%)', () {
      expect(
          const DailySummary(tasksDone: 0, tasksTotal: 0, focused: Duration.zero)
              .score,
          0);
      expect(
          const DailySummary(
                  tasksDone: 2, tasksTotal: 4, focused: Duration(hours: 1))
              .score,
          50);
      expect(
          const DailySummary(
                  tasksDone: 4, tasksTotal: 4, focused: Duration(hours: 5))
              .score,
          100);
    });
  });

  test('formatters', () {
    expect(formatDuration(const Duration(minutes: 45)), '45m');
    expect(formatDuration(const Duration(minutes: 120)), '2h');
    expect(formatDuration(const Duration(minutes: 135)), '2h 15m');
    expect(formatClock(const Duration(minutes: 5, seconds: 7)), '05:07');
  });
}
