import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'storage.dart';

enum FocusStatus { idle, running, paused }

class FocusSession {
  final DateTime endedAt;
  final Duration duration;

  const FocusSession({required this.endedAt, required this.duration});

  Map<String, dynamic> toJson() =>
      {'endedAt': endedAt.toIso8601String(), 'seconds': duration.inSeconds};

  factory FocusSession.fromJson(Map<String, dynamic> j) => FocusSession(
        endedAt: DateTime.parse(j['endedAt'] as String),
        duration: Duration(seconds: j['seconds'] as int),
      );
}

class FocusState {
  final Duration target;
  final Duration remaining;
  final FocusStatus status;
  final List<FocusSession> sessions;

  const FocusState({
    required this.target,
    required this.remaining,
    required this.status,
    required this.sessions,
  });

  double get progress => target.inSeconds == 0
      ? 0
      : 1 - remaining.inSeconds / target.inSeconds;

  FocusState copyWith({
    Duration? target,
    Duration? remaining,
    FocusStatus? status,
    List<FocusSession>? sessions,
  }) =>
      FocusState(
        target: target ?? this.target,
        remaining: remaining ?? this.remaining,
        status: status ?? this.status,
        sessions: sessions ?? this.sessions,
      );
}

const focusPresets = [
  Duration(minutes: 15),
  Duration(minutes: 25),
  Duration(minutes: 45),
];

/// Sessions shorter than this are not worth recording when stopped early.
const minRecordedSession = Duration(minutes: 1);

class FocusNotifier extends Notifier<FocusState> {
  static const _key = 'focus.sessions.v1';
  Timer? _timer;

  @override
  FocusState build() {
    ref.onDispose(() => _timer?.cancel());
    const target = Duration(minutes: 25);
    return FocusState(
      target: target,
      remaining: target,
      status: FocusStatus.idle,
      sessions: _load(),
    );
  }

  List<FocusSession> _load() {
    final raw = ref.read(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => FocusSession.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  void setTarget(Duration target) {
    if (state.status != FocusStatus.idle) return;
    state = state.copyWith(target: target, remaining: target);
  }

  void start() {
    if (state.status == FocusStatus.running) return;
    state = state.copyWith(status: FocusStatus.running);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  void pause() {
    if (state.status != FocusStatus.running) return;
    _timer?.cancel();
    state = state.copyWith(status: FocusStatus.paused);
  }

  /// Ends the session early, recording elapsed time if it is meaningful.
  void stop() {
    _timer?.cancel();
    final elapsed = state.target - state.remaining;
    if (elapsed >= minRecordedSession) _record(elapsed);
    state = state.copyWith(
      status: FocusStatus.idle,
      remaining: state.target,
    );
  }

  /// Advances the timer by one second. Public for tests.
  void tick() => _advance(const Duration(seconds: 1));

  /// Applies wall-clock time that passed while the app was in the background
  /// (Dart timers don't fire while the app is suspended).
  void catchUp(Duration elapsed) {
    if (elapsed > Duration.zero) _advance(elapsed);
  }

  void _advance(Duration by) {
    if (state.status != FocusStatus.running) return;
    final next = state.remaining - by;
    if (next <= Duration.zero) {
      _timer?.cancel();
      _record(state.target);
      state = state.copyWith(status: FocusStatus.idle, remaining: state.target);
    } else {
      state = state.copyWith(remaining: next);
    }
  }

  void _record(Duration d) {
    final sessions = [
      FocusSession(endedAt: ref.read(clockProvider)(), duration: d),
      ...state.sessions,
    ];
    state = state.copyWith(sessions: List.unmodifiable(sessions));
    ref.read(sharedPreferencesProvider).setString(
        _key, jsonEncode(sessions.map((s) => s.toJson()).toList()));
  }
}

final focusProvider =
    NotifierProvider<FocusNotifier, FocusState>(FocusNotifier.new);

/// Total focused time per day for the last 7 days, oldest first.
final weeklyFocusProvider = Provider<List<Duration>>((ref) {
  final sessions = ref.watch(focusProvider.select((s) => s.sessions));
  final today = dateOnly(ref.watch(clockProvider)());
  return List.generate(7, (i) {
    final day = today.subtract(Duration(days: 6 - i));
    return sessions
        .where((s) => dateOnly(s.endedAt) == day)
        .fold(Duration.zero, (a, s) => a + s.duration);
  });
});

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

String formatClock(Duration d) {
  final m = d.inMinutes.toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}
