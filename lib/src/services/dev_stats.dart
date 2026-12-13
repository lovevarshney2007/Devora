import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:devora/src/state/storage.dart';

/// Activity per calendar day (local dates at midnight) → count.
typedef DayCounts = Map<DateTime, int>;

Map<String, int> _daysToJson(DayCounts d) =>
    {for (final e in d.entries) _key(e.key): e.value};

DayCounts _daysFromJson(Map<String, dynamic> j) => {
      for (final e in j.entries) DateTime.parse(e.key): (e.value as num).toInt()
    };

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Public GitHub contribution calendar for the last year.
class GithubStats {
  final String username;
  final DayCounts days;

  const GithubStats({required this.username, required this.days});

  int get total => days.values.fold(0, (a, b) => a + b);

  Map<String, dynamic> toJson() =>
      {'username': username, 'days': _daysToJson(days)};

  factory GithubStats.fromJson(Map<String, dynamic> j) => GithubStats(
        username: j['username'] as String,
        days: _daysFromJson(j['days'] as Map<String, dynamic>),
      );
}

/// Public LeetCode profile numbers plus the submission calendar.
class LeetcodeStats {
  final String username;
  final int easy, medium, hard;
  final int totalEasy, totalMedium, totalHard;
  final DayCounts days;

  const LeetcodeStats({
    required this.username,
    required this.easy,
    required this.medium,
    required this.hard,
    required this.totalEasy,
    required this.totalMedium,
    required this.totalHard,
    required this.days,
  });

  int get solved => easy + medium + hard;

  Map<String, dynamic> toJson() => {
        'username': username,
        'easy': easy,
        'medium': medium,
        'hard': hard,
        'totalEasy': totalEasy,
        'totalMedium': totalMedium,
        'totalHard': totalHard,
        'days': _daysToJson(days),
      };

  factory LeetcodeStats.fromJson(Map<String, dynamic> j) => LeetcodeStats(
        username: j['username'] as String,
        easy: j['easy'] as int,
        medium: j['medium'] as int,
        hard: j['hard'] as int,
        totalEasy: j['totalEasy'] as int,
        totalMedium: j['totalMedium'] as int,
        totalHard: j['totalHard'] as int,
        days: _daysFromJson(j['days'] as Map<String, dynamic>),
      );
}

/// A readable failure for the UI.
class DevStatsException implements Exception {
  final String message;
  const DevStatsException(this.message);
  @override
  String toString() => message;
}

final _dayCell = RegExp(r'data-date="(\d{4}-\d{2}-\d{2})"\s+id="([^"]+)"');
final _tooltip =
    RegExp(r'<tool-tip[^>]*\bfor="([^"]+)"[^>]*>([^<]*)</tool-tip>');
final _count = RegExp(r'^\s*([\d,]+)\s+contributions?');

/// Parses GitHub's public contributions fragment
/// (`github.com/users/<name>/contributions`). Each day cell has a date and
/// an id; the count lives in a tooltip that points at that id.
DayCounts parseGithubContributions(String html) {
  final dateById = {
    for (final m in _dayCell.allMatches(html)) m.group(2)!: m.group(1)!
  };
  if (dateById.isEmpty) {
    throw const DevStatsException('Couldn’t read the GitHub calendar.');
  }
  final days = <DateTime, int>{};
  for (final m in _tooltip.allMatches(html)) {
    final date = dateById[m.group(1)];
    if (date == null) continue;
    final c = _count.firstMatch(m.group(2)!);
    days[DateTime.parse(date)] =
        c == null ? 0 : int.parse(c.group(1)!.replaceAll(',', ''));
  }
  // Cells without a tooltip count as zero.
  for (final date in dateById.values) {
    days.putIfAbsent(DateTime.parse(date), () => 0);
  }
  return days;
}

const leetcodeQuery = r'''
query devora($u: String!) {
  matchedUser(username: $u) {
    username
    submitStats { acSubmissionNum { difficulty count } }
    userCalendar { submissionCalendar }
  }
  allQuestionsCount { difficulty count }
}''';

