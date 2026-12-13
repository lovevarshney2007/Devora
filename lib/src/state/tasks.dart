import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notifications.dart';
import 'storage.dart';
import 'sync.dart';

class Task {
  final String id;
  final String title;
  final DateTime? due;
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
    this.remindAt,
    this.done = false,
    this.completedAt,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? createdAt;

  Task toggled(DateTime now) => Task(
        id: id,
        title: title,
        due: due,
        remindAt: remindAt,
        createdAt: createdAt,
        done: !done,
        completedAt: done ? null : now,
        updatedAt: now,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'due': due?.toIso8601String(),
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

  @override
  List<Task> build() {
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

  void _syncReminder(Task t) {
    final id = taskReminderId(t.id);
    if (!t.done && t.remindAt != null && t.remindAt!.isAfter(_now)) {
      _notifications.scheduleAt(id, 'Reminder', t.title, t.remindAt!);
    } else {
      _notifications.cancel(id);
    }
  }

  /// Returns false when [title] is blank.
  bool add(String title, {DateTime? due, DateTime? remindAt}) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return false;
    final now = _now;
    final task = Task(
      id: now.microsecondsSinceEpoch.toString(),
      title: trimmed,
      due: due == null ? null : dateOnly(due),
      remindAt: remindAt,
      createdAt: now,
    );
    _save([task, ...state]);
    if (remindAt != null) {
      _notifications.requestPermission().then((_) => _syncReminder(task));
    }
    _sync.pushTask(task);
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
    final restored = Task(
      id: task.id,
      title: task.title,
      due: task.due,
      remindAt: task.remindAt,
      done: task.done,
      createdAt: task.createdAt,
      completedAt: task.completedAt,
      updatedAt: _now,
    );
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
