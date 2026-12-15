import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/main.dart';
import 'package:devora/src/services/notifications.dart';
import 'package:devora/src/services/sleep_alarm.dart';
import 'package:devora/src/state/sleep_alarm.dart';
import 'package:devora/src/state/storage.dart';

class _DeniedNotifications extends NoopNotificationService {
  @override
  Future<bool> requestPermission() async => false;
}

void main() {
  group('SleepAlarmConfig', () {
    const cfg = SleepAlarmConfig(); // 21:00–05:00, 6 h, latest 08:00

    test('old settings get a built-in tone and safe volume defaults', () {
      final old = SleepAlarmConfig.fromJson({'enabled': true});
      expect(old.tone, AlarmTone.pulse);
      expect(old.volume, 80);
      expect(old.enabled, isTrue);
      final saved = old.copyWith(tone: AlarmTone.bells, volume: 55);
      final restored = SleepAlarmConfig.fromJson(saved.toJson());
      expect(restored.tone, AlarmTone.bells);
      expect(restored.volume, 55);
      expect(SleepAlarmConfig.fromJson({'tone': 'unknown', 'volume': 150}).volume, 100);
      expect(old.copyWith(volume: 0).volume, 10);
    });

    test('window wraps past midnight', () {
      expect(cfg.inWindow(DateTime(2026, 12, 14, 20, 59)), isFalse);
      expect(cfg.inWindow(DateTime(2026, 12, 14, 21, 0)), isTrue);
      expect(cfg.inWindow(DateTime(2026, 12, 15, 0, 30)), isTrue);
      expect(cfg.inWindow(DateTime(2026, 12, 15, 4, 59)), isTrue);
      expect(cfg.inWindow(DateTime(2026, 12, 15, 5, 0)), isFalse);
      expect(cfg.inWindow(DateTime(2026, 12, 15, 13, 0)), isFalse);
    });

    test('same-day window', () {
      const day = SleepAlarmConfig(startMin: 13 * 60, endMin: 16 * 60);
      expect(day.inWindow(DateTime(2026, 12, 14, 14)), isTrue);
      expect(day.inWindow(DateTime(2026, 12, 14, 17)), isFalse);
    });

    test('wake = asleep + sleep length', () {
      expect(cfg.wakeTimeFor(DateTime(2026, 12, 14, 23, 40)),
          DateTime(2026, 12, 15, 5, 40));
    });

    test('capped at the latest wake time', () {
      // 3:30 + 6 h = 9:30, capped to 8:00 the same morning.
      expect(cfg.wakeTimeFor(DateTime(2026, 12, 15, 3, 30)),
          DateTime(2026, 12, 15, 8, 0));
      // No cap: 9:30.
      expect(
          cfg.copyWith(latestMin: -1).wakeTimeFor(DateTime(2026, 12, 15, 3, 30)),
          DateTime(2026, 12, 15, 9, 30));
    });

    test('screen-off outside the window sets nothing', () {
      expect(cfg.wakeTimeFor(DateTime(2026, 12, 14, 18)), isNull);
    });

    test('JSON round-trip and defaults', () {
      final c = cfg.copyWith(enabled: true, sleepMin: 420, intervalMin: 10);
      final back = SleepAlarmConfig.fromJson(c.toJson());
      expect(back.toJson(), c.toJson());
      expect(SleepAlarmConfig.fromJson(const {}).sleepMin, 360);
    });
  });

  group('SleepAlarmNotifier', () {
    Future<(ProviderContainer, NoopSleepAlarmService)> make(
        {NotificationService? notes, Map<String, Object> prefs = const {}}) async {
      SharedPreferences.setMockInitialValues(prefs);
      final sp = await SharedPreferences.getInstance();
      final native = NoopSleepAlarmService();
      final c = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        sleepAlarmServiceProvider.overrideWithValue(native),
        notificationServiceProvider
            .overrideWithValue(notes ?? NoopNotificationService()),
      ]);
      addTearDown(c.dispose);
      return (c, native);
    }

    test('enabling saves, pushes to native and survives relaunch', () async {
      final (c, native) = await make();
      final n = c.read(sleepAlarmProvider.notifier);
      expect(await n.set(const SleepAlarmConfig(enabled: true, sleepMin: 420)),
          isTrue);
      expect(native.configured!.enabled, isTrue);
      expect(native.configured!.sleepMin, 420);

      final sp = await SharedPreferences.getInstance();
      final c2 = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        sleepAlarmServiceProvider.overrideWithValue(native),
      ]);
      addTearDown(c2.dispose);
      expect(c2.read(sleepAlarmProvider).enabled, isTrue);
      expect(c2.read(sleepAlarmProvider).sleepMin, 420);
    });

    test('stays off when notifications are denied', () async {
      final (c, native) = await make(notes: _DeniedNotifications());
      final ok = await c
          .read(sleepAlarmProvider.notifier)
          .set(const SleepAlarmConfig(enabled: true));
      expect(ok, isFalse);
      expect(c.read(sleepAlarmProvider).enabled, isFalse);
      expect(native.configured, isNull);
    });
  });

  testWidgets('a ringing alarm opens the wake screen; "I’m awake" stops it',
      (t) async {
    t.view.physicalSize = const Size(400, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final native = NoopSleepAlarmService()..ringing = true;
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        sleepAlarmServiceProvider.overrideWithValue(native),
      ],
      child: const DevoraApp(),
    ));
    await t.pumpAndSettle();

    expect(find.text('Good morning!'), findsOneWidget);
    // Back does not leave the wake screen.
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Good morning!'), findsOneWidget);

    await t.tap(find.text('I’m awake'));
    await t.pumpAndSettle();
    expect(native.ringing, isFalse);
    expect(find.text('Good morning!'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('settings: turn on the auto wake alarm and run a test',
      (t) async {
    t.view.physicalSize = const Size(400, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final native = NoopSleepAlarmService();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        sleepAlarmServiceProvider.overrideWithValue(native),
      ],
      child: const DevoraApp(),
    ));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();

    await t.ensureVisible(find.text('Alarm sound'));
    await t.pumpAndSettle();
    await t.tap(find.text('Alarm sound'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bells'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Slider));
    await t.pumpAndSettle();
    await t.tap(find.text('Preview'));
    await t.pumpAndSettle();
    expect(native.previewing, (AlarmTone.bells, 55));
    await t.tap(find.text('Stop preview'));
    await t.pumpAndSettle();
    expect(native.previewing, isNull);
    await t.tap(find.text('Preview'));
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(native.previewing, isNull);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Bells • 55%'), findsOneWidget);
    expect(native.configured?.tone, AlarmTone.bells);
    expect(native.configured?.volume, 55);
    await t.tap(find.text('Alarm sound'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sunrise'));
    await t.tap(find.text('Preview'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(native.previewing, isNull);
    expect(find.text('Bells • 55%'), findsOneWidget);

    final toggle = find.text('Wake me after sleep');
    await t.ensureVisible(toggle);
    await t.pumpAndSettle();
    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(native.configured?.enabled, isTrue);

    await t.ensureVisible(find.text('7 h'));
    await t.pumpAndSettle();
    await t.tap(find.text('7 h'));
    await t.pumpAndSettle();
    expect(native.configured?.sleepMin, 420);

    await t.ensureVisible(find.text('Test the alarm'));
    await t.pumpAndSettle();
    await t.tap(find.text('Test the alarm'));
    await t.pumpAndSettle();
    expect(native.tests, 1);
    expect(t.takeException(), isNull);
  });
}
