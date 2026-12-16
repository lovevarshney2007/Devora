import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'focus.dart';
import 'screen_time.dart';
import 'storage.dart';

const _channel = MethodChannel('devora/focus');
bool get strictSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
final strictAccessProvider = FutureProvider<bool>((ref) async {
  if (!strictSupported) return false;
  try {
    return await _channel.invokeMethod<bool>('available') ?? false;
  } on MissingPluginException {
    return false;
  }
});
Future<void> openFocusSettings() => _channel.invokeMethod('settings');

class StrictPreference extends Notifier<bool> {
  static const key = 'strict.enabled';
  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(key) ?? false;
  void set(bool value) {
    state = value;
    ref.read(sharedPreferencesProvider).setBool(key, value);
  }
}

final strictProvider =
    NotifierProvider<StrictPreference, bool>(StrictPreference.new);

// Keep the native deadline current even when the Focus tab isn't visible.
final strictBridgeProvider = FutureProvider<void>((ref) async {
  if (!strictSupported) return;
  final enabled = ref.watch(strictProvider);
  final apps = ref.watch(distractingAppsProvider);
  final end = ref.watch(focusProvider.select((s) => s.endsAt));
  try {
    await _channel.invokeMethod('sync', {
      'end': enabled ? end?.millisecondsSinceEpoch : null,
      'apps': enabled && end != null ? apps.toList() : <String>[],
    });
  } on MissingPluginException {
    // No native channel in widget tests.
  }
});

final installedAppsProvider = FutureProvider.autoDispose<Map<String, String>>(
    (ref) async =>
        await _channel.invokeMapMethod<String, String>('choices') ?? {});
