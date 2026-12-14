import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'storage.dart';
import 'sync.dart';

String newId() =>
    '${DateTime.now().microsecondsSinceEpoch}${math.Random().nextInt(1000)}';

/// Splits pasted text into one item per non-empty line, dropping list
/// markers like "1.", "-", "*" and "[ ]".
List<String> splitLines(String text) => [
      for (final l in const LineSplitter().convert(text))
        if (l
                .trim()
                .replaceFirst(RegExp(r'^((\d+[.)]|[-*•]|\[[ xX]?\])\s*)+'), '')
                .trim()
            case final t when t.isNotEmpty)
          t,
    ];

// ---------------------------------------------------------------- Sheets

enum ItemStatus { todo, done, revise }

class SheetItem {
  final String id;
  final String title;
  final ItemStatus status;
  final String note;

  const SheetItem({
    required this.id,
    required this.title,
    this.status = ItemStatus.todo,
    this.note = '',
  });

  SheetItem copyWith({String? title, ItemStatus? status, String? note}) =>
      SheetItem(
        id: id,
        title: title ?? this.title,
        status: status ?? this.status,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'title': title, 'status': status.name, 'note': note};

  factory SheetItem.fromJson(Map<String, dynamic> j) => SheetItem(
        id: j['id'] as String,
        title: j['title'] as String,
        status:
            ItemStatus.values.where((s) => s.name == j['status']).firstOrNull ??
                ItemStatus.todo,
        note: j['note'] as String? ?? '',
      );
}

class StudySheet {
  final String id;
  final String name;
  final List<SheetItem> items;

  const StudySheet(
      {required this.id, required this.name, this.items = const []});

  int count(ItemStatus s) => items.where((i) => i.status == s).length;
  double get progress =>
      items.isEmpty ? 0 : count(ItemStatus.done) / items.length;

  StudySheet copyWith({String? name, List<SheetItem>? items}) =>
      StudySheet(id: id, name: name ?? this.name, items: items ?? this.items);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'items': [for (final i in items) i.toJson()],
      };

  factory StudySheet.fromJson(Map<String, dynamic> j) => StudySheet(
        id: j['id'] as String,
        name: j['name'] as String,
        items: [
          for (final i in j['items'] as List)
            SheetItem.fromJson(i as Map<String, dynamic>)
        ],
      );
}

/// A list of things persisted as JSON in prefs under [key], and synced to
/// Supabase (`user_docs`, one row per item) when signed in. When each item
/// last changed and which were deleted are kept beside the list, so the
/// item JSON itself stays unchanged.
abstract class JsonListNotifier<T> extends Notifier<List<T>> {
  String get key;

  /// `user_docs.kind` for this list.
  String get kind;
  T fromJson(Map<String, dynamic> j);
  Map<String, dynamic> toJson(T t);
  String idOf(T t);

  String get _metaKey => '$key.updated';
  String get _tombKey => '$key.deleted';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  DateTime _now() => ref.read(clockProvider)();

  @override
  List<T> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(key);
    if (raw == null) return const [];
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          fromJson(j as Map<String, dynamic>)
      ];
    } catch (_) {
      return const [];
    }
  }

  Map<String, DateTime> _readTimes(String k) {
    final raw = _prefs.getString(k);
    if (raw == null) return {};
    try {
      return {
        for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
          e.key: DateTime.parse(e.value as String),
      };
    } catch (_) {
      return {};
    }
  }

  void _writeTimes(String k, Map<String, DateTime> m) => _prefs.setString(
      k,
      jsonEncode(
          {for (final e in m.entries) e.key: e.value.toIso8601String()}));

  void _set(List<T> v) {
    state = v;
    _prefs.setString(key, jsonEncode([for (final t in v) toJson(t)]));
  }

  void _changed(T t) {
    final at = _now();
    final meta = _readTimes(_metaKey)..[idOf(t)] = at;
    _writeTimes(_metaKey, meta);
    ref.read(syncServiceProvider).pushDoc(kind, Doc(idOf(t), toJson(t), at));
  }

  void add(T t) {
    _set([...state, t]);
    _changed(t);
  }

  void put(T t) {
    _set([for (final x in state) idOf(x) == idOf(t) ? t : x]);
    _changed(t);
  }

  void remove(String id) {
    _set([
      for (final x in state)
        if (idOf(x) != id) x
    ]);
    final at = _now();
    _writeTimes(_metaKey, _readTimes(_metaKey)..remove(id));
    _writeTimes(_tombKey, _readTimes(_tombKey)..[id] = at);
    ref.read(syncServiceProvider).pushDocDelete(kind, id, at);
  }

  T? byId(String id) => state.where((x) => idOf(x) == id).firstOrNull;

  // ---- sync

  /// Items saved before sync existed count as changed at the epoch, so any
  /// server copy wins and items the server lacks are uploaded.
  List<Doc> docs() {
    final meta = _readTimes(_metaKey);
    return [
      for (final t in state)
        Doc(idOf(t), toJson(t),
            meta[idOf(t)] ?? DateTime.fromMillisecondsSinceEpoch(0)),
    ];
  }

  Map<String, DateTime> tombstones() => _readTimes(_tombKey);

  void replaceDocs(List<Doc> docs) {
    final items = <T>[];
    final meta = <String, DateTime>{};
    for (final d in docs) {
      try {
        items.add(fromJson(d.data));
        meta[d.id] = d.updatedAt;
      } catch (_) {
        // A row this version can't read: leave it on the server.
      }
    }
    _set(items);
    _writeTimes(_metaKey, meta);
  }

  void clearTombstones(Set<String> ids) {
    if (ids.isEmpty) return;
    final t = tombstones()..removeWhere((id, _) => ids.contains(id));
    _writeTimes(_tombKey, t);
  }
}

