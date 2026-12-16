import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:devora/src/state/sync.dart';

final _materialsProvider = FutureProvider.autoDispose((ref) async {
  ref.watch(authUserProvider);
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return <Map<String, dynamic>>[];
  return client
      .from('study_materials')
      .select('id,branch,semester,subject,title,url,status')
      .order('branch')
      .order('semester')
      .order('subject')
      .order('title');
});

class MaterialsTab extends ConsumerStatefulWidget {
  const MaterialsTab({super.key, this.reviewOnly = false});

  final bool reviewOnly;

  @override
  ConsumerState<MaterialsTab> createState() => _MaterialsTabState();
}

class _MaterialsTabState extends ConsumerState<MaterialsTab> {
  String _query = '';

  Future<void> _submit() async {
    final material = await showDialog<Map<String, Object>>(
      context: context,
      builder: (_) => const _MaterialForm(),
    );
    if (material == null || !mounted) return;
    try {
      await ref
          .read(supabaseClientProvider)!
          .from('study_materials')
          .insert(material);
      if (!mounted) return;
      ref.invalidate(_materialsProvider);
      _message('Link submitted for review.');
    } catch (_) {
      if (mounted) _message('Couldn’t submit the link. Try again.');
    }
  }

  Future<void> _review(String id, String status) async {
    try {
      await ref
          .read(supabaseClientProvider)!
          .from('study_materials')
          .update({'status': status})
          .eq('id', id)
          .eq('status', 'pending')
          .select('id')
          .single();
      if (!mounted) return;
      ref.invalidate(_materialsProvider);
      _message('Submission ${status == 'approved' ? 'approved' : 'rejected'}.');
    } catch (_) {
      if (!mounted) return;
      ref.invalidate(_materialsProvider);
      _message('Couldn’t update the submission. Refresh and try again.');
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // The platform can reject a URL without a registered handler.
      }
    }
    if (mounted) _message('Couldn’t open the link.');
  }

  @override
  Widget build(BuildContext context) {
    final materials = ref.watch(_materialsProvider);
    final user = ref.watch(authUserProvider).valueOrNull;
    final isAdmin = user?.appMetadata['role'] == 'admin';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(
              labelText: 'Search branch, semester, subject or title',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
          ),
        ),
        if (user != null && !widget.reviewOnly)
          OutlinedButton.icon(
            onPressed: _submit,
            icon: const Icon(Icons.add_link),
            label: const Text('Submit an AKTU study link'),
          ),
        Expanded(
          child: materials.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => Center(
              child: TextButton(
                onPressed: () => ref.invalidate(_materialsProvider),
                child: const Text('Couldn’t load materials. Retry'),
              ),
            ),
            data: (rows) {
              final matches = rows.where((row) {
                final status = row['status'];
                if (widget.reviewOnly && status != 'pending') return false;

                final searchable =
                    "${row['branch']} semester ${row['semester']} "
                    "${row['subject']} ${row['title']}";
                return searchable.toLowerCase().contains(_query);
              }).toList();
              if (matches.isEmpty) {
                return Center(
                  child: Text(_query.isEmpty
                      ? (widget.reviewOnly
                          ? 'No submissions awaiting review.'
                          : 'No AKTU study materials yet.')
                      : 'No materials match your search.'),
                );
              }
              return RefreshIndicator(
                onRefresh: () async => ref.refresh(_materialsProvider.future),
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: matches.length,
                  itemBuilder: (context, index) {
                    final row = matches[index];
                    final status = row['status'] as String;
                    final pending = status == 'pending';
                    return ListTile(
                      title: Text(row['title'] as String),
                      subtitle: Text(
                          "${row['branch']} · Semester ${row['semester']} "
                          "· ${row['subject']}${status == 'approved' ? '' : ' · $status'}"),
                      onTap: () => _open(row['url'] as String),
                      trailing: widget.reviewOnly && isAdmin && pending
                          ? PopupMenuButton<String>(
                              tooltip: 'Review submission',
                              onSelected: (value) =>
                                  _review(row['id'] as String, value),
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                    value: 'approved', child: Text('Approve')),
                                PopupMenuItem(
                                    value: 'rejected', child: Text('Reject')),
                              ],
                            )
                          : const Icon(Icons.open_in_new),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MaterialForm extends StatefulWidget {
  const _MaterialForm();

  @override
  State<_MaterialForm> createState() => _MaterialFormState();
}

class _MaterialFormState extends State<_MaterialForm> {
  final _form = GlobalKey<FormState>();
  final _values = <String, Object>{};

  Widget _field(String key, String label, int limit) => TextFormField(
        decoration: InputDecoration(labelText: label),
        maxLength: limit,
        keyboardType: switch (key) {
          'semester' => TextInputType.number,
          'url' => TextInputType.url,
          _ => TextInputType.text,
        },
        validator: (input) {
          final value = (input ?? '').trim();
          if (value.isEmpty) return 'Required';
          if (key == 'semester' && !RegExp(r'^[1-8]$').hasMatch(value)) {
            return 'Enter a semester from 1 to 8.';
          }
          if (key == 'url') {
            final uri = Uri.tryParse(value);
            if (uri == null ||
                uri.scheme != 'https' ||
                uri.host.isEmpty ||
                uri.userInfo.isNotEmpty ||
                RegExp(r'\s').hasMatch(value)) {
              return 'Enter a valid HTTPS link.';
            }
          }
          return null;
        },
        onSaved: (input) {
          final value = input!.trim();
          _values[key] = key == 'semester' ? int.parse(value) : value;
        },
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Submit an AKTU study link'),
        scrollable: true,
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field('branch', 'Branch', 80),
              _field('semester', 'Semester', 1),
              _field('subject', 'Subject', 100),
              _field('title', 'Material title', 160),
              _field('url', 'HTTPS link', 2048),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              _form.currentState!.save();
              Navigator.pop(context, _values);
            },
            child: const Text('Submit'),
          ),
        ],
      );
}
