import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notifications.dart';
import 'storage.dart';
import 'sync.dart';

enum FocusStatus { idle, running, paused }

class FocusSession {
  final String id;
  final DateTime endedAt;
  final Duration duration;

  FocusSession({String? id, required this.endedAt, required this.duration})
      : id = id ?? endedAt.microsecondsSinceEpoch.toString();

  Map<String, dynamic> toJson() => {
        'id': id,
        'endedAt': endedAt.toIso8601String(),
        'seconds': duration.inSeconds,
      };

  factory FocusSession.fromJson(Map<String, dynamic> j) => FocusSession(
        id: j['id'] as String?,
        endedAt: DateTime.parse(j['endedAt'] as String),
        duration: Duration(seconds: j['seconds'] as int),
      );
}

class FocusState {
  final Duration target;
  final Duration remaining;
  final FocusStatus status;
  final List<FocusSession> sessions;

  /// Wall-clock end time while running; null otherwise.
  final DateTime? endsAt;

  const FocusState({
    required this.target,
    required this.remaining,
    required this.status,
    required this.sessions,
    this.endsAt,
  });

  double get progress => target.inSeconds == 0
      ? 0
      : 1 - remaining.inSeconds / target.inSeconds;

  FocusState copyWith({
    Duration? target,
    Duration? remaining,
    FocusStatus? status,
    List<FocusSession>? sessions,
    DateTime? Function()? endsAt,
  }) =>
      FocusState(
        target: target ?? this.target,
        remaining: remaining ?? this.remaining,
        status: status ?? this.status,
        sessions: sessions ?? this.sessions,
        endsAt: endsAt == null ? this.endsAt : endsAt(),
      );
}

const focusPresets = [
  Duration(minutes: 15),
  Duration(minutes: 25),
  Duration(minutes: 45),
];

/// Sessions shorter than this are not worth recording when stopped early.
const minRecordedSession = Duration(minutes: 1);

/// The countdown is derived from a wall-clock end time and persisted, so it
/// stays correct while the app is backgrounded or killed. A scheduled
/// notification announces the end even if the app isn't running.
class FocusNotifier extends Notifier<FocusState> {
  static const _sessionsKey = 'focus.sessions.v1';
  static const _activeKey = 'focus.active.v1';
  Timer? _timer;

  DateTime get _now => ref.read(clockProvider)();

