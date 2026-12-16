import '../../state/adaptive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/storage.dart';
import '../../state/tasks.dart';
import '../../widgets/common.dart';
import '../../widgets/task_tile.dart';

List<Task> suggestPlan(List<Task> tasks, DateTime day, DateTime now,
    {required int start,
    required int end,
    required int minutes,
    Set<String> excluded = const {}}) {
  final pending = tasks
      .where((t) =>
          !t.done &&
          !t.isScheduled &&
          !excluded.contains(t.id) &&
          !(t.due?.isAfter(dateOnly(day)) ?? false))
      .toList()
    ..sort(comparePlanOrder);
  final plan = <Task>[];
  final duration = Duration(minutes: minutes);
  for (final task in pending) {
    final slot = nextFreeSlot(
        tasks: [...tasks, ...plan],
        day: day,
        now: now,
        duration: duration,
        dayStart: start,
        dayEnd: end);
    if (slot == null) break;
    plan.add(task.copyWith(
        startAt: () => slot,
        due: () => dateOnly(slot),
        duration: () => duration));
  }
  return plan;
}

class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});
  @override
  ConsumerState<PlannerScreen> createState() => _PlannerState();
}

class _PlannerState extends ConsumerState<PlannerScreen> {
  final topic = TextEditingController();
  @override
  void dispose() {
    topic.dispose();
    super.dispose();
  }

  int offset = 0, start = 6, end = 23, minutes = 30;
  final excluded = <String>{};
  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final day = DateTime(now.year, now.month, now.day + offset);
    final all = ref.watch(tasksProvider);
    final plan = suggestPlan(all, day, now,
        start: start, end: end, minutes: minutes, excluded: excluded);
    final pending = all
        .where(
            (t) => !t.done && !t.isScheduled && !(t.due?.isAfter(day) ?? false))
        .toList()
      ..sort(comparePlanOrder);
    final byId = {for (final t in plan) t.id: t};
    Widget hour(String label, int value, int min, int max,
            ValueChanged<int> change) =>
        Expanded(
            child: DropdownButtonFormField<int>(
                initialValue: value,
                key: ValueKey('$label$value'),
                isExpanded: true,
                decoration: InputDecoration(labelText: label),
                items: [
                  for (int i = min; i <= max; i++)
                    DropdownMenuItem(
                        value: i,
                        child: Text(
                            TimeOfDay(hour: i % 24, minute: 0).format(context)))
                ],
                onChanged: (v) => setState(() => change(v!))));
    return Scaffold(
        appBar: AppBar(title: const Text('Daily planner')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          SegmentedButton<int>(segments: const [
            ButtonSegment(value: 0, label: Text('Today')),
            ButtonSegment(value: 1, label: Text('Tomorrow'))
          ], selected: {
            offset
          }, onSelectionChanged: (s) => setState(() => offset = s.first)),
          const SizedBox(height: 16),
          SectionCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Text(formatDate(day),
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(children: [
                  hour('From', start, 0, end - 1, (v) => start = v),
                  const SizedBox(width: 12),
                  hour('Until', end, start + 1, 24, (v) => end = v)
                ]),
                const SizedBox(height: 16),
                const Text('Minutes per task'),
                const SizedBox(height: 4),
                SegmentedButton<int>(
                    style: const ButtonStyle(
                        padding: WidgetStatePropertyAll(EdgeInsets.zero)),
                    showSelectedIcon: false,
                    segments: [
                      for (final i in [15, 30, 45, 60])
                        ButtonSegment(value: i, label: Text('$i'))
                    ],
                    selected: {minutes},
                    onSelectionChanged: (s) =>
                        setState(() => minutes = s.first)),
                const SizedBox(height: 12),
                const Text(
                    'Oldest due first. Scheduled tasks and reminders stay fixed. Due dates move to this day.',
                    style: TextStyle(fontSize: 12)),
              ])),
          const SizedBox(height: 20),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Adaptive planner'),
            subtitle: const Text(
                'Move missed blocks now and on app open or return. Find space over 7 days, 06:00–23:00. Reminders move too.'),
            value: ref.watch(adaptiveProvider),
            onChanged: ref.read(adaptiveProvider.notifier).enable,
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Smart revision'),
            subtitle: const Text('Review after 1, 3, 7, 15 and 30 days'),
            children: [
              TextField(
                  controller: topic,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Study topic')),
              OutlinedButton(
                  onPressed: () {
                    final count = ref
                        .read(adaptiveProvider.notifier)
                        .scheduleRevision(topic.text);
                    final message = topic.text.trim().isEmpty
                        ? 'Enter a study topic'
                        : count == 0
                            ? 'Already scheduled'
                            : 'Added $count revision tasks';
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(message)));
                    if (count > 0) topic.clear();
                  },
                  child: const Text('Schedule revision')),
            ],
          ),
          const SizedBox(height: 12),
          if (pending.isEmpty)
            const Text(
                'Add an unscheduled task due by this day to get started.'),
          for (final t in pending)
            Card(
                child: CheckboxListTile(
                    value: !excluded.contains(t.id),
                    title: Text(t.title),
                    subtitle: Text(byId.containsKey(t.id)
                        ? formatBlock(context, byId[t.id]!)
                        : excluded.contains(t.id)
                            ? 'Skipped'
                            : 'No free slot'),
                    onChanged: (v) => setState(() {
                          if (v!) {
                            excluded.remove(t.id);
                          } else {
                            excluded.add(t.id);
                          }
                        }))),
        ]),
        bottomNavigationBar: SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('${plan.length} of ${pending.length} tasks fit',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 6),
                      FilledButton.icon(
                          icon: const Icon(Icons.event_available),
                          label: const Text('Apply plan'),
                          onPressed: plan.isEmpty
                              ? null
                              : () {
                                  final latest = ref.read(clockProvider)();
                                  if (plan.first.startAt!.isBefore(latest)) {
                                    setState(() {});
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                'Start time passed. Review the updated slots.')));
                                    return;
                                  }
                                  for (final t in plan) {
                                    ref.read(tasksProvider.notifier).update(t);
                                  }
                                  Navigator.pop(context);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(
                                              'Scheduled ${plan.length} tasks for ${formatDate(day)}')));
                                })
                    ]))));
  }
}
