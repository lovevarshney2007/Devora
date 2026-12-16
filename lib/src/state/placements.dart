import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'storage.dart';

enum Stage {
  saved('Saved'),
  applied('Applied'),
  assessment('Online assessment'),
  interview('Interview'),
  offer('Offer'),
  rejected('Rejected'),
  withdrawn('Withdrawn');

  const Stage(this.label);
  final String label;
}

class Application {
  final String id, company, role, notes;
  final Stage stage;
  final DateTime? next;
  const Application(
      {required this.id,
      required this.company,
      required this.role,
      required this.stage,
      this.next,
      this.notes = ''});
  Map<String, dynamic> toJson() => {
        'id': id,
        'company': company,
        'role': role,
        'stage': stage.name,
        'notes': notes,
        'next': next?.toIso8601String()
      };
  factory Application.fromJson(Map<String, dynamic> j) => Application(
        id: j['id'] as String,
        company: j['company'] as String,
        role: j['role'] as String,
        stage: Stage.values.byName(j['stage'] as String),
        notes: j['notes'] as String? ?? '',
        next: DateTime.tryParse(j['next'] as String? ?? ''),
      );
}

class Applications extends Notifier<List<Application>> {
  static const key = 'placements.v1';
  @override
  List<Application> build() {
    final rows = ref.watch(sharedPreferencesProvider).getStringList(key) ?? [];
    final items = <Application>[];
    for (final row in rows) {
      try {
        items
            .add(Application.fromJson(jsonDecode(row) as Map<String, dynamic>));
      } catch (_) {
        continue;
      }
    }
    return items;
  }

  void _save(List<Application> items) {
    state = items;
    ref
        .read(sharedPreferencesProvider)
        .setStringList(key, items.map(jsonEncode).toList());
  }

  void put(Application item) =>
      _save([item, ...state.where((x) => x.id != item.id)]);
  void remove(String id) => _save(state.where((x) => x.id != id).toList());
}

final placementsProvider =
    NotifierProvider<Applications, List<Application>>(Applications.new);
