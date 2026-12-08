import 'package:flutter/material.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';

Duration? gymStatusRefreshDelay(Map<String, dynamic> status) {
  final nextChange = DateTime.tryParse(
    status['next_change_at']?.toString() ?? '',
  );
  if (nextChange == null) return null;
  final delay = nextChange.difference(DateTime.now());
  return delay < const Duration(seconds: 1)
      ? const Duration(seconds: 1)
      : delay;
}

Color gymOpeningStateColor(String state) {
  switch (state.toLowerCase()) {
    case 'open':
      return AppColors.success;
    case 'closing_soon':
    case 'break':
      return AppColors.warning;
    case 'holiday':
      return AppColors.error;
    case 'weekly_off':
    case 'closed':
    case 'unconfigured':
    default:
      return AppColors.textMuted;
  }
}

Color gymBusynessColor(String level) {
  switch (level.toLowerCase()) {
    case 'busy':
      return AppColors.error;
    case 'moderate':
      return AppColors.warning;
    case 'quiet':
    default:
      return AppColors.success;
  }
}

class GymOpeningStatusPill extends StatelessWidget {
  const GymOpeningStatusPill({
    super.key,
    required this.operatingStatus,
    this.compact = false,
  });

  final Map<String, dynamic> operatingStatus;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final state = operatingStatus['state']?.toString() ?? 'unconfigured';
    final label =
        operatingStatus['label']?.toString().trim() ?? 'Hours not set';
    final detail = operatingStatus['detail']?.toString().trim() ?? '';
    final color = gymOpeningStateColor(state);

    final text = detail.isNotEmpty ? '$label · $detail' : label;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 6 : 7,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LiveGymCrowdPill extends StatelessWidget {
  const LiveGymCrowdPill({
    super.key,
    required this.liveOccupancy,
    this.compact = false,
  });

  final Map<String, dynamic> liveOccupancy;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final count = (liveOccupancy['members_in_gym_count'] as num?)?.toInt() ?? 0;
    final level = liveOccupancy['busyness_level']?.toString() ?? 'quiet';
    final busynessLabel =
        liveOccupancy['busyness_label']?.toString().trim() ?? 'Quiet';
    final color = gymBusynessColor(level);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 6 : 7,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.groups_2_rounded, size: 15, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$count in gym · $busynessLabel',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class UpcomingClosureBanner extends StatelessWidget {
  const UpcomingClosureBanner({super.key, required this.closure, this.onTap});

  final Map<String, dynamic> closure;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final daysAway = (closure['days_away'] as num?)?.toInt();
    final isToday = closure['is_today'] == true || daysAway == 0;
    final closedOnRaw = closure['closed_on']?.toString() ?? '';
    final parsed = tryParseIndiaDate(closedOnRaw);
    final dateLabel = parsed != null
        ? DateFormat('d MMM').format(parsed)
        : closedOnRaw;
    final reason = closure['reason']?.toString().trim() ?? 'Scheduled closure';

    final title = isToday
        ? 'Gym closed today'
        : daysAway == 1
        ? 'Closed tomorrow ($dateLabel)'
        : 'Upcoming holiday ($dateLabel)';

    return Material(
      color: AppColors.warning.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.warning.withValues(alpha: 0.32)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.event_busy_rounded,
                  size: 18,
                  color: AppColors.warning,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      reason,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.warning,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
