import 'package:flutter/material.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/common_widgets.dart';
import 'member_task_sheet.dart';

String rewardGoalMetricLabel(String metric) => switch (metric) {
  'gym_visits' => 'Gym visits',
  'in_gym_workouts' => 'In-gym workouts',
  'daily_steps' => 'Daily steps',
  'total_steps' => 'Total steps',
  _ => metric,
};

String rewardGoalCadenceLabel(String cadence) => switch (cadence) {
  'daily' => 'Daily',
  'weekly' => 'Weekly',
  'monthly' => 'Monthly',
  'date_range' => 'Date range',
  _ => cadence,
};

String rewardGoalSummaryLine(Map<String, dynamic> goal, {required bool isGlobal}) {
  final metric = rewardGoalMetricLabel(goal['metric_type']?.toString() ?? '');
  final cadence = rewardGoalCadenceLabel(goal['cadence']?.toString() ?? '');
  final target = NumberFormat.decimalPattern().format(
    (goal['target_value'] as num?)?.toInt() ?? 0,
  );
  final points = (goal['points'] ??
          (isGlobal ? goal['global_points'] : goal['gym_points']) ??
          0)
      as num;
  final scopeLabel = isGlobal ? 'global' : 'gym';
  final completions = (goal['completions_count'] as num?)?.toInt();
  final parts = <String>[
    '$metric · Target $target ($cadence)',
    '+${NumberFormat.decimalPattern().format(points)} $scopeLabel pts',
    if (completions != null && completions > 0) '$completions completed',
  ];
  return parts.join(' · ');
}

