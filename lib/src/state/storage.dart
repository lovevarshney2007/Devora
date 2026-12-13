import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Overridden in `main()` (and in tests) with a loaded [SharedPreferences].
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPreferencesProvider not overridden'),
);

/// Injectable clock so date-dependent logic is testable.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
