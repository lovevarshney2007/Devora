import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/themes/app_theme.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/tasks.dart';
import 'package:devora/src/widgets/common.dart';

/// "9:00 AM – 10:30 AM" for a planned block.
String formatBlock(BuildContext context, Task t) =>
    '${TimeOfDay.fromDateTime(t.startAt!).format(context)} – '
    '${TimeOfDay.fromDateTime(t.endAt!).format(context)}';

/// A task row: checkbox toggles it, tap opens the editor, swipe deletes it
/// (with undo).
class TaskTile extends ConsumerWidget {
  final Task task;
  final bool dismissible;

  const TaskTile({super.key, required this.task, this.dismissible = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final today = dateOnly(ref.watch(clockProvider)());
    final overdue = !task.done && task.due != null && task.due!.isBefore(today);

    String? dueLabel;
    if (task.due != null) {
      final diff = task.due!.difference(today).inDays;
      dueLabel = switch (diff) {
        0 => 'Today',
        1 => 'Tomorrow',
        < 0 => 'Overdue · ${formatDate(task.due!)}',
        _ => formatDate(task.due!),
      };
    }

    final block = task.isScheduled ? formatBlock(context, task) : null;
    final clashes = block == null || task.done
        ? 0
        : conflictsWith(ref.watch(tasksProvider),
                startAt: task.startAt!,
                duration: task.endAt!.difference(task.startAt!),
                exceptId: task.id)
            .length;
    final reminder = task.remindAt != null && !task.done
        ? TimeOfDay.fromDateTime(task.remindAt!).format(context)
        : null;

    final tile = Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => showEditTaskSheet(context, task),
        contentPadding: const EdgeInsets.only(left: 4, right: 16),
        leading: Checkbox(
          value: task.done,
          onChanged: (_) => ref.read(tasksProvider.notifier).toggle(task.id),
        ),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.borderRadiusMd)),
        title: Text(
          task.title,
          style: theme.textTheme.bodyLarge?.copyWith(
            decoration: task.done ? TextDecoration.lineThrough : null,
            color: task.done ? cs.onSurfaceVariant : cs.onSurface,
          ),
        ),
        subtitle: dueLabel == null && reminder == null && block == null
            ? null
            : Wrap(
                spacing: 12,
                children: [
                  if (block != null)
                    _Meta(
                      icon: Icons.schedule,
                      text: block,
                      color: cs.primary,
                    ),
                  if (clashes > 0)
                    _Meta(
                      icon: Icons.warning_amber_rounded,
                      text: 'Overlaps',
                      color: cs.error,
                    ),
                  if (dueLabel != null)
                    _Meta(
                      icon: Icons.event,
                      text: dueLabel,
                      color: overdue ? cs.error : cs.onSurfaceVariant,
                    ),
                  if (reminder != null)
                    _Meta(
                      icon: Icons.notifications_none,
                      text: reminder,
                      color: cs.onSurfaceVariant,
                    ),
                ],
              ),
      ),
    );

    if (!dismissible) return tile;

    return Dismissible(
      key: ValueKey(task.id),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: cs.error,
          borderRadius: BorderRadius.circular(AppTheme.borderRadiusMd),
        ),
        child: Icon(Icons.delete_outline, color: cs.onError),
      ),
      onDismissed: (_) {
        // Capture the notifier now: this tile is disposed before Undo runs,
        // so its `ref` can't be used inside the snackbar callback.
        final notifier = ref.read(tasksProvider.notifier);
        final removed = notifier.remove(task.id);
        if (removed == null) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text('Deleted “${task.title}”'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => notifier.restore(removed.$1, removed.$2),
            ),
          ));
      },
      child: tile,
    );
  }
}

class _Meta extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _Meta({required this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(child: Text(text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color))),
      ],
    );
  }
}

/// Opens the "new task" bottom sheet.
Future<void> showAddTaskSheet(BuildContext context) => _openSheet(context, null);