Future<Map<String, dynamic>?> showRewardGoalFormSheet(
  BuildContext context, {
  required bool isGlobal,
  Map<String, dynamic>? initialGoal,
}) {
  final formKey = GlobalKey<FormState>();
  final titleController = TextEditingController(
    text: initialGoal?['title']?.toString() ?? '',
  );
  final descriptionController = TextEditingController(
    text: initialGoal?['description']?.toString() ?? '',
  );
  final targetController = TextEditingController(
    text: initialGoal?['target_value']?.toString() ?? (isGlobal ? '50000' : '12'),
  );
  final initialPoints = initialGoal == null
      ? (isGlobal ? 25 : 30)
      : ((initialGoal['points'] ??
                  (isGlobal
                      ? initialGoal['global_points']
                      : initialGoal['gym_points']) ??
                  25)
              as num)
          .toInt();
  final pointsController = TextEditingController(text: '$initialPoints');

  var metricType = initialGoal?['metric_type']?.toString() ??
      (isGlobal ? 'total_steps' : 'gym_visits');
  var cadence = initialGoal?['cadence']?.toString() ?? 'weekly';
  var isActive = initialGoal?['is_active'] != false;
  DateTime? startsOn = tryParseIndiaDate(
    initialGoal?['starts_on']?.toString() ?? '',
  );
  DateTime? endsOn = tryParseIndiaDate(
    initialGoal?['ends_on']?.toString() ?? '',
  );
  String? dateError;

  final editing = initialGoal != null;

  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (sheetContext) => DisposableControllerScope(
      controllers: [
        titleController,
        descriptionController,
        targetController,
        pointsController,
      ],
      child: StatefulBuilder(
        builder: (context, update) => MemberTaskSheet(
          title: editing
              ? (isGlobal ? 'Edit global goal' : 'Edit gym goal')
              : (isGlobal ? 'Add global goal' : 'Add gym goal'),
          formKey: formKey,
          sections: [
            Text(
              isGlobal
                  ? 'Global goals award Global points to all eligible members.'
                  : 'Gym goals award Gym points toward your club standings and perks.',
              style: Theme.of(sheetContext).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            MemberSheetPanel(
              title: 'Goal target',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  TextFormField(
                    controller: titleController,
                    maxLength: 100,
                    decoration: const InputDecoration(labelText: 'Goal title *'),
                    validator: (value) => (value?.trim().length ?? 0) < 2
                        ? 'Enter at least 2 characters'
                        : null,
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: metricType,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Activity metric'),
                    items: const [
                      DropdownMenuItem(
                        value: 'gym_visits',
                        child: Text('Gym visits'),
                      ),
                      DropdownMenuItem(
                        value: 'in_gym_workouts',
                        child: Text('In-gym workouts'),
                      ),
                      DropdownMenuItem(
                        value: 'daily_steps',
                        child: Text('Daily steps'),
                      ),
                      DropdownMenuItem(
                        value: 'total_steps',
                        child: Text('Total steps'),
                      ),
                    ],
                    onChanged: (value) => update(
                      () => metricType = value ?? metricType,
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: cadence,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Schedule cadence'),
                    items: const [
                      DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                      DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                      DropdownMenuItem(value: 'daily', child: Text('Daily')),
                      DropdownMenuItem(
                        value: 'date_range',
                        child: Text('Custom date range'),
                      ),
                    ],
                    onChanged: (value) => update(() {
                      cadence = value ?? cadence;
                      dateError = null;
                    }),
                  ),
                  TextFormField(
                    controller: targetController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: metricType.contains('steps')
                          ? 'Target steps *'
                          : 'Target count *',
                    ),
                    validator: (value) {
                      final parsed = int.tryParse(value?.trim() ?? '');
                      if (parsed == null || parsed < 1 || parsed > 1000000) {
                        return 'Enter 1 to 1,000,000';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            MemberSheetPanel(
              title: isGlobal ? 'Global points reward' : 'Gym points reward',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  TextFormField(
                    controller: pointsController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isGlobal
                          ? 'Global points (1–200) *'
                          : 'Gym points (1–200) *',
                    ),
                    validator: (value) {
                      final parsed = int.tryParse(value?.trim() ?? '');
                      if (parsed == null || parsed < 1 || parsed > 200) {
                        return 'Enter 1 to 200 points';
                      }
                      return null;
                    },
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [15, 25, 50, 100])
                        ActionChip(
                          label: Text('+$preset pts'),
                          onPressed: () {
                            pointsController.text = '$preset';
                            update(() {});
                          },
                        ),
                    ],
                  ),
                  TextFormField(
                    controller: descriptionController,
                    maxLength: 255,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                    ),
                  ),
                  if (cadence == 'date_range' ||
                      startsOn != null ||
                      endsOn != null) ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                currentDate: indiaToday(),
                                context: context,
                                firstDate: indiaNow().subtract(
                                  const Duration(days: 30),
                                ),
                                lastDate: indiaNow().add(
                                  const Duration(days: 730),
                                ),
                                initialDate: startsOn ?? indiaNow(),
                              );
                              if (picked != null) {
                                update(() {
                                  startsOn = picked;
                                  dateError = null;
                                });
                              }
                            },
                            icon: const Icon(Icons.date_range_rounded, size: 18),
                            label: Text(
                              startsOn == null
                                  ? 'Start date'
                                  : DateFormat('dd MMM yy').format(startsOn!),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                currentDate: indiaToday(),
                                context: context,
                                firstDate: startsOn ?? indiaNow(),
                                lastDate: indiaNow().add(
                                  const Duration(days: 730),
                                ),
                                initialDate: endsOn ?? startsOn ?? indiaNow(),
                              );
                              if (picked != null) {
                                update(() {
                                  endsOn = picked;
                                  dateError = null;
                                });
                              }
                            },
                            icon: const Icon(Icons.event_available_rounded, size: 18),
                            label: Text(
                              endsOn == null
                                  ? 'End date'
                                  : DateFormat('dd MMM yy').format(endsOn!),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (dateError != null)
                      Text(
                        dateError!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                  ],
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Goal active'),
                      value: isActive,
                      onChanged: (value) => update(() => isActive = value),
                    ),
                  ),
                ],
              ),
            ),
          ],
          footer: GradientButton(
            label: editing ? 'Save goal' : 'Create goal',
            icon: Icons.check_rounded,
            expanded: true,
            onPressed: () {
              final validForm = formKey.currentState!.validate();
              if (cadence == 'date_range' &&
                  (startsOn == null || endsOn == null)) {
                update(() {
                  dateError = 'Choose both start and end dates.';
                });
                return;
              }
              if (startsOn != null &&
                  endsOn != null &&
                  endsOn!.isBefore(startsOn!)) {
                update(() {
                  dateError = 'End date must be on or after start date.';
                });
                return;
              }
              if (!validForm) return;
              Navigator.pop(sheetContext, {
                'title': titleController.text.trim(),
                'description': descriptionController.text.trim().isEmpty
                    ? null
                    : descriptionController.text.trim(),
                'metric_type': metricType,
                'cadence': cadence,
                'target_value': int.parse(targetController.text.trim()),
                'points': int.parse(pointsController.text.trim()),
                if (startsOn != null)
                  'starts_on': DateFormat('yyyy-MM-dd').format(startsOn!),
                if (endsOn != null)
                  'ends_on': DateFormat('yyyy-MM-dd').format(endsOn!),
                'is_active': isActive,
              });
            },
          ),
        ),
      ),
    ),
  );
}
