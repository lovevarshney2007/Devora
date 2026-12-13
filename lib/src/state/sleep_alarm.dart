import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/src/services/notifications.dart';
import 'package:devora/src/services/sleep_alarm.dart';
import 'package:devora/src/state/storage.dart';

/// The user's auto wake alarm settings, mirrored to the native side.
class SleepAlarmNotifier extends Notifier<SleepAlarmConfig> {
  static const _key = 'sleepAlarm.v1';

  @override
  SleepAlarmConfig build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const SleepAlarmConfig();
    try {
      return SleepAlarmConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const SleepAlarmConfig();
    }
  }

  /// Saves and applies [config]. Turning it on asks for notification
  /// permission first; returns false (and stays off) when denied.
  Future<bool> set(SleepAlarmConfig config) async {
    if (config.enabled && !state.enabled) {
      final ok = await ref.read(notificationServiceProvider).requestPermission();
      if (!ok) return false;
    }
    state = config;
    await ref
        .read(sharedPreferencesProvider)
        .setString(_key, jsonEncode(config.toJson()));
    await ref.read(sleepAlarmServiceProvider).configure(config);
    ref.invalidate(sleepAlarmStatusProvider);
    return true;
  }

  /// Re-sends the saved settings (app start), so schedules survive updates.
  Future<void> resync() => ref.read(sleepAlarmServiceProvider).configure(state);
}

final sleepAlarmProvider =
    NotifierProvider<SleepAlarmNotifier, SleepAlarmConfig>(
        SleepAlarmNotifier.new);

final sleepAlarmStatusProvider = FutureProvider<SleepAlarmStatus>(
    (ref) => ref.watch(sleepAlarmServiceProvider).status());
