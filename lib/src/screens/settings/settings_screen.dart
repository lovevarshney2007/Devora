import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devora/src/config/env.dart';
import 'package:devora/src/routes.dart';
import 'package:devora/src/services/notifications.dart';
import 'package:devora/src/services/sleep_alarm.dart';
import 'package:devora/src/state/sleep_alarm.dart';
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
            if (ref.watch(authUserProvider).valueOrNull?.appMetadata['role'] ==
                'admin')
              ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: const Text('Review study materials'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(Routes.admin),
              ),
            const SizedBox(height: 24),
          ],
          const SectionHeader('Reminders'),
          const _RemindersCard(),
          const SizedBox(height: 24),
          const SectionHeader('Auto wake alarm'),
          const _WakeAlarmCard(),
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

TimeOfDay _tod(int min) => TimeOfDay(hour: min ~/ 60, minute: min % 60);
int _min(TimeOfDay t) => t.hour * 60 + t.minute;

String _hours(int min) =>
    min % 60 == 0 ? '${min ~/ 60} h' : '${min ~/ 60}h ${min % 60}m';

/// Rings after N hours of sleep, counted from when the screen went off
/// inside the night window — for nights you forget to set an alarm.
class _WakeAlarmCard extends ConsumerWidget {
  const _WakeAlarmCard();

  static const _sleepOptions = [300, 360, 420, 480];
  static const _intervalOptions = [2, 5, 10];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(sleepAlarmProvider);
    final n = ref.read(sleepAlarmProvider.notifier);
    final status = ref.watch(sleepAlarmStatusProvider).valueOrNull;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    Future<void> save(SleepAlarmConfig c) async {
      final ok = await n.set(c);
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Notifications are blocked. Allow them in system '
              'settings so the alarm can ring.'),
        ));
      }
    }

    Future<void> pick(int current, String help,
        SleepAlarmConfig Function(int) apply) async {
      final t = await showTimePicker(
          context: context, initialTime: _tod(current), helpText: help);
      if (t != null) await save(apply(_min(t)));
    }

    // Example: falling asleep 30 min into the window.
    final exampleStart = DateTime(2000, 1, 1, cfg.startMin ~/ 60,
            cfg.startMin % 60)
        .add(const Duration(hours: 2));
    final exampleWake = cfg.wakeTimeFor(exampleStart);

    final String statusText;
    if (!cfg.enabled) {
      statusText = 'Off';
    } else if (status?.armedAt != null) {
      statusText =
          'Alarm set for ${TimeOfDay.fromDateTime(status!.armedAt!).format(context)}';
    } else if (status?.monitoring == true) {
      statusText = 'Watching — the alarm is set when your screen goes off';
    } else {
      statusText = 'Starts watching at ${_tod(cfg.startMin).format(context)}';
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.bedtime_outlined),
            title: const Text('Wake me after sleep'),
            subtitle: Text(statusText),
            value: cfg.enabled,
            onChanged: (v) => save(cfg.copyWith(enabled: v)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'If your screen turns off between '
              '${_tod(cfg.startMin).format(context)} and '
              '${_tod(cfg.endMin).format(context)}, Devora counts that as '
              'falling asleep and rings ${_hours(cfg.sleepMin)} later'
              '${cfg.latestMin >= 0 ? ' (no later than ${_tod(cfg.latestMin).format(context)})' : ''}. '
              'Calls, lock-screen alerts and short unlocks keep your alarm. '
              'Five continuous minutes with the screen on and unlocked '
              'outside a call reset it. '
              '${exampleWake == null ? '' : 'Asleep at ${TimeOfDay.fromDateTime(exampleStart).format(context)} → alarm at ${TimeOfDay.fromDateTime(exampleWake).format(context)}.'}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.music_note_outlined),
            title: const Text('Alarm sound'),
            subtitle: Text('${cfg.tone.label} • ${cfg.volume}%'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final sound = await showDialog<(AlarmTone, int)>(
                context: context,
                builder: (_) => _SoundDialog(
                  config: cfg,
                  service: ref.read(sleepAlarmServiceProvider),
                ),
              );
              if (sound != null && context.mounted) {
                await save(cfg.copyWith(tone: sound.$1, volume: sound.$2));
              }
            },
          ),
          const Divider(height: 1),
          ListTile(
            enabled: cfg.enabled,
            leading: const Icon(Icons.nights_stay_outlined),
            title: const Text('Night window'),
            subtitle: const Text('When screen-off means sleep'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: cfg.enabled
                      ? () => pick(cfg.startMin, 'Watch from',
                          (m) => cfg.copyWith(startMin: m))
                      : null,
                  child: Text(_tod(cfg.startMin).format(context)),
                ),
                const Text('–'),
                TextButton(
                  onPressed: cfg.enabled
                      ? () => pick(cfg.endMin, 'Watch until',
                          (m) => cfg.copyWith(endMin: m))
                      : null,
                  child: Text(_tod(cfg.endMin).format(context)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text('Sleep length', style: theme.textTheme.labelLarge),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in _sleepOptions)
                  ChoiceChip(
                    label: Text(_hours(m)),
                    selected: cfg.sleepMin == m,
                    showCheckmark: false,
                    onSelected: cfg.enabled
                        ? (_) => save(cfg.copyWith(sleepMin: m))
                        : null,
                  ),
              ],
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.wb_twilight),
            title: const Text('Wake no later than'),
            subtitle: Text(cfg.latestMin >= 0
                ? _tod(cfg.latestMin).format(context)
                : 'No limit'),
            value: cfg.latestMin >= 0,
            onChanged: cfg.enabled
                ? (v) => v
                    ? pick(8 * 60, 'Wake no later than',
                        (m) => cfg.copyWith(latestMin: m))
                    : save(cfg.copyWith(latestMin: -1))
                : null,
          ),
          if (cfg.latestMin >= 0)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton(
                  onPressed: cfg.enabled
                      ? () => pick(cfg.latestMin, 'Wake no later than',
                          (m) => cfg.copyWith(latestMin: m))
                      : null,
                  child: const Text('Change time'),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text('Ring again every', style: theme.textTheme.labelLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final m in _intervalOptions)
                  ChoiceChip(
                    label: Text('$m min'),
                    selected: cfg.intervalMin == m,
                    showCheckmark: false,
                    onSelected: cfg.enabled
                        ? (_) => save(cfg.copyWith(intervalMin: m))
                        : null,
                  ),
              ],
            ),
          ),
          if (cfg.enabled && status != null && !status.canFullScreen) ...[
            const Divider(height: 1),
            ListTile(
              leading: Icon(Icons.screen_lock_portrait_outlined, color: cs.error),
              title: const Text('Show alarm over the lock screen'),
              subtitle: const Text('Without this the alarm only shows as a '
                  'notification.'),
              trailing: TextButton(
                onPressed: () =>
                    ref.read(sleepAlarmServiceProvider).openFullScreenSettings(),
                child: const Text('Allow'),
              ),
            ),
          ],
          const Divider(height: 1),
          ListTile(
            enabled: cfg.enabled,
            leading: const Icon(Icons.play_circle_outline),
            title: const Text('Test the alarm'),
            subtitle: const Text('Rings in 10 seconds — lock your phone to '
                'see it'),
            onTap: () async {
              await ref.read(sleepAlarmServiceProvider).test(delaySec: 10);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Test alarm rings in 10 seconds')));
              }
            },
          ),
        ],
      ),
    );
  }
}


