import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/themes/app_theme.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/tasks.dart';
import 'package:devora/src/widgets/common.dart';

/// A task row: tap or checkbox toggles it, swipe deletes it (with undo).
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

    final reminder = task.remindAt != null && !task.done
        ? TimeOfDay.fromDateTime(task.remindAt!).format(context)
        : null;

    final tile = Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: CheckboxListTile(
        value: task.done,
        onChanged: (_) => ref.read(tasksProvider.notifier).toggle(task.id),
        controlAffinity: ListTileControlAffinity.leading,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.borderRadiusMd)),
        title: Text(
          task.title,
          style: theme.textTheme.bodyLarge?.copyWith(
            decoration: task.done ? TextDecoration.lineThrough : null,
            color: task.done ? cs.onSurfaceVariant : cs.onSurface,
          ),
        ),
        subtitle: dueLabel == null && reminder == null
            ? null
            : Wrap(
                spacing: 12,
                children: [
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
        Text(text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color)),
      ],
    );
  }
}

/// Opens the "new task" bottom sheet.
Future<void> showAddTaskSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    // Cover the bottom navigation bar instead of sitting above it.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _AddTaskSheet(),
  );
}

enum _DuePreset { none, today, tomorrow, pick }

class _AddTaskSheet extends ConsumerStatefulWidget {
  const _AddTaskSheet();

  @override
  ConsumerState<_AddTaskSheet> createState() => _AddTaskSheetState();
}

class _AddTaskSheetState extends ConsumerState<_AddTaskSheet> {
  final _controller = TextEditingController();
  _DuePreset _preset = _DuePreset.today;
  DateTime? _picked;
  TimeOfDay? _remindTime;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  DateTime? get _due {
    final today = dateOnly(ref.read(clockProvider)());
    return switch (_preset) {
      _DuePreset.none => null,
      _DuePreset.today => today,
      _DuePreset.tomorrow => today.add(const Duration(days: 1)),
      _DuePreset.pick => _picked,
    };
  }

  Future<void> _pickDate() async {
    // Otherwise focus returns to the title field and the keyboard pops up
    // over the sheet when the picker closes.
    FocusManager.instance.primaryFocus?.unfocus();
    final today = dateOnly(ref.read(clockProvider)());
    final picked = await showDatePicker(
      context: context,
      initialDate: _picked ?? today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365 * 2)),
    );
    if (picked != null && mounted) {
      setState(() {
        _picked = picked;
        _preset = _DuePreset.pick;
      });
    }
  }

  /// Reminder on the due date (today if undated); if that time has already
  /// passed today, the next day.
  DateTime? get _remindAt {
    final t = _remindTime;
    if (t == null) return null;
    final now = ref.read(clockProvider)();
    final day = _due ?? dateOnly(now);
    var at = DateTime(day.year, day.month, day.day, t.hour, t.minute);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    return at;
  }

  Future<void> _pickReminder() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showTimePicker(
      context: context,
      initialTime: _remindTime ?? const TimeOfDay(hour: 9, minute: 0),
      helpText: 'Remind me at',
    );
    if (picked != null && mounted) setState(() => _remindTime = picked);
  }

  void _submit() {
    final ok = ref
        .read(tasksProvider.notifier)
        .add(_controller.text, due: _due, remindAt: _remindAt);
    if (!ok) {
      setState(() => _error = 'Give the task a name');
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('New task', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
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
          Text('Due', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (preset, label) in [
                (_DuePreset.today, 'Today'),
                (_DuePreset.tomorrow, 'Tomorrow'),
                (_DuePreset.none, 'No date'),
              ])
                ChoiceChip(
                  label: Text(label),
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
          Text('Reminder', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              InputChip(
                avatar: const Icon(Icons.notifications_none, size: 18),
                label: Text(_remindTime == null
                    ? 'Add reminder'
                    : _remindTime!.format(context)),
                selected: _remindTime != null,
                showCheckmark: false,
                onPressed: _pickReminder,
                onDeleted: _remindTime == null
                    ? null
                    : () => setState(() => _remindTime = null),
                deleteButtonTooltipMessage: 'Remove reminder',
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _submit,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: const Text('Add task'),
          ),
        ],
      ),
    );
  }
}
