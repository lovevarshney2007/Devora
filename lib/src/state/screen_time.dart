import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'storage.dart';

class AppUsage {
  final String package;
  final String label;
  final Duration time;

  const AppUsage(this.package, this.label, this.time);
}

abstract class ScreenTimeService {
  bool get supported;
  Future<bool> hasAccess();
  Future<void> openSettings();
  Future<List<AppUsage>> usage(DateTime start, DateTime end);
}

class UnsupportedScreenTimeService implements ScreenTimeService {
  @override
  bool get supported => false;
  @override
  Future<bool> hasAccess() async => false;
  @override
  Future<void> openSettings() async {}
  @override
  Future<List<AppUsage>> usage(DateTime start, DateTime end) async => const [];
}

class NativeScreenTimeService implements ScreenTimeService {
  static const _ch = MethodChannel('devora/screen_time');

  @override
  bool get supported => true;

  @override
  Future<bool> hasAccess() async =>
      await _ch.invokeMethod<bool>('hasAccess') ?? false;

  @override
  Future<void> openSettings() => _ch.invokeMethod('openSettings');

  @override
  Future<List<AppUsage>> usage(DateTime start, DateTime end) async {
    final raw = await _ch.invokeListMethod<Map>('usage', {
      'start': start.millisecondsSinceEpoch,
      'end': end.millisecondsSinceEpoch,
    });
    return [
      for (final m in raw ?? const <Map>[])
        AppUsage(m['package'] as String, m['label'] as String,
            Duration(milliseconds: (m['ms'] as num).toInt())),
    ]..sort((a, b) => b.time.compareTo(a.time));
  }
}

final screenTimeServiceProvider =
    Provider<ScreenTimeService>((ref) => UnsupportedScreenTimeService());

/// Bumped to re-check access and reload (e.g. on returning from Settings).
final screenTimeRefreshProvider = StateProvider<int>((ref) => 0);

final screenTimeAccessProvider = FutureProvider<bool>((ref) {
  ref.watch(screenTimeRefreshProvider);
  return ref.watch(screenTimeServiceProvider).hasAccess();
});

enum UsageRange {
  today('Today'),
  yesterday('Yesterday'),
  week('Last 7 days');

  final String label;
  const UsageRange(this.label);

  (DateTime, DateTime) window(DateTime now) {
    final today = dateOnly(now);
    return switch (this) {
      UsageRange.today => (today, now),
      UsageRange.yesterday =>
        (DateTime(today.year, today.month, today.day - 1), today),
      UsageRange.week =>
        (DateTime(today.year, today.month, today.day - 6), now),
    };
  }

  /// Number of days the window covers, for per-day averages.
  int get days => this == UsageRange.week ? 7 : 1;
}

final usageProvider =
    FutureProvider.family<List<AppUsage>, UsageRange>((ref, range) async {
  ref.watch(screenTimeRefreshProvider);
  final (start, end) = range.window(ref.read(clockProvider)());
  return ref.watch(screenTimeServiceProvider).usage(start, end);
});

/// Apps the user counts as distracting. Starts with common social and
/// video apps; the user can change it.
class DistractingAppsNotifier extends Notifier<Set<String>> {
  static const _key = 'screenTime.distracting.v1';
  static const defaults = {
    'com.instagram.android',
    'com.google.android.youtube',
    'com.facebook.katana',
    'com.snapchat.android',
    'com.twitter.android',
    'com.zhiliaoapp.musically',
    'com.reddit.frontpage',
    'in.mohalla.sharechat',
    'com.netflix.mediaclient',
    'com.mxtech.videoplayer.ad',
  };

  @override
  Set<String> build() {
    final list = ref.watch(sharedPreferencesProvider).getStringList(_key);
    return list == null ? defaults : list.toSet();
  }

  void toggle(String package) {
    final s = {...state};
    if (!s.remove(package)) s.add(package);
    state = s;
    ref.read(sharedPreferencesProvider).setStringList(_key, s.toList());
  }
}

final distractingAppsProvider =
    NotifierProvider<DistractingAppsNotifier, Set<String>>(
        DistractingAppsNotifier.new);
