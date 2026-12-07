import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class TeamRosterSummary extends StatelessWidget {
  const TeamRosterSummary({super.key, required this.metrics, this.valueStyle});

  final Map<String, Object?> metrics;
  final TextStyle? valueStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final metric in metrics.entries) ...[
              if (metric.key != metrics.keys.first)
                const VerticalDivider(width: 1, color: AppColors.stroke),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        metric.value?.toString() ?? '—',
                        style: valueStyle ?? theme.headlineMedium,
                        textAlign: TextAlign.center,
                      ),
                      Text(
                        metric.key,
                        style: theme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
