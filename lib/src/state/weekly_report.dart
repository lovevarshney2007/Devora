import 'focus.dart';
import 'quiz.dart';
import 'tasks.dart';

class WeeklyReport {
  final Duration focus, previousFocus;
  final int completed, previousCompleted, sessionCount, answered, correct;
  final String? weakest;
  const WeeklyReport._(
      this.focus,
      this.previousFocus,
      this.completed,
      this.previousCompleted,
      this.sessionCount,
      this.answered,
      this.correct,
      this.weakest);

  factory WeeklyReport(DateTime now, List<Task> tasks,
      List<FocusSession> sessions, List<QuizAttempt> attempts) {
    final start = DateTime(now.year, now.month, now.day - 6);
    final previous = DateTime(now.year, now.month, now.day - 13);
    bool current(DateTime t) => !t.isBefore(start) && !t.isAfter(now);
    bool prior(DateTime t) => !t.isBefore(previous) && t.isBefore(start);
    final dates = tasks
        .where((t) => t.done)
        .map((t) => t.completedAt)
        .whereType<DateTime>();
    final recent = sessions.where((s) => current(s.endedAt));
    Duration total(Iterable<FocusSession> rows) =>
        rows.fold(Duration.zero, (d, s) => d + s.duration);
    final scores = <String, ({int right, int total})>{};
    var correct = 0, answered = 0;
    for (final a in attempts.where((a) => current(a.at) && a.total > 0)) {
      final topic = a.topic.trim().toLowerCase();
      final row = scores[topic];
      scores[topic] = (
        right: (row?.right ?? 0) + a.score,
        total: (row?.total ?? 0) + a.total
      );
      correct += a.score;
      answered += a.total;
    }
    String? weakest;
    var lowest = 1.0;
    for (final e in scores.entries) {
      final ratio = e.value.right / e.value.total;
      if (ratio < lowest) {
        lowest = ratio;
        weakest = e.key;
      }
    }
    return WeeklyReport._(
        total(recent),
        total(sessions.where((s) => prior(s.endedAt))),
        dates.where(current).length,
        dates.where(prior).length,
        recent.length,
        answered,
        correct,
        weakest);
  }
}
