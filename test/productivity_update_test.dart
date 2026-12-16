import 'package:devora/src/screens/dashboard/planner_screen.dart';
import 'package:devora/src/screens/dashboard/placement_screen.dart';
import 'package:devora/src/screens/dashboard/sleep_screen.dart';
import 'package:devora/src/state/placements.dart';
import 'package:devora/src/state/tasks.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/strict_focus.dart';
import 'package:devora/src/state/screen_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'state_test.dart' show makeHarness;
import 'app_flow_test.dart' show pumpApp, openTab;

void main() {
  test(
      'repeating tasks preserve calendar times, unique IDs and independent reminders',
      () async {
    final h = await makeHarness();
    final tasks = h.c.read(tasksProvider.notifier);
    final start = DateTime(2026, 12, 31, 9);
    tasks.add('Lab',
        startAt: start,
        remindAt: start.subtract(const Duration(minutes: 10)),
        repeatDays: 7,
        occurrences: 3);
    await Future<void>.delayed(Duration.zero);
    expect(h.notifications.scheduled.length, 3);
    final rows = h.c.read(tasksProvider);
    expect(rows[1].startAt, DateTime(2027, 1, 7, 9));
    expect(rows[2].remindAt, DateTime(2027, 1, 14, 8, 50));
    tasks.toggle(rows.first.id);
    tasks.remove(rows[1].id);
    expect(h.notifications.scheduled.length, 1);
    tasks.add('Read', repeatDays: 3, occurrences: 4);
    final saved = h.relaunch().c.read(tasksProvider);
    expect(saved.map((t) => t.id).toSet().length, 6);
    expect(saved.where((t) => t.done).length, 1);
    expect(saved[3].due, DateTime(2026, 12, 22));
  });
  test('planner protects existing blocks and prioritizes overdue tasks',
      () async {
    final h = await makeHarness();
    final n = h.c.read(tasksProvider.notifier);
    n.add('Undated');
    n.add('Due yesterday', due: DateTime(2026, 12, 12));
    n.add('Occupied', startAt: DateTime(2026, 12, 13, 10, 30));
    n.add('Later', due: DateTime(2026, 12, 14));
    n.add('Skip');
    final all = h.c.read(tasksProvider);
    final plan = suggestPlan(all, h.now, h.now,
        start: 10, end: 12, minutes: 30, excluded: {all.first.id});
    expect(plan.map((t) => t.title), ['Due yesterday', 'Undated']);
    expect(plan.last.startAt, DateTime(2026, 12, 13, 11));
    expect(all.where((t) => t.isScheduled).length, 1);
    expect(
        suggestPlan(all, h.now, h.now, start: 6, end: 9, minutes: 30), isEmpty);
  });
  test('short sleep entries never display as zero minutes', () {
    expect(sleepDurationLabel(const Duration(seconds: 39)), '<1m');
    expect(sleepDurationLabel(const Duration(minutes: 1)), '1m');
    expect(sleepDurationLabel(const Duration(hours: 6)), '6h');
  });
  test('sleep totals use wake day and exclude older entries', () {
    final days = sleepWeek([
      SleepEntry(DateTime(2026, 12, 12, 23), DateTime(2026, 12, 13, 5)),
      SleepEntry(DateTime(2026, 12, 13, 13), DateTime(2026, 12, 13, 14)),
      SleepEntry(DateTime(2026, 12, 5, 22), DateTime(2026, 12, 6, 4)),
    ], DateTime(2026, 12, 13));
    expect(days.last, const Duration(hours: 7));
    expect(days.take(6), everyElement(Duration.zero));
  });
  test('placement updates replace one record and survive restart', () async {
    final h = await makeHarness();
    final n = h.c.read(placementsProvider.notifier);
    for (final stage in [Stage.applied, Stage.interview]) {
      n.put(Application(
          id: 'a',
          company: 'Studio',
          role: 'Engineer',
          stage: stage,
          next: h.now,
          notes: 'Round 2'));
    }
    expect(
        h.relaunch().c.read(placementsProvider).single.stage, Stage.interview);
    n.remove('a');
    expect(h.relaunch().c.read(placementsProvider), isEmpty);
  });
  testWidgets('planner applies a preview from Tasks on a small phone',
      (t) async {
    await pumpApp(t, size: const Size(320, 640));
    final c = ProviderScope.containerOf(t.element(find.byType(NavigationBar)),
        listen: false);
    c.read(tasksProvider.notifier).add('Prepare');
    await openTab(t, 'Tasks');
    await t.tap(find.byTooltip('Daily planner'));
    await t.pumpAndSettle();

    expect(find.text('1 of 1 tasks fit'), findsOneWidget);
    await t.dragUntilVisible(find.text('Prepare'), find.byType(ListView).first,
        const Offset(0, -200));
    await t.pumpAndSettle();
    expect(find.text('Prepare'), findsOneWidget);
    await t.tap(find.text('Apply plan'));
    await t.pumpAndSettle();
    expect(c.read(tasksProvider).single.isScheduled, isTrue);
  });
  testWidgets('repeat dropdown adds a daily series', (t) async {
    await pumpApp(t);
    await openTab(t, 'Tasks');
    await t.tap(find.text('New task'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Practice');
    await t.ensureVisible(find.text('Once'));
    await t.tap(find.text('Once'));
    await t.pumpAndSettle();
    await t.tap(find.text('Daily').last);
    await t.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Add task');
    await t.ensureVisible(save);
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(find.text('To do · 7'), findsOneWidget);
  });
  testWidgets('placement form validates, saves, deletes and restores',
      (t) async {
    final h = await makeHarness();
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(UncontrolledProviderScope(
        container: h.c, child: const MaterialApp(home: PlacementScreen())));
    await t.tap(find.text('Add application'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Required'), findsNWidgets(2));
    await t.enterText(find.byType(TextFormField).first, 'Studio');
    await t.enterText(find.byType(TextFormField).at(1), 'Developer');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Studio'), findsOneWidget);
    await t.tap(find.byTooltip('Remove application'));
    await t.pumpAndSettle();
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(find.text('Studio'), findsOneWidget);
  });
  testWidgets('sleep history renders a native estimate', (t) async {
    final h = await makeHarness();
    const channel = MethodChannel('devora/sleep_alarm');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel,
        (call) async => [
              [
                h.now.subtract(const Duration(hours: 6)).millisecondsSinceEpoch,
                h.now.millisecondsSinceEpoch
              ]
            ]);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.pumpWidget(UncontrolledProviderScope(
        container: h.c, child: const MaterialApp(home: SleepScreen())));
    await t.pumpAndSettle();
    expect(find.text('1 / 7'), findsOneWidget);
    expect(find.text('6h'), findsNWidgets(2));
  });
  testWidgets('strict focus syncs only running sessions and stops on pause',
      (t) async {
    final events = <Map>[];
    const channel = MethodChannel('devora/focus');
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'sync') {
        events.add(call.arguments as Map);
        return null;
      }
      if (call.method == 'choices') return {'example.app': 'Example'};
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await pumpApp(t);
    final c = ProviderScope.containerOf(t.element(find.byType(NavigationBar)),
        listen: false);
    await openTab(t, 'Focus');
    await t.tap(find.text('Strict focus'));
    await t.pumpAndSettle();
    await t.tap(find.text('Enable'));
    await t.pumpAndSettle();
    expect(c.read(strictProvider), true);
    expect(events.last['end'], isNull);
    await t.ensureVisible(find.text('Choose distracting apps'));
    await t.tap(find.text('Choose distracting apps'));
    await t.pumpAndSettle();
    await t.tap(find.text('Example'));
    await t.pumpAndSettle();
    expect(c.read(distractingAppsProvider), contains('example.app'));
    await t.tap(find.byTooltip('Done'));
    await t.pumpAndSettle();
    final n = c.read(focusProvider.notifier);
    n.start();
    await t.pump();
    expect(events.last['end'], isA<int>());
    expect(events.last['apps'], contains('example.app'));
    n.pause();
    await t.pump();
    expect(events.last['end'], isNull);
    n.start();
    await t.pump();
    n.stop();
    await t.pump();
    expect(events.last['apps'], isEmpty);
    expect(c.read(sharedPreferencesProvider).getBool('strict.enabled'), true);
  });
}
