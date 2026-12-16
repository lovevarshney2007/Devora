import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../routes.dart';
import '../../state/focus.dart';
import '../../state/storage.dart';
import '../../state/sleep_alarm.dart';
import '../../widgets/common.dart';

class SleepEntry {
  final DateTime start, end;
  const SleepEntry(this.start, this.end);
  Duration get duration => end.difference(start);
}

final sleepHistoryProvider =
    FutureProvider.autoDispose<List<SleepEntry>>((ref) async {
  const channel = MethodChannel('devora/sleep_alarm');
  try {
    final rows = await channel.invokeListMethod<List>('history');
    return [
      for (final row in rows ?? const <List>[])
        if (row.length == 2 && row[1] > row[0])
          SleepEntry(DateTime.fromMillisecondsSinceEpoch(row[0] as int),
              DateTime.fromMillisecondsSinceEpoch(row[1] as int))
    ];
  } on MissingPluginException {
    return [];
  }
});

String sleepDurationLabel(Duration duration) =>
    duration > Duration.zero && duration.inMinutes == 0
        ? '<1m'
        : formatDuration(duration);

List<Duration> sleepWeek(List<SleepEntry> entries, DateTime today) =>
    List.generate(7, (i) {
      final d = DateTime(today.year, today.month, today.day + i - 6);
      return entries
          .where((e) => dateOnly(e.end) == d)
          .fold(Duration.zero, (sum, e) => sum + e.duration);
    });

class SleepScreen extends ConsumerWidget {
  const SleepScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(clockProvider)();
    final config = ref.watch(sleepAlarmProvider);
    String time(DateTime d) => TimeOfDay.fromDateTime(d).format(context);
    return Scaffold(
        appBar: AppBar(title: const Text('Sleep analytics'), actions: [
          IconButton(
              tooltip: 'Refresh',
              onPressed: () => ref.invalidate(sleepHistoryProvider),
              icon: const Icon(Icons.refresh)),
        ]),
        body: ref.watch(sleepHistoryProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => Center(
                child: TextButton(
                    onPressed: () => ref.invalidate(sleepHistoryProvider),
                    child: const Text('Retry sleep history'))),
            data: (items) {
              final days = sleepWeek(items, today);
              final nights = days.where((d) => d > Duration.zero).length;
              final total = days.fold(Duration.zero, (a, b) => a + b);
              return ListView(padding: const EdgeInsets.all(16), children: [
                SectionCard(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      const SectionHeader('Last 7 days'),
                      Row(children: [
                        Expanded(
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: StatTile(
                                    value: nights == 0
                                        ? '—'
                                        : sleepDurationLabel(total ~/ nights),
                                    label: 'Average per logged day'))),
                        Expanded(
                            child: StatTile(
                                value: '$nights / 7', label: 'Days logged')),
                      ]),
                      const SizedBox(height: 20),
                      WeekBarChart(
                          values: [
                            for (final d in days)
                              d.inMilliseconds / Duration.millisecondsPerHour
                          ],
                          dayLabels: lastSevenDayLabels(today),
                          valueLabel: (v) => v == 0
                              ? '—'
                              : sleepDurationLabel(Duration(
                                  milliseconds:
                                      (v * Duration.millisecondsPerHour)
                                          .round()))),
                    ])),
                Card(
                    child: ListTile(
                        leading: const Icon(Icons.alarm),
                        title: Text(config.enabled
                            ? 'Auto wake • ${formatDuration(Duration(minutes: config.sleepMin))}'
                            : 'Set up auto wake'),
                        subtitle:
                            const Text('Manage sleep tracking in Settings'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(Routes.settings))),
                const SizedBox(height: 16),
                const Text(
                    'Estimates use screen-off time until the first alarm or sustained unlock. Sessions count toward the day they end. Calls can count as sleep. Only this phone stores the last 90 sessions.'),
                const SizedBox(height: 20),
                const SectionHeader('Sleep history'),
                if (items.isEmpty)
                  const EmptyState(
                      icon: Icons.bedtime_outlined,
                      title: 'No sleep logged yet',
                      message:
                          'Enable auto wake and complete a sleep window. Test alarms are excluded.'),
                for (final entry in items)
                  Card(
                      child: ListTile(
                    title: Text('${formatDate(entry.end)} · ${entry.end.year}'),
                    subtitle: Text('${time(entry.start)} – ${time(entry.end)}'),
                    trailing: Text(sleepDurationLabel(entry.duration)),
                  )),
              ]);
            }));
  }
}
