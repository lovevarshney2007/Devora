import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/src/state/quiz.dart';
import '../../state/practice.dart';
import '../../state/adaptive.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/widgets/common.dart';

class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen({super.key});

  @override
  ConsumerState<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends ConsumerState<QuizScreen> {
  final _topic = TextEditingController();
  QuizMode _mode = QuizMode.understand;
  int _count = 5;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final topic = _topic.text.trim();
    if (topic.length < 2) {
      setState(() => _error = 'Enter a topic, e.g. “DBMS normalization”');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final qs = await ref.read(quizApiProvider).generate(topic, _mode, _count);
      if (!mounted) return;
      setState(() => _loading = false);
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => QuizRunScreen(topic: topic, mode: _mode, questions: qs),
      ));
    } on QuizException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message.toLowerCase().contains('missing api key')
              ? 'AI is unavailable. Try the offline set below.'
              : e.message;
        });
      }
    }
  }

  void _openQuestionSheet() {
    final topic = _topic.text.trim();
    if (topic.length < 2) {
      setState(() => _error = 'Enter a topic for the question sheet.');
      return;
    }
    FocusScope.of(context).unfocus();
    final request = (topic: topic, mode: _mode, count: _count);
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _QuestionSheetScreen(request: request),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final history = ref.watch(quizHistoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('AI quiz')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _topic,
                  enabled: !_loading,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.go,
                  maxLength: 120,
                  decoration: InputDecoration(
                    labelText: 'Topic',
                    hintText: 'e.g. Binary search, OS deadlocks, SQL joins',
                    errorText: _error,
                    errorMaxLines: 3,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _generate(),
                ),
                const SizedBox(height: 12),
                SegmentedButton<QuizMode>(
                  segments: [
                    for (final m in QuizMode.values)
                      ButtonSegment(value: m, label: Text(m.label)),
                  ],
                  selected: {_mode},
                  showSelectedIcon: false,
                  onSelectionChanged:
                      _loading ? null : (s) => setState(() => _mode = s.first),
                ),
                const SizedBox(height: 6),
                Text(_mode.description,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                Row(children: [
                  const Text('Questions'),
                  const SizedBox(width: 12),
                  for (final n in const [5, 10]) ...[
                    ChoiceChip(
                      label: Text('$n'),
                      selected: _count == n,
                      onSelected:
                          _loading ? null : (_) => setState(() => _count = n),
                    ),
                    const SizedBox(width: 8),
                  ],
                ]),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _loading ? null : _generate,
                  icon: _loading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.auto_awesome),
                  label: Text(_loading ? 'Making your quiz…' : 'Make quiz'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _loading ? null : _openQuestionSheet,
                  child: const Text('Make question sheet'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            icon: const Icon(Icons.offline_bolt_outlined),
            label: Text('Offline practice • ${practiceTopics[_mode]} (5)'),
            onPressed: _loading
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => QuizRunScreen(
                        topic: practiceTopics[_mode]!,
                        mode: _mode,
                        questions: practiceSet(_mode)))),
          ),
          const SizedBox(height: 12),
          if (history.revise.isNotEmpty) ...[
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.replay, color: Colors.orange),
                title: Text('Revise ${history.revise.length} '
                    '${history.revise.length == 1 ? 'question' : 'questions'}'),
                subtitle: const Text('Ones you got wrong. Works offline.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => QuizRunScreen(
                    topic: 'Revision',
                    mode: QuizMode.understand,
                    questions: history.revise.take(10).toList(),
                    revision: true,
                  ),
                )),
              ),
            ),
            const SizedBox(height: 24),
          ],
          if (history.attempts.isNotEmpty) ...[
            const SectionHeader('Recent quizzes'),
            Card(
              margin: EdgeInsets.zero,
              child: Column(children: [
                for (final a in history.attempts.take(10))
                  ListTile(
                    title: Text(a.topic,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${a.mode.label} • ${formatDate(a.at)}'),
                    trailing: Text('${a.score}/${a.total}',
                        style: theme.textTheme.titleMedium),
                  ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuestionSheetScreen extends ConsumerWidget {
  const _QuestionSheetScreen({required this.request});

  final ({String topic, QuizMode mode, int count}) request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = questionSheetProvider(request);
    return Scaffold(
      appBar: AppBar(title: Text(request.topic)),
      body: ref.watch(provider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error is QuizException
                        ? error.message
                        : 'Couldn’t load the question sheet.'),
                    TextButton(
                      onPressed: () => ref.invalidate(provider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            data: (questions) => ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: questions.length,
              itemBuilder: (_, index) => ExpansionTile(
                title: Text('${index + 1}. ${questions[index].question}'),
                children: [
                  ListTile(
                    title: const Text('Sample answer'),
                    subtitle: Text(questions[index].sampleAnswer),
                  ),
                ],
              ),
            ),
          ),
    );
  }
}

class QuizRunScreen extends ConsumerStatefulWidget {
  final String topic;
  final QuizMode mode;
  final List<QuizQuestion> questions;

  /// Practising the revise list: right answers leave it.
  final bool revision;

  const QuizRunScreen({
    super.key,
    required this.topic,
    required this.mode,
    required this.questions,
    this.revision = false,
  });

  @override
  ConsumerState<QuizRunScreen> createState() => _QuizRunScreenState();
}

class _QuizRunScreenState extends ConsumerState<QuizRunScreen> {
  int _index = 0;
  final _picked = <int, int>{};
  bool _finished = false;

  List<QuizQuestion> get _qs => widget.questions;
  int get _score =>
      _picked.entries.where((e) => _qs[e.key].answer == e.value).length;

  void _next() {
    if (_index < _qs.length - 1) {
      setState(() => _index++);
      return;
    }
    final wrong = [
      for (final e in _picked.entries)
        if (_qs[e.key].answer != e.value) _qs[e.key]
    ];
    final right = [
      for (final e in _picked.entries)
        if (_qs[e.key].answer == e.value) _qs[e.key]
    ];
    final h = ref.read(quizHistoryProvider.notifier);
    if (widget.revision) {
      h.resolved(right);
    } else {
      h.record(
        QuizAttempt(
          topic: widget.topic,
          mode: widget.mode,
          at: ref.read(clockProvider)(),
          score: _score,
          total: _qs.length,
        ),
        wrong,
      );
    }
    setState(() => _finished = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.topic)),
      body: SafeArea(child: _finished ? _result(context) : _question(context)),
    );
  }

  Widget _question(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final q = _qs[_index];
    final picked = _picked[_index];
    final answered = picked != null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        LinearProgressIndicator(value: (_index + 1) / _qs.length),
        const SizedBox(height: 8),
        Text('Question ${_index + 1} of ${_qs.length}',
            style: theme.textTheme.labelMedium
                ?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 12),
        Text(q.question, style: theme.textTheme.titleMedium),
        const SizedBox(height: 16),
        for (var i = 0; i < q.options.length; i++) ...[
          _OptionTile(
            text: q.options[i],
            state: !answered
                ? _OptState.idle
                : i == q.answer
                    ? _OptState.correct
                    : i == picked
                        ? _OptState.wrong
                        : _OptState.dim,
            onTap: answered ? null : () => setState(() => _picked[_index] = i),
          ),
          const SizedBox(height: 8),
        ],
        if (answered) ...[
          const SizedBox(height: 8),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(picked == q.answer ? 'Correct' : 'Not quite',
                    style: theme.textTheme.titleSmall?.copyWith(
                        color: picked == q.answer
                            ? Colors.green.shade600
                            : cs.error)),
                if (q.explanation.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(q.explanation),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _next,
            child: Text(_index < _qs.length - 1 ? 'Next' : 'See result'),
          ),
        ],
      ],
    );
  }

  Widget _result(BuildContext context) {
    final theme = Theme.of(context);
    final total = _qs.length;
    final wrong = total - _score;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 24),
        Icon(
          _score == total ? Icons.emoji_events : Icons.check_circle_outline,
          size: 64,
          color: theme.colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text('$_score / $total',
            textAlign: TextAlign.center, style: theme.textTheme.displaySmall),
        const SizedBox(height: 8),
        Text(
          widget.revision
              ? (_score == 0
                  ? 'These stay in your revise list.'
                  : '$_score cleared from your revise list.')
              : wrong == 0
                  ? 'Perfect score.'
                  : '$wrong added to your revise list.',
          textAlign: TextAlign.center,
        ),
        if (!widget.revision)
          TextButton.icon(
              icon: const Icon(Icons.event_repeat),
              label: const Text('Schedule revision • 1, 3, 7, 15, 30 days'),
              onPressed: () {
                final count = ref
                    .read(adaptiveProvider.notifier)
                    .scheduleRevision(widget.topic);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(count == 0
                        ? 'Already scheduled'
                        : 'Added $count revision tasks')));
              }),
        const SizedBox(height: 32),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

enum _OptState { idle, correct, wrong, dim }

class _OptionTile extends StatelessWidget {
  final String text;
  final _OptState state;
  final VoidCallback? onTap;

  const _OptionTile({required this.text, required this.state, this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (Color border, Color? fill, IconData? icon) = switch (state) {
      _OptState.idle => (cs.outlineVariant, null, null),
      _OptState.correct => (
          Colors.green.shade600,
          Colors.green.withValues(alpha: 0.12),
          Icons.check_circle
        ),
      _OptState.wrong => (
          cs.error,
          cs.error.withValues(alpha: 0.1),
          Icons.cancel
        ),
      _OptState.dim => (cs.outlineVariant, null, null),
    };
    return Material(
      color: fill ?? Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border, width: state == _OptState.idle ? 1 : 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      color: state == _OptState.dim
                          ? cs.onSurfaceVariant
                          : cs.onSurface)),
            ),
            if (icon != null) Icon(icon, color: border),
          ]),
        ),
      ),
    );
  }
}
