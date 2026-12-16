import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/src/screens/quiz/quiz_screen.dart';
import 'package:devora/src/state/quiz.dart';
import 'package:devora/src/state/storage.dart';

const _q1 = QuizQuestion(
  question: 'Binary search runs in?',
  options: ['O(n)', 'O(log n)', 'O(1)', 'O(n log n)'],
  answer: 1,
  explanation: 'It halves the range each step.',
);
const _q2 = QuizQuestion(
  question: 'Which is not a join?',
  options: ['INNER', 'LEFT', 'CROSS', 'BETWEEN'],
  answer: 3,
  explanation: 'BETWEEN is a range operator.',
);

class _FakeApi implements QuizApi {
  Object? error;
  String? lastTopic;
  @override
  Future<List<QuizQuestion>> generate(String t, QuizMode m, int c) async {
    lastTopic = t;
    if (error != null) throw error!;
    return const [_q1, _q2];
  }
}

void main() {
  testWidgets('missing key offers offline practice and a revision schedule',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = _FakeApi()..error = const QuizException('missing API key');
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        quizApiProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(home: QuizScreen()),
    ));
    await t.enterText(find.byType(TextField), 'Trees');
    await t.tap(find.text('Make quiz'));
    await t.pumpAndSettle();
    expect(find.textContaining('AI is unavailable'), findsOneWidget);
    final offline = find.textContaining('Offline practice');
    await t.ensureVisible(offline);
    await t.tap(offline);
    await t.pumpAndSettle();
    for (final answer in ['Stack', 'BFS', 'O(1)', '11', 'Root']) {
      await t.tap(find.text(answer));
      await t.pumpAndSettle();
      final next = find.text(answer == 'Root' ? 'See result' : 'Next');
      await t.ensureVisible(next);
      await t.tap(next);
      await t.pumpAndSettle();
    }
    expect(find.text('5 / 5'), findsOneWidget);
    await t.tap(find.textContaining('Schedule revision'));
    await t.pumpAndSettle();
    expect(find.text('Added 5 revision tasks'), findsOneWidget);
  });

  test('tryParse rejects malformed questions', () {
    expect(QuizQuestion.tryParse({'question': 'x'}), isNull);
    expect(
        QuizQuestion.tryParse({
          'question': 'x',
          'options': ['a', 'b', 'c'],
          'answer': 0,
        }),
        isNull);
    expect(
        QuizQuestion.tryParse({
          'question': 'x',
          'options': ['a', 'b', 'c', 'd'],
          'answer': 4,
        }),
        isNull);
    final ok = QuizQuestion.tryParse({
      'question': 'x',
      'options': ['a', 'b', 'c', 'd'],
      'answer': 2,
    }, topic: 'T');
    expect(ok?.topic, 'T');
    expect(ok?.explanation, '');
  });

  testWidgets('make a quiz, answer, wrong one goes to revise, revise clears',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = _FakeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        quizApiProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(home: QuizScreen()),
    ));

    await tester.tap(find.text('Make quiz'));
    await tester.pump();
    expect(find.textContaining('Enter a topic'), findsOneWidget);

    api.error = const QuizException('Daily limit reached (20 quizzes).');
    await tester.enterText(find.byType(TextField), 'Algorithms');
    await tester.tap(find.text('Make quiz'));
    await tester.pumpAndSettle();
    expect(find.text('Daily limit reached (20 quizzes).'), findsOneWidget);

    api.error = null;
    await tester.tap(find.text('Make quiz'));
    await tester.pumpAndSettle();
    expect(api.lastTopic, 'Algorithms');

    // Q1 right.
    expect(find.text('Question 1 of 2'), findsOneWidget);
    await tester.tap(find.text('O(log n)'));
    await tester.pumpAndSettle();
    expect(find.text('Correct'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    // Q2 wrong.
    await tester.tap(find.text('LEFT'));
    await tester.pumpAndSettle();
    expect(find.text('Not quite'), findsOneWidget);
    expect(find.text('BETWEEN is a range operator.'), findsOneWidget);
    await tester.tap(find.text('See result'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('1 added to your revise list.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text('Revise 1 question'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);

    // Revise: answer right → list clears.
    await tester.tap(find.text('Revise 1 question'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BETWEEN'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See result'));
    await tester.pumpAndSettle();
    expect(find.text('1 cleared from your revise list.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Revise'), findsNothing);
  });
}
