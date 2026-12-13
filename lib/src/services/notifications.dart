import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Fixed notification ids. Task reminders use [taskReminderId].
abstract final class NotificationIds {
  static const focusDone = 1;
  static const dailyStudy = 2;
}

/// Stable id for a task's reminder (FNV-1a; String.hashCode is not stable
/// across app runs, and the OS keeps pending alarms across runs).
int taskReminderId(String taskId) {
  var h = 0x811c9dc5;
  for (final c in taskId.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0x7fffffff;
  }
  // Keep clear of the fixed ids above.
  return 1000 + h % 1000000000;
}

abstract class NotificationService {
  Future<void> init();

  /// Asks for the Android 13+ notification permission. Returns whether
  /// notifications are allowed.
  Future<bool> requestPermission();

  /// Whether on-time (exact) alarms are allowed; otherwise reminders may be
  /// delivered a few minutes late.
  Future<bool> canScheduleExact();

  /// Opens the system screen where the user can allow exact alarms.
  Future<void> requestExactPermission();

  Future<void> scheduleAt(int id, String title, String body, DateTime at);
  Future<void> scheduleDaily(int id, String title, String body, TimeOfDay time);
  Future<void> cancel(int id);
}

/// Used in tests, on web, and anywhere the plugin is unavailable.
class NoopNotificationService implements NotificationService {
  final scheduled = <int, DateTime>{};
  final daily = <int, TimeOfDay>{};

  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<bool> canScheduleExact() async => true;
  @override
  Future<void> requestExactPermission() async {}
  @override
  Future<void> scheduleAt(int id, String title, String body, DateTime at) async =>
      scheduled[id] = at;
  @override
  Future<void> scheduleDaily(
          int id, String title, String body, TimeOfDay time) async =>
      daily[id] = time;
  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
    daily.remove(id);
  }
}

class LocalNotificationService implements NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Task reminders, focus sessions and study alarms',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (e) {
      // Unknown zone name: fall back to UTC. One-off reminders still fire at
      // the right instant; only daily alarms could shift.
      debugPrint('Timezone lookup failed, using UTC: $e');
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_stat_devora'),
      ),
    );
  }

  @override
  Future<bool> requestPermission() async =>
      await _android?.requestNotificationsPermission() ?? true;

  @override
  Future<bool> canScheduleExact() async =>
      await _android?.canScheduleExactNotifications() ?? true;

  @override
  Future<void> requestExactPermission() async =>
      _android?.requestExactAlarmsPermission();

  Future<AndroidScheduleMode> _mode() async => await canScheduleExact()
      ? AndroidScheduleMode.exactAllowWhileIdle
      : AndroidScheduleMode.inexactAllowWhileIdle;

  @override
  Future<void> scheduleAt(int id, String title, String body, DateTime at) async {
    if (!at.isAfter(DateTime.now())) return;
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: _details,
      androidScheduleMode: await _mode(),
    );
  }

  @override
  Future<void> scheduleDaily(
      int id, String title, String body, TimeOfDay time) async {
    final now = tz.TZDateTime.now(tz.local);
    var next = tz.TZDateTime(
        tz.local, now.year, now.month, now.day, time.hour, time.minute);
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: next,
      notificationDetails: _details,
      androidScheduleMode: await _mode(),
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);
}

final notificationServiceProvider =
    Provider<NotificationService>((ref) => NoopNotificationService());
