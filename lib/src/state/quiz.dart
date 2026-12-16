import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'storage.dart';
import 'sync.dart';

enum QuizMode {
  understand('Understand', 'Concepts, basics to edge cases'),
  interview('Interview', 'How an interviewer would ask'),
  placement('Placement', 'Aptitude, DSA, CS core');

  final String label;
  final String description;
  const QuizMode(this.label, this.description);
}

class QuizQuestion {
  final String question;
  final List<String> options;
  final int answer;
  final String explanation;
  final String topic;

  const QuizQuestion({
    required this.question,
    required this.options,
    required this.answer,
    required this.explanation,
    this.topic = '',
  });

  Map<String, dynamic> toJson() => {
        'question': question,
        'options': options,
        'answer': answer,
        'explanation': explanation,
        'topic': topic,
      };

  /// Returns null for anything malformed, so one bad question from the
  /// model never breaks a quiz.
  static QuizQuestion? tryParse(Object? j, {String topic = ''}) {
    if (j is! Map) return null;
    final q = j['question'], o = j['options'], a = j['answer'];
    final e = j['explanation'];
    if (q is! String || o is! List || o.length != 4 || a is! int) return null;
    if (a < 0 || a > 3 || o.any((x) => x is! String)) return null;
    return QuizQuestion(
      question: q,
      options: o.cast<String>(),
      answer: a,
      explanation: e is String ? e : '',
      topic: j['topic'] as String? ?? topic,
    );
  }
}

class QuizException implements Exception {
  final String message;
  const QuizException(this.message);
  @override
  String toString() => message;
}

abstract class QuizApi {
  Future<List<QuizQuestion>> generate(String topic, QuizMode mode, int count);
}

/// Calls the `quiz` Supabase Edge Function, which holds the Gemini key.
typedef SheetQuestion = ({String question, String sampleAnswer});

class SupabaseQuizApi implements QuizApi {
  final SupabaseClient client;
  SupabaseQuizApi(this.client);

  @override
  Future<List<QuizQuestion>> generate(
      String topic, QuizMode mode, int count) async {
    final list = await _request({
      'topic': topic,
      'mode': mode.name,
      'count': count,
    });
    final qs = [
      for (final j in list)
        if (QuizQuestion.tryParse(j, topic: topic) case final q?) q,
    ];
    if (qs.isEmpty) {
      throw const QuizException('Couldn’t make a quiz. Try again.');
    }
    return qs;
  }

  Future<List<SheetQuestion>> generateSheet(
      String topic, QuizMode mode, int count) async {
    final list = await _request({
      'topic': topic,
      'mode': mode.name,
      'count': count,
      'format': 'sheet',
    });
    final questions = [
      for (final row in list)
        if (row
            case {
              'question': final String question,
              'sample_answer': final String answer
            })
          if (question.trim().isNotEmpty && answer.trim().isNotEmpty)
            (question: question, sampleAnswer: answer),
    ];
    if (questions.isEmpty) {
      throw const QuizException('Couldn’t make a question sheet. Try again.');
    }
    return questions;
  }

  Future<List<dynamic>> _request(Map<String, Object> body) async {
    if (client.auth.currentUser == null) {
      throw const QuizException('Sign in (Settings → Account) to use AI quiz.');
    }
    try {
      final res = await client.functions.invoke('quiz', body: body);
      final list = (res.data as Map?)?['questions'];
      return list is List ? list : const [];
    } on FunctionException catch (e) {
      final d = e.details;
      final msg = d is Map && d['error'] is String
          ? d['error'] as String
          : 'The quiz service had a problem (${e.status}).';
      throw QuizException(msg);
    } on QuizException {
      rethrow;
    } catch (_) {
      throw const QuizException('No connection. Check your internet.');
    }
  }
}

class _NoQuizApi implements QuizApi {
  @override
  Future<List<QuizQuestion>> generate(String t, QuizMode m, int c) async =>
      throw const QuizException('AI quiz needs the online account features.');
}

final questionSheetProvider = FutureProvider.autoDispose
    .family<List<SheetQuestion>, ({String topic, QuizMode mode, int count})>(
        (ref, request) async {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) {
    throw const QuizException('Question sheets need an online account.');
  }
  ref.watch(authUserProvider);
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 10), link.close);
  ref.onDispose(timer.cancel);
  try {
    return await SupabaseQuizApi(client)
        .generateSheet(request.topic, request.mode, request.count);
  } catch (_) {
    link.close();
    rethrow;
  }
});

final quizApiProvider = Provider<QuizApi>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? _NoQuizApi() : SupabaseQuizApi(client);
});

class QuizAttempt {
  final String topic;
  final QuizMode mode;
  final DateTime at;
  final int score;
  final int total;

  const QuizAttempt({
    required this.topic,
    required this.mode,
    required this.at,
    required this.score,
    required this.total,
  });

  Map<String, dynamic> toJson() => {
        'topic': topic,
        'mode': mode.name,
        'at': at.toIso8601String(),
        'score': score,
        'total': total,
      };

  factory QuizAttempt.fromJson(Map<String, dynamic> j) => QuizAttempt(
        topic: j['topic'] as String,
        mode: QuizMode.values.where((m) => m.name == j['mode']).firstOrNull ??
            QuizMode.understand,
        at: DateTime.parse(j['at'] as String),
        score: j['score'] as int,
        total: j['total'] as int,
      );
}

class QuizHistory {
  final List<QuizAttempt> attempts;

  /// Questions answered wrong, to practise again.
  final List<QuizQuestion> revise;

  const QuizHistory({this.attempts = const [], this.revise = const []});
}

class QuizHistoryNotifier extends Notifier<QuizHistory> {
  static const _key = 'quiz.history.v1';
  static const maxAttempts = 30;
  static const maxRevise = 100;

  @override
  QuizHistory build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const QuizHistory();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return QuizHistory(
        attempts: [
          for (final a in j['attempts'] as List)
            QuizAttempt.fromJson(a as Map<String, dynamic>)
        ],
        revise: [
          for (final q in j['revise'] as List)
            if (QuizQuestion.tryParse(q) case final x?) x
        ],
      );
    } catch (_) {
      return const QuizHistory();
    }
  }

  void _set(QuizHistory h) {
    state = h;
    ref.read(sharedPreferencesProvider).setString(
        _key,
        jsonEncode({
          'attempts': [for (final a in h.attempts) a.toJson()],
          'revise': [for (final q in h.revise) q.toJson()],
        }));
  }

  /// Saves a finished quiz; wrong questions join the revise list.
  void record(QuizAttempt a, List<QuizQuestion> wrong) {
    final revise = [
      for (final q in wrong) q,
      for (final q in state.revise)
        if (!wrong.any((w) => w.question == q.question)) q,
    ];
    _set(QuizHistory(
      attempts: [a, ...state.attempts].take(maxAttempts).toList(),
      revise: revise.take(maxRevise).toList(),
    ));
  }

  /// Drops questions now answered right from the revise list.
  void resolved(Iterable<QuizQuestion> right) {
    final gone = {for (final q in right) q.question};
    _set(QuizHistory(
      attempts: state.attempts,
      revise: [
        for (final q in state.revise)
          if (!gone.contains(q.question)) q
      ],
    ));
  }
}

final quizHistoryProvider =
    NotifierProvider<QuizHistoryNotifier, QuizHistory>(QuizHistoryNotifier.new);
