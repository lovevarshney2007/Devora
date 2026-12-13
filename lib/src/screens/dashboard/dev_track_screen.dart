import 'package:flutter/material.dart';

import 'package:devora/themes/app_theme.dart';
import 'package:devora/src/themes/app_colors.dart';
import 'package:devora/src/widgets/common.dart';

/// Dev Track has no git/IDE integration yet, so it shows clearly-labelled
/// sample data instead of pretending to be live.
class DevTrackScreen extends StatelessWidget {
  const DevTrackScreen({super.key});

  static const _commits = [
    ('feat: add productivity dashboard', '2h ago'),
    ('fix: resolve memory leak in timer', '4h ago'),
    ('refactor: extract theme constants', '6h ago'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Dev Track')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.secondaryContainer,
              borderRadius: BorderRadius.circular(AppTheme.borderRadiusMd),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: cs.onSecondaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Preview with sample data. Git and editor tracking '
                    'aren’t connected yet.',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: cs.onSecondaryContainer),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader("Today's coding"),
                Row(
                  children: [
                    Expanded(
                        child: StatTile(
                            value: '5h 32m',
                            label: 'Time tracked',
                            icon: Icons.schedule,
                            color: cs.primary)),
                    Expanded(
                        child: StatTile(
                            value: '2',
                            label: 'Active projects',
                            icon: Icons.folder_outlined,
                            color: cs.secondary)),
                    Expanded(
                        child: StatTile(
                            value: '12',
                            label: 'Commits',
                            icon: Icons.commit,
                            color: cs.primary)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Languages'),
                _LanguageBar(language: 'Dart', percentage: 45, color: cs.primary),
                const SizedBox(height: 12),
                _LanguageBar(
                    language: 'JavaScript', percentage: 30, color: cs.secondary),
                const SizedBox(height: 12),
                const _LanguageBar(
                    language: 'Python',
                    percentage: 25,
                    color: AppColors.warning),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Recent commits'),
                for (final (msg, time) in _commits)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.commit, color: cs.primary),
                    title: Text(msg, style: theme.textTheme.bodyMedium),
                    subtitle: Text(time),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageBar extends StatelessWidget {
  final String language;
  final int percentage;
  final Color color;

  const _LanguageBar({
    required this.language,
    required this.percentage,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$language $percentage percent',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(language, style: theme.textTheme.labelLarge)),
              Text('$percentage%',
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percentage / 100,
              minHeight: 8,
              color: color,
              backgroundColor: color.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }
}
