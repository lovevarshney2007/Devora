import '../../widgets/strict_focus_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/themes/app_colors.dart';
import 'package:devora/src/widgets/common.dart';

class FocusClockScreen extends ConsumerWidget {
  const FocusClockScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tell the user when a session finishes, even if they're on this tab.
    ref.listen(focusProvider.select((s) => s.sessions.length), (prev, next) {
      if (prev != null && next > prev) {
        final last = ref.read(focusProvider).sessions.first;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text('Session saved: ${formatDuration(last.duration)}'),
          ));
      }
    });

    return Scaffold(
      appBar: AppBar(title: const Text('Focus')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: const [
          _TimerDial(),
          SizedBox(height: 24),
          _Controls(),
          SizedBox(height: 16),
          StrictFocusCard(),
          SizedBox(height: 32),
          _History(),
        ],
      ),
    );
  }
}

class _TimerDial extends ConsumerWidget {
  const _TimerDial();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = ref.watch(focusProvider);
    final status = switch (s.status) {
      FocusStatus.idle => 'Ready',
      FocusStatus.running => 'Focusing',
      FocusStatus.paused => 'Paused',
    };

    return Center(
      child: Semantics(
        label: '$status, ${formatClock(s.remaining)} remaining',
        liveRegion: s.status != FocusStatus.running,
        excludeSemantics: true,
        child: SizedBox.square(
          dimension: 240,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: s.progress,
                strokeWidth: 10,
                strokeCap: StrokeCap.round,
                backgroundColor: cs.primary.withValues(alpha: 0.12),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatClock(s.remaining),
                      style: theme.textTheme.displayLarge?.copyWith(
                        fontSize: 52,
                        color: cs.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      status,
                      style: theme.textTheme.labelLarge
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Controls extends ConsumerWidget {
  const _Controls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(focusProvider);
    final n = ref.read(focusProvider.notifier);
    final idle = s.status == FocusStatus.idle;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<Duration>(
          segments: [
            for (final d in focusPresets)
              ButtonSegment(value: d, label: Text('${d.inMinutes} min')),
          ],
          selected: {s.target},
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          // Duration can only change between sessions.
          onSelectionChanged: idle
              ? (sel) {
                  if (sel.isNotEmpty) n.setTarget(sel.first);
                }
              : null,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (!idle) ...[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: n.stop,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Stop'),
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52)),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: s.status == FocusStatus.running ? n.pause : n.start,
                icon: Icon(s.status == FocusStatus.running
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded),
                label: Text(switch (s.status) {
                  FocusStatus.idle => 'Start focus',
                  FocusStatus.running => 'Pause',
                  FocusStatus.paused => 'Resume',
                }),
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52)),
              ),
            ),
          ],
        ),
        if (!idle)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Stopping early saves the time you focused (1 min or more).',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _History extends ConsumerWidget {
  const _History();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final sessions = ref.watch(focusProvider.select((s) => s.sessions));
    final today = dateOnly(ref.watch(clockProvider)());
    final recent = sessions.take(10).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Recent sessions'),
        if (recent.isEmpty)
          const SectionCard(
            child: EmptyState(
              icon: Icons.self_improvement,
              title: 'No sessions yet',
              message: 'Finished sessions will show up here.',
            ),
          )
        else
          for (final s in recent)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.check_circle, color: AppColors.success),
                title: Text(formatDuration(s.duration),
                    style: theme.textTheme.titleMedium),
                subtitle: Text(_when(s.endedAt, today)),
              ),
            ),
      ],
    );
  }

  static String _when(DateTime t, DateTime today) {
    final hm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final diff = today.difference(dateOnly(t)).inDays;
    final day = switch (diff) {
      0 => 'Today',
      1 => 'Yesterday',
      _ => formatDate(t),
    };
    return '$day · $hm';
  }
}
