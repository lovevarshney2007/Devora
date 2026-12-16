import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:devora/src/screens/study/materials_tab.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/study.dart';
import 'package:devora/src/widgets/common.dart';

/// Asks for one line (or several, with [multiline]) of text.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String? hint,
  bool multiline = false,
  String action = 'Save',
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _PromptDialog(
        title: title,
        label: label,
        initial: initial,
        hint: hint,
        multiline: multiline,
        action: action,
      ),
    );

class _PromptDialog extends StatefulWidget {
  final String title, label, initial, action;
  final String? hint;
  final bool multiline;

  const _PromptDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.hint,
    required this.multiline,
    required this.action,
  });

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);
  bool _empty = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_ctrl.text.trim().isEmpty) {
      setState(() => _empty = true);
      return;
    }
    Navigator.pop(context, _ctrl.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _ctrl,
          autofocus: true,
          minLines: widget.multiline ? 4 : 1,
          maxLines: widget.multiline ? 10 : 1,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            errorText: _empty ? 'This can’t be empty' : null,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_empty) setState(() => _empty = false);
          },
          onSubmitted: widget.multiline ? null : (_) => _submit(),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: Text(widget.action)),
        ],
      );
}

Future<bool> confirmDelete(BuildContext context, String what) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete $what?'),
        content: const Text('This can’t be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    ) ??
    false;

Future<void> openLink(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  final ok = uri != null &&
      uri.hasScheme &&
      await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Couldn’t open the link')));
  }
}

const _pasteHint = 'One per line. You can paste a list.';

class StudyScreen extends StatelessWidget {
  const StudyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Study'),
          bottom: const TabBar(isScrollable: true, tabs: [
            Tab(text: 'Sheets'),
            Tab(text: 'Subjects'),
            Tab(text: 'Playlists'),
            Tab(text: 'AKTU'),
          ]),
        ),
        body: const TabBarView(children: [
          _SheetsTab(),
          _SubjectsTab(),
          _PlaylistsTab(),
          MaterialsTab(),
        ]),
      ),
    );
  }
}

class _ProgressLine extends StatelessWidget {
  final double value;
  final String label;
  const _ProgressLine({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: value, minHeight: 6),
        ),
        const SizedBox(height: 4),
        Text(label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

// ------------------------------------------------------------------ Sheets

class _SheetsTab extends ConsumerWidget {
  const _SheetsTab();

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await promptText(context,
        title: 'New sheet', label: 'Name', hint: 'e.g. DSA – Arrays');
    if (name == null || !context.mounted) return;
    final items = await promptText(context,
        title: 'Add items',
        label: 'Problems or topics',
        hint: _pasteHint,
        multiline: true,
        action: 'Add');
    if (!context.mounted) return;
    final id =
        ref.read(sheetsProvider.notifier).create(name, items ?? '');
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SheetDetailScreen(sheetId: id)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheets = ref.watch(sheetsProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'sheet',
        onPressed: () => _create(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New sheet'),
      ),
      body: sheets.isEmpty
          ? const EmptyState(
              icon: Icons.fact_check_outlined,
              title: 'No sheets yet',
              message: 'Make a checklist of problems or topics and mark each '
                  'one done or “revise”, with notes.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                for (final s in sheets) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) =>
                                  SheetDetailScreen(sheetId: s.id))),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.name,
                                style: Theme.of(context).textTheme.titleMedium),
                            _ProgressLine(
                              value: s.progress,
                              label: '${s.count(ItemStatus.done)} of '
                                  '${s.items.length} done'
                                  '${s.count(ItemStatus.revise) > 0 ? ' • ${s.count(ItemStatus.revise)} to revise' : ''}',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
    );
  }
}

enum _SheetFilter { all, todo, revise, done }

class SheetDetailScreen extends ConsumerStatefulWidget {
  final String sheetId;
  const SheetDetailScreen({super.key, required this.sheetId});

  @override
  ConsumerState<SheetDetailScreen> createState() => _SheetDetailScreenState();
}

class _SheetDetailScreenState extends ConsumerState<SheetDetailScreen> {
  _SheetFilter _filter = _SheetFilter.all;

