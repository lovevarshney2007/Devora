import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notifications.dart';
import 'storage.dart';
import 'sync.dart';

class Task {
  final String id;
  final String title;
  final DateTime? due;

  /// Planned time block ("when will I do this"). Null = anytime.
  final DateTime? startAt;
  final Duration? duration;

  final DateTime? remindAt;
  final bool done;
  final DateTime createdAt;
  final DateTime? completedAt;

  /// Last local or remote edit; newest wins when syncing.
  final DateTime updatedAt;

  Task({
    required this.id,
    required this.title,
    required this.createdAt,
    this.due,
    this.startAt,
    this.duration,
    this.remindAt,
    this.done = false,
    this.completedAt,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? createdAt;

  bool get isScheduled => startAt != null;

  /// End of the planned block (start + duration, default 30 min).
  DateTime? get endAt =>
      startAt?.add(duration ?? const Duration(minutes: 30));

  Task toggled(DateTime now) => copyWith(
        done: !done,
        completedAt: () => done ? null : now,
        updatedAt: now,
      );

  Task copyWith({
    String? title,
    DateTime? Function()? due,
    DateTime? Function()? startAt,
    Duration? Function()? duration,
    DateTime? Function()? remindAt,
    bool? done,
    DateTime? Function()? completedAt,
    DateTime? updatedAt,
  }) =>
      Task(
        id: id,
        title: title ?? this.title,
        createdAt: createdAt,
        due: due == null ? this.due : due(),
        startAt: startAt == null ? this.startAt : startAt(),
        duration: duration == null ? this.duration : duration(),
        remindAt: remindAt == null ? this.remindAt : remindAt(),
        done: done ?? this.done,
        completedAt: completedAt == null ? this.completedAt : completedAt(),
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'due': due?.toIso8601String(),
        'startAt': startAt?.toIso8601String(),
        'durationMin': duration?.inMinutes,
        'remindAt': remindAt?.toIso8601String(),
        'done': done,
        'createdAt': createdAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  static DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        due: _date(j['due']),
        startAt: _date(j['startAt']),
        duration: j['durationMin'] == null
            ? null
            : Duration(minutes: j['durationMin'] as int),
        remindAt: _date(j['remindAt']),
        done: j['done'] as bool? ?? false,
        createdAt: DateTime.parse(j['createdAt'] as String),
        completedAt: _date(j['completedAt']),
        updatedAt: _date(j['updatedAt']),
      );
}

enum TaskFilter { all, today, upcoming }

extension TaskFilterLabel on TaskFilter {
  String get label => switch (this) {
        TaskFilter.all => 'All',
        TaskFilter.today => 'Today',
        TaskFilter.upcoming => 'Upcoming',
      };
}

class TasksNotifier extends Notifier<List<Task>> {
  static const _key = 'tasks.v1';
  static const tombstonesKey = 'tasks.deleted.v1';

  bool _disposed = false;

  @override
  List<Task> build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return List.unmodifiable(
          list.map((e) => Task.fromJson(e as Map<String, dynamic>)));
    } catch (_) {
      // Corrupt data should never brick the app.
      return const [];
    }
  }

  void _save(List<Task> tasks) {
    state = List.unmodifiable(tasks);
    ref
        .read(sharedPreferencesProvider)
        .setString(_key, jsonEncode(tasks.map((t) => t.toJson()).toList()));
  }

  DateTime get _now => ref.read(clockProvider)();
  NotificationService get _notifications =>
      ref.read(notificationServiceProvider);
  SyncService get _sync => ref.read(syncServiceProvider);

  Future<void> _requestSeriesReminders(List<Task> tasks) async {
    final allowed = await _notifications.requestPermission();
    // The task may have been edited, completed or deleted during the prompt.
    if (!allowed || _disposed) return;
    for (final task in tasks) {
      if (state.contains(task)) _syncReminder(task);
    }
  }

  void _syncReminder(Task t) {
    final id = taskReminderId(t.id);
    if (!t.done && t.remindAt != null && t.remindAt!.isAfter(_now)) {
      _notifications.scheduleAt(id, 'Reminder', t.title, t.remindAt!);
    } else {
      _notifications.cancel(id);
    }
  }

