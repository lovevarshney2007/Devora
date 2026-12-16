import 'quiz.dart';

/// Explicitly separate curated practice from live topic generation.
const practiceTopics = {
  QuizMode.understand: 'Data structures',
  QuizMode.interview: 'Database interviews',
  QuizMode.placement: 'Quantitative aptitude',
};

List<QuizQuestion> practiceSet(QuizMode mode) {
  final topic = practiceTopics[mode]!;
  QuizQuestion q(String prompt, List<String> options, int answer, String why) =>
      QuizQuestion(
          question: prompt,
          options: options,
          answer: answer,
          explanation: why,
          topic: topic);
  return switch (mode) {
    QuizMode.understand => [
        q(
            'Which structure removes the most recently inserted item first?',
            ['Queue', 'Stack', 'Min heap', 'Set'],
            1,
            'A stack uses last in, first out.'),
        q(
            'Which traversal uses a queue to visit vertices by distance in an unweighted graph?',
            ['DFS', 'Inorder', 'BFS', 'Postorder'],
            2,
            'Breadth-first search processes one level at a time.'),
        q(
            'What is the cost of reading a valid index in a fixed-width array?',
            ['O(1)', 'O(log n)', 'O(n)', 'O(n²)'],
            0,
            'The address follows directly from the index and element width.'),
        q(
            'How many edges does a tree with 12 vertices have?',
            ['12', '13', '10', '11'],
            3,
            'A tree with n vertices has n − 1 edges.'),
        q(
            'Where is a minimum value guaranteed in a nonempty min heap?',
            ['Last leaf', 'Root', 'Left leaf', 'Right leaf'],
            1,
            'Each parent is no larger than its children.'),
      ],
    QuizMode.interview => [
        q(
            'Which join keeps every customer even when they have no orders, with customers on the left?',
            ['INNER', 'CROSS', 'LEFT', 'RIGHT'],
            2,
            'A left join preserves unmatched rows from the left table.'),
        q(
            'How do you count rows including those with a missing email?',
            ['COUNT(*)', 'COUNT(email)', 'SUM(email)', 'MAX(email)'],
            0,
            'COUNT(*) counts every row. COUNT(email) skips nulls.'),
        q(
            'Which clause filters grouped results by their count?',
            ['WHERE', 'ORDER BY', 'LIMIT', 'HAVING'],
            3,
            'HAVING filters groups after aggregation.'),
        q(
            'Which transaction property prevents a transfer from completing only one of its two writes?',
            ['Isolation', 'Atomicity', 'Durability', 'Ordering'],
            1,
            'Atomicity makes a transaction all or nothing.'),
        q(
            'Which predicate finds missing email values in standard SQL?',
            ['email = NULL', 'email = 0', 'email IS NULL', 'email <> NULL'],
            2,
            'Testing for NULL requires IS NULL.'),
      ],
    QuizMode.placement => [
        q('What is 15% of 240?', ['24', '36', '42', '48'], 1,
            '10% is 24 and 5% is 12.'),
        q('A train covers 150 km in 2.5 hours. Average speed in km/h?',
            ['50', '55', '65', '60'], 3, 'Divide 150 by 2.5.'),
        q('The mean of 8, 12 and x is 10. Find x.', ['10', '8', '12', '14'], 0,
            'The total is 30, so x is 30 − 20.'),
        q(
            'Split 84 in the ratio 3 to 4. What is the smaller share?',
            ['28', '32', '36', '48'],
            2,
            'Each of seven parts is 12. Three parts make 36.'),
        q(
            'A fair die is rolled once. Probability of a result above 4?',
            ['1/2', '1/3', '1/6', '2/3'],
            1,
            'Two of six outcomes qualify, 5 and 6.'),
      ],
  };
}
