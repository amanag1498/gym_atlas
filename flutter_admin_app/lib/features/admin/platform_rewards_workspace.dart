import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'reward_goal_form_sheet.dart';

enum _PlatformRewardsSection {
  goals('Global goals', Icons.flag_outlined),
  gyms('Gyms', Icons.storefront_outlined);

  const _PlatformRewardsSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

class PlatformRewardsWorkspace extends StatefulWidget {
  const PlatformRewardsWorkspace({
    super.key,
    required this.repository,
  });

  final AdminRepository repository;

  @override
  State<PlatformRewardsWorkspace> createState() =>
      _PlatformRewardsWorkspaceState();
}

class _PlatformRewardsWorkspaceState extends State<PlatformRewardsWorkspace> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  _PlatformRewardsSection _section = _PlatformRewardsSection.goals;
  Map<String, dynamic> _overview = const {};
  List<Map<String, dynamic>> _goals = const [];
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchPlatformRewardOverview(search: _search),
        widget.repository.fetchPlatformRewardGoals(),
      ]);
      if (!mounted) return;
      final goalsPayload = results[1];
      setState(() {
        _overview = results[0];
        _goals = (goalsPayload['goals'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action, String message) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(userFacingError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addOrEditGoal([Map<String, dynamic>? initialGoal]) async {
    final result = await showRewardGoalFormSheet(
      context,
      isGlobal: true,
      initialGoal: initialGoal,
    );
    if (result == null || !mounted) return;
    if (initialGoal == null) {
      await _run(
        () => widget.repository.createPlatformRewardGoal(result),
        'Global goal created.',
      );
    } else {
      await _run(
        () => widget.repository.updatePlatformRewardGoal(
          (initialGoal['id'] as num).toInt(),
          result,
        ),
        'Global goal updated.',
      );
    }
  }

  Future<void> _deleteGoal(Map<String, dynamic> goal) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: 'Remove "${goal['title'] ?? 'goal'}"?',
        message:
            'If members already completed this goal, it will be paused instead of deleted.',
        confirmLabel: 'Remove goal',
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      () => widget.repository.deletePlatformRewardGoal(
        (goal['id'] as num).toInt(),
      ),
      'Global goal updated.',
    );
  }

  String _num(Object? value) {
    final parsed = value is num ? value : num.tryParse(value?.toString() ?? '');
    return parsed == null ? '—' : NumberFormat.decimalPattern().format(parsed);
  }

  Widget _surface({required Widget child}) => Material(
    color: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: AppColors.stroke),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final totals = _overview['totals'] as Map? ?? const {};
    final gyms = (_overview['gyms'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return SafeArea(
      top: false,
      child: AsyncStateView(
        isLoading: _loading,
        error: _error,
        onRetry: _load,
        loadingChild: const LoadingState(label: 'Loading platform rewards…'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final section in _PlatformRewardsSection.values) ...[
                          ChoiceChip(
                            avatar: Icon(
                              section.icon,
                              size: 16,
                              color: _section == section
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                            ),
                            label: Text(section.label),
                            selected: _section == section,
                            onSelected: (_) =>
                                setState(() => _section = section),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ),
                IconButton.outlined(
                  tooltip: 'Refresh platform rewards',
                  onPressed: _saving ? null : _load,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    _surface(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: AdminMetricStrip(
                          metrics: [
                            (
                              label: 'Enabled gyms',
                              value: _num(totals['enabled_gyms']),
                            ),
                            (
                              label: 'Global goals',
                              value: _num(totals['active_global_goals']),
                            ),
                            (label: 'Awards', value: _num(totals['awards'])),
                            (
                              label: 'Pending claims',
                              value: _num(totals['pending_claims']),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (_section == _PlatformRewardsSection.goals) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  'Global reward goals',
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                                Text(
                                  'Members earn Global points across the app.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _saving ? null : () => _addOrEditGoal(),
                            child: const Text('Add goal'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _surface(
                        child: _goals.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text('No custom global goals yet.'),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final (i, goal) in _goals.indexed) ...[
                                    if (i > 0)
                                      const Divider(
                                        height: 1,
                                        indent: 16,
                                        endIndent: 16,
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        spacing: 4,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  goal['title']?.toString() ??
                                                      'Goal',
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.titleSmall,
                                                ),
                                              ),
                                              Text(
                                                goal['is_active'] == true
                                                    ? 'Active'
                                                    : 'Paused',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelLarge
                                                    ?.copyWith(
                                                      color:
                                                          goal['is_active'] ==
                                                              true
                                                          ? AppColors.success
                                                          : AppColors
                                                                .textSecondary,
                                                    ),
                                              ),
                                            ],
                                          ),
                                          Text(
                                            rewardGoalSummaryLine(
                                              goal,
                                              isGlobal: true,
                                            ),
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodySmall,
                                          ),
                                          if (goal['description']
                                                  ?.toString()
                                                  .trim()
                                                  .isNotEmpty ==
                                              true)
                                            Text(
                                              goal['description'].toString(),
                                              style: Theme.of(
                                                context,
                                              ).textTheme.bodySmall,
                                            ),
                                          Wrap(
                                            spacing: 8,
                                            children: [
                                              TextButton(
                                                onPressed: _saving
                                                    ? null
                                                    : () => _addOrEditGoal(goal),
                                                child: const Text('Edit'),
                                              ),
                                              TextButton(
                                                onPressed: _saving
                                                    ? null
                                                    : () => _run(
                                                        () => widget.repository
                                                            .togglePlatformRewardGoal(
                                                              (goal['id']
                                                                      as num)
                                                                  .toInt(),
                                                            ),
                                                        goal['is_active'] ==
                                                                true
                                                            ? 'Goal paused.'
                                                            : 'Goal resumed.',
                                                      ),
                                                child: Text(
                                                  goal['is_active'] == true
                                                      ? 'Pause'
                                                      : 'Resume',
                                                ),
                                              ),
                                              TextButton(
                                                onPressed: _saving
                                                    ? null
                                                    : () => _deleteGoal(goal),
                                                child: const Text('Remove'),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),
                    ] else ...[
                      TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (value) {
                          setState(() => _search = value.trim());
                          _load();
                        },
                        decoration: InputDecoration(
                          labelText: 'Search gyms',
                          suffixIcon: IconButton(
                            tooltip: 'Search gyms',
                            onPressed: () {
                              setState(
                                () => _search = _searchController.text.trim(),
                              );
                              _load();
                            },
                            icon: const Icon(Icons.search_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _surface(
                        child: gyms.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text('No gyms matched.'),
                              )
                            : Column(
                                children: [
                                  for (final (i, gym) in gyms.indexed) ...[
                                    if (i > 0)
                                      const Divider(
                                        height: 1,
                                        indent: 16,
                                        endIndent: 16,
                                      ),
                                    SwitchListTile.adaptive(
                                      title: Text(
                                        gym['name']?.toString() ?? 'Gym',
                                      ),
                                      subtitle: Text(
                                        'Owner: ${gym['owner_name'] ?? 'Unassigned'} · ${_num(gym['gym_points'])} pts · ${_num(gym['goals_count'])} goals',
                                      ),
                                      value: gym['gym_enabled'] == true,
                                      onChanged: _saving
                                          ? null
                                          : (val) => _run(
                                              () => widget.repository
                                                  .updatePlatformGymRewardsEnabled(
                                                    (gym['id'] as num).toInt(),
                                                    val,
                                                  ),
                                              'Gym rewards updated.',
                                            ),
                                    ),
                                  ],
                                ],
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
