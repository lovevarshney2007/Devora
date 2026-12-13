import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/src/screens/screen_time/screen_time_screen.dart';
import 'package:devora/src/state/screen_time.dart';
import 'package:devora/src/state/storage.dart';

class _Fake implements ScreenTimeService {
  bool access = false;
  int settingsOpened = 0;
  (DateTime, DateTime)? lastWindow;

  @override
  bool get supported => true;
  @override
  Future<bool> hasAccess() async => access;
  @override
  Future<void> openSettings() async => settingsOpened++;
  @override
  Future<List<AppUsage>> usage(DateTime start, DateTime end) async {
    lastWindow = (start, end);
    return const [
      AppUsage('com.instagram.android', 'Instagram', Duration(minutes: 90)),
      AppUsage('com.android.chrome', 'Chrome', Duration(minutes: 30)),
    ];
  }
}

final _now = DateTime(2026, 12, 16, 15);

void main() {
  test('usage windows', () {
    expect(UsageRange.today.window(_now), (DateTime(2026, 12, 16), _now));
    expect(UsageRange.yesterday.window(_now),
        (DateTime(2026, 12, 15), DateTime(2026, 12, 16)));
    expect(UsageRange.week.window(_now).$1, DateTime(2026, 12, 10));
  });

  testWidgets('asks for access, then shows totals and toggles distracting',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fake = _Fake();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        clockProvider.overrideWithValue(() => _now),
        screenTimeServiceProvider.overrideWithValue(fake),
      ],
      child: const MaterialApp(home: ScreenTimeScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Allow usage access'));
    expect(fake.settingsOpened, 1);

    // User grants it and comes back.
    fake.access = true;
    final container = ProviderScope.containerOf(
        tester.element(find.byType(ScreenTimeScreen)));
    container.read(screenTimeRefreshProvider.notifier).state++;
    await tester.pumpAndSettle();

    expect(find.text('2h'), findsOneWidget); // total
    expect(find.text('1h 30m'), findsNWidgets(2)); // distracting + Instagram
    expect(fake.lastWindow, (DateTime(2026, 12, 16), _now));

    // Chrome counts as distracting once tapped.
    await tester.tap(find.text('Chrome'));
    await tester.pumpAndSettle();
    expect(find.text('2h'), findsNWidgets(2));
    expect(prefs.getStringList('screenTime.distracting.v1'),
        contains('com.android.chrome'));

    await tester.tap(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    expect(find.text('Daily average'), findsOneWidget);
    expect(find.text('17m'), findsNWidgets(2)); // 120 / 7
  });
}