class SheetsNotifier extends JsonListNotifier<StudySheet> {
  @override
  String get key => 'study.sheets.v1';
  @override
  String get kind => 'sheet';
  @override
  StudySheet fromJson(Map<String, dynamic> j) => StudySheet.fromJson(j);
  @override
  Map<String, dynamic> toJson(StudySheet t) => t.toJson();
  @override
  String idOf(StudySheet t) => t.id;

  String create(String name, String itemsText) {
    final s = StudySheet(id: newId(), name: name.trim(), items: [
      for (final t in splitLines(itemsText)) SheetItem(id: newId(), title: t),
    ]);
    add(s);
    return s.id;
  }

  void addItems(String sheetId, String text) {
    final s = byId(sheetId);
    if (s == null) return;
    put(s.copyWith(items: [
      ...s.items,
      for (final t in splitLines(text)) SheetItem(id: newId(), title: t),
    ]));
  }

  void updateItem(String sheetId, SheetItem item) {
    final s = byId(sheetId);
    if (s == null) return;
    put(s.copyWith(
        items: [for (final i in s.items) i.id == item.id ? item : i]));
  }

  void removeItem(String sheetId, String itemId) {
    final s = byId(sheetId);
    if (s == null) return;
    put(s.copyWith(items: [
      for (final i in s.items)
        if (i.id != itemId) i
    ]));
  }
}

final sheetsProvider =
    NotifierProvider<SheetsNotifier, List<StudySheet>>(SheetsNotifier.new);

// ---------------------------------------------------------------- Subjects

class Subject {
  final String id;
  final String name;
  final DateTime? examAt;
  final int attended;
  final int held;

  /// Attendance the college requires, in percent.
  final int required;
  final List<SheetItem> syllabus;

  const Subject({
    required this.id,
    required this.name,
    this.examAt,
    this.attended = 0,
    this.held = 0,
    this.required = 75,
    this.syllabus = const [],
  });

  double? get attendance => held == 0 ? null : attended / held;

  /// Classes you can still miss and stay at [required]% (if ≥ 0), or the
  /// classes in a row you must attend to get back to it (if < 0).
  int get attendanceMargin {
    // Integer maths so 30/40 at 75% is exactly "on the line".
    final r = required;
    if (held == 0) return 0;
    final surplus = 100 * attended - r * held;
    if (surplus >= 0) {
      // 100*attended >= r*(held + x)  →  x <= surplus / r
      return surplus ~/ r;
    }
    if (r >= 100) return -(held - attended);
    // 100*(attended + x) >= r*(held + x)  →  x >= -surplus / (100 - r)
    final need = -surplus;
    return -((need + (100 - r) - 1) ~/ (100 - r));
  }

  double get syllabusProgress => syllabus.isEmpty
      ? 0
      : syllabus.where((i) => i.status == ItemStatus.done).length /
          syllabus.length;

  Subject copyWith({
    String? name,
    DateTime? Function()? examAt,
    int? attended,
    int? held,
    int? required,
    List<SheetItem>? syllabus,
  }) =>
      Subject(
        id: id,
        name: name ?? this.name,
        examAt: examAt == null ? this.examAt : examAt(),
        attended: attended ?? this.attended,
        held: held ?? this.held,
        required: required ?? this.required,
        syllabus: syllabus ?? this.syllabus,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'examAt': examAt?.toIso8601String(),
        'attended': attended,
        'held': held,
        'required': required,
        'syllabus': [for (final i in syllabus) i.toJson()],
      };