  SheetsNotifier get _n => ref.read(sheetsProvider.notifier);

  @override
  Widget build(BuildContext context) {
    final sheet = ref.watch(sheetsProvider
        .select((l) => l.where((s) => s.id == widget.sheetId).firstOrNull));
    if (sheet == null) return const Scaffold();
    final items = sheet.items.where((i) => switch (_filter) {
          _SheetFilter.all => true,
          _SheetFilter.todo => i.status == ItemStatus.todo,
          _SheetFilter.revise => i.status == ItemStatus.revise,
          _SheetFilter.done => i.status == ItemStatus.done,
        });

    return Scaffold(
      appBar: AppBar(
        title: Text(sheet.name),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'rename') {
                final name = await promptText(context,
                    title: 'Rename sheet', label: 'Name', initial: sheet.name);
                if (name != null) _n.put(sheet.copyWith(name: name.trim()));
              } else if (v == 'delete') {
                if (await confirmDelete(context, 'this sheet') &&
                    context.mounted) {
                  Navigator.pop(context);
                  _n.remove(sheet.id);
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'delete', child: Text('Delete sheet')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final text = await promptText(context,
              title: 'Add items',
              label: 'Problems or topics',
              hint: _pasteHint,
              multiline: true,
              action: 'Add');
          if (text != null) _n.addItems(sheet.id, text);
        },
        icon: const Icon(Icons.add),
        label: const Text('Add items'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _ProgressLine(
              value: sheet.progress,
              label: '${(sheet.progress * 100).round()}% complete • '
                  '${sheet.count(ItemStatus.done)}/${sheet.items.length}',
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(children: [
              for (final f in _SheetFilter.values) ...[
                ChoiceChip(
                  label: Text(switch (f) {
                    _SheetFilter.all => 'All ${sheet.items.length}',
                    _SheetFilter.todo =>
                      'To do ${sheet.count(ItemStatus.todo)}',
                    _SheetFilter.revise =>
                      'Revise ${sheet.count(ItemStatus.revise)}',
                    _SheetFilter.done =>
                      'Done ${sheet.count(ItemStatus.done)}',
                  }),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
                const SizedBox(width: 8),
              ],
            ]),
          ),
          if (items.isEmpty)
            const EmptyState(
              icon: Icons.inbox_outlined,
              title: 'Nothing here',
              message: 'Items with this status show up here.',
            ),
          for (final item in items) _itemTile(sheet.id, item),
        ],
      ),
    );
  }

  Widget _itemTile(String sheetId, SheetItem item) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      leading: Checkbox(
        value: item.status == ItemStatus.done,
        onChanged: (v) => _n.updateItem(sheetId,
            item.copyWith(status: v! ? ItemStatus.done : ItemStatus.todo)),
      ),
      title: Text(
        item.title,
        style: item.status == ItemStatus.done
            ? TextStyle(
                decoration: TextDecoration.lineThrough,
                color: cs.onSurfaceVariant)
            : null,
      ),
      subtitle: item.note.isEmpty
          ? null
          : Text(item.note, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        tooltip: item.status == ItemStatus.revise
            ? 'Remove from revise'
            : 'Mark for revision',
        icon: Icon(
          item.status == ItemStatus.revise
              ? Icons.replay_circle_filled
              : Icons.replay,
          color: item.status == ItemStatus.revise ? Colors.orange : null,
        ),
        onPressed: () => _n.updateItem(
            sheetId,
            item.copyWith(
                status: item.status == ItemStatus.revise
                    ? ItemStatus.todo
                    : ItemStatus.revise)),
      ),
      onTap: () => _editItem(sheetId, item),
    );
  }

  Future<void> _editItem(String sheetId, SheetItem item) async {
    final note = TextEditingController(text: item.note);
    final title = TextEditingController(text: item.title);
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit item'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'Title')),
          const SizedBox(height: 12),
          TextField(
            controller: note,
            minLines: 2,
            maxLines: 6,
            decoration: const InputDecoration(
                labelText: 'Notes', hintText: 'Approach, mistakes, link…'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('Delete')),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('Save')),
        ],
      ),
    );
    if (action == 'save') {
      _n.updateItem(
          sheetId,
          item.copyWith(
              title: title.text.trim().isEmpty ? item.title : title.text.trim(),
              note: note.text.trim()));
    } else if (action == 'delete') {
      _n.removeItem(sheetId, item.id);
    }
    note.dispose();
    title.dispose();
  }
}

