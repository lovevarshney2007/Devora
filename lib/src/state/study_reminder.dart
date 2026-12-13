import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notifications.dart';
import 'storage.dart';

class StudyReminder {
  final bool enabled;
  final TimeOfDay time;

  const StudyReminder({required this.enabled, required this.time});
}

/// Daily "time to study" alarm, persisted and scheduled with the OS.
class StudyReminderNotifier extends Notifier<StudyReminder> {
  static const _enabledKey = 'studyReminder.enabled';
  static const _minutesKey = 'studyReminder.minutes';
  static const defaultTime = TimeOfDay(hour: 19, minute: 0);

  @override
  StudyReminder build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final minutes = prefs.getInt(_minutesKey);
    return StudyReminder(
      enabled: prefs.getBool(_enabledKey) ?? false,
      time: minutes == null
          ? defaultTime
          : TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
    );
  }

  NotificationService get _n => ref.read(notificationServiceProvider);

  /// Returns false if the user denied notification permission.
  Future<bool> setEnabled(bool enabled) async {
    if (enabled && !await _n.requestPermission()) return false;
    await _apply(StudyReminder(enabled: enabled, time: state.time));
    return true;
  }

  Future<void> setTime(TimeOfDay time) =>
      _apply(StudyReminder(enabled: state.enabled, time: time));

  Future<void> _apply(StudyReminder r) async {
    state = r;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(_enabledKey, r.enabled);
    await prefs.setInt(_minutesKey, r.time.hour * 60 + r.time.minute);
    if (r.enabled) {
      await _n.scheduleDaily(
        NotificationIds.dailyStudy,
        'Time to study',
        'Your daily focus block starts now. Open Devora and start a session.',
        r.time,
      );
    } else {
      await _n.cancel(NotificationIds.dailyStudy);
    }
  }
}

final studyReminderProvider =
    NotifierProvider<StudyReminderNotifier, StudyReminder>(
        StudyReminderNotifier.new);
