import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AlarmTone {
  pulse('Pulse'),
  sunrise('Sunrise'),
  bells('Bells');

  const AlarmTone(this.label);
  final String label;
}

/// Settings for the auto wake alarm. Times are minutes since midnight.
class SleepAlarmConfig {
  final bool enabled;

  /// Night window: screen-off inside it counts as falling asleep.
  final int startMin;
  final int endMin;

  /// How long to let the user sleep.
  final int sleepMin;

  /// Never ring later than this (-1 = no cap).
  final int latestMin;

  /// Ring again every N minutes until dismissed in the app.
  final int intervalMin;
  final AlarmTone tone;
  final int volume;

  const SleepAlarmConfig({
    this.enabled = false,
    this.startMin = 21 * 60,
    this.endMin = 5 * 60,
    this.sleepMin = 6 * 60,
    this.latestMin = 8 * 60,
    this.intervalMin = 5,
    this.tone = AlarmTone.pulse,
    this.volume = 80,
  });

  SleepAlarmConfig copyWith({
    bool? enabled,
    int? startMin,
    int? endMin,
    int? sleepMin,
    int? latestMin,
    int? intervalMin,
    AlarmTone? tone,
    int? volume,
  }) =>
      SleepAlarmConfig(
        enabled: enabled ?? this.enabled,
        startMin: startMin ?? this.startMin,
        endMin: endMin ?? this.endMin,
        sleepMin: sleepMin ?? this.sleepMin,
        latestMin: latestMin ?? this.latestMin,
        intervalMin: intervalMin ?? this.intervalMin,
        tone: tone ?? this.tone,
        volume: (volume ?? this.volume).clamp(10, 100),
      );

  Map<String, Object> toJson() => {
        'enabled': enabled,
        'startMin': startMin,
        'endMin': endMin,
        'sleepMin': sleepMin,
        'latestMin': latestMin,
        'intervalMin': intervalMin,
        'tone': tone.name,
        'volume': volume,
      };

  factory SleepAlarmConfig.fromJson(Map<String, dynamic> j) =>
      SleepAlarmConfig(
        enabled: j['enabled'] as bool? ?? false,
        startMin: j['startMin'] as int? ?? 21 * 60,
        endMin: j['endMin'] as int? ?? 5 * 60,
        sleepMin: j['sleepMin'] as int? ?? 6 * 60,
        latestMin: j['latestMin'] as int? ?? 8 * 60,
        intervalMin: j['intervalMin'] as int? ?? 5,
        tone: AlarmTone.values.asNameMap()[j['tone']] ?? AlarmTone.pulse,
        volume: (j['volume'] as int? ?? 80).clamp(10, 100),
      );

  /// Same rule as the native side (SleepAlarm.inWindow).
  bool inWindow(DateTime t) {
    final m = t.hour * 60 + t.minute;
    return startMin <= endMin
        ? m >= startMin && m < endMin
        : m >= startMin || m < endMin;
  }

  /// When the alarm would ring if the screen went off at [asleepAt], or null
  /// if that moment is outside the window. Mirrors SleepAlarm.wakeTimeFor.
  DateTime? wakeTimeFor(DateTime asleepAt) {
    if (!inWindow(asleepAt)) return null;
    var wake = asleepAt.add(Duration(minutes: sleepMin));
    if (latestMin >= 0) {
      var cap = DateTime(asleepAt.year, asleepAt.month, asleepAt.day,
          latestMin ~/ 60, latestMin % 60);
      if (!cap.isAfter(asleepAt)) {
        cap = DateTime(cap.year, cap.month, cap.day + 1, cap.hour, cap.minute);
      }
      if (cap.isBefore(wake)) wake = cap;
    }
    return wake;
  }
}

class SleepAlarmStatus {
  final bool ringing;
  final DateTime? armedAt;
  final DateTime? asleepAt;
  final bool monitoring;
  final bool canExact;
  final bool canFullScreen;

  const SleepAlarmStatus({
    this.ringing = false,
    this.armedAt,
    this.asleepAt,
    this.monitoring = false,
    this.canExact = true,
    this.canFullScreen = true,
  });
}

abstract class SleepAlarmService {
  bool get supported;

  /// Called when the ringing alarm's notification is tapped while the app
  /// is already open.
  set onOpenWake(void Function()? callback);
  Future<void> configure(SleepAlarmConfig config);
  Future<SleepAlarmStatus> status();
  Future<void> dismiss();
  Future<void> test({int delaySec = 10});
  Future<void> preview(AlarmTone tone, int volume);
  Future<void> stopPreview();
  Future<void> openFullScreenSettings();
}

class NoopSleepAlarmService implements SleepAlarmService {
  SleepAlarmConfig? configured;
  bool ringing = false;
  int tests = 0;
  (AlarmTone, int)? previewing;

  @override
  Future<void> preview(AlarmTone tone, int volume) async {
    previewing = (tone, volume);
  }

  @override
  Future<void> stopPreview() async {
    previewing = null;
  }

  @override
  bool get supported => false;
  @override
  set onOpenWake(void Function()? callback) {}
  @override
  Future<void> configure(SleepAlarmConfig config) async => configured = config;
  @override
  Future<SleepAlarmStatus> status() async =>
      SleepAlarmStatus(ringing: ringing);
  @override
  Future<void> dismiss() async => ringing = false;
  @override
  Future<void> test({int delaySec = 10}) async => tests++;
  @override
  Future<void> openFullScreenSettings() async {}
}

class NativeSleepAlarmService implements SleepAlarmService {
  @override
  Future<void> preview(AlarmTone tone, int volume) =>
      _ch.invokeMethod('preview', {'tone': tone.name, 'volume': volume});

  @override
  Future<void> stopPreview() => _ch.invokeMethod('stopPreview');

  static const _ch = MethodChannel('devora/sleep_alarm');

  @override
  bool get supported => true;

  @override
  set onOpenWake(void Function()? callback) {
    _ch.setMethodCallHandler(callback == null
        ? null
        : (call) async {
            if (call.method == 'openWake') callback();
          });
  }

  @override
  Future<void> configure(SleepAlarmConfig config) =>
      _ch.invokeMethod('configure', config.toJson());

  @override
  Future<SleepAlarmStatus> status() async {
    final m = await _ch.invokeMapMethod<String, dynamic>('status') ?? const {};
    DateTime? at(Object? v) => (v is int && v > 0)
        ? DateTime.fromMillisecondsSinceEpoch(v)
        : null;
    return SleepAlarmStatus(
      ringing: m['ringing'] == true,
      armedAt: at(m['armedAt']),
      asleepAt: at(m['asleepAt']),
      monitoring: m['monitoring'] == true,
      canExact: m['canExact'] != false,
      canFullScreen: m['canFullScreen'] != false,
    );
  }

  @override
  Future<void> dismiss() => _ch.invokeMethod('dismiss');

  @override
  Future<void> test({int delaySec = 10}) =>
      _ch.invokeMethod('test', {'delaySec': delaySec});

  @override
  Future<void> openFullScreenSettings() =>
      _ch.invokeMethod('openFullScreenSettings');
}

/// Overridden in main() with [NativeSleepAlarmService] on Android.
final sleepAlarmServiceProvider =
    Provider<SleepAlarmService>((ref) => NoopSleepAlarmService());
