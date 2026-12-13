import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/src/services/dev_stats.dart';
import 'package:devora/src/state/storage.dart';

/// One source's slice of the Dev Track state.
class SourceState<T> {
  final String? username;
  final T? data;
  final DateTime? fetchedAt;
  final bool loading;
  final String? error;

  const SourceState({
    this.username,
    this.data,
    this.fetchedAt,
    this.loading = false,
    this.error,
  });

  bool get connected => username != null;

  SourceState<T> copyWith({
    String? Function()? username,
    T? Function()? data,
    DateTime? Function()? fetchedAt,
    bool? loading,
    String? Function()? error,
  }) =>
      SourceState<T>(
        username: username != null ? username() : this.username,
        data: data != null ? data() : this.data,
        fetchedAt: fetchedAt != null ? fetchedAt() : this.fetchedAt,
        loading: loading ?? this.loading,
        error: error != null ? error() : this.error,
      );
}

class DevTrackState {
  final SourceState<GithubStats> github;
  final SourceState<LeetcodeStats> leetcode;

  const DevTrackState({
    this.github = const SourceState(),
    this.leetcode = const SourceState(),
  });

  bool get anyConnected => github.connected || leetcode.connected;
}

enum DevSource { github, leetcode }

/// Usernames and the last fetched stats live in prefs so the screen opens
/// instantly and works offline; [refresh] pulls fresh numbers.
class DevTrackNotifier extends Notifier<DevTrackState> {
  static const _ghUser = 'dev.github.user';
  static const _lcUser = 'dev.leetcode.user';
  static const _ghCache = 'dev.github.cache.v1';
  static const _lcCache = 'dev.leetcode.cache.v1';

  /// Stats older than this are refreshed when the screen opens.
  static const staleAfter = Duration(hours: 1);

  @override
  DevTrackState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return DevTrackState(
      github: _restore(prefs.getString(_ghUser), prefs.getString(_ghCache),
          GithubStats.fromJson),
      leetcode: _restore(prefs.getString(_lcUser), prefs.getString(_lcCache),
          LeetcodeStats.fromJson),
    );
  }

  SourceState<T> _restore<T>(
      String? user, String? cache, T Function(Map<String, dynamic>) fromJson) {
    if (user == null) return const SourceState();
    if (cache == null) return SourceState(username: user);
    try {
      final j = jsonDecode(cache) as Map<String, dynamic>;
      return SourceState(
        username: user,
        data: fromJson(j['data'] as Map<String, dynamic>),
        fetchedAt: DateTime.parse(j['at'] as String),
      );
    } catch (_) {
      return SourceState(username: user); // corrupt cache: refetch
    }
  }

  DevStatsApi get _api => ref.read(devStatsApiProvider);
  DateTime get _now => ref.read(clockProvider)();

  /// Strips spaces, a leading "@" and a pasted profile URL.
  static String? cleanUsername(String raw) {
    var s = raw.trim();
    final url = RegExp(r'(?:github\.com|leetcode\.com)/(?:u/)?([^/?#\s]+)')
        .firstMatch(s);
    if (url != null) s = url.group(1)!;
    s = s.replaceFirst(RegExp(r'^@'), '').replaceAll(RegExp(r'/+$'), '');
    return s.isEmpty ? null : s;
  }

  /// Saves (or clears, with null/blank) a username and fetches its stats.
  /// Returns the error message, or null on success.
  Future<String?> setUsername(DevSource source, String? raw) async {
    final prefs = ref.read(sharedPreferencesProvider);
    final user = raw == null ? null : cleanUsername(raw);
    final userKey = source == DevSource.github ? _ghUser : _lcUser;
    final cacheKey = source == DevSource.github ? _ghCache : _lcCache;
    await prefs.remove(cacheKey);
    if (user == null) {
      await prefs.remove(userKey);
      _clear(source);
      return null;
    }
    await prefs.setString(userKey, user);
    _clear(source, user);
    return _fetch(source);
  }

  /// Refreshes connected sources; with [onlyIfStale], skips fresh ones.
  Future<void> refresh({bool onlyIfStale = false}) async {
    final now = _now;
    bool due(SourceState s) =>
        s.connected &&
        !s.loading &&
        (!onlyIfStale ||
            s.fetchedAt == null ||
            now.difference(s.fetchedAt!) > staleAfter);
    await Future.wait([
      if (due(state.github)) _fetch(DevSource.github),
      if (due(state.leetcode)) _fetch(DevSource.leetcode),
    ]);
  }

  void _setGithub(SourceState<GithubStats> g) =>
      state = DevTrackState(github: g, leetcode: state.leetcode);
  void _setLeetcode(SourceState<LeetcodeStats> l) =>
      state = DevTrackState(github: state.github, leetcode: l);

  void _clear(DevSource source, [String? username]) =>
      source == DevSource.github
          ? _setGithub(SourceState(username: username))
          : _setLeetcode(SourceState(username: username));

  Future<String?> _fetch(DevSource source) async {
    final user = source == DevSource.github
        ? state.github.username
        : state.leetcode.username;
    if (user == null) return null;
    if (source == DevSource.github) {
      _setGithub(state.github.copyWith(loading: true, error: () => null));
    } else {
      _setLeetcode(state.leetcode.copyWith(loading: true, error: () => null));
    }
    try {
      if (source == DevSource.github) {
        final data = await _api.github(user);
        if (state.github.username != user) return null; // changed meanwhile
        final at = _now;
        await _cache(_ghCache, at, data.toJson());
        _setGithub(state.github
            .copyWith(loading: false, data: () => data, fetchedAt: () => at));
      } else {
        final data = await _api.leetcode(user);
        if (state.leetcode.username != user) return null;
        final at = _now;
        await _cache(_lcCache, at, data.toJson());
        _setLeetcode(state.leetcode
            .copyWith(loading: false, data: () => data, fetchedAt: () => at));
      }
      return null;
    } catch (e) {
      final msg = e is DevStatsException ? e.message : 'Something went wrong.';
      if (source == DevSource.github) {
        if (state.github.username == user) {
          _setGithub(state.github.copyWith(loading: false, error: () => msg));
        }
      } else if (state.leetcode.username == user) {
        _setLeetcode(state.leetcode.copyWith(loading: false, error: () => msg));
      }
      return msg;
    }
  }

  Future<void> _cache(String key, DateTime at, Map<String, dynamic> data) => ref
      .read(sharedPreferencesProvider)
      .setString(key, jsonEncode({'at': at.toIso8601String(), 'data': data}));
}

final devTrackProvider =
    NotifierProvider<DevTrackNotifier, DevTrackState>(DevTrackNotifier.new);

/// Combined coding activity (GitHub contributions + LeetCode submissions)
/// for each of the last 7 days, oldest first.
final weeklyCodingProvider = Provider<List<int>>((ref) {
  final s = ref.watch(devTrackProvider);
  final today = dateOnly(ref.watch(clockProvider)());
  return List.generate(7, (i) {
    final d = DateTime(today.year, today.month, today.day - 6 + i);
    return (s.github.data?.days[d] ?? 0) + (s.leetcode.data?.days[d] ?? 0);
  });
});
