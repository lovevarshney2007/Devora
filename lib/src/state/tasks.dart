import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'storage.dart';

class Task {
  final String id;
  final String title;
  final DateTime? due;
  final bool done;
  final DateTime createdAt;
  final DateTime? completedAt;

  const Task({
    required this.id,
    required this.title,
    required this.createdAt,
    this.due,
    this.done = false,
    this.completedAt,
  });

  Task toggled(DateTime now) => Task(
        id: id,
        title: title,
        due: due,
        createdAt: createdAt,
        done: !done,
        completedAt: done ? null : now,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'due': due?.toIso8601String(),
        'done': done,
        'createdAt': createdAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
      };

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        due: j['due'] == null ? null : DateTime.parse(j['due'] as String),
        done: j['done'] as bool? ?? false,
        createdAt: DateTime.parse(j['createdAt'] as String),
        completedAt: j['completedAt'] == null
            ? null
            : DateTime.parse(j['completedAt'] as String),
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

  @override
  List<Task> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => Task.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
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

  /// Returns false when [title] is blank.
  bool add(String title, {DateTime? due}) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return false;
    final now = _now;
    _save([
      Task(
        id: now.microsecondsSinceEpoch.toString(),
        title: trimmed,
        due: due == null ? null : dateOnly(due),
        createdAt: now,
      ),
      ...state,
    ]);
    return true;
  }

  void toggle(String id) {
    final now = _now;
    _save([for (final t in state) t.id == id ? t.toggled(now) : t]);
  }

  /// Removes a task and returns it with its index so it can be restored.
  (Task, int)? remove(String id) {
    final index = state.indexWhere((t) => t.id == id);
    if (index < 0) return null;
    final task = state[index];
    _save([...state]..removeAt(index));
    return (task, index);
  }

  void restore(Task task, int index) {
    final list = [...state];
    list.insert(index.clamp(0, list.length), task);
    _save(list);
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
