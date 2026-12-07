import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// A compact row of record facts, with the same dividers as the staff roster.
class AdminMetricStrip extends StatelessWidget {
  const AdminMetricStrip({super.key, required this.metrics});

  final List<({String label, String value})> metrics;

  @override
  Widget build(BuildContext context) {
    if (metrics.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final minimum = MediaQuery.textScalerOf(context).scale(84);
        final columns = math.min(
          3,
          math.max(1, (constraints.maxWidth / minimum).floor()),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var start = 0; start < metrics.length; start += columns) ...[
              if (start > 0) const Divider(height: 16, color: AppColors.stroke),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var index = 0; index < columns; index++) ...[
                      if (index > 0 && start + index < metrics.length)
                        const VerticalDivider(
                          width: 16,
                          color: AppColors.stroke,
                        ),
                      Expanded(
                        child: start + index >= metrics.length
                            ? const SizedBox.shrink()
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 4,
                                children: [
                                  Text(
                                    metrics[start + index].label,
                                    style: theme.bodySmall,
                                  ),
                                  Text(
                                    metrics[start + index].value,
                                    style: theme.titleSmall?.copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
