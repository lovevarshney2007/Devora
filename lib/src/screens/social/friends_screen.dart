import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devora/src/routes.dart';

import 'package:devora/src/screens/study/study_screen.dart' show promptText;
import 'package:devora/src/state/sync.dart';

final _friendsProvider = FutureProvider.autoDispose((ref) async {
  final user = ref.watch(authUserProvider).valueOrNull;
  final client = ref.watch(supabaseClientProvider);
  if (user == null || client == null) return <Map<String, dynamic>>[];
  final rows = await client.rpc('social_overview');
  return List<Map<String, dynamic>>.from(rows as List);
});

class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  bool _busy = false;

  Future<void> _editUsername({String? current, required bool addFriend}) async {
    final result = await promptText(
      context,
      title: addFriend ? 'Add a friend' : 'Your username',
      label: 'Username',
      hint: '3–24 letters, numbers or underscores',
      initial: current ?? '',
      action: addFriend ? 'Send request' : 'Save',
    );
    if (!mounted || result == null) return;
    final name = result.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(name)) {
      _message('Use 3–24 letters, numbers or underscores.');
      return;
    }
    await _change(
      addFriend ? 'send_friend_request' : 'set_social_username',
      {'p_username': name},
      addFriend ? 'Friend request sent.' : 'Username saved.',
    );
  }

  Future<void> _change(
    String method,
    Map<String, dynamic> params,
    String success,
  ) async {
    final client = ref.read(supabaseClientProvider);
    if (_busy || client?.auth.currentUser == null) return;
    setState(() => _busy = true);
    try {
      final result = await client!.rpc(method, params: params);
      if (!mounted) return;
      ref.invalidate(_friendsProvider);
      _message(result == false
          ? 'No change. Check the username or request.'
          : success);
    } catch (_) {
      if (mounted) _message('Couldn’t update friends. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authUserProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Friends'),
        actions: [
          IconButton(
            tooltip: 'Study teams',
            onPressed: () => context.push(Routes.studyTeams),
            icon: const Icon(Icons.groups_outlined),
          ),
        ],
      ),
      body: user == null
          ? const Center(child: Text('Sign in from Settings to add friends.'))
          : ref.watch(_friendsProvider).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => Center(
                  child: TextButton(
                    onPressed: () => ref.invalidate(_friendsProvider),
                    child: const Text('Couldn’t load friends. Retry'),
                  ),
                ),
                data: (rows) {
                  final own =
                      rows.where((r) => r['relationship'] == 'you').firstOrNull;
                  final username = own?['username'] as String?;
                  return RefreshIndicator(
                    onRefresh: () async => ref.refresh(_friendsProvider.future),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      children: [
                        ListTile(
                          title: Text(username == null
                              ? 'Choose a username'
                              : '@$username'),
                          subtitle: Text(username == null
                              ? 'Accepted friends can see your focus minutes for the last 7 days.'
                              : "${own?['focus_minutes'] ?? 0} min focused in the last 7 days"),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: _busy
                              ? null
                              : () => _editUsername(
                                  current: username, addFriend: false),
                        ),
                        if (username != null)
                          OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _editUsername(addFriend: true),
                            icon: const Icon(Icons.person_add_outlined),
                            label: const Text('Add a friend'),
                          ),
                        for (final row in rows)
                          if (row['relationship'] != 'you') _friend(row),
                      ],
                    ),
                  );
                },
              ),
    );
  }

  Widget _friend(Map<String, dynamic> row) {
    final username = row['username'] as String;
    final relationship = row['relationship'];
    return ListTile(
      title: Text('@$username'),
      subtitle: Text(switch (relationship) {
        'friend' => "${row['focus_minutes']} min focused in the last 7 days",
        'incoming' => 'Friend request',
        _ => 'Request sent',
      }),
      trailing: PopupMenuButton<bool>(
        enabled: !_busy,
        tooltip: 'Manage @$username',
        onSelected: (accept) => _change(
          'respond_to_friend_request',
          {'p_username': username, 'p_accept': accept},
          accept ? 'Friend request accepted.' : 'Connection removed.',
        ),
        itemBuilder: (_) => [
          if (relationship == 'incoming')
            const PopupMenuItem(value: true, child: Text('Accept')),
          PopupMenuItem(
            value: false,
            child: Text(switch (relationship) {
              'friend' => 'Remove friend',
              'incoming' => 'Decline',
              _ => 'Cancel request',
            }),
          ),
        ],
      ),
    );
  }
}