  /// Returns false when [title] is blank. A planned [startAt] also sets the
  /// due date to that day.
  bool add(
    String title, {
    DateTime? due,
    DateTime? startAt,
    Duration? duration,
    DateTime? remindAt,
    int repeatDays = 1,
    int occurrences = 1,
  }) {
    final trimmed = title.trim();
    if (trimmed.isEmpty || occurrences < 1 || occurrences > 30 || repeatDays < 1) return false;
    final now = _now;
    final day = startAt ?? due ?? (occurrences > 1 ? now : null);
    final used = state.map((t) => t.id).toSet();
    var id = now.microsecondsSinceEpoch;
    final added = <Task>[];
    for (var i = 0; i < occurrences; i++) {
      DateTime? shift(DateTime? value) => value == null ? null : DateTime(
          value.year, value.month, value.day + i * repeatDays, value.hour,
          value.minute, value.second, value.millisecond, value.microsecond);
      while (!used.add(id.toString())) { id++; }
      added.add(Task(
        id: (id++).toString(),
        title: trimmed,
        due: day == null ? null : dateOnly(shift(day)!),
        startAt: shift(startAt),
        duration: startAt == null ? null : duration,
        remindAt: shift(remindAt),
        createdAt: now,
      ));
    }
    _save([...added, ...state]);
    if (remindAt != null) _requestSeriesReminders(added);
    for (final task in added) {
      _sync.pushTask(task);
    }
    return true;
  }

  /// Saves an edited task. Returns false when the title is blank.
  bool update(Task edited) {
    final title = edited.title.trim();
    if (title.isEmpty) return false;
    final day = edited.startAt ?? edited.due;
    final saved = edited.copyWith(
      title: title,
      due: () => day == null ? null : dateOnly(day),
      duration: () => edited.startAt == null ? null : edited.duration,
      updatedAt: _now,
    );
    if (!state.any((t) => t.id == saved.id)) return false;
    _save([for (final t in state) t.id == saved.id ? saved : t]);
    if (saved.remindAt != null) {
      _requestSeriesReminders([saved]);
    } else {
      _syncReminder(saved);
    }
    _sync.pushTask(saved);
    return true;
  }

  void toggle(String id) {
    final now = _now;
    Task? changed;
    _save([
      for (final t in state)
        if (t.id == id) changed = t.toggled(now) else t
    ]);
    if (changed != null) {
      _syncReminder(changed);
      _sync.pushTask(changed);
    }
  }

  /// Removes a task and returns it with its index so it can be restored.
  (Task, int)? remove(String id) {
    final index = state.indexWhere((t) => t.id == id);
    if (index < 0) return null;
    final task = state[index];
    _save([...state]..removeAt(index));
    _notifications.cancel(taskReminderId(id));
    final at = _now;
    _setTombstone(id, at);
    _sync.pushTaskDelete(id, at);
    return (task, index);
  }

  void restore(Task task, int index) {
    final restored = task.copyWith(updatedAt: _now);
    final list = [...state]..insert(index.clamp(0, state.length), restored);
    _save(list);
    _clearTombstone(task.id);
    _syncReminder(restored);
    _sync.pushTask(restored);
  }

  /// Replaces all tasks after a cloud merge and re-syncs reminders.
  void replaceAll(List<Task> tasks) {
    final sorted = [...tasks]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _save(sorted);
    for (final t in sorted) {
      _syncReminder(t);
    }
  }

  // Tombstones: ids deleted locally, so deletions propagate on next sync.
  Map<String, DateTime> tombstones() {
    final raw = ref.read(sharedPreferencesProvider).getString(tombstonesKey);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, DateTime.parse(v as String)));
    } catch (_) {
      return {};
    }
  }

  void _writeTombstones(Map<String, DateTime> t) => ref
      .read(sharedPreferencesProvider)
      .setString(tombstonesKey,
          jsonEncode(t.map((k, v) => MapEntry(k, v.toIso8601String()))));

  void _setTombstone(String id, DateTime at) =>
      _writeTombstones(tombstones()..[id] = at);

  void _clearTombstone(String id) {
    final t = tombstones();
    if (t.remove(id) != null) _writeTombstones(t);
  }

  void clearTombstones(Iterable<String> ids) {
    final t = tombstones();
    var changed = false;
    for (final id in ids) {
      changed |= t.remove(id) != null;
    }
    if (changed) _writeTombstones(t);
  }
}

final tasksProvider =
    NotifierProvider<TasksNotifier, List<Task>>(TasksNotifier.new);

final taskFilterProvider = StateProvider<TaskFilter>((ref) => TaskFilter.all);