// ---------------------------------------------------------------- Subjects

String examCountdown(DateTime exam, DateTime now) {
  final days = dateOnly(exam).difference(dateOnly(now)).inDays;
  if (days < 0) return 'Exam done';
  if (days == 0) return 'Exam today';
  if (days == 1) return 'Exam tomorrow';
  return 'Exam in $days days';
}

String attendanceAdvice(Subject s) {
  if (s.held == 0) return 'No classes marked yet';
  final m = s.attendanceMargin;
  if (m > 0) return 'You can miss $m more ${m == 1 ? 'class' : 'classes'}';
  if (m == 0) return 'Don’t miss the next class';
  final n = -m;
  return 'Attend the next $n ${n == 1 ? 'class' : 'classes'} to reach '
      '${s.required}%';
}

class _SubjectsTab extends ConsumerWidget {
  const _SubjectsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subjects = ref.watch(subjectsProvider);
    final now = ref.watch(clockProvider)();
    final theme = Theme.of(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'subject',
        onPressed: () async {
          final name = await promptText(context,
              title: 'New subject', label: 'Subject name');
          if (name == null) return;
          ref
              .read(subjectsProvider.notifier)
              .add(Subject(id: newId(), name: name.trim()));
        },
        icon: const Icon(Icons.add),
        label: const Text('Add subject'),
      ),
      body: subjects.isEmpty
          ? const EmptyState(
              icon: Icons.school_outlined,
              title: 'No subjects yet',
              message: 'Add your subjects to track attendance, the syllabus '
                  'and count down to exams.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                for (final s in subjects) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) =>
                                  SubjectDetailScreen(subjectId: s.id))),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                  child: Text(s.name,
                                      style: theme.textTheme.titleMedium)),
                              if (s.attendance != null)
                                Text(
                                  '${(s.attendance! * 100).round()}%',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                      color: s.attendanceMargin < 0
                                          ? theme.colorScheme.error
                                          : Colors.green.shade600),
                                ),
                            ]),
                            const SizedBox(height: 4),
                            Text(
                              [
                                attendanceAdvice(s),
                                if (s.examAt != null)
                                  examCountdown(s.examAt!, now),
                              ].join(' • '),
                              style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant),
                            ),
                            if (s.syllabus.isNotEmpty)
                              _ProgressLine(
                                value: s.syllabusProgress,
                                label:
                                    'Syllabus ${(s.syllabusProgress * 100).round()}% covered',
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
    );
  }
}

