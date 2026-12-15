// Run explicitly with flutter test tool/live_profiles_test.dart.
import 'package:devora/src/services/dev_stats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('GitHub returns a parseable public calendar', () async {
    final stats = await HttpDevStatsApi().github('torvalds');
    expect(stats.days, isNotEmpty);
  });

  test('LeetCode returns public problem counts', () async {
    final stats = await HttpDevStatsApi().leetcode('lee215');
    expect(stats.totalEasy, greaterThan(0));
  });
}
