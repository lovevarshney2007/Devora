import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/main.dart';
import 'package:devora/src/services/dev_stats.dart';
import 'package:devora/src/state/dev_track.dart';
import 'package:devora/src/state/storage.dart';

// Trimmed from the real github.com/users/<name>/contributions markup.
const _ghHtml = '''
<td tabindex="0" data-ix="0" aria-selected="false" style="width: 10px" data-date="2026-12-11" id="contribution-day-component-5-50" data-level="2" role="gridcell" class="ContributionCalendar-day"></td>
<tool-tip style="pointer-events: none;" id="tooltip-a" for="contribution-day-component-5-50" popover="manual" data-type="label" class="sr-only position-absolute">2 contributions on December 11th.</tool-tip>
<td tabindex="0" data-ix="0" data-date="2026-12-12" id="contribution-day-component-6-50" data-level="4" role="gridcell"></td>
<tool-tip id="tooltip-b" for="contribution-day-component-6-50" popover="manual" class="sr-only">1,204 contributions on December 12th.</tool-tip>
<td tabindex="0" data-date="2026-12-13" id="contribution-day-component-0-51" data-level="1" role="gridcell"></td>
<tool-tip id="tooltip-c" for="contribution-day-component-0-51" popover="manual" class="sr-only">1 contribution on December 13th.</tool-tip>
<td tabindex="0" data-date="2026-12-10" id="contribution-day-component-4-50" data-level="0" role="gridcell"></td>
<tool-tip id="tooltip-d" for="contribution-day-component-4-50" popover="manual" class="sr-only">No contributions on December 10th.</tool-tip>
<td tabindex="0" data-date="2026-12-09" id="contribution-day-component-3-50" data-level="0" role="gridcell"></td>
''';

Map<String, dynamic> _lcBody({String user = 'love_v'}) => {
      'data': {
        'matchedUser': {
          'username': user,
          'submitStats': {
            'acSubmissionNum': [
              {'difficulty': 'All', 'count': 60},
              {'difficulty': 'Easy', 'count': 40},
              {'difficulty': 'Medium', 'count': 18},
              {'difficulty': 'Hard', 'count': 2},
            ]
          },
          'userCalendar': {
            // 2026-12-12T00:00Z and 2026-12-13T00:00Z
            'submissionCalendar': '{"1797033600": 3, "1797120000": 5}'
          },
        },
        'allQuestionsCount': [
          {'difficulty': 'All', 'count': 3500},
          {'difficulty': 'Easy', 'count': 880},
          {'difficulty': 'Medium', 'count': 1830},
          {'difficulty': 'Hard', 'count': 790},
        ],
      }
    };

class FakeApi implements DevStatsApi {
  int githubCalls = 0;
  int leetcodeCalls = 0;
  Object? githubError;

  @override
  Future<GithubStats> github(String username) async {
    githubCalls++;
    if (githubError != null) throw githubError!;
    return GithubStats(
        username: username, days: parseGithubContributions(_ghHtml));
  }

  @override
  Future<LeetcodeStats> leetcode(String username) async {
    leetcodeCalls++;
    if (username == 'nobody') {
      throw const DevStatsException('No LeetCode user with that name.');
    }
    return parseLeetcode(_lcBody(user: username));
  }
}

