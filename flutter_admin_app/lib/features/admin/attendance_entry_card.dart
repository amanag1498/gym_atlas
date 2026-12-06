import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// The identity, details, and action layout for an attendance record.
class AttendanceEntryCard extends StatelessWidget {
  const AttendanceEntryCard({
    super.key,
    required this.title,
    required this.icon,
    required this.badge,
    required this.details,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.actions,
  });

  final String title;
  final IconData icon;
  final Widget badge;
  final Widget details;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      leading ?? AttendanceEntryIcon(icon: icon),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: theme.titleMedium),
                            if (subtitle != null) ...[
                              const SizedBox(height: 2),
                              Text(subtitle!, style: theme.bodySmall),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 116),
                            child: badge,
                          ),
                          if (trailing != null) trailing!,
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.stroke),
                    ),
                    child: details,
                  ),
                ],
              ),
            ),
          ),
          if (actions != null) ...[
            const Divider(height: 1, color: AppColors.stroke),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: actions,
            ),
          ],
        ],
      ),
    );
  }
}

class AttendanceEntryIcon extends StatelessWidget {
  const AttendanceEntryIcon({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: AppColors.surfaceSoft,
      border: Border.all(color: AppColors.stroke),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(icon, size: 20, color: AppColors.primaryBright),
  );
}
