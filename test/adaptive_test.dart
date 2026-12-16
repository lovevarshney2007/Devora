import 'package:devora/src/state/adaptive.dart';
import 'package:devora/src/state/tasks.dart';
import 'package:devora/src/state/weekly_report.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/quiz.dart';
import 'package:devora/src/state/practice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'state_test.dart' show makeHarness;

void main() {
  test('revision uses calendar days across years, deduplicates and persists',
      () async {
    final h = await makeHarness();
    final p = h.c.read(adaptiveProvider.notifier);
    expect(p.scheduleRevision(' '), 0);
    expect(p.scheduleRevision(' SQL '), 5);
    expect(p.scheduleRevision('sql'), 0);
    expect(
        h.relaunch().c.read(tasksProvider).map((t) => t.due).toList().reversed,
        [
          for (final i in [1, 3, 7, 15, 30]) DateTime(2026, 12, 13 + i)
        ]);
  });
  test(
      'adaptive recovery respects opt in, fixed blocks, reminder offsets and completion',
      () async {
    final h = await makeHarness();
    final tasks = h.c.read(tasksProvider.notifier);
    final p = h.c.read(adaptiveProvider.notifier);
    tasks.add('Done', startAt: DateTime(2026, 12, 12));
    tasks.toggle(h.c.read(tasksProvider).single.id);
    tasks.add('Missed',
        startAt: DateTime(2026, 12, 13, 9),
        duration: const Duration(minutes: 45),
        remindAt: DateTime(2026, 12, 13, 8, 50));
    tasks.add('Fixed', startAt: h.now);
    tasks.add('Missed too', startAt: DateTime(2026, 12, 13, 9, 30));
    expect(p.catchUp(), 0);
    p.enable(true);
    final list = h.c.read(tasksProvider);
    expect(list[2].startAt, DateTime(2026, 12, 13, 10, 30));
    expect(list[2].remindAt, DateTime(2026, 12, 13, 10, 20));
    expect(list[0].startAt, DateTime(2026, 12, 13, 11, 15));
    expect(list.last.done, isTrue);
    expect(p.catchUp(), 0);
    expect(h.relaunch().c.read(adaptiveProvider), isTrue);
  });
  test('late missed tasks roll to tomorrow, oversized blocks stay put',
      () async {
    final h = await makeHarness();
    h.now = DateTime(2026, 12, 31, 23);
    final n = h.c.read(tasksProvider.notifier);
    n.add('Too long',
        startAt: DateTime(2026, 12, 29), duration: const Duration(hours: 18));
    n.add('Read', startAt: DateTime(2026, 12, 31, 20));
    h.c.read(adaptiveProvider.notifier).enable(true);
    expect(h.c.read(tasksProvider).first.startAt, DateTime(2027, 1, 1, 6));
    expect(h.c.read(tasksProvider).last.startAt, DateTime(2026, 12, 29));
  });
  test('weekly report splits dates and weights quiz accuracy by questions', () {
    final now = DateTime(2027, 1, 3, 12);
    QuizAttempt attempt(String topic, int score, int total) => QuizAttempt(
        topic: topic,
        score: score,
        total: total,
        at: now,
        mode: QuizMode.interview);
    final r = WeeklyReport(now, [
      Task(id: '1', title: 'x', createdAt: now, done: true, completedAt: now)
    ], [
      for (final d in [20, 21, 27, 28])
        FocusSession(
            endedAt: DateTime(2026, 12, d),
            duration: const Duration(minutes: 20))
    ], [
      attempt('SQL', 1, 2),
      attempt('sql', 1, 8),
      attempt('OS', 2, 5)
    ]);
    expect(r.focus.inMinutes, 20);
    expect(r.previousFocus.inMinutes, 40);
    expect(r.completed, 1);
    expect(r.weakest, 'sql');
    expect(r.correct, 4);
    expect(r.answered, 15);
  });
  test('offline sets have distinct valid questions for every mode', () {
    final all = QuizMode.values.expand(practiceSet);
    expect(all.map((q) => q.question).toSet().length, 15);
    for (final q in all) {
      expect(q.options.toSet(), hasLength(4));
      expect(QuizQuestion.tryParse(q.toJson()), isNotNull);
    }
  });
}