class SubjectDetailScreen extends ConsumerWidget {
  final String subjectId;
  const SubjectDetailScreen({super.key, required this.subjectId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(subjectsProvider
        .select((l) => l.where((x) => x.id == subjectId).firstOrNull));
    if (s == null) return const Scaffold();
    final n = ref.read(subjectsProvider.notifier);
    final now = ref.watch(clockProvider)();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.name),
        actions: [
          IconButton(
            tooltip: 'Delete subject',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (await confirmDelete(context, s.name) && context.mounted) {
                Navigator.pop(context);
                n.remove(s.id);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionHeader('Attendance'),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.attendance == null
                      ? 'No classes yet'
                      : '${(s.attendance! * 100).toStringAsFixed(1)}% '
                          '(${s.attended}/${s.held})',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(attendanceAdvice(s)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => n.markClass(s.id, present: true),
                      icon: const Icon(Icons.check),
                      label: const Text('Present'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => n.markClass(s.id, present: false),
                      icon: const Icon(Icons.close),
                      label: const Text('Absent'),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  TextButton(
                    onPressed: () => _editCounts(context, n, s),
                    child: const Text('Edit counts'),
                  ),
                  const Spacer(),
                  const Text('Required'),
                  const SizedBox(width: 8),
                  DropdownButton<int>(
                    value: s.required,
                    items: [
                      for (final r in const [60, 65, 70, 75, 80, 85, 90])
                        DropdownMenuItem(value: r, child: Text('$r%')),
                    ],
                    onChanged: (r) => n.put(s.copyWith(required: r)),
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const SectionHeader('Exam'),
          SectionCard(
            child: Row(children: [
              Expanded(
                child: Text(s.examAt == null
                    ? 'No exam date'
                    : '${formatDate(s.examAt!)} • ${examCountdown(s.examAt!, now)}'),
              ),
              TextButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: s.examAt ?? now,
                    firstDate: DateTime(now.year - 1),
                    lastDate: DateTime(now.year + 3),
                  );
                  if (d != null) n.put(s.copyWith(examAt: () => d));
                },
                child: Text(s.examAt == null ? 'Set date' : 'Change'),
              ),
              if (s.examAt != null)
                IconButton(
                  tooltip: 'Clear exam date',
                  icon: const Icon(Icons.close),
                  onPressed: () => n.put(s.copyWith(examAt: () => null)),
                ),
            ]),
          ),
          const SizedBox(height: 24),
          SectionHeader(
            'Syllabus',
            trailing: TextButton.icon(
              onPressed: () async {
                final t = await promptText(context,
                    title: 'Add topics',
                    label: 'Topics',
                    hint: _pasteHint,
                    multiline: true,
                    action: 'Add');
                if (t != null) n.addTopics(s.id, t);
              },
              icon: const Icon(Icons.add),
              label: const Text('Add topics'),
            ),
          ),
          if (s.syllabus.isEmpty)
            const SectionCard(
              child: Text('Paste your syllabus units or topics to tick them '
                  'off as you study.'),
            )
          else
            Card(
              margin: EdgeInsets.zero,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: _ProgressLine(
                      value: s.syllabusProgress,
                      label:
                          '${(s.syllabusProgress * 100).round()}% covered'),
                ),
                for (final t in s.syllabus)
                  CheckboxListTile(
                    value: t.status == ItemStatus.done,
                    onChanged: (_) => n.toggleTopic(s.id, t.id),
                    title: Text(t.title),
                    controlAffinity: ListTileControlAffinity.leading,
                    secondary: IconButton(
                      tooltip: 'Remove topic',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => n.removeTopic(s.id, t.id),
                    ),
                  ),
              ]),
            ),
        ],
      ),
    );
  }

  Future<void> _editCounts(
      BuildContext context, SubjectsNotifier n, Subject s) async {
    final attended = TextEditingController(text: '${s.attended}');
    final held = TextEditingController(text: '${s.held}');
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Edit attendance'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: attended,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Classes attended'),
            ),
            TextField(
              controller: held,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                  labelText: 'Classes held', errorText: error),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final a = int.tryParse(attended.text) ?? 0;
                final h = int.tryParse(held.text) ?? 0;
                if (a > h) {
                  setState(() => error = 'Can’t be less than attended');
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      n.put(s.copyWith(
          attended: int.tryParse(attended.text) ?? 0,
          held: int.tryParse(held.text) ?? 0));
    }
    attended.dispose();
    held.dispose();
  }
}

// --------------------------------------------------------------- Playlists

class _PlaylistsTab extends ConsumerWidget {
  const _PlaylistsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(playlistsProvider);
    final theme = Theme.of(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'playlist',
        onPressed: () async {
          final p = await showDialog<Playlist>(
              context: context, builder: (_) => const _PlaylistDialog());
          if (p != null) ref.read(playlistsProvider.notifier).add(p);
        },
        icon: const Icon(Icons.add),
        label: const Text('Add playlist'),
      ),
      body: lists.isEmpty
          ? const EmptyState(
              icon: Icons.playlist_play,
              title: 'No playlists yet',
              message: 'Add a YouTube course playlist and tick videos as you '
                  'watch them.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                for (final p in lists) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) =>
                                  PlaylistDetailScreen(playlistId: p.id))),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.title, style: theme.textTheme.titleMedium),
                            _ProgressLine(
                              value: p.progress,
                              label: p.next == null
                                  ? 'Finished • ${p.videos} videos'
                                  : '${p.watched.length} of ${p.videos} watched'
                                      ' • next: video ${p.next}',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
    );
  }
}