void main() {
  group('parsers', () {
    test('GitHub calendar: counts, thousands, zero and missing tooltips', () {
      final days = parseGithubContributions(_ghHtml);
      expect(days[DateTime(2026, 12, 11)], 2);
      expect(days[DateTime(2026, 12, 12)], 1204);
      expect(days[DateTime(2026, 12, 13)], 1);
      expect(days[DateTime(2026, 12, 10)], 0);
      expect(days[DateTime(2026, 12, 9)], 0);
      expect(days.length, 5);
    });

    test('GitHub calendar: unexpected markup is a readable error', () {
      expect(() => parseGithubContributions('<html>rate limited</html>'),
          throwsA(isA<DevStatsException>()));
    });

    test('LeetCode: solved by difficulty, totals and UTC calendar days', () {
      final s = parseLeetcode(_lcBody());
      expect((s.easy, s.medium, s.hard, s.solved), (40, 18, 2, 60));
      expect((s.totalEasy, s.totalMedium, s.totalHard), (880, 1830, 790));
      expect(s.days, {DateTime(2026, 12, 12): 3, DateTime(2026, 12, 13): 5});
    });

    test('LeetCode: unknown user', () {
      expect(
          () => parseLeetcode({
                'errors': [
                  {'message': 'That user does not exist.'}
                ],
                'data': {'matchedUser': null}
              }),
          throwsA(isA<DevStatsException>().having(
              (e) => e.message, 'message', contains('No LeetCode user'))));
    });

    test('stats survive JSON', () {
      final s = parseLeetcode(_lcBody());
      final back = LeetcodeStats.fromJson(s.toJson());
      expect(back.solved, 60);
      expect(back.days, s.days);
      final g =
          GithubStats(username: 'u', days: parseGithubContributions(_ghHtml));
      expect(GithubStats.fromJson(g.toJson()).total, 1207);
    });
  });

  group('currentStreak', () {
    final today = DateTime(2026, 12, 13, 15);
    test('counts back from today', () {
      expect(
          currentStreak({
            DateTime(2026, 12, 13): 1,
            DateTime(2026, 12, 12): 4,
            DateTime(2026, 12, 11): 0,
            DateTime(2026, 12, 10): 2,
          }, today),
          2);
    });
    test('an empty today does not break yesterday\'s streak', () {
      expect(
          currentStreak({
            DateTime(2026, 12, 12): 1,
            DateTime(2026, 12, 11): 1,
          }, today),
          2);
    });
    test('zero when the last activity was two days ago', () {
      expect(currentStreak({DateTime(2026, 12, 11): 5}, today), 0);
    });
    test('crosses month boundaries', () {
      expect(
          currentStreak({
            DateTime(2026, 12, 2): 1,
            DateTime(2026, 12, 1): 1,
            DateTime(2026, 11, 30): 1,
          }, DateTime(2026, 12, 2)),
          3);
    });
  });

  test('cleanUsername accepts @handles and pasted profile URLs', () {
    expect(DevTrackNotifier.cleanUsername('  @octocat '), 'octocat');
    expect(DevTrackNotifier.cleanUsername('https://github.com/octocat/'),
        'octocat');
    expect(DevTrackNotifier.cleanUsername('https://leetcode.com/u/love_v/'),
        'love_v');
    expect(DevTrackNotifier.cleanUsername('leetcode.com/love_v'), 'love_v');
    expect(DevTrackNotifier.cleanUsername('   '), isNull);
  });

  group('DevTrackNotifier', () {
    late DateTime now;
    late FakeApi api;

    Future<ProviderContainer> make([SharedPreferences? reuse]) async {
      if (reuse == null) SharedPreferences.setMockInitialValues({});
      final sp = reuse ?? await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        clockProvider.overrideWithValue(() => now),
        devStatsApiProvider.overrideWithValue(api),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    setUp(() {
      now = DateTime(2026, 12, 13, 20);
      api = FakeApi();
    });

    test('saving usernames fetches, caches and restores offline', () async {
      final c = await make();
      final n = c.read(devTrackProvider.notifier);
      expect(await n.setUsername(DevSource.leetcode, '@love_v'), isNull);
      expect(await n.setUsername(DevSource.github, 'github.com/love'), isNull);
      final s = c.read(devTrackProvider);
      expect(s.leetcode.username, 'love_v');
      expect(s.leetcode.data!.solved, 60);
      expect(s.github.username, 'love');
      expect(s.github.data!.total, 1207);
      expect(s.github.fetchedAt, now);

      // Relaunch: cached stats are there without a network call.
      final c2 = await make(await SharedPreferences.getInstance());
      final s2 = c2.read(devTrackProvider);
      expect(s2.leetcode.data!.solved, 60);
      expect(s2.github.data!.total, 1207);
      expect(api.githubCalls, 1);
    });

    test('refresh(onlyIfStale) skips fresh data and refetches stale', () async {
      final c = await make();
      final n = c.read(devTrackProvider.notifier);
      await n.setUsername(DevSource.github, 'love');
      await n.refresh(onlyIfStale: true);
      expect(api.githubCalls, 1);
      now = now.add(const Duration(hours: 2));
      await n.refresh(onlyIfStale: true);
      expect(api.githubCalls, 2);
      await n.refresh();
      expect(api.githubCalls, 3);
    });

    test('errors are kept per source and keep the last good data', () async {
      final c = await make();
      final n = c.read(devTrackProvider.notifier);
      expect(await n.setUsername(DevSource.leetcode, 'nobody'),
          'No LeetCode user with that name.');
      await n.setUsername(DevSource.github, 'love');
      api.githubError =
          const DevStatsException('No connection. Try again later.');
      await n.refresh();
      final s = c.read(devTrackProvider);
      expect(s.leetcode.error, contains('No LeetCode user'));
      expect(s.github.error, 'No connection. Try again later.');
      expect(s.github.data!.total, 1207); // stale data still shown
      expect(s.github.loading, isFalse);
    });

    test('clearing a username disconnects it', () async {
      final c = await make();
      final n = c.read(devTrackProvider.notifier);
      await n.setUsername(DevSource.github, 'love');
      await n.setUsername(DevSource.github, '  ');
      expect(c.read(devTrackProvider).github.connected, isFalse);
      final c2 = await make(await SharedPreferences.getInstance());
      expect(c2.read(devTrackProvider).anyConnected, isFalse);
    });

    test('weekly coding combines both sources per day', () async {
      final c = await make();
      final n = c.read(devTrackProvider.notifier);
      await n.setUsername(DevSource.github, 'love');
      await n.setUsername(DevSource.leetcode, 'love_v');
      // Last 7 days end on Dec 13: ... Dec 11 = 2, Dec 12 = 1204 + 3, Dec 13 = 1 + 5
      expect(c.read(weeklyCodingProvider), [0, 0, 0, 0, 2, 1207, 6]);
    });
  });

  testWidgets('Dev tab: connect profiles and see stats', (t) async {
    t.view.physicalSize = const Size(400, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 13, 20)),
        devStatsApiProvider.overrideWithValue(FakeApi()),
      ],
      child: const DevoraApp(),
    ));
    await t.pumpAndSettle();
    await t.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('Dev')));
    await t.pumpAndSettle();

    expect(find.text('Track your coding'), findsOneWidget);
    await t.tap(find.text('Connect profiles'));
    await t.pumpAndSettle();
    await t.enterText(
        find.widgetWithText(TextField, 'LeetCode username'), 'nobody');
    await t.enterText(
        find.widgetWithText(TextField, 'GitHub username'), '@love');
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await t.pumpAndSettle();

    // Bad LeetCode name keeps the sheet open with the error.
    expect(find.text('No LeetCode user with that name.'), findsWidgets);
    await t.enterText(
        find.widgetWithText(TextField, 'LeetCode username'), 'love_v');
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await t.pumpAndSettle();
    expect(find.text('Coding profiles'), findsNothing);

    expect(find.text('60'), findsOneWidget); // solved
    expect(find.text('40 / 880'), findsOneWidget);
    await t.scrollUntilVisible(find.text('1207'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('1207'), findsOneWidget); // GitHub total
    expect(t.takeException(), isNull);
  });
}
