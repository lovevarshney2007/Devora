import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devora/src/routes.dart';
import 'package:devora/src/services/sleep_alarm.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/sleep_alarm.dart';
import 'package:devora/src/state/storage.dart';

/// Shown while the auto wake alarm rings. The only way out is "I'm awake",
/// so the alarm can't be silenced by accident.
class WakeScreen extends ConsumerStatefulWidget {
  const WakeScreen({super.key});

  @override
  ConsumerState<WakeScreen> createState() => _WakeScreenState();
}

class _WakeScreenState extends ConsumerState<WakeScreen> {
  bool _stopping = false;

  Future<void> _awake() async {
    setState(() => _stopping = true);
    await ref.read(sleepAlarmServiceProvider).dismiss();
    ref.invalidate(sleepAlarmStatusProvider);
    if (mounted) context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final now = ref.watch(clockProvider)();
    final asleepAt = ref.watch(sleepAlarmStatusProvider).valueOrNull?.asleepAt;
    final slept = asleepAt == null ? null : now.difference(asleepAt);

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: cs.primaryContainer,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                Icon(Icons.wb_sunny_outlined,
                    size: 64, color: cs.onPrimaryContainer),
                const SizedBox(height: 24),
                Text(
                  TimeOfDay.fromDateTime(now).format(context),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displayLarge
                      ?.copyWith(color: cs.onPrimaryContainer),
                ),
                const SizedBox(height: 8),
                Text(
                  'Good morning!',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium
                      ?.copyWith(color: cs.onPrimaryContainer),
                ),
                if (slept != null && slept > Duration.zero) ...[
                  const SizedBox(height: 8),
                  Text(
                    'You slept about ${formatDuration(slept)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: cs.onPrimaryContainer),
                  ),
                ],
                const Spacer(),
                FilledButton.icon(
                  onPressed: _stopping ? null : _awake,
                  icon: const Icon(Icons.alarm_off),
                  label: const Text('I’m awake'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(64),
                    textStyle: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'The alarm keeps ringing again until you tap this.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: cs.onPrimaryContainer),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
