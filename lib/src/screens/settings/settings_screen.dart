import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devora/src/config/env.dart';
import 'package:devora/src/routes.dart';
import 'package:devora/src/services/notifications.dart';
import 'package:devora/src/state/study_reminder.dart';
import 'package:devora/src/state/sync.dart';
import 'package:devora/src/state/theme_mode.dart';
import 'package:devora/src/widgets/common.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (Env.supabaseConfigured) ...[
            const SectionHeader('Account'),
            const _AccountCard(),
            const SizedBox(height: 24),
          ],
          const SectionHeader('Reminders'),
          const _RemindersCard(),
          const SizedBox(height: 24),
          const SectionHeader('Appearance'),
          const _ThemeCard(),
        ],
      ),
    );
  }
}

class _AccountCard extends ConsumerWidget {
  const _AccountCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider).valueOrNull;
    final status = ref.watch(syncStatusProvider);
    final theme = Theme.of(context);

    if (user == null) {
      return Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('Sign in to back up and sync'),
          subtitle: const Text('Keep your tasks and focus history safe '
              'across devices.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(Routes.account),
        ),
      );
    }

    final (statusText, statusColor) = switch (status) {
      SyncRunning() => ('Syncing…', theme.colorScheme.onSurfaceVariant),
      SyncOk(:final at) => (
          'Synced at ${TimeOfDay.fromDateTime(at).format(context)}',
          theme.colorScheme.onSurfaceVariant
        ),
      SyncFailed(:final message) => (message, theme.colorScheme.error),
      SyncIdle() => ('Not synced yet', theme.colorScheme.onSurfaceVariant),
    };

    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(user.email ?? 'Signed in'),
            subtitle: Text(statusText, style: TextStyle(color: statusColor)),
            trailing: IconButton(
              tooltip: 'Sync now',
              icon: const Icon(Icons.sync),
              onPressed: status is SyncRunning
                  ? null
                  : () => ref.read(syncServiceProvider).syncAll(),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Sign out?'),
                  content: const Text('Your data stays on this device. '
                      'Sign in again any time to resume syncing.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Sign out')),
                  ],
                ),
              );
              if (ok == true) {
                await ref.read(supabaseClientProvider)?.auth.signOut();
                ref.read(syncStatusProvider.notifier).state = const SyncIdle();
              }
            },
          ),
        ],
      ),
    );
  }
}

class _RemindersCard extends ConsumerStatefulWidget {
  const _RemindersCard();

  @override
  ConsumerState<_RemindersCard> createState() => _RemindersCardState();
}

class _RemindersCardState extends ConsumerState<_RemindersCard> {
  bool? _exact;

  @override
  void initState() {
    super.initState();
    _refreshExact();
  }

  Future<void> _refreshExact() async {
    final v = await ref.read(notificationServiceProvider).canScheduleExact();
    if (mounted) setState(() => _exact = v);
  }

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(studyReminderProvider);
    final n = ref.read(studyReminderProvider.notifier);

    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.alarm),
            title: const Text('Daily study reminder'),
            subtitle: Text(r.enabled
                ? 'Every day at ${r.time.format(context)}'
                : 'Off'),
            value: r.enabled,
            onChanged: (v) async {
              final ok = await n.setEnabled(v);
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Notifications are blocked. Allow them in '
                      'system settings to get reminders.'),
                ));
              }
            },
          ),
          ListTile(
            enabled: r.enabled,
            leading: const Icon(Icons.schedule),
            title: const Text('Reminder time'),
            trailing: Text(r.time.format(context)),
            onTap: () async {
              final t = await showTimePicker(context: context, initialTime: r.time);
              if (t != null) await n.setTime(t);
            },
          ),
          if (_exact == false) ...[
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('On-time reminders are off'),
              subtitle: const Text('Reminders may arrive a few minutes late.'),
              trailing: TextButton(
                onPressed: () async {
                  await ref.read(notificationServiceProvider).requestExactPermission();
                  await _refreshExact();
                },
                child: const Text('Allow'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThemeCard extends ConsumerWidget {
  const _ThemeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return SegmentedButton<ThemeMode>(
      segments: const [
        ButtonSegment(value: ThemeMode.system, label: Text('System')),
        ButtonSegment(value: ThemeMode.light, label: Text('Light')),
        ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
      ],
      selected: {mode},
      showSelectedIcon: false,
      onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).set(s.first),
    );
  }
}
