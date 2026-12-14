import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'focus.dart';
import 'storage.dart';
import 'study.dart';
import 'tasks.dart';

// ---------------------------------------------------------------------------
// Status
// ---------------------------------------------------------------------------

sealed class SyncStatus {
  const SyncStatus();
}

class SyncIdle extends SyncStatus {
  const SyncIdle();
}

class SyncRunning extends SyncStatus {
  const SyncRunning();
}

class SyncOk extends SyncStatus {
  final DateTime at;
  const SyncOk(this.at);
}

class SyncFailed extends SyncStatus {
  final String message;
  const SyncFailed(this.message);
}

final syncStatusProvider = StateProvider<SyncStatus>((ref) => const SyncIdle());

// ---------------------------------------------------------------------------
// Merge (pure, unit-tested)
// ---------------------------------------------------------------------------

class RemoteTask {
  final Task task;
  final bool deleted;
  const RemoteTask(this.task, {this.deleted = false});
}

class TaskMerge {
  /// The task list the device should now hold.
  final List<Task> local;

  /// Local tasks the server is missing or has older copies of.
  final List<Task> push;

  /// Local deletions the server still shows as alive.
  final Map<String, DateTime> pushDeletes;

  /// Tombstones that no longer need to be kept.
  final Set<String> resolvedTombstones;

  const TaskMerge(
      this.local, this.push, this.pushDeletes, this.resolvedTombstones);
}

/// Last-write-wins merge of local tasks (+ local deletions) with the server.
TaskMerge mergeTasks({
  required List<Task> local,
  required Map<String, DateTime> tombstones,
  required List<RemoteTask> remote,
}) {
  final result = {for (final t in local) t.id: t};
  final push = <String, Task>{};
  final pushDeletes = <String, DateTime>{};
  final resolved = <String>{};
  final remoteIds = <String>{};

  for (final r in remote) {
    final id = r.task.id;
    remoteIds.add(id);
    final mine = result[id];
    final tomb = tombstones[id];

    if (r.deleted) {
      if (tomb != null) resolved.add(id);
      if (mine != null) {
        if (mine.updatedAt.isAfter(r.task.updatedAt)) {
          push[id] = mine; // edited here after it was deleted elsewhere
        } else {
          result.remove(id);
        }
      }
      continue;
    }

    if (tomb != null) {
      if (r.task.updatedAt.isAfter(tomb)) {
        result[id] = r.task; // edited elsewhere after we deleted it
        resolved.add(id);
      } else {
        pushDeletes[id] = tomb;
      }
      continue;
    }

    if (mine == null) {
      result[id] = r.task;
    } else if (r.task.updatedAt.isAfter(mine.updatedAt)) {
      result[id] = r.task;
    } else if (mine.updatedAt.isAfter(r.task.updatedAt)) {
      push[id] = mine;
    }
  }

  for (final t in local) {
    if (!remoteIds.contains(t.id)) push[t.id] = t;
  }
  for (final id in tombstones.keys) {
    if (!remoteIds.contains(id)) resolved.add(id); // never reached the server
  }

  return TaskMerge(
      result.values.toList(), push.values.toList(), pushDeletes, resolved);
}

/// A synced JSON document (a study sheet, subject or playlist).
class Doc {
  final String id;
  final Map<String, dynamic> data;
  final DateTime updatedAt;
  final bool deleted;
  const Doc(this.id, this.data, this.updatedAt, {this.deleted = false});
}

class DocMerge {
  /// Documents the device should now hold, local order first.
  final List<Doc> local;
  final List<Doc> push;
  final Map<String, DateTime> pushDeletes;
  final Set<String> resolvedTombstones;
  const DocMerge(
      this.local, this.push, this.pushDeletes, this.resolvedTombstones);
}

/// Same last-write-wins rules as [mergeTasks], for documents.
DocMerge mergeDocs({
  required List<Doc> local,
  required Map<String, DateTime> tombstones,
  required List<Doc> remote,
}) {
  final result = {for (final d in local) d.id: d};
  final push = <String, Doc>{};
  final pushDeletes = <String, DateTime>{};
  final resolved = <String>{};
  final remoteIds = <String>{};

  for (final r in remote) {
    remoteIds.add(r.id);
    final mine = result[r.id];
    final tomb = tombstones[r.id];
    if (r.deleted) {
      if (tomb != null) resolved.add(r.id);
      if (mine != null) {
        if (mine.updatedAt.isAfter(r.updatedAt)) {
          push[r.id] = mine;
        } else {
          result.remove(r.id);
        }
      }
      continue;
    }
    if (tomb != null) {
      if (r.updatedAt.isAfter(tomb)) {
        result[r.id] = r;
        resolved.add(r.id);
      } else {
        pushDeletes[r.id] = tomb;
      }
      continue;
    }
    if (mine == null || r.updatedAt.isAfter(mine.updatedAt)) {
      result[r.id] = r;
    } else if (mine.updatedAt.isAfter(r.updatedAt)) {
      push[r.id] = mine;
    }
  }
  for (final d in local) {
    if (!remoteIds.contains(d.id)) push[d.id] = d;
  }
  for (final id in tombstones.keys) {
    if (!remoteIds.contains(id)) resolved.add(id);
  }
  return DocMerge(
      result.values.toList(), push.values.toList(), pushDeletes, resolved);
}