/// Tasks visible under the current filter. "Today" includes overdue tasks.
final filteredTasksProvider = Provider<List<Task>>((ref) {
  final tasks = ref.watch(tasksProvider);
  final filter = ref.watch(taskFilterProvider);
  final today = dateOnly(ref.watch(clockProvider)());
  return switch (filter) {
    TaskFilter.all => tasks,
    TaskFilter.today =>
      tasks.where((t) => t.due != null && !t.due!.isAfter(today)).toList(),
    TaskFilter.upcoming =>
      tasks.where((t) => t.due != null && t.due!.isAfter(today)).toList(),
  };
});

/// Tasks relevant for today: due today/overdue, or undated and still open,
/// plus anything completed today.
final todayTasksProvider = Provider<List<Task>>((ref) {
  final tasks = ref.watch(tasksProvider);
  final today = dateOnly(ref.watch(clockProvider)());
  return tasks.where((t) {
    if (t.done) {
      return t.completedAt != null && dateOnly(t.completedAt!) == today;
    }
    return t.due == null || !t.due!.isAfter(today);
  }).toList();
});

/// Today's planned (time-blocked) tasks, earliest first.
final todayPlanProvider = Provider<List<Task>>((ref) {
  final today = dateOnly(ref.watch(clockProvider)());
  final list = ref
      .watch(tasksProvider)
      .where((t) => t.startAt != null && dateOnly(t.startAt!) == today)
      .toList()
    ..sort((a, b) => a.startAt!.compareTo(b.startAt!));
  return list;
});

/// Plan order: dated before undated, earlier day first, timed blocks by
/// start before anytime tasks on the same day; ties keep creation order.
int comparePlanOrder(Task a, Task b) {
  final da = a.startAt != null ? dateOnly(a.startAt!) : a.due;
  final db = b.startAt != null ? dateOnly(b.startAt!) : b.due;
  if (da == null || db == null) {
    if (da == null && db == null) return a.createdAt.compareTo(b.createdAt);
    return da == null ? 1 : -1;
  }
  final byDay = da.compareTo(db);
  if (byDay != 0) return byDay;
  if (a.isScheduled != b.isScheduled) return a.isScheduled ? -1 : 1;
  if (a.isScheduled) return a.startAt!.compareTo(b.startAt!);
  return a.createdAt.compareTo(b.createdAt);
}

/// Whether two planned blocks overlap in time.
bool blocksOverlap(Task a, Task b) =>
    a.startAt != null &&
    b.startAt != null &&
    a.startAt!.isBefore(b.endAt!) &&
    b.startAt!.isBefore(a.endAt!);

/// Open planned tasks on [startAt]'s day whose block overlaps
/// [startAt, startAt + duration), ignoring [exceptId].
List<Task> conflictsWith(
  List<Task> tasks, {
  required DateTime startAt,
  required Duration duration,
  String? exceptId,
}) {
  final probe = Task(
      id: '', title: '', createdAt: startAt, startAt: startAt, duration: duration);
  return tasks
      .where((t) => t.id != exceptId && !t.done && blocksOverlap(t, probe))
      .toList();
}

DateTime _roundUp(DateTime t, Duration step) {
  final us = step.inMicroseconds;
  final r = t.microsecondsSinceEpoch % us;
  return r == 0 ? t : t.add(Duration(microseconds: us - r));
}

/// Earliest start on [day] where a [duration] block fits between other open
/// planned tasks, searching [dayStart]–[dayEnd] (hours) in 15-minute steps
/// and never before [now]. Null when the day is full.
DateTime? nextFreeSlot({
  required List<Task> tasks,
  required DateTime day,
  required Duration duration,
  required DateTime now,
  int dayStart = 6,
  int dayEnd = 23,
  String? exceptId,
}) {
  const step = Duration(minutes: 15);
  final d = dateOnly(day);
  final open = DateTime(d.year, d.month, d.day, dayStart);
  final close = DateTime(d.year, d.month, d.day, dayEnd);
  var candidate = _roundUp(now.isAfter(open) ? now : open, step);
  final blocks = tasks
      .where((t) =>
          t.id != exceptId &&
          !t.done &&
          t.startAt != null &&
          t.startAt!.isBefore(close) && t.endAt!.isAfter(open))
      .toList()
    ..sort((a, b) => a.startAt!.compareTo(b.startAt!));
  while (!candidate.add(duration).isAfter(close)) {
    final clash = conflictsWith(blocks, startAt: candidate, duration: duration);
    if (clash.isEmpty) return candidate;
    final latestEnd = clash
        .map((t) => t.endAt!)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    candidate = _roundUp(latestEnd, step);
  }
  return null;
}
