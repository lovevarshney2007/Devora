import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devora/src/state/sync.dart';
import 'materials_tab.dart';

class MaterialReviewScreen extends ConsumerWidget {
  const MaterialReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(authUserProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Review study materials')),
      body: account.isLoading
          ? const Center(child: CircularProgressIndicator())
          : account.valueOrNull?.appMetadata['role'] == 'admin'
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: const MaterialsTab(reviewOnly: true),
                  ),
                )
              : const Center(child: Text('Sign in with an admin account.')),
    );
  }
}