/// Parses the LeetCode GraphQL response for [leetcodeQuery].
LeetcodeStats parseLeetcode(Map<String, dynamic> body) {
  final data = body['data'] as Map<String, dynamic>?;
  final user = data?['matchedUser'] as Map<String, dynamic>?;
  if (user == null) {
    throw const DevStatsException('No LeetCode user with that name.');
  }
  Map<String, int> byDifficulty(List<dynamic> rows) => {
        for (final r in rows.cast<Map<String, dynamic>>())
          r['difficulty'] as String: (r['count'] as num).toInt()
      };
  final solved = byDifficulty((user['submitStats']
      as Map<String, dynamic>)['acSubmissionNum'] as List<dynamic>);
  final totals =
      byDifficulty(data!['allQuestionsCount'] as List<dynamic>? ?? const []);

  // Keys are UTC-midnight epoch seconds; keep the UTC calendar date.
  final raw = (user['userCalendar']
      as Map<String, dynamic>?)?['submissionCalendar'] as String?;
  final days = <DateTime, int>{};
  if (raw != null && raw.isNotEmpty) {
    final cal = jsonDecode(raw) as Map<String, dynamic>;
    for (final e in cal.entries) {
      final utc = DateTime.fromMillisecondsSinceEpoch(int.parse(e.key) * 1000,
          isUtc: true);
      final d = DateTime(utc.year, utc.month, utc.day);
      days[d] = (days[d] ?? 0) + (e.value as num).toInt();
    }
  }
  return LeetcodeStats(
    username: user['username'] as String,
    easy: solved['Easy'] ?? 0,
    medium: solved['Medium'] ?? 0,
    hard: solved['Hard'] ?? 0,
    totalEasy: totals['Easy'] ?? 0,
    totalMedium: totals['Medium'] ?? 0,
    totalHard: totals['Hard'] ?? 0,
    days: days,
  );
}

/// Days in a row with activity, ending today (or yesterday, so a streak is
/// not "lost" before today's work is done).
int currentStreak(DayCounts days, DateTime today) {
  bool active(DateTime d) => (days[d] ?? 0) > 0;
  var d = dateOnly(today);
  if (!active(d)) d = DateTime(d.year, d.month, d.day - 1);
  var streak = 0;
  while (active(d)) {
    streak++;
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return streak;
}

/// Fetches public profile data. No tokens: both sources are public pages.
abstract class DevStatsApi {
  Future<GithubStats> github(String username);
  Future<LeetcodeStats> leetcode(String username);
}

class HttpDevStatsApi implements DevStatsApi {
  final http.Client _client;
  HttpDevStatsApi([http.Client? client]) : _client = client ?? http.Client();

  static const _timeout = Duration(seconds: 15);

  Future<http.Response> _guard(Future<http.Response> req) async {
    try {
      return await req.timeout(_timeout);
    } on DevStatsException {
      rethrow;
    } catch (_) {
      throw const DevStatsException('No connection. Try again later.');
    }
  }

  @override
  Future<GithubStats> github(String username) async {
    final res = await _guard(_client.get(
      Uri.https('github.com',
          '/users/${Uri.encodeComponent(username)}/contributions'),
    ));
    if (res.statusCode == 404) {
      throw const DevStatsException('No GitHub user with that name.');
    }
    if (res.statusCode != 200) {
      throw DevStatsException('GitHub answered ${res.statusCode}. Try later.');
    }
    return GithubStats(
        username: username, days: parseGithubContributions(res.body));
  }

  @override
  Future<LeetcodeStats> leetcode(String username) async {
    final res = await _guard(_client.post(
      Uri.https('leetcode.com', '/graphql'),
      headers: {
        'Content-Type': 'application/json',
        'Referer': 'https://leetcode.com',
      },
      body: jsonEncode({
        'query': leetcodeQuery,
        'variables': {'u': username},
      }),
    ));
    if (res.statusCode != 200 && res.statusCode != 400) {
      throw DevStatsException(
          'LeetCode answered ${res.statusCode}. Try later.');
    }
    final Map<String, dynamic> body;
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw const DevStatsException('Couldn’t read the LeetCode response.');
    }
    return parseLeetcode(body);
  }
}

final devStatsApiProvider = Provider<DevStatsApi>((ref) => HttpDevStatsApi());
