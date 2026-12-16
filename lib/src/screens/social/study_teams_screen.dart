import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/src/screens/study/study_screen.dart' show promptText;
import 'package:devora/src/state/study.dart';
import 'package:devora/src/state/sync.dart';

final _teamsProvider = FutureProvider.autoDispose((ref) async {
  final user = ref.watch(authUserProvider).valueOrNull;
  final client = ref.watch(supabaseClientProvider);
  if (user == null || client == null) return <Map<String, dynamic>>[];
  return List<Map<String, dynamic>>.from(
    await client.rpc('study_teams_overview') as List,
  );
});

class StudyTeamsScreen extends ConsumerStatefulWidget {
  const StudyTeamsScreen({super.key});

  @override
  ConsumerState<StudyTeamsScreen> createState() => _StudyTeamsScreenState();
}

class _StudyTeamsScreenState extends ConsumerState<StudyTeamsScreen> {
  bool _busy = false;

  Future<void> _run(String method, Map<String, dynamic> params) async {
    final client = ref.read(supabaseClientProvider);
    if (_busy || client?.auth.currentUser == null) return;
    setState(() => _busy = true);
    try {
      final result = await client!.rpc(method, params: params);
      if (!mounted) return;
      if (result == false)
        _message('No change. Check the team or invite code.');
      ref.invalidate(_teamsProvider);
    } catch (_) {
      if (mounted)
        _message(
            'Couldn’t update the team. Check your username and connection.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _create() async {
    final name =
        await promptText(context, title: 'New study team', label: 'Team name');
    if (!mounted || name == null) return;
    final target = await promptText(context,
        title: 'Weekly team target',
        label: 'Total focus minutes',
        initial: '300');
    if (!mounted || target == null) return;
    final minutes = int.tryParse(target.trim());
    if (name.trim().length > 80 ||
        minutes == null ||
        minutes < 1 ||
        minutes > 10080) {
      _message(
          'Enter a name up to 80 characters and a target from 1 to 10,080 minutes.');
      return;
    }
    await _run(
        'create_study_team', {'p_name': name.trim(), 'p_target': minutes});
  }

  Future<void> _join() async {
    final code = await promptText(context,
        title: 'Join a study team', label: 'Invite code', action: 'Join');
    if (!mounted || code == null) return;
    final value = code.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
        .hasMatch(value)) {
      _message('Enter the invite code from the team owner.');
      return;
    }
    await _run('join_study_team', {'p_code': value});
  }

  Future<void> _share(String teamId) async {
    final sheets =
        ref.read(sheetsProvider).where((s) => s.items.isNotEmpty).toList();
    if (sheets.isEmpty) {
      _message('Create a study sheet with at least one item first.');
      return;
    }
    final selected = await showDialog<StudySheet>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Share a copy of a study sheet'),
        children: [
          for (final sheet in sheets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, sheet),
              child: Text(sheet.name),
            ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    if (selected.items.length > 100 || selected.name.length > 160) {
      _message(
          'A shared sheet supports up to 100 items and a 160-character title.');
      return;
    }
    await _run('share_study_sheet', {
      'p_team': teamId,
      'p_title': selected.name,
      'p_items': [for (final item in selected.items) item.title],
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authUserProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Study teams')),
      body: user == null
          ? const Center(child: Text('Sign in from Settings to join a team.'))
          : ref.watch(_teamsProvider).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => Center(
                    child: TextButton(
                  onPressed: () => ref.invalidate(_teamsProvider),
                  child: const Text('Couldn’t load study teams. Retry'),
                )),
                data: (teams) => RefreshIndicator(
                  onRefresh: () async => ref.refresh(_teamsProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(spacing: 8, children: [
                        FilledButton(
                            onPressed: _busy ? null : _create,
                            child: const Text('Create team')),
                        OutlinedButton(
                            onPressed: _busy ? null : _join,
                            child: const Text('Join team')),
                      ]),
                      if (teams.isEmpty)
                        const ListTile(
                          title: Text('No study teams yet'),
                          subtitle: Text(
                              'Set a username in Friends before creating or joining a team.'),
                        ),
                      for (final team in teams) _team(team),
                    ],
                  ),
                ),
              ),
    );
  }

  Widget _team(Map<String, dynamic> team) {
    final id = team['id'] as String;
    final target = team['weekly_target_minutes'] as int;
    final leaders =
        List<Map<String, dynamic>>.from(team['leaderboard'] as List);
    final sheets = List<Map<String, dynamic>>.from(team['sheets'] as List);
    final total = leaders.fold(0, (sum, row) => sum + (row['minutes'] as int));
    final code = team['join_code'] as String?;
    return ExpansionTile(
      key: PageStorageKey(id),
      title: Text(team['name'] as String),
      subtitle: Text('$total / $target focus minutes this week (UTC)'),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (code != null)
          ListTile(
            leading: const Icon(Icons.copy),
            title: const Text('Copy invite code'),
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: code));
              if (mounted) _message('Invite code copied.');
            },
          )
        else
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Leave team'),
            onTap:
                _busy ? null : () => _run('leave_study_team', {'p_team': id}),
          ),
        const ListTile(title: Text('Weekly focus leaderboard')),
        for (final row in leaders)
          ListTile(
              title: Text("@${row['username']}"),
              trailing: Text("${row['minutes']} min")),
        ListTile(
          leading: const Icon(Icons.post_add),
          title: const Text('Share a study sheet'),
          onTap: _busy ? null : () => _share(id),
        ),
        for (final sheet in sheets) _sheet(sheet),
      ],
    );
  }

  Widget _sheet(Map<String, dynamic> sheet) {
    final items = List<String>.from(sheet['items'] as List);
    final checks = List<Map<String, dynamic>>.from(sheet['checks'] as List);
    return ExpansionTile(
      key: PageStorageKey(sheet['id']),
      title: Text(sheet['title'] as String),
      children: [
        for (final (index, title) in items.indexed)
          Builder(builder: (_) {
            final checked =
                checks.where((check) => check['index'] == index).toList();
            return CheckboxListTile(
              title: Text(title),
              subtitle: checked.isEmpty
                  ? null
                  : Text(
                      "Done by ${checked.map((check) => '@${check['username']}').join(', ')}"),
              value: checked.any((check) => check['mine'] == true),
              onChanged: _busy
                  ? null
                  : (done) => _run('check_study_team_item', {
                        'p_sheet': sheet['id'],
                        'p_index': index,
                        'p_done': done == true,
                      }),
            );
          }),
      ],
    );
  }
}
