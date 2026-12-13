import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/main.dart';
import 'package:devora/src/state/storage.dart';

Future<void> pumpApp(WidgetTester tester, {Size size = const Size(400, 860)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  // Fixed start date that moves forward with the test's fake time.
  final start = clock.now();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      clockProvider.overrideWithValue(
          () => DateTime(2026, 12, 13, 18).add(clock.now().difference(start))),
    ],
    child: const DevoraApp(),
  ));
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(
      of: find.byType(NavigationBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('home shows real date, greeting and empty state', (t) async {
    await pumpApp(t);
    expect(find.text('Sun, Dec 13'), findsOneWidget);
    expect(find.text('Good evening'), findsOneWidget);
    expect(find.text('Nothing planned for today'), findsOneWidget);
  });

  testWidgets('every tab is reachable and renders without overflow',
      (t) async {
    await pumpApp(t, size: const Size(320, 640)); // small phone
    for (final (tab, title) in [
      ('Tasks', 'Tasks'),
      ('Focus', 'Focus'),
      ('Dev', 'Dev Track'),
      ('Insights', 'Insights'),
      ('Home', 'Good evening'),
    ]) {
      await openTab(t, tab);
      expect(find.text(title), findsWidgets, reason: tab);
      expect(t.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('add, complete and delete a task (with undo)', (t) async {
    await pumpApp(t);
    await openTab(t, 'Tasks');
    expect(find.text('No tasks yet'), findsOneWidget);

    // Blank title shows an error rather than adding.
    await t.tap(find.text('New task'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Add task'));
    await t.pumpAndSettle();
    expect(find.text('Give the task a name'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'Ship the release');
    await t.tap(find.widgetWithText(FilledButton, 'Add task'));
    await t.pumpAndSettle();
    expect(find.text('Ship the release'), findsOneWidget);
    expect(find.text('To do · 1'), findsOneWidget);

    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    expect(find.text('Completed · 1'), findsOneWidget);

    await t.drag(find.text('Ship the release'), const Offset(-500, 0));
    await t.pumpAndSettle();
    expect(find.text('No tasks yet'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(find.text('Ship the release'), findsOneWidget);
  });

  testWidgets('task added from home quick action updates the score', (t) async {
    await pumpApp(t);
    await t.tap(find.text('New task'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Review PR');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Review PR'), findsOneWidget);
    expect(find.text('0 of 1 tasks done • 0m focused'), findsOneWidget);

    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    expect(find.text('60%'), findsOneWidget);
  });

  testWidgets('focus timer starts, pauses and stops', (t) async {
    await pumpApp(t);
    await openTab(t, 'Focus');
    expect(find.text('25:00'), findsOneWidget);

    await t.tap(find.text('15 min'));
    await t.pumpAndSettle();
    expect(find.text('15:00'), findsOneWidget);

    await t.tap(find.text('Start focus'));
    await t.pump(const Duration(seconds: 3));
    expect(find.text('14:57'), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);

    await t.tap(find.text('Pause'));
    await t.pump(const Duration(seconds: 3));
    expect(find.text('14:57'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);

    await t.tap(find.text('Stop'));
    await t.pumpAndSettle();
    expect(find.text('15:00'), findsOneWidget);
    expect(find.text('No sessions yet'), findsOneWidget);
  });

  testWidgets('theme toggle switches to dark mode', (t) async {
    await pumpApp(t);
    expect(Theme.of(t.element(find.byType(NavigationBar))).brightness,
        Brightness.light);
    await t.tap(find.byTooltip('Switch to dark theme'));
    await t.pumpAndSettle();
    expect(Theme.of(t.element(find.byType(NavigationBar))).brightness,
        Brightness.dark);
  });

  testWidgets('settings: theme choice and daily reminder toggle', (t) async {
    await pumpApp(t);
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    expect(find.text('Daily study reminder'), findsOneWidget);
    // No Supabase config in tests: account section is hidden.
    expect(find.text('Account'), findsNothing);

    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(find.textContaining('Every day at'), findsOneWidget);

    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(Theme.of(t.element(find.text('Settings'))).brightness,
        Brightness.dark);

    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
