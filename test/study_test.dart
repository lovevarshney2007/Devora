import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/src/screens/study/study_screen.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/study.dart';

final _now = DateTime(2026, 12, 16, 12);

Future<ProviderContainer> _container() async {
  SharedPreferences.setMockInitialValues({});
  final p = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [
    sharedPreferencesProvider.overrideWithValue(p),
    clockProvider.overrideWithValue(() => _now),
  ]);
  addTearDown(c.dispose);
  return c;
}

Subject _s(int attended, int held, [int req = 75]) =>
    Subject(id: 'x', name: 'x', attended: attended, held: held, required: req);

void main() {
  test('splitLines drops blanks and list markers', () {
    expect(
      splitLines('1. Two Sum\n\n - Valid Anagram\n* [ ] Top K\n3) LRU Cache  \n'),
      ['Two Sum', 'Valid Anagram', 'Top K', 'LRU Cache'],
    );
  });

  test('attendance margin', () {
    expect(_s(30, 40).attendanceMargin, 0); // exactly 75%
    expect(_s(36, 40).attendanceMargin, 8); // 36/48 = 75%
    expect(_s(20, 30).attendanceMargin, -10); // 30/40 = 75%
    expect(_s(29, 40).attendanceMargin, -4); // 33/44 = 75%
    expect(_s(0, 0).attendanceMargin, 0);
    expect(attendanceAdvice(_s(36, 40)), 'You can miss 8 more classes');
    expect(attendanceAdvice(_s(29, 40)),
        'Attend the next 4 classes to reach 75%');
    expect(attendanceAdvice(_s(30, 40)), 'Don’t miss the next class');
  });

  test('exam countdown', () {
    expect(examCountdown(DateTime(2026, 12, 16, 9), _now), 'Exam today');
    expect(examCountdown(DateTime(2026, 12, 17), _now), 'Exam tomorrow');
    expect(examCountdown(DateTime(2026, 12, 26), _now), 'Exam in 10 days');
    expect(examCountdown(DateTime(2026, 12, 1), _now), 'Exam done');
  });

  test('sheets: create, status, notes, persist', () async {
    final c = await _container();
    final n = c.read(sheetsProvider.notifier);
    final id = n.create('Arrays', 'Two Sum\nBest Time to Buy\n3Sum');
    var s = c.read(sheetsProvider).single;
    expect(s.items.length, 3);
    n.updateItem(id, s.items[0].copyWith(status: ItemStatus.done));
    n.updateItem(id,
        s.items[1].copyWith(status: ItemStatus.revise, note: 'use min so far'));
    n.removeItem(id, s.items[2].id);
    s = c.read(sheetsProvider).single;
    expect(s.progress, 0.5);
    expect(s.count(ItemStatus.revise), 1);

    final c2 = ProviderContainer(overrides: [
      sharedPreferencesProvider
          .overrideWithValue(c.read(sharedPreferencesProvider)),
    ]);
    addTearDown(c2.dispose);
    final r = c2.read(sheetsProvider).single;
    expect(r.items[1].note, 'use min so far');
    expect(r.items[1].status, ItemStatus.revise);
  });

  test('subjects: attendance, topics and upcoming exams', () async {
    final c = await _container();
    final n = c.read(subjectsProvider.notifier);
    n.add(Subject(id: 'a', name: 'DBMS', examAt: DateTime(2026, 12, 20)));
    n.add(Subject(id: 'b', name: 'OS', examAt: DateTime(2026, 12, 18)));
    n.add(Subject(id: 'c', name: 'Old', examAt: DateTime(2026, 12, 1)));
    n.markClass('a', present: true);
    n.markClass('a', present: false);
    n.addTopics('a', 'ER model\nSQL');
    n.toggleTopic('a', n.byId('a')!.syllabus.first.id);

    final a = n.byId('a')!;
    expect((a.attended, a.held), (1, 2));
    expect(a.syllabusProgress, 0.5);
    expect(c.read(upcomingExamsProvider).map((s) => s.name), ['OS', 'DBMS']);
  });

  test('playlists: toggle, watch up to, shrink keeps valid', () async {
    final c = await _container();
    final n = c.read(playlistsProvider.notifier);
    n.add(const Playlist(id: 'p', title: 'DBMS', videos: 10));
    n.watchedUpTo('p', 4);
    n.toggle('p', 2);
    var p = n.byId('p')!;
    expect(p.watched, {1, 3, 4});
    expect(p.next, 2);
    n.put(p.copyWith(videos: 3));
    p = n.byId('p')!;
    expect(p.watched, {1, 3});
    expect(looksLikeYoutubePlaylist(
            'https://www.youtube.com/playlist?list=PLabc_12-x'),
        isTrue);
    expect(looksLikeYoutubePlaylist('https://youtube.com/watch?v=abc'),
        isFalse);
  });

  testWidgets('create a sheet by pasting a list, tick an item',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        clockProvider.overrideWithValue(() => _now),
      ],
      child: const MaterialApp(home: StudyScreen()),
    ));
    expect(find.text('No sheets yet'), findsOneWidget);

    await tester.tap(find.text('New sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('This can’t be empty'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Graphs');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1. BFS\n2. DFS');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    // Opens the new sheet.
    expect(find.text('BFS'), findsOneWidget);
    expect(find.text('0% complete • 0/2'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('50% complete • 1/2'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 done'), findsOneWidget);

    // Subjects tab: add one and mark attendance.
    await tester.tap(find.text('Subjects'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add subject'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'DBMS');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DBMS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Present'));
    await tester.pumpAndSettle();
    expect(find.text('100.0% (1/1)'), findsOneWidget);
    expect(find.text('You can miss 0 more classes'), findsNothing);
  });
}
