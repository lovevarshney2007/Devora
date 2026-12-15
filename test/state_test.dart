import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/src/services/notifications.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/productivity.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/study_reminder.dart';
import 'package:devora/src/state/sync.dart';
import 'package:devora/src/state/tasks.dart';

final fixedNow = DateTime(2026, 12, 13, 10, 0);

/// Test harness with a controllable clock and a recording notifier.
class Harness {
  final ProviderContainer c;
  final NoopNotificationService notifications;
  final SharedPreferences prefs;
  DateTime now;

  Harness(this.c, this.notifications, this.prefs, this.now);

  void advance(Duration d) => now = now.add(d);

  /// A second app launch on the same storage and clock.
  Harness relaunch() {
    late Harness h;
    final c2 = ProviderContainer(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      clockProvider.overrideWithValue(() => h.now),
      notificationServiceProvider.overrideWithValue(notifications),
    ]);
    addTearDown(c2.dispose);
    h = Harness(c2, notifications, prefs, now);
    return h;
  }
}

Future<Harness> makeHarness([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
  final sp = await SharedPreferences.getInstance();
  final notes = NoopNotificationService();
  late Harness h;
  final c = ProviderContainer(overrides: [
    sharedPreferencesProvider.overrideWithValue(sp),
    clockProvider.overrideWithValue(() => h.now),
    notificationServiceProvider.overrideWithValue(notes),
  ]);
  addTearDown(c.dispose);
  h = Harness(c, notes, sp, fixedNow);
  return h;
}

Task t(String id, {DateTime? updated, bool done = false}) => Task(
      id: id,
      title: id,
      createdAt: fixedNow,
      updatedAt: updated ?? fixedNow,
      done: done,
    );

void main() {
  group('TasksNotifier', () {
    test('add rejects blank titles and trims', () async {
      final h = await makeHarness();
      final n = h.c.read(tasksProvider.notifier);
      expect(n.add('   '), isFalse);
      expect(n.add('  Write docs  '), isTrue);
      expect(h.c.read(tasksProvider).single.title, 'Write docs');
    });

    test('toggle sets and clears completedAt and bumps updatedAt', () async {
      final h = await makeHarness();
      h.c.read(tasksProvider.notifier).add('A');
      final id = h.c.read(tasksProvider).single.id;
      h.advance(const Duration(minutes: 5));
      h.c.read(tasksProvider.notifier).toggle(id);
      final done = h.c.read(tasksProvider).single;
      expect(done.done, isTrue);
      expect(done.completedAt, h.now);
      expect(done.updatedAt, h.now);
      h.c.read(tasksProvider.notifier).toggle(id);
      expect(h.c.read(tasksProvider).single.completedAt, isNull);
    });

    test('remove + restore puts the task back and tracks tombstones', () async {
      final h = await makeHarness();
      final n = h.c.read(tasksProvider.notifier);
      n.restore(t('b'), 0);
      n.restore(t('c'), 1);
      final removed = n.remove('c')!;
      expect(h.c.read(tasksProvider).map((x) => x.id), ['b']);
      expect(n.tombstones().keys, ['c']);
      n.restore(removed.$1, removed.$2);
      expect(h.c.read(tasksProvider).map((x) => x.id), ['b', 'c']);
      expect(n.tombstones(), isEmpty);
    });

    test('persists across launches (including reminders)', () async {
      final h = await makeHarness();
      final at = fixedNow.add(const Duration(hours: 2));
      h.c.read(tasksProvider.notifier).add('Persist me', remindAt: at);
      final h2 = h.relaunch();
      final task = h2.c.read(tasksProvider).single;
      expect(task.title, 'Persist me');
      expect(task.remindAt, at);
    });

    test('corrupt storage yields empty list instead of crashing', () async {
      final h = await makeHarness({'tasks.v1': 'not json'});
      expect(h.c.read(tasksProvider), isEmpty);
    });

    test('filters: today includes overdue, upcoming is future only', () async {
      final h = await makeHarness();
      final n = h.c.read(tasksProvider.notifier);
      final today = dateOnly(fixedNow);
      Task due(String id, DateTime? d) =>
          Task(id: id, title: id, createdAt: fixedNow, due: d);
      n.restore(due('overdue', today.subtract(const Duration(days: 1))), 0);
      n.restore(due('today', today), 0);
      n.restore(due('later', today.add(const Duration(days: 3))), 0);
      n.restore(due('undated', null), 0);

      h.c.read(taskFilterProvider.notifier).state = TaskFilter.today;
      expect(h.c.read(filteredTasksProvider).map((x) => x.id).toSet(),
          {'overdue', 'today'});
      h.c.read(taskFilterProvider.notifier).state = TaskFilter.upcoming;
      expect(h.c.read(filteredTasksProvider).map((x) => x.id), ['later']);
      expect(h.c.read(todayTasksProvider).map((x) => x.id).toSet(),
          {'overdue', 'today', 'undated'});
    });
  });

  group('Task reminders', () {
    test('future reminder is scheduled; completing or deleting cancels it',
        () async {
      final h = await makeHarness();
      final at = fixedNow.add(const Duration(hours: 1));
      h.c.read(tasksProvider.notifier).add('Call mentor', remindAt: at);
      await Future<void>.delayed(Duration.zero); // permission future
      final id = h.c.read(tasksProvider).single.id;
      expect(h.notifications.scheduled[taskReminderId(id)], at);

      h.c.read(tasksProvider.notifier).toggle(id);
      expect(h.notifications.scheduled, isEmpty);
      h.c.read(tasksProvider.notifier).toggle(id);
      expect(h.notifications.scheduled[taskReminderId(id)], at);

      h.c.read(tasksProvider.notifier).remove(id);
      expect(h.notifications.scheduled, isEmpty);
    });

    test('reminder ids are stable and avoid fixed ids', () {
      expect(taskReminderId('123'), taskReminderId('123'));
      expect(taskReminderId('123'), isNot(taskReminderId('124')));
      expect(taskReminderId('x'), greaterThanOrEqualTo(1000));
    });
  });

  group('FocusNotifier (wall clock)', () {
    test('counts down from the clock and records a completed session',
        () async {
      final h = await makeHarness();
      final n = h.c.read(focusProvider.notifier)
        ..setTarget(const Duration(minutes: 15))
        ..start();
      h.advance(const Duration(minutes: 5));
      n.tick();
      expect(h.c.read(focusProvider).remaining, const Duration(minutes: 10));
      h.advance(const Duration(minutes: 10));
      n.tick();
      final s = h.c.read(focusProvider);
      expect(s.status, FocusStatus.idle);
      expect(s.sessions.single.duration, const Duration(minutes: 15));
    });

    test('start schedules the done notification; pause cancels it', () async {
      final h = await makeHarness();
      final n = h.c.read(focusProvider.notifier)..start();
      await Future<void>.delayed(Duration.zero);
      expect(h.notifications.scheduled[NotificationIds.focusDone],
          fixedNow.add(const Duration(minutes: 25)));
      n.pause();
      expect(h.notifications.scheduled, isEmpty);
    });

    test('pause after expiry records the session exactly once', () async {
      final h = await makeHarness();
      final n = h.c.read(focusProvider.notifier)..start();
      h.advance(const Duration(minutes: 26));
      n.pause();
      n.tick();
      final state = h.c.read(focusProvider);
      expect(state.status, FocusStatus.idle);
      expect(state.sessions.single.endedAt, fixedNow.add(state.target));
    });

    test('pause before permission resolves keeps notification canceled', () async {
      final h = await makeHarness();
      h.c.read(focusProvider.notifier)
        ..start()
        ..pause();
      await Future<void>.delayed(Duration.zero);
      expect(h.notifications.scheduled, isEmpty);
    });

    test('pause freezes remaining time; duration locked while active',
        () async {
      final h = await makeHarness();
      final n = h.c.read(focusProvider.notifier)..start();
      h.advance(const Duration(minutes: 1));
      n.pause();
      h.advance(const Duration(minutes: 10));
      n.tick();
      expect(h.c.read(focusProvider).remaining, const Duration(minutes: 24));
      n.setTarget(const Duration(minutes: 45));
      expect(h.c.read(focusProvider).target, const Duration(minutes: 25));
    });

    test('survives an app kill: still running after relaunch', () async {
      final h = await makeHarness();
      h.c.read(focusProvider.notifier).start();
      h.advance(const Duration(minutes: 10));
      final h2 = h.relaunch();
      final s = h2.c.read(focusProvider);
      expect(s.status, FocusStatus.running);
      expect(s.remaining, const Duration(minutes: 15));
      h2.c.read(focusProvider.notifier).pause();
    });

    test('session that ended while the app was closed is recorded on launch',
        () async {
      final h = await makeHarness();
      h.c.read(focusProvider.notifier).start();
      h.advance(const Duration(hours: 1));
      final s = h.relaunch().c.read(focusProvider);
      expect(s.status, FocusStatus.idle);
      expect(s.sessions.single.duration, const Duration(minutes: 25));
      expect(s.sessions.single.endedAt, fixedNow.add(const Duration(minutes: 25)));
    });

    test('stop records only meaningful partial sessions', () async {
      final h = await makeHarness();
      final n = h.c.read(focusProvider.notifier)..start();
      h.advance(const Duration(seconds: 30));
      n.stop();
      expect(h.c.read(focusProvider).sessions, isEmpty);
      n.start();
      h.advance(const Duration(seconds: 90));
      n.stop();
      expect(h.c.read(focusProvider).sessions.single.duration,
          const Duration(seconds: 90));
    });
  });

  group('Study reminder', () {
    test('enabling schedules a daily alarm; disabling cancels', () async {
      final h = await makeHarness();
      final n = h.c.read(studyReminderProvider.notifier);
      await n.setEnabled(true);
      expect(h.notifications.daily[NotificationIds.dailyStudy],
          const TimeOfDay(hour: 19, minute: 0));
      await n.setTime(const TimeOfDay(hour: 6, minute: 30));
      expect(h.notifications.daily[NotificationIds.dailyStudy],
          const TimeOfDay(hour: 6, minute: 30));
      expect(h.relaunch().c.read(studyReminderProvider).time,
          const TimeOfDay(hour: 6, minute: 30));
      await n.setEnabled(false);
      expect(h.notifications.daily, isEmpty);
    });
  });

  group('mergeTasks', () {
    final old = fixedNow;
    final newer = fixedNow.add(const Duration(minutes: 1));

    test('local-only tasks are pushed; remote-only tasks are pulled', () {
      final m = mergeTasks(
        local: [t('a')],
        tombstones: {},
        remote: [RemoteTask(t('b'))],
      );
      expect(m.local.map((x) => x.id).toSet(), {'a', 'b'});
      expect(m.push.map((x) => x.id), ['a']);
    });

    test('newest edit wins in both directions', () {
      final m = mergeTasks(
        local: [t('a', updated: newer, done: true), t('b', updated: old)],
        tombstones: {},
        remote: [
          RemoteTask(t('a', updated: old)),
          RemoteTask(t('b', updated: newer, done: true)),
        ],
      );
      final byId = {for (final x in m.local) x.id: x};
      expect(byId['a']!.done, isTrue);
      expect(byId['b']!.done, isTrue);
      expect(m.push.map((x) => x.id), ['a']);
    });

    test('remote deletion removes an older local copy', () {
      final m = mergeTasks(
        local: [t('a', updated: old)],
        tombstones: {},
        remote: [RemoteTask(t('a', updated: newer), deleted: true)],
      );
      expect(m.local, isEmpty);
      expect(m.push, isEmpty);
    });

    test('local deletion is pushed unless remote was edited later', () {
      final pushed = mergeTasks(
        local: [],
        tombstones: {'a': newer},
        remote: [RemoteTask(t('a', updated: old))],
      );
      expect(pushed.pushDeletes.keys, ['a']);
      expect(pushed.local, isEmpty);

      final revived = mergeTasks(
        local: [],
        tombstones: {'a': old},
        remote: [RemoteTask(t('a', updated: newer))],
      );
      expect(revived.local.map((x) => x.id), ['a']);
      expect(revived.resolvedTombstones, {'a'});
    });

    test('tombstones for tasks the server never saw are dropped', () {
      final m = mergeTasks(local: [], tombstones: {'x': old}, remote: []);
      expect(m.resolvedTombstones, {'x'});
      expect(m.pushDeletes, isEmpty);
    });
  });

  group('row mapping', () {
    test('task survives a round trip through a server row', () {
      final task = Task(
        id: '1',
        title: 'Ship',
        createdAt: fixedNow,
        due: DateTime(2026, 12, 20),
        remindAt: fixedNow.add(const Duration(hours: 3)),
        updatedAt: fixedNow.add(const Duration(minutes: 2)),
      );
      final row = taskToRow(task, 'user-1');
      expect(row['due'], '2026-12-20');
      final back = taskFromRow(row).task;
      expect(back.due, DateTime(2026, 12, 20));
      expect(back.remindAt, task.remindAt);
      expect(back.updatedAt, task.updatedAt);
      expect(back.createdAt, task.createdAt);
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
    expect(formatDuration(const Duration(minutes: 135)), '2h 15m');
    expect(formatClock(const Duration(minutes: 5, seconds: 7)), '05:07');
  });

  group('Time blocks', () {
    Task block(String id, int h, int m, int minutes, {bool done = false}) =>
        Task(
          id: id,
          title: id,
          createdAt: fixedNow,
          startAt: DateTime(2026, 12, 13, h, m),
          duration: Duration(minutes: minutes),
          done: done,
        );

    test('add with startAt sets due to that day and keeps duration',
        () async {
      final h = await makeHarness();
      h.c.read(tasksProvider.notifier).add('Study',
          startAt: DateTime(2026, 12, 14, 9, 30),
          duration: const Duration(minutes: 45));
      final t = h.c.read(tasksProvider).single;
      expect(t.due, DateTime(2026, 12, 14));
      expect(t.endAt, DateTime(2026, 12, 14, 10, 15));
    });

    test('blocks without a duration last 30 minutes', () {
      final t = Task(
          id: 'a',
          title: 'a',
          createdAt: fixedNow,
          startAt: DateTime(2026, 12, 13, 9));
      expect(t.endAt, DateTime(2026, 12, 13, 9, 30));
    });

    test('conflictsWith finds overlaps, ignores touching, done and self', () {
      final tasks = [
        block('a', 11, 0, 60),
        block('b', 12, 0, 30),
        block('c', 11, 30, 30, done: true),
      ];
      List<String> ids(int h, int m, int mins, [String? except]) =>
          conflictsWith(tasks,
                  startAt: DateTime(2026, 12, 13, h, m),
                  duration: Duration(minutes: mins),
                  exceptId: except)
              .map((t) => t.id)
              .toList();
      expect(ids(11, 30, 60), ['a', 'b']);
      expect(ids(12, 30, 30), isEmpty); // touches b's end
      expect(ids(10, 0, 60), isEmpty); // touches a's start
      expect(ids(11, 0, 15, 'a'), isEmpty);
    });

    test('deletion before permission resolves keeps reminder canceled', () async {
      final h = await makeHarness();
      final n = h.c.read(tasksProvider.notifier);
      n.add('Study', remindAt: fixedNow.add(const Duration(hours: 1)));
      n.remove(h.c.read(tasksProvider).single.id);
      await Future<void>.delayed(Duration.zero);
      expect(h.notifications.scheduled, isEmpty);
    });

    test('nextFreeSlot skips past blocks and never returns the past', () {
      final tasks = [block('a', 10, 0, 60), block('b', 11, 0, 30)];
      // now = 10:00 → a and b occupy 10:00–11:30.
      expect(
          nextFreeSlot(
              tasks: tasks,
              day: fixedNow,
              duration: const Duration(minutes: 30),
              now: fixedNow),
          DateTime(2026, 12, 13, 11, 30));
      // Rounds 10:07 up to the next quarter hour on an empty day.
      expect(
          nextFreeSlot(
              tasks: const [],
              day: fixedNow,
              duration: const Duration(minutes: 30),
              now: DateTime(2026, 12, 13, 10, 7)),
          DateTime(2026, 12, 13, 10, 15));
      // A future day starts at 6:00.
      expect(
          nextFreeSlot(
              tasks: tasks,
              day: DateTime(2026, 12, 14),
              duration: const Duration(hours: 2),
              now: fixedNow),
          DateTime(2026, 12, 14, 6));
      // Editing a block ignores itself.
      expect(
          nextFreeSlot(
              tasks: tasks,
              day: fixedNow,
              duration: const Duration(minutes: 30),
              now: fixedNow,
              exceptId: 'a'),
          DateTime(2026, 12, 13, 10));
    });

    test('nextFreeSlot returns null when the day is full', () {
      expect(
          nextFreeSlot(
              tasks: const [],
              day: fixedNow,
              duration: const Duration(minutes: 30),
              now: DateTime(2026, 12, 13, 22, 50)),
          isNull);
    });

    test('update moves a block, reschedules its reminder and syncs date',
        () async {
      final h = await makeHarness();
      final n = h.c.read(tasksProvider.notifier);
      n.add('Gym',
          startAt: DateTime(2026, 12, 13, 17),
          duration: const Duration(minutes: 60),
          remindAt: DateTime(2026, 12, 13, 16, 50));
      final t = h.c.read(tasksProvider).single;
      final moved = DateTime(2026, 12, 15, 7);
      expect(
          n.update(t.copyWith(
              startAt: () => moved,
              remindAt: () => moved.subtract(const Duration(minutes: 10)))),
          isTrue);
      await Future<void>.delayed(Duration.zero);
      final saved = h.c.read(tasksProvider).single;
      expect(saved.due, DateTime(2026, 12, 15));
      expect(saved.updatedAt, h.now);
      expect(h.notifications.scheduled[taskReminderId(t.id)],
          DateTime(2026, 12, 15, 6, 50));

      expect(n.update(saved.copyWith(title: '  ')), isFalse);
      n.update(saved.copyWith(startAt: () => null, remindAt: () => null));
      final cleared = h.c.read(tasksProvider).single;
      expect(cleared.duration, isNull);
      expect(h.notifications.scheduled.containsKey(taskReminderId(t.id)),
          isFalse);
    });

    test('comparePlanOrder: day, then timed by start, then anytime, undated last',
        () {
      final anytime = Task(
          id: 'any', title: 'any', createdAt: fixedNow, due: DateTime(2026, 12, 13));
      final undated = Task(id: 'none', title: 'none', createdAt: fixedNow);
      final tomorrow = Task(
          id: 'tmr', title: 'tmr', createdAt: fixedNow, due: DateTime(2026, 12, 14));
      final list = [undated, tomorrow, anytime, block('late', 15, 0, 30),
          block('early', 8, 0, 30)]
        ..sort(comparePlanOrder);
      expect(list.map((t) => t.id), ['early', 'late', 'any', 'tmr', 'none']);
    });

    test('time block survives JSON and row mapping', () {
      final t = block('a', 9, 15, 90);
      final back = Task.fromJson(t.toJson());
      expect(back.startAt, t.startAt);
      expect(back.duration, t.duration);
      final row = taskToRow(t, 'u');
      expect(row['duration_minutes'], 90);
      final fromRow = taskFromRow(row);
      expect(fromRow.task.startAt, t.startAt);
      expect(fromRow.task.duration, const Duration(minutes: 90));
    });
  });
}
