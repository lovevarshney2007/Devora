import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/strict_focus.dart';
import '../state/screen_time.dart';

class StrictFocusCard extends ConsumerWidget {
  const StrictFocusCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!strictSupported) return const SizedBox.shrink();
    final enabled = ref.watch(strictProvider);
    final ready = ref.watch(strictAccessProvider).valueOrNull == true;
    final count = ref.watch(distractingAppsProvider).length;
    final error = ref.watch(strictBridgeProvider).hasError;
    return Card(
        child: Column(children: [
      SwitchListTile(
          title: const Text('Strict focus'),
          subtitle: Text(!enabled
              ? 'Return to Home when a distracting app opens during focus.'
              : error
                  ? 'Couldn’t update blocking.'
                  : !ready
                      ? 'Inactive • Accessibility access needed'
                      : count == 0
                          ? 'Select distracting apps first'
                          : 'Selected apps are blocked while the timer runs.'),
          value: enabled,
          onChanged: (v) async {
            if (!v) {
              ref.read(strictProvider.notifier).set(false);
              return;
            }
            final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                      scrollable: true,
                      title: const Text('Enable strict focus?'),
                      content: const Text(
                          'Devora uses Android Accessibility to detect selected apps opening and return you to Home during a focus timer. It checks app names locally, without reading screen contents or sending activity data. Pause or stop the timer to unblock. You can disable the service in Android Settings at any time.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Cancel')),
                        FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Enable')),
                      ],
                    ));
            if (ok == true && context.mounted) {
              ref.read(strictProvider.notifier).set(true);
            }
          }),
      if (enabled)
        Wrap(alignment: WrapAlignment.center, children: [
          if (!ready)
            const TextButton(
                onPressed: openFocusSettings,
                child: Text('Accessibility settings')),
          TextButton(
              onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => const _AppPicker()),
              child: const Text('Choose distracting apps')),
        ]),
    ]));
  }
}

class _AppPicker extends ConsumerWidget {
  const _AppPicker();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(distractingAppsProvider);
    return FractionallySizedBox(
        heightFactor: .85,
        child: SafeArea(
            child: Column(children: [
          ListTile(
              title: const Text('Distracting apps'),
              subtitle: const Text(
                  'Shared with Screen time. Changes save automatically.'),
              trailing: IconButton(
                  tooltip: 'Done',
                  icon: const Icon(Icons.check),
                  onPressed: () => Navigator.pop(context))),
          Expanded(
              child: ref.watch(installedAppsProvider).when(
                    data: (apps) {
                      final ids = apps.keys.toList()
                        ..sort((a, b) => apps[a]!
                            .toLowerCase()
                            .compareTo(apps[b]!.toLowerCase()));
                      return ListView.builder(
                          itemCount: ids.length,
                          itemBuilder: (_, i) {
                            final id = ids[i];
                            return CheckboxListTile(
                                title: Text(apps[id]!),
                                subtitle: Text(id),
                                value: selected.contains(id),
                                onChanged: (_) => ref
                                    .read(distractingAppsProvider.notifier)
                                    .toggle(id));
                          });
                    },
                    error: (_, __) => Center(
                        child: TextButton(
                            onPressed: () =>
                                ref.invalidate(installedAppsProvider),
                            child: const Text('Retry app list'))),
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                  )),
        ])));
  }
}
