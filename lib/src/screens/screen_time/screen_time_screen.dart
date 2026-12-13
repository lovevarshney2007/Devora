import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/src/state/focus.dart' show formatDuration;
import 'package:devora/src/state/screen_time.dart';
import 'package:devora/src/widgets/common.dart';

class ScreenTimeScreen extends ConsumerStatefulWidget {
  const ScreenTimeScreen({super.key});

  @override
  ConsumerState<ScreenTimeScreen> createState() => _ScreenTimeScreenState();
}

class _ScreenTimeScreenState extends ConsumerState<ScreenTimeScreen> {
  late final AppLifecycleListener _life;
  UsageRange _range = UsageRange.today;

  @override
  void initState() {
    super.initState();
    // Coming back from the Usage access settings page.
    _life = AppLifecycleListener(
        onResume: () => ref.read(screenTimeRefreshProvider.notifier).state++);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(screenTimeServiceProvider);
    final access = ref.watch(screenTimeAccessProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Screen time')),
      body: !service.supported
          ? const EmptyState(
              icon: Icons.phonelink_off,
              title: 'Not available here',
              message: 'Screen time works on Android phones.',
            )
          : access.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => const EmptyState(
                icon: Icons.error_outline,
                title: 'Couldn’t check access',
                message: 'Close and reopen this page.',
              ),
              data: (ok) => ok ? _body(context) : _askAccess(service),
            ),
    );
  }

  Widget _askAccess(ScreenTimeService service) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            child: EmptyState(
              icon: Icons.hourglass_bottom,
              title: 'See where your time goes',
              message: 'Devora needs Usage access to show how long you spend '
                  'in each app. The data stays on this phone and is never '
                  'uploaded.\n\nOn the next screen, find Devora and turn on '
                  '“Permit usage access”.',
              action: FilledButton.icon(
                onPressed: service.openSettings,
                icon: const Icon(Icons.open_in_new),
                label: const Text('Allow usage access'),
              ),
            ),
          ),
        ],
      );

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final usage = ref.watch(usageProvider(_range));
    final distracting = ref.watch(distractingAppsProvider);

    return RefreshIndicator(
      onRefresh: () async {
        ref.read(screenTimeRefreshProvider.notifier).state++;
        await ref.read(usageProvider(_range).future);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(spacing: 8, children: [
            for (final r in UsageRange.values)
              ChoiceChip(
                label: Text(r.label),
                selected: _range == r,
                onSelected: (_) => setState(() => _range = r),
              ),
          ]),
          const SizedBox(height: 16),
          ...usage.when(
            loading: () => const [
              Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (_, __) => const [
              EmptyState(
                icon: Icons.error_outline,
                title: 'Couldn’t read usage',
                message: 'Pull down to try again.',
              ),
            ],
            data: (apps) {
              if (apps.isEmpty) {
                return const [
                  EmptyState(
                    icon: Icons.hourglass_empty,
                    title: 'No app usage yet',
                    message: 'Use your phone for a while and check back.',
                  ),
                ];
              }
              final total = apps.fold(Duration.zero, (a, u) => a + u.time);
              final bad = apps
                  .where((u) => distracting.contains(u.package))
                  .fold(Duration.zero, (a, u) => a + u.time);
              final perDay = _range.days > 1;
              Duration avg(Duration d) =>
                  Duration(minutes: d.inMinutes ~/ _range.days);
              return [
                SectionCard(
                  child: Row(children: [
                    Expanded(
                      child: StatTile(
                        value: formatDuration(perDay ? avg(total) : total),
                        label: perDay ? 'Daily average' : 'Total',
                      ),
                    ),
                    Expanded(
                      child: StatTile(
                        value: formatDuration(perDay ? avg(bad) : bad),
                        label: perDay
                            ? 'Distracting / day'
                            : 'Distracting',
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 24),
                SectionHeader('Apps',
                    trailing: Text('Tap to mark distracting',
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant))),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(children: [
                    for (final u in apps.take(30))
                      _AppRow(
                        usage: u,
                        fraction: u.time.inSeconds /
                            apps.first.time.inSeconds.clamp(1, 1 << 31),
                        distracting: distracting.contains(u.package),
                        onTap: () => ref
                            .read(distractingAppsProvider.notifier)
                            .toggle(u.package),
                      ),
                  ]),
                ),
              ];
            },
          ),
        ],
      ),
    );
  }
}

class _AppRow extends StatelessWidget {
  final AppUsage usage;
  final double fraction;
  final bool distracting;
  final VoidCallback onTap;

  const _AppRow({
    required this.usage,
    required this.fraction,
    required this.distracting,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = distracting ? cs.error : cs.primary;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(usage.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (distracting) ...[
                Icon(Icons.do_not_disturb_on_outlined, size: 16, color: cs.error),
                const SizedBox(width: 6),
              ],
              Text(formatDuration(usage.time),
                  style: theme.textTheme.titleSmall),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: fraction.clamp(0.0, 1.0),
                minHeight: 5,
                color: color,
                backgroundColor: color.withValues(alpha: 0.12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