  factory Subject.fromJson(Map<String, dynamic> j) => Subject(
        id: j['id'] as String,
        name: j['name'] as String,
        examAt:
            j['examAt'] == null ? null : DateTime.parse(j['examAt'] as String),
        attended: j['attended'] as int? ?? 0,
        held: j['held'] as int? ?? 0,
        required: j['required'] as int? ?? 75,
        syllabus: [
          for (final i in j['syllabus'] as List? ?? const [])
            SheetItem.fromJson(i as Map<String, dynamic>)
        ],
      );
}

class SubjectsNotifier extends JsonListNotifier<Subject> {
  @override
  String get key => 'study.subjects.v1';
  @override
  String get kind => 'subject';
  @override
  Subject fromJson(Map<String, dynamic> j) => Subject.fromJson(j);
  @override
  Map<String, dynamic> toJson(Subject t) => t.toJson();
  @override
  String idOf(Subject t) => t.id;

  void markClass(String id, {required bool present}) {
    final s = byId(id);
    if (s == null) return;
    put(s.copyWith(held: s.held + 1, attended: s.attended + (present ? 1 : 0)));
  }

  void addTopics(String id, String text) {
    final s = byId(id);
    if (s == null) return;
    put(s.copyWith(syllabus: [
      ...s.syllabus,
      for (final t in splitLines(text)) SheetItem(id: newId(), title: t),
    ]));
  }

  void toggleTopic(String id, String topicId) {
    final s = byId(id);
    if (s == null) return;
    put(s.copyWith(syllabus: [
      for (final i in s.syllabus)
        i.id == topicId
            ? i.copyWith(
                status: i.status == ItemStatus.done
                    ? ItemStatus.todo
                    : ItemStatus.done)
            : i
    ]));
  }

  void removeTopic(String id, String topicId) {
    final s = byId(id);
    if (s == null) return;
    put(s.copyWith(syllabus: [
      for (final i in s.syllabus)
        if (i.id != topicId) i
    ]));
  }
}

final subjectsProvider =
    NotifierProvider<SubjectsNotifier, List<Subject>>(SubjectsNotifier.new);

/// Subjects with an upcoming exam, soonest first.
final upcomingExamsProvider = Provider<List<Subject>>((ref) {
  final today = dateOnly(ref.watch(clockProvider)());
  return ref
      .watch(subjectsProvider)
      .where((s) => s.examAt != null && !dateOnly(s.examAt!).isBefore(today))
      .toList()
    ..sort((a, b) => a.examAt!.compareTo(b.examAt!));
});

// ---------------------------------------------------------------- Playlists

class Playlist {
  final String id;
  final String title;
  final String url;
  final int videos;
  final Set<int> watched;

  const Playlist({
    required this.id,
    required this.title,
    this.url = '',
    required this.videos,
    this.watched = const {},
  });

  double get progress => videos == 0 ? 0 : watched.length / videos;

  /// First unwatched video number (1-based), or null when finished.
  int? get next {
    for (var i = 1; i <= videos; i++) {
      if (!watched.contains(i)) return i;
    }
    return null;
  }

  Playlist copyWith(
      {String? title, String? url, int? videos, Set<int>? watched}) {
    final n = videos ?? this.videos;
    return Playlist(
      id: id,
      title: title ?? this.title,
      url: url ?? this.url,
      videos: n,
      watched: {
        for (final w in watched ?? this.watched)
          if (w <= n) w
      },
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'videos': videos,
        'watched': (watched.toList()..sort()),
      };

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'] as String,
        title: j['title'] as String,
        url: j['url'] as String? ?? '',
        videos: j['videos'] as int,
        watched: {for (final w in j['watched'] as List) w as int},
      );
}

class PlaylistsNotifier extends JsonListNotifier<Playlist> {
  @override
  String get key => 'study.playlists.v1';
  @override
  String get kind => 'playlist';
  @override
  Playlist fromJson(Map<String, dynamic> j) => Playlist.fromJson(j);
  @override
  Map<String, dynamic> toJson(Playlist t) => t.toJson();
  @override
  String idOf(Playlist t) => t.id;

  void toggle(String id, int video) {
    final p = byId(id);
    if (p == null) return;
    final w = {...p.watched};
    if (!w.remove(video)) w.add(video);
    put(p.copyWith(watched: w));
  }

  /// Marks every video up to and including [video] as watched.
  void watchedUpTo(String id, int video) {
    final p = byId(id);
    if (p == null) return;
    put(p
        .copyWith(watched: {...p.watched, for (var i = 1; i <= video; i++) i}));
  }
}

final playlistsProvider =
    NotifierProvider<PlaylistsNotifier, List<Playlist>>(PlaylistsNotifier.new);

/// Accepts youtube.com/playlist?list=… and video links with &list=….
bool looksLikeYoutubePlaylist(String url) =>
    RegExp(r'(youtube\.com|youtu\.be)/.*[?&]list=[\w-]+').hasMatch(url.trim());