class _PlaylistDialog extends StatefulWidget {
  final Playlist? initial;
  const _PlaylistDialog({this.initial});

  @override
  State<_PlaylistDialog> createState() => _PlaylistDialogState();
}

class _PlaylistDialogState extends State<_PlaylistDialog> {
  late final _title = TextEditingController(text: widget.initial?.title);
  late final _url = TextEditingController(text: widget.initial?.url);
  late final _count =
      TextEditingController(text: widget.initial?.videos.toString());
  String? _titleErr, _urlErr, _countErr;

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    _count.dispose();
    super.dispose();
  }

  void _save() {
    final n = int.tryParse(_count.text) ?? 0;
    final url = _url.text.trim();
    setState(() {
      _titleErr = _title.text.trim().isEmpty ? 'Add a title' : null;
      _countErr = n < 1 || n > 500 ? 'Between 1 and 500' : null;
      _urlErr = url.isNotEmpty && !looksLikeYoutubePlaylist(url)
          ? 'Paste a YouTube playlist link'
          : null;
    });
    if (_titleErr != null || _countErr != null || _urlErr != null) return;
    final base = widget.initial;
    Navigator.pop(
      context,
      base == null
          ? Playlist(
              id: newId(), title: _title.text.trim(), url: url, videos: n)
          : base.copyWith(title: _title.text.trim(), url: url, videos: n),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.initial == null ? 'Add playlist' : 'Edit playlist'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _title,
              autofocus: widget.initial == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                  labelText: 'Title',
                  hintText: 'e.g. DBMS full course',
                  errorText: _titleErr),
            ),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                  labelText: 'YouTube link (optional)', errorText: _urlErr),
            ),
            TextField(
              controller: _count,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                  labelText: 'Number of videos', errorText: _countErr),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}

class PlaylistDetailScreen extends ConsumerWidget {
  final String playlistId;
  const PlaylistDetailScreen({super.key, required this.playlistId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(playlistsProvider
        .select((l) => l.where((x) => x.id == playlistId).firstOrNull));
    if (p == null) return const Scaffold();
    final n = ref.read(playlistsProvider.notifier);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(p.title),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') {
                final e = await showDialog<Playlist>(
                    context: context,
                    builder: (_) => _PlaylistDialog(initial: p));
                if (e != null) n.put(e);
              } else if (v == 'delete' &&
                  await confirmDelete(context, 'this playlist') &&
                  context.mounted) {
                Navigator.pop(context);
                n.remove(p.id);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Delete playlist')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ProgressLine(
            value: p.progress,
            label: '${(p.progress * 100).round()}% • '
                '${p.watched.length} of ${p.videos} videos watched',
          ),
          const SizedBox(height: 16),
          Row(children: [
            if (p.url.isNotEmpty)
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => openLink(context, p.url),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(p.next == null
                      ? 'Open on YouTube'
                      : 'Watch video ${p.next}'),
                ),
              ),
            if (p.url.isNotEmpty && p.next != null) const SizedBox(width: 12),
            if (p.next != null)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => n.toggle(p.id, p.next!),
                  icon: const Icon(Icons.check),
                  label: Text('Done with ${p.next}'),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          Text('Tap a video to mark it watched. Long-press to mark all up to it.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 1; i <= p.videos; i++)
                _VideoChip(
                  number: i,
                  watched: p.watched.contains(i),
                  onTap: () => n.toggle(p.id, i),
                  onLongPress: () => n.watchedUpTo(p.id, i),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VideoChip extends StatelessWidget {
  final int number;
  final bool watched;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _VideoChip({
    required this.number,
    required this.watched,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      checked: watched,
      label: 'Video $number',
      child: Material(
        color: watched ? cs.primary : cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Text(
                '$number',
                style: TextStyle(
                  color: watched ? cs.onPrimary : cs.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