/// Opens the editor for an existing task.
Future<void> showEditTaskSheet(BuildContext context, Task task) =>
    _openSheet(context, task);

Future<void> _openSheet(BuildContext context, Task? task) {
  return showModalBottomSheet<void>(
    context: context,
    // Cover the bottom navigation bar instead of sitting above it.
    useRootNavigator: true,
    // Keep a tall sheet below the status bar.
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _TaskSheet(initial: task),
  );
}

enum _DuePreset { none, today, tomorrow, pick }

enum _RemindMode { none, atStart, tenBefore, custom }

const _durations = [15, 30, 45, 60, 90, 120];

class _TaskSheet extends ConsumerStatefulWidget {
  final Task? initial;

  const _TaskSheet({this.initial});

  @override
  ConsumerState<_TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends ConsumerState<_TaskSheet> {
  late final TextEditingController _controller;
  _DuePreset _preset = _DuePreset.today;
  DateTime? _picked;
  TimeOfDay? _start;
  int _durationMin = 30;
  int _repeatDays = 0;
  int _count = 7;
  _RemindMode _remind = _RemindMode.none;
  TimeOfDay? _customRemind;
  String? _error;
  String? _slotMessage;

  bool get _editing => widget.initial != null;
  DateTime get _now => ref.read(clockProvider)();
  DateTime get _today => dateOnly(_now);

  @override
  void initState() {
    super.initState();
    final t = widget.initial;
    _controller = TextEditingController(text: t?.title ?? '');
    if (t == null) return;

    final due = t.due;
    if (due == null) {
      _preset = _DuePreset.none;
    } else if (due == _today) {
      _preset = _DuePreset.today;
    } else if (due == _today.add(const Duration(days: 1))) {
      _preset = _DuePreset.tomorrow;
    } else {
      _preset = _DuePreset.pick;
      _picked = due;
    }
    if (t.startAt != null) {
      _start = TimeOfDay.fromDateTime(t.startAt!);
      _durationMin = t.duration?.inMinutes ?? 30;
    }
    final r = t.remindAt;
    if (r != null) {
      if (t.startAt != null && r == t.startAt) {
        _remind = _RemindMode.atStart;
      } else if (t.startAt != null &&
          r == t.startAt!.subtract(const Duration(minutes: 10))) {
        _remind = _RemindMode.tenBefore;
      } else {
        _remind = _RemindMode.custom;
        _customRemind = TimeOfDay.fromDateTime(r);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  DateTime? get _due => switch (_preset) {
        _DuePreset.none => null,
        _DuePreset.today => _today,
        _DuePreset.tomorrow => _today.add(const Duration(days: 1)),
        _DuePreset.pick => _picked,
      };

  /// A time block needs a day; undated tasks are planned for today.
  DateTime get _blockDay => _due ?? _today;

  DateTime? get _startAt {
    final t = _start;
    if (t == null) return null;
    final d = _blockDay;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Duration get _duration => Duration(minutes: _durationMin);

  DateTime? get _remindAt {
    final start = _startAt;
    switch (_remind) {
      case _RemindMode.none:
        return null;
      case _RemindMode.atStart:
        return start;
      case _RemindMode.tenBefore:
        return start?.subtract(const Duration(minutes: 10));
      case _RemindMode.custom:
        final t = _customRemind;
        if (t == null) return null;
        final d = _due ?? _today;
        var at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
        // A custom time already past today means "tomorrow" for undated tasks.
        if (_due == null && !at.isAfter(_now)) {
          at = at.add(const Duration(days: 1));
        }
        return at;
    }
  }

  void _unfocus() => FocusManager.instance.primaryFocus?.unfocus();

  Future<void> _pickDate() async {
    // Otherwise focus returns to the title field and the keyboard pops up
    // over the sheet when the picker closes.
    _unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: _picked ?? _today,
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 365 * 2)),
    );
    if (picked != null && mounted) {
      setState(() {
        _picked = picked;
        _preset = _DuePreset.pick;
      });
    }
  }

  Future<void> _pickStart() async {
    _unfocus();
    final picked = await showTimePicker(
      context: context,
      initialTime: _start ?? TimeOfDay.fromDateTime(_now),
      helpText: 'Start at',
    );
    if (picked != null && mounted) {
      setState(() {
        _start = picked;
        _slotMessage = null;
        if (_preset == _DuePreset.none) _preset = _DuePreset.today;
      });
    }
  }

  void _suggestSlot() {
    _unfocus();
    final slot = nextFreeSlot(
      tasks: ref.read(tasksProvider),
      day: _blockDay,
      duration: _duration,
      now: _now,
      exceptId: widget.initial?.id,
    );
    setState(() {
      if (slot == null) {
        _slotMessage = 'No free $_durationMin-minute slot left on this day.';
      } else {
        _start = TimeOfDay.fromDateTime(slot);
        _slotMessage = null;
        if (_preset == _DuePreset.none) _preset = _DuePreset.today;
      }
    });
  }

  Future<void> _pickCustomReminder() async {
    _unfocus();
    final picked = await showTimePicker(
      context: context,
      initialTime: _customRemind ?? _start ?? const TimeOfDay(hour: 9, minute: 0),
      helpText: 'Remind me at',
    );
    if (picked != null && mounted) {
      setState(() {
        _customRemind = picked;
        _remind = _RemindMode.custom;
      });
    }
  }

  void _clearStart() => setState(() {
        _start = null;
        if (_remind == _RemindMode.atStart || _remind == _RemindMode.tenBefore) {
          _remind = _RemindMode.none;
        }
      });

  void _submit() {
    final n = ref.read(tasksProvider.notifier);
    final start = _startAt;
    final ok = _editing
        ? n.update(widget.initial!.copyWith(
            title: _controller.text,
            due: () => _due,
            startAt: () => start,
            duration: () => start == null ? null : _duration,
            remindAt: () => _remindAt,
          ))
        : n.add(
            _controller.text,
            due: _due,
            repeatDays: _repeatDays == 0 ? 1 : _repeatDays,
            occurrences: _repeatDays == 0 ? 1 : _count,
            startAt: start,
            duration: start == null ? null : _duration,
            remindAt: _remindAt,
          );
    if (!ok) {
      setState(() => _error = 'Give the task a name');
      return;
    }
    Navigator.of(context).pop();
  }

  void _delete() {
    final notifier = ref.read(tasksProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final task = widget.initial!;
    Navigator.of(context).pop();
    final removed = notifier.remove(task.id);
    if (removed == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted “${task.title}”'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => notifier.restore(removed.$1, removed.$2),
        ),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final start = _startAt;
    final conflicts = start == null
        ? const <Task>[]
        : conflictsWith(ref.watch(tasksProvider),
            startAt: start,
            duration: _duration,
            exceptId: widget.initial?.id);
    final label = theme.textTheme.labelLarge;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_editing ? 'Edit task' : 'New task',
                    style: theme.textTheme.headlineMedium),
              ),
              if (_editing)
                IconButton(
                  tooltip: 'Delete task',
                  icon: Icon(Icons.delete_outline, color: cs.error),
                  onPressed: _delete,
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: !_editing,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: 'What needs doing?',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Text('Day', style: label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (preset, text) in [
                (_DuePreset.today, 'Today'),
                (_DuePreset.tomorrow, 'Tomorrow'),
                (_DuePreset.none, 'No date'),
              ])
                ChoiceChip(
                  label: Text(text),
                  selected: _preset == preset,
                  onSelected: (_) => setState(() => _preset = preset),
                ),
              ChoiceChip(
                avatar: const Icon(Icons.calendar_today, size: 16),
                label: Text(_preset == _DuePreset.pick && _picked != null
                    ? formatDate(_picked!)
                    : 'Pick date'),
                selected: _preset == _DuePreset.pick,
                onSelected: (_) => _pickDate(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Time', style: label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              InputChip(
                avatar: const Icon(Icons.schedule, size: 18),
                label: Text(_start == null
                    ? 'Set start time'
                    : 'Starts ${_start!.format(context)}'),
                selected: _start != null,
                showCheckmark: false,
                onPressed: _pickStart,
                onDeleted: _start == null ? null : _clearStart,
                deleteButtonTooltipMessage: 'Remove time',
              ),
              ActionChip(
                avatar: const Icon(Icons.auto_awesome, size: 18),
                label: const Text('Next free slot'),
                onPressed: _suggestSlot,
              ),
            ],
          ),
          if (_slotMessage != null) ...[
            const SizedBox(height: 8),
            Text(_slotMessage!,
                style: theme.textTheme.bodySmall?.copyWith(color: cs.error)),
          ],
          const SizedBox(height: 12),
          Text('Duration', style: theme.textTheme.bodySmall
              ?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in _durations)
                ChoiceChip(
                  label: Text(m < 60
                      ? '$m min'
                      : m % 60 == 0
                          ? '${m ~/ 60} h'
                          : '${m ~/ 60}h ${m % 60}m'),
                  selected: _durationMin == m,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _durationMin = m),
                ),
            ],
          ),
          if (conflicts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppTheme.borderRadiusMd),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: cs.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Overlaps with “${conflicts.first.title}” '
                      '(${formatBlock(context, conflicts.first)})'
                      '${conflicts.length > 1 ? ' and ${conflicts.length - 1} more' : ''}.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text('Reminder', style: label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('None'),
                selected: _remind == _RemindMode.none,
                onSelected: (_) => setState(() => _remind = _RemindMode.none),
              ),
              if (_start != null) ...[
                ChoiceChip(
                  label: const Text('At start'),
                  selected: _remind == _RemindMode.atStart,
                  onSelected: (_) =>
                      setState(() => _remind = _RemindMode.atStart),
                ),
                ChoiceChip(
                  label: const Text('10 min before'),
                  selected: _remind == _RemindMode.tenBefore,
                  onSelected: (_) =>
                      setState(() => _remind = _RemindMode.tenBefore),
                ),
              ],
              ChoiceChip(
                avatar: const Icon(Icons.notifications_none, size: 18),
                label: Text(_remind == _RemindMode.custom && _customRemind != null
                    ? _customRemind!.format(context)
                    : 'Custom time'),
                selected: _remind == _RemindMode.custom,
                onSelected: (_) => _pickCustomReminder(),
              ),
            ],
          ),
          if (!_editing) ...[
            const SizedBox(height: 8),
            Row(children: [
              const Icon(Icons.repeat, size: 20),
              const SizedBox(width: 8),
              const Expanded(child: Text('Repeat')),
              DropdownButton<int>(
                value: _repeatDays,
                onChanged: (v) => setState(() => _repeatDays = v!),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('Once')),
                  const DropdownMenuItem(value: 1, child: Text('Daily')),
                  const DropdownMenuItem(value: 7, child: Text('Weekly')),
                  for (var i = 2; i <= 30; i++)
                    if (i != 7) DropdownMenuItem(value: i, child: Text('Every $i days')),
                ],
              ),
            ]),
            if (_repeatDays > 0) ...[
              Row(children: [
                const Expanded(child: Text('Total occurrences')),
                DropdownButton<int>(
                  value: _count,
                  onChanged: (v) => setState(() => _count = v!),
                  items: [for (var i = 2; i <= 30; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                ),
              ]),
              Text('Creates $_count independent tasks starting ${formatDate(_blockDay)}. Edit or delete each date separately.',style: theme.textTheme.bodySmall),
            ],
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _submit,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(_editing ? 'Save changes' : 'Add task'),
          ),
        ],
      ),
    );
  }
}