  @override
  FocusState build() {
    ref.onDispose(() => _timer?.cancel());
    final prefs = ref.read(sharedPreferencesProvider);
    var s = FocusState(
      target: const Duration(minutes: 25),
      remaining: const Duration(minutes: 25),
      status: FocusStatus.idle,
      sessions: _loadSessions(),
    );

    final raw = prefs.getString(_activeKey);
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        final target = Duration(seconds: j['target'] as int);
        final status = FocusStatus.values.byName(j['status'] as String);
        final endsAt = j['endsAt'] == null
            ? null
            : DateTime.parse(j['endsAt'] as String);
        s = s.copyWith(
          target: target,
          remaining: Duration(seconds: j['remaining'] as int),
          status: status,
          endsAt: () => endsAt,
        );
        if (status == FocusStatus.running && endsAt != null) {
          final left = endsAt.difference(_now);
          if (left <= Duration.zero) {
            // Finished while the app was closed.
            final session = FocusSession(endedAt: endsAt, duration: target);
            s = s.copyWith(
              sessions: List.unmodifiable([session, ...s.sessions]),
              status: FocusStatus.idle,
              remaining: target,
              endsAt: () => null,
            );
            _persistSessions(s.sessions);
            _persistActive(s);
            Future.microtask(
                () => ref.read(syncServiceProvider).pushSession(session));
          } else {
            s = s.copyWith(remaining: _ceilSeconds(left));
            _startTicker();
          }
        }
      } catch (_) {
        prefs.remove(_activeKey);
      }
    }
    return s;
  }

  static Duration _ceilSeconds(Duration d) =>
      Duration(seconds: (d.inMilliseconds / 1000).ceil());

  List<FocusSession> _loadSessions() {
    final raw = ref.read(sharedPreferencesProvider).getString(_sessionsKey);
    if (raw == null) return const [];
    try {
      return List.unmodifiable((jsonDecode(raw) as List<dynamic>)
          .map((e) => FocusSession.fromJson(e as Map<String, dynamic>)));
    } catch (_) {
      return const [];
    }
  }

  void _persistSessions(List<FocusSession> sessions) =>
      ref.read(sharedPreferencesProvider).setString(
          _sessionsKey, jsonEncode(sessions.map((s) => s.toJson()).toList()));

  void _persistActive(FocusState s) {
    final prefs = ref.read(sharedPreferencesProvider);
    if (s.status == FocusStatus.idle &&
        s.target == const Duration(minutes: 25)) {
      prefs.remove(_activeKey);
      return;
    }
    prefs.setString(
        _activeKey,
        jsonEncode({
          'target': s.target.inSeconds,
          'remaining': s.remaining.inSeconds,
          'status': s.status.name,
          'endsAt': s.endsAt?.toIso8601String(),
        }));
  }

  void _set(FocusState s) {
    state = s;
    _persistActive(s);
  }

  void _startTicker() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  NotificationService get _notifications =>
      ref.read(notificationServiceProvider);

  void setTarget(Duration target) {
    if (state.status != FocusStatus.idle) return;
    _set(state.copyWith(target: target, remaining: target));
  }

  void start() {
    if (state.status == FocusStatus.running) return;
    final endsAt = _now.add(state.remaining);
    _set(state.copyWith(status: FocusStatus.running, endsAt: () => endsAt));
    _startTicker();
    final ticker = _timer!;
    _notifications.requestPermission().then((allowed) async {
      // A pause, stop or restart cancels this particular ticker.
      if (!allowed || !ticker.isActive) return;
      await _notifications.scheduleAt(
        NotificationIds.focusDone,
        'Focus session complete',
        'Nice work! ${formatDuration(state.target)} of deep focus done.',
        endsAt,
      );
    });
  }

  void pause() {
    if (state.status == FocusStatus.running) tick();
    if (state.status != FocusStatus.running) return;
    _timer?.cancel();
    _notifications.cancel(NotificationIds.focusDone);
    _set(state.copyWith(
      status: FocusStatus.paused,
      endsAt: () => null,
    ));
  }

  /// Ends the session early, recording elapsed time if it is meaningful.
  void stop() {
    if (state.status == FocusStatus.running) tick();
    if (state.status == FocusStatus.idle) return;
    _timer?.cancel();
    _notifications.cancel(NotificationIds.focusDone);
    final elapsed = state.target - state.remaining;
    if (elapsed >= minRecordedSession) _record(elapsed, _now);
    _set(state.copyWith(
      status: FocusStatus.idle,
      remaining: state.target,
      endsAt: () => null,
    ));
  }

  /// Recomputes the remaining time from the wall clock. Called every second
  /// and when the app returns to the foreground.
  void tick() {
    if (state.status != FocusStatus.running || state.endsAt == null) return;
    final left = state.endsAt!.difference(_now);
    if (left <= Duration.zero) {
      _timer?.cancel();
      _record(state.target, state.endsAt!);
      _set(state.copyWith(
        status: FocusStatus.idle,
        remaining: state.target,
        endsAt: () => null,
      ));
    } else {
      state = state.copyWith(remaining: _ceilSeconds(left));
    }
  }

  void _record(Duration d, DateTime endedAt) {
    final session = FocusSession(endedAt: endedAt, duration: d);
    final sessions = List<FocusSession>.unmodifiable([session, ...state.sessions]);
    state = state.copyWith(sessions: sessions);
    _persistSessions(sessions);
    ref.read(syncServiceProvider).pushSession(session);
  }

  /// Replaces the session list after a cloud merge.
  void replaceSessions(List<FocusSession> sessions) {
    final sorted = [...sessions]..sort((a, b) => b.endedAt.compareTo(a.endedAt));
    state = state.copyWith(sessions: List.unmodifiable(sorted));
    _persistSessions(state.sessions);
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
