import 'package:flutter/material.dart';

import 'package:devora/themes/app_theme.dart';

/// Section title with an optional trailing action.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionHeader(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Padded card used for every grouped block in the app.
class SectionCard extends StatelessWidget {
  final Widget child;

  const SectionCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

/// Friendly placeholder shown when a list has nothing in it.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(title,
              style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

/// A big number with a caption underneath.
class StatTile extends StatelessWidget {
  final String value;
  final String label;
  final Color? color;
  final IconData? icon;

  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = color ?? theme.colorScheme.primary;
    return Column(
      children: [
        if (icon != null) ...[
          Icon(icon, color: c, size: 22),
          const SizedBox(height: 6),
        ],
        Text(
          value,
          style: theme.textTheme.headlineMedium?.copyWith(color: c),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// Simple vertical bar chart for 7 days (oldest first).
class WeekBarChart extends StatelessWidget {
  final List<double> values;
  final List<String> dayLabels;
  final String Function(double) valueLabel;
  final double height;

  const WeekBarChart({
    super.key,
    required this.values,
    required this.dayLabels,
    required this.valueLabel,
    this.height = 120,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxV = values.fold<double>(0, (a, b) => b > a ? b : a);
    final labelStyle =
        theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant);

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Semantics(
                label: '${dayLabels[i]}: ${valueLabel(values[i])}',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor: maxV == 0
                                ? 0.04
                                : (values[i] / maxV).clamp(0.04, 1.0),
                            widthFactor: 1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: i == values.length - 1
                                    ? cs.primary
                                    : cs.primary.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(
                                    AppTheme.borderRadiusSm),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(dayLabels[i], style: labelStyle),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String weekdayShort(DateTime d) => _weekdays[d.weekday - 1];
String formatDate(DateTime d) =>
    '${weekdayShort(d)}, ${_months[d.month - 1]} ${d.day}';

/// Labels for the 7 days ending at [today], oldest first.
List<String> lastSevenDayLabels(DateTime today) => List.generate(
    7, (i) => weekdayShort(today.subtract(Duration(days: 6 - i))));
