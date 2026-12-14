import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:devora/src/state/focus.dart';
import 'package:devora/src/state/storage.dart';
import 'package:devora/src/state/study.dart';
import 'package:devora/src/state/sync.dart';
import 'package:devora/src/state/tasks.dart';

DateTime _t(int min) => DateTime(2026, 12, 16, 12, min);

class _RecordingSync implements SyncService {
  final pushed = <String>[];
  final deleted = <String>[];
  @override
  Future<void> pushDoc(String kind, Doc doc) async =>
      pushed.add('$kind/${doc.id}');
  @override
  Future<void> pushDocDelete(String kind, String id, DateTime at) async =>
      deleted.add('$kind/$id');
  @override
  Future<void> pushTask(Task task) async {}
  @override
  Future<void> pushTaskDelete(String id, DateTime at) async {}
  @override
  Future<void> pushSession(FocusSession session) async {}
  @override
  Future<void> syncAll() async {}
}

void main() {
  group('mergeDocs', () {
    Doc d(String id, int min, {bool deleted = false, String v = ''}) =>
        Doc(id, {'v': v}, _t(min), deleted: deleted);

    test('newer side wins, missing rows are pushed', () {
      final m = mergeDocs(
        local: [d('a', 5, v: 'mine'), d('b', 1, v: 'old'), d('c', 1)],
        tombstones: {},
        remote: [d('a', 2, v: 'theirs'), d('b', 3, v: 'new'), d('r', 1)],
      );
      expect({for (final x in m.local) x.id: x.data['v']},
          {'a': 'mine', 'b': 'new', 'c': '', 'r': ''});
      expect(m.push.map((x) => x.id), unorderedEquals(['a', 'c']));
    });

    test('deletes travel both ways unless edited later', () {
      final m = mergeDocs(
        local: [d('a', 1), d('b', 9)],
        tombstones: {'x': _t(5), 'y': _t(5), 'z': _t(5)},
        remote: [
          d('a', 3, deleted: true), // deleted elsewhere → gone here
          d('b', 3, deleted: true), // edited here after → keep and push
          d('x', 2), // deleted here after → push delete
          d('y', 8), // edited there after → comes back
        ],
      );
      expect(m.local.map((x) => x.id), unorderedEquals(['b', 'y']));
      expect(m.push.map((x) => x.id), ['b']);
      expect(m.pushDeletes.keys, ['x']);
      expect(m.resolvedTombstones, unorderedEquals(['y', 'z']));
    });
  });

  test('sheet edits are timestamped, pushed, and deletes leave tombstones',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sync = _RecordingSync();
    var now = _t(0);
    final c = ProviderContainer(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      clockProvider.overrideWithValue(() => now),
      syncServiceProvider.overrideWithValue(sync),
    ]);
    addTearDown(c.dispose);
    final sheets = c.read(sheetsProvider.notifier);

    final id = sheets.create('Blind 75', '1. Two Sum\n2. LRU Cache');
    now = _t(4);
    sheets.addItems(id, 'Top K');
    expect(sync.pushed, ['sheet/$id', 'sheet/$id']);
    expect(sheets.docs().single.updatedAt, _t(4));

    now = _t(6);
    sheets.remove(id);
    expect(sync.deleted, ['sheet/$id']);
    expect(sheets.tombstones(), {id: _t(6)});
    expect(sheets.docs(), isEmpty);

    // A pulled server copy replaces the list and keeps its timestamp.
    sheets.replaceDocs([
      Doc('s2', const StudySheet(id: 's2', name: 'DSA', items: []).toJson(),
          _t(9)),
      Doc('bad', const {'nonsense': true}, _t(9)),
    ]);
    expect(c.read(sheetsProvider).map((s) => s.name), ['DSA']);
    expect(sheets.docs().single.updatedAt, _t(9));
    sheets.clearTombstones({id});
    expect(sheets.tombstones(), isEmpty);
  });

  test('sheets saved before sync are pushed and lose to the server', () async {
    const old = StudySheet(id: 'o', name: 'Old', items: []);
    SharedPreferences.setMockInitialValues({
      'study.sheets.v1': '[${_json(old)}]',
    });
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
    ]);
    addTearDown(c.dispose);
    final doc = c.read(sheetsProvider.notifier).docs().single;
    expect(doc.updatedAt, DateTime.fromMillisecondsSinceEpoch(0));
  });
}

String _json(StudySheet s) => jsonEncode(s.toJson());