class _SoundDialog extends StatefulWidget {
  const _SoundDialog({required this.config, required this.service});

  final SleepAlarmConfig config;
  final SleepAlarmService service;

  @override
  State<_SoundDialog> createState() => _SoundDialogState();
}

class _SoundDialogState extends State<_SoundDialog> {
  late AlarmTone tone = widget.config.tone;
  late int volume = widget.config.volume;
  Timer? timer;
  bool playing = false;
  bool failed = false;

  void stop() {
    timer?.cancel();
    if (playing) unawaited(widget.service.stopPreview());
    playing = false;
  }

  Future<void> preview() async {
    if (playing) {
      setState(stop);
      return;
    }
    setState(() {
      playing = true;
      failed = false;
    });
    timer = Timer(const Duration(seconds: 4), () => setState(stop));
    try {
      await widget.service.preview(tone, volume);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        stop();
        failed = true;
      });
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Alarm sound'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final option in AlarmTone.values)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(option.label),
                  selected: option == tone,
                  trailing: option == tone ? const Icon(Icons.check) : null,
                  onTap: () => setState(() {
                    stop();
                    tone = option;
                  }),
                ),
              const Divider(),
              Text('Alarm volume • $volume%'),
              Slider(
                min: 10,
                max: 100,
                divisions: 18,
                value: volume.toDouble(),
                label: '$volume%',
                onChanged: (value) => setState(() {
                  stop();
                  volume = value.round();
                }),
              ),
              Text(
                'Your phone’s alarm volume also affects loudness.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: preview,
                icon: Icon(playing ? Icons.stop : Icons.play_arrow),
                label: Text(playing ? 'Stop preview' : 'Preview'),
              ),
              if (failed) const Text('Couldn’t play the preview. Try again.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, (tone, volume)),
            child: const Text('Save'),
          ),
        ],
      );
}
