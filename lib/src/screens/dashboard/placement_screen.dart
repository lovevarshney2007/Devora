import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/placements.dart';
import '../../state/storage.dart';
import '../../state/study.dart' show newId;
import '../../widgets/common.dart';

class PlacementScreen extends ConsumerStatefulWidget {
  const PlacementScreen({super.key});
  @override
  ConsumerState<PlacementScreen> createState() => _PlacementState();
}

class _PlacementState extends ConsumerState<PlacementScreen> {
  Stage? filter;
  Future<void> edit([Application? item]) async {
    final result = await showDialog<Application>(
        context: context, builder: (_) => _Editor(item));
    if (!mounted || result == null) return;
    ref.read(placementsProvider.notifier).put(result);
    setState(() => filter = null);
  }

  void remove(Application item) {
    final n = ref.read(placementsProvider.notifier);
    n.remove(item.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text('Removed ${item.company}'),
          action: SnackBarAction(label: 'Undo', onPressed: () => n.put(item))));
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(placementsProvider);
    final visible = items
        .where((a) => filter == null || a.stage == filter)
        .toList()
      ..sort((a, b) =>
          (a.next ?? DateTime(9999)).compareTo(b.next ?? DateTime(9999)));
    final today = dateOnly(ref.watch(clockProvider)());
    return Scaffold(
        appBar: AppBar(title: const Text('Placements')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('Add application')),
        body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            children: [
              SectionCard(
                  child: Row(children: [
                Expanded(
                    child:
                        StatTile(value: '${items.length}', label: 'Tracked')),
                for (final stage in [Stage.interview, Stage.offer])
                  Expanded(
                      child: StatTile(
                          value:
                              '${items.where((a) => a.stage == stage).length}',
                          label: '${stage.label}s')),
              ])),
              const SizedBox(height: 12),
              SizedBox(
                  height: 52,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final stage in <Stage?>[null, ...Stage.values])
                      Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                              label: Text(stage?.label ?? 'All'),
                              selected: filter == stage,
                              onSelected: (_) =>
                                  setState(() => filter = stage))),
                  ])),
              const SizedBox(height: 8),
              if (visible.isEmpty)
                EmptyState(
                    icon: Icons.work_outline,
                    title:
                        items.isEmpty ? 'Your first application' : 'No matches',
                    message: items.isEmpty
                        ? 'Track saved roles, rounds, offers and decisions on this phone.'
                        : 'Choose another stage.'),
              for (final item in visible)
                Card(
                    child: ListTile(
                  onTap: () => edit(item),
                  title: Text(item.company),
                  subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${item.role} • ${item.stage.label}'),
                        if (item.next != null)
                          Text(
                              'Next • ${formatDate(item.next!)} ${item.next!.year}',
                              style: TextStyle(
                                  color: item.next!.isBefore(today)
                                      ? Theme.of(context).colorScheme.error
                                      : Theme.of(context).colorScheme.primary)),
                        if (item.notes.isNotEmpty)
                          Text(item.notes,
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                      ]),
                  trailing: IconButton(
                      tooltip: 'Remove application',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => remove(item)),
                )),
            ]));
  }
}

class _Editor extends StatefulWidget {
  const _Editor(this.item);
  final Application? item;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final form = GlobalKey<FormState>();
  late String company = widget.item?.company ?? '',
      role = widget.item?.role ?? '',
      notes = widget.item?.notes ?? '';
  late Stage stage = widget.item?.stage ?? Stage.applied;
  late DateTime? next = widget.item?.next;
  String? requiredText(String? s) =>
      (s ?? '').trim().isEmpty ? 'Required' : null;
  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(
              widget.item == null ? 'New application' : 'Edit application'),
          scrollable: true,
          content: Form(
              key: form,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                    initialValue: company,
                    decoration: const InputDecoration(labelText: 'Company'),
                    validator: requiredText,
                    onChanged: (v) => company = v),
                const SizedBox(height: 12),
                TextFormField(
                    initialValue: role,
                    decoration: const InputDecoration(labelText: 'Role'),
                    validator: requiredText,
                    onChanged: (v) => role = v),
                const SizedBox(height: 12),
                DropdownButtonFormField<Stage>(
                    initialValue: stage,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Stage'),
                    items: [
                      for (final s in Stage.values)
                        DropdownMenuItem(value: s, child: Text(s.label))
                    ],
                    onChanged: (s) => stage = s!),
                Row(children: [
                  Expanded(
                      child: TextButton.icon(
                          icon: const Icon(Icons.event),
                          label: Text(next == null
                              ? 'Next date'
                              : '${formatDate(next!)} ${next!.year}'),
                          onPressed: () async {
                            final date = await showDatePicker(
                                context: context,
                                firstDate: DateTime(2000),
                                lastDate: DateTime(2100),
                                initialDate: next ?? DateTime.now());
                            if (date != null && mounted) {
                              setState(() => next = date);
                            }
                          })),
                  if (next != null)
                    IconButton(
                        tooltip: 'Clear date',
                        onPressed: () => setState(() => next = null),
                        icon: const Icon(Icons.clear)),
                ]),
                TextFormField(
                    initialValue: notes,
                    decoration: const InputDecoration(labelText: 'Notes'),
                    maxLines: 3,
                    onChanged: (v) => notes = v),
              ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () {
                  if (form.currentState!.validate()) {
                    Navigator.pop(
                        context,
                        Application(
                            id: widget.item?.id ?? newId(),
                            company: company.trim(),
                            role: role.trim(),
                            stage: stage,
                            notes: notes.trim(),
                            next: next));
                  }
                },
                child: const Text('Save')),
          ]);
}