// ---------------------------------------------------------------------------
// Row mapping
// ---------------------------------------------------------------------------

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _ts(Object? v) =>
    v == null ? null : DateTime.parse(v as String).toLocal();

Map<String, dynamic> taskToRow(Task t, String userId) => {
      'user_id': userId,
      'id': t.id,
      'title': t.title,
      'due': t.due == null ? null : _day(t.due!),
      'start_at': t.startAt?.toUtc().toIso8601String(),
      'duration_minutes': t.duration?.inMinutes,
      'remind_at': t.remindAt?.toUtc().toIso8601String(),
      'done': t.done,
      'created_at': t.createdAt.toUtc().toIso8601String(),
      'completed_at': t.completedAt?.toUtc().toIso8601String(),
      'updated_at': t.updatedAt.toUtc().toIso8601String(),
      'deleted': false,
    };

RemoteTask taskFromRow(Map<String, dynamic> r) {
  final due = r['due'] as String?;
  return RemoteTask(
    Task(
      id: r['id'] as String,
      title: r['title'] as String,
      due: due == null ? null : DateTime.parse(due),
      startAt: _ts(r['start_at']),
      duration: r['duration_minutes'] == null
          ? null
          : Duration(minutes: r['duration_minutes'] as int),
      remindAt: _ts(r['remind_at']),
      done: r['done'] as bool,
      createdAt: _ts(r['created_at'])!,
      completedAt: _ts(r['completed_at']),
      updatedAt: _ts(r['updated_at']),
    ),
    deleted: r['deleted'] as bool? ?? false,
  );
}

Map<String, dynamic> sessionToRow(FocusSession s, String userId) => {
      'user_id': userId,
      'id': s.id,
      'ended_at': s.endedAt.toUtc().toIso8601String(),
      'seconds': s.duration.inSeconds,
    };

Map<String, dynamic> docToRow(String kind, Doc d, String userId) => {
      'user_id': userId,
      'kind': kind,
      'id': d.id,
      'data': d.data,
      'updated_at': d.updatedAt.toUtc().toIso8601String(),
      'deleted': false,
    };

Doc docFromRow(Map<String, dynamic> r) => Doc(
      r['id'] as String,
      (r['data'] as Map).cast<String, dynamic>(),
      _ts(r['updated_at'])!,
      deleted: r['deleted'] as bool? ?? false,
    );

// ---------------------------------------------------------------------------
// Service
// ---------------------------------------------------------------------------

abstract class SyncService {
  Future<void> pushTask(Task task);
  Future<void> pushTaskDelete(String id, DateTime at);
  Future<void> pushSession(FocusSession session);
  Future<void> pushDoc(String kind, Doc doc);
  Future<void> pushDocDelete(String kind, String id, DateTime at);

  /// Full two-way sync. Safe to call repeatedly.
  Future<void> syncAll();
}

/// Builds without Supabase config, signed-out use, and tests.
class DisabledSyncService implements SyncService {
  @override
  Future<void> pushTask(Task task) async {}
  @override
  Future<void> pushTaskDelete(String id, DateTime at) async {}
  @override
  Future<void> pushSession(FocusSession session) async {}
  @override
  Future<void> pushDoc(String kind, Doc doc) async {}
  @override
  Future<void> pushDocDelete(String kind, String id, DateTime at) async {}
  @override
  Future<void> syncAll() async {}
}

class SupabaseSyncService implements SyncService {
  final Ref ref;
  final SupabaseClient client;
  bool _running = false;

  SupabaseSyncService(this.ref, this.client);

  String? get _uid => client.auth.currentUser?.id;

  void _status(SyncStatus s) => ref.read(syncStatusProvider.notifier).state = s;

  static String describe(Object e) {
    if (e is PostgrestException) return 'Server error: ${e.message}';
    if (e is AuthException) return e.message;
    return 'Couldn’t reach the server. Changes are saved on this device and '
        'will sync later.';
  }

