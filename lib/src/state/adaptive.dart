import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'storage.dart';
import 'tasks.dart';

class AdaptivePlanner extends Notifier<bool> {
  static const key = 'planner.adaptive.v1';
  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(key) ?? false;

  void enable(bool value) {
    state = value;
    ref.read(sharedPreferencesProvider).setBool(key, value);
    catchUp();
  }

  int scheduleRevision(String input) {
    final topic = input.trim();
    if (topic.isEmpty) return 0;
    final title = 'Review • $topic';
    final today = ref.read(clockProvider)();
    final existing = ref
        .read(tasksProvider)
        .where((t) => t.title.toLowerCase() == title.toLowerCase())
        .map((t) => t.due)
        .toSet();
    var count = 0;
    for (final offset in [1, 3, 7, 15, 30]) {
      final due = DateTime(today.year, today.month, today.day + offset);
      if (!existing.contains(due) &&
          ref.read(tasksProvider.notifier).add(title, due: due)) {
        count++;
      }
    }
    return count;
  }

  int catchUp() {
    if (!state) return 0;
    final now = ref.read(clockProvider)();
    final missed = ref
        .read(tasksProvider)
        .where((t) => !t.done && t.endAt != null && !t.endAt!.isAfter(now))
        .toList()
      ..sort(comparePlanOrder);
    var moved = 0;
    for (final t in missed) {
      final length = t.duration ?? const Duration(minutes: 30);
      if (length <= Duration.zero) continue;
      for (var day = 0; day < 7; day++) {
        final slot = nextFreeSlot(
            tasks: ref.read(tasksProvider),
            day: DateTime(now.year, now.month, now.day + day),
            duration: length,
            now: now);
        if (slot == null) continue;
        final reminder = t.remindAt;
        final shifted =
            reminder == null ? null : slot.add(reminder.difference(t.startAt!));
        final updated = t.copyWith(
            startAt: () => slot,
            remindAt: () =>
                shifted != null && !shifted.isAfter(now) ? slot : shifted);
        if (ref.read(tasksProvider.notifier).update(updated)) moved++;
        break;
      }
    }
    return moved;
  }
}

final adaptiveProvider =
    NotifierProvider<AdaptivePlanner, bool>(AdaptivePlanner.new);