  /// Single-row pushes are best effort: a failure is picked up by the next
  /// full sync because the local copy stays newer than the server's.
  Future<void> _quiet(Future<void> Function(String uid) op) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await op(uid);
    } catch (e) {
      debugPrint('sync push failed: $e');
    }
  }

  @override
  Future<void> pushTask(Task task) => _quiet((uid) => client
      .from('tasks')
      .upsert(taskToRow(task, uid), onConflict: 'user_id,id'));

  @override
  Future<void> pushTaskDelete(String id, DateTime at) => _quiet((uid) => client
      .from('tasks')
      .update({'deleted': true, 'updated_at': at.toUtc().toIso8601String()})
      .eq('user_id', uid)
      .eq('id', id));

  @override
  Future<void> pushSession(FocusSession session) => _quiet((uid) => client
      .from('focus_sessions')
      .upsert(sessionToRow(session, uid), onConflict: 'user_id,id'));

  @override
  Future<void> pushDoc(String kind, Doc doc) => _quiet((uid) => client
      .from('user_docs')
      .upsert(docToRow(kind, doc, uid), onConflict: 'user_id,kind,id'));

  @override
  Future<void> pushDocDelete(String kind, String id, DateTime at) =>
      _quiet((uid) => client
          .from('user_docs')
          .update({'deleted': true, 'updated_at': at.toUtc().toIso8601String()})
          .eq('user_id', uid)
          .eq('kind', kind)
          .eq('id', id));

  Future<void> _syncDocs(String uid) async {
    final rows = await client.from('user_docs').select().eq('user_id', uid);
    final byKind = <String, List<Doc>>{};
    for (final r in rows) {
      byKind.putIfAbsent(r['kind'] as String, () => []).add(docFromRow(r));
    }
    for (final JsonListNotifier<Object?> store in [
      ref.read(sheetsProvider.notifier),
      ref.read(subjectsProvider.notifier),
      ref.read(playlistsProvider.notifier),
    ]) {
      final kind = store.kind;
      final merge = mergeDocs(
        local: store.docs(),
        tombstones: store.tombstones(),
        remote: byKind[kind] ?? const [],
      );
      store.replaceDocs(merge.local);
      if (merge.push.isNotEmpty) {
        await client.from('user_docs').upsert(
            [for (final d in merge.push) docToRow(kind, d, uid)],
            onConflict: 'user_id,kind,id');
      }
      for (final e in merge.pushDeletes.entries) {
        await client
            .from('user_docs')
            .update({
              'deleted': true,
              'updated_at': e.value.toUtc().toIso8601String(),
            })
            .eq('user_id', uid)
            .eq('kind', kind)
            .eq('id', e.key);
      }
      store.clearTombstones(
          {...merge.resolvedTombstones, ...merge.pushDeletes.keys});
    }
  }

  @override
  Future<void> syncAll() async {
    final uid = _uid;
    if (uid == null || _running) return;
    _running = true;
    _status(const SyncRunning());
    try {
      // Tasks
      final rows = await client.from('tasks').select().eq('user_id', uid);
      final tasks = ref.read(tasksProvider.notifier);
      final merge = mergeTasks(
        local: ref.read(tasksProvider),
        tombstones: tasks.tombstones(),
        remote: rows.map(taskFromRow).toList(),
      );
      tasks.replaceAll(merge.local);
      if (merge.push.isNotEmpty) {
        await client.from('tasks').upsert(
            [for (final t in merge.push) taskToRow(t, uid)],
            onConflict: 'user_id,id');
      }
      for (final e in merge.pushDeletes.entries) {
        await client
            .from('tasks')
            .update({
              'deleted': true,
              'updated_at': e.value.toUtc().toIso8601String(),
            })
            .eq('user_id', uid)
            .eq('id', e.key);
      }
      tasks.clearTombstones(
          {...merge.resolvedTombstones, ...merge.pushDeletes.keys});

      // Focus sessions (append-only union)
      final sRows =
          await client.from('focus_sessions').select().eq('user_id', uid);
      final remoteSessions = {
        for (final r in sRows)
          if (r['deleted'] != true)
            r['id'] as String: FocusSession(
              id: r['id'] as String,
              endedAt: _ts(r['ended_at'])!,
              duration: Duration(seconds: r['seconds'] as int),
            ),
      };
      final localSessions = ref.read(focusProvider).sessions;
      final missingRemote = localSessions
          .where((s) => !remoteSessions.containsKey(s.id))
          .toList();
      if (missingRemote.isNotEmpty) {
        await client.from('focus_sessions').upsert(
            [for (final s in missingRemote) sessionToRow(s, uid)],
            onConflict: 'user_id,id');
      }
      final merged = {
        for (final s in localSessions) s.id: s,
        ...remoteSessions,
      };
      if (merged.length != localSessions.length) {
        ref
            .read(focusProvider.notifier)
            .replaceSessions(merged.values.toList());
      }

      await _syncDocs(uid);

      _status(SyncOk(ref.read(clockProvider)()));
    } catch (e) {
      _status(SyncFailed(describe(e)));
    } finally {
      _running = false;
    }
  }
}

// ---------------------------------------------------------------------------
// Providers
// ---------------------------------------------------------------------------

/// Null when the build has no Supabase config (offline-only build, tests).
final supabaseClientProvider = Provider<SupabaseClient?>((ref) => null);

/// Current signed-in user, or null.
final authUserProvider = StreamProvider<User?>((ref) async* {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) {
    yield null;
    return;
  }
  yield client.auth.currentUser;
  yield* client.auth.onAuthStateChange.map((e) => e.session?.user);
});

final syncServiceProvider = Provider<SyncService>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null
      ? DisabledSyncService()
      : SupabaseSyncService(ref, client);
});
