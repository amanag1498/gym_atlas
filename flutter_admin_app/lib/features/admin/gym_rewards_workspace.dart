import 'package:gym_flutter_core/india_time.dart';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';

class GymRewardsWorkspace extends StatefulWidget {
  const GymRewardsWorkspace({
    super.key,
    required this.repository,
    required this.appUser,
  });

  final AdminRepository repository;
  final AppUser appUser;

  @override
  State<GymRewardsWorkspace> createState() => _GymRewardsWorkspaceState();
}

class _GymRewardsWorkspaceState extends State<GymRewardsWorkspace> {
  static const _days = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  bool _loading = true;
  bool _saving = false;
  bool _ledgerLoading = false;
  String? _error;
  int _section = 0;
  int _pointsTab = 0;
  int _overviewRequest = 0;
  int _ledgerRequest = 0;
  int _awardPage = 1;
  int _lastAwardPage = 1;
  int _ledgerPage = 1;
  int _lastLedgerPage = 1;
  String _ledgerSearch = '';
  final TextEditingController _ledgerSearchController = TextEditingController();
  int? _gymId;
  Map<String, dynamic> _overview = const {};
  Map<String, dynamic> _perks = const {};
  List<Map<String, dynamic>> _closures = const [];
  List<Map<String, dynamic>> _awards = const [];
  List<Map<String, dynamic>> _ledger = const [];

  @override
  void initState() {
    super.initState();
    _gymId =
        widget.repository.activeGymId ??
        (widget.appUser.gyms.firstOrNull?['id'] as num?)?.toInt();
    _load();
  }

  @override
  void didUpdateWidget(covariant GymRewardsWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    final activeGymId = widget.repository.activeGymId;
    if (activeGymId != null && activeGymId != _gymId) {
      _gymId = activeGymId;
      _awardPage = 1;
      _ledgerPage = 1;
      _load();
    }
  }

  @override
  void dispose() {
    _ledgerSearchController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _branches =>
      (_overview['branches'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

  Future<void> _load() async {
    final request = ++_overviewRequest;
    final ledgerRequest = ++_ledgerRequest;
    final gymId =
        _gymId ??
        widget.repository.activeGymId ??
        (widget.appUser.gyms.firstOrNull?['id'] as num?)?.toInt();
    _gymId = gymId;
    if (gymId == null) {
      setState(() {
        _loading = false;
        _error = 'No gym is available for this account.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _ledgerLoading = false;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchRewardOverview(gymId),
        widget.repository.fetchRewardPerks(gymId),
        widget.repository.fetchRewardClosures(gymId),
        widget.repository.fetchRewardAwards(gymId, page: _awardPage),
        widget.repository.fetchRewardLedger(
          gymId,
          page: _ledgerPage,
          search: _ledgerSearch,
        ),
      ]);
      if (!mounted || _gymId != gymId || request != _overviewRequest) return;
      final awards = results[3] as PaginatedResponse<Map<String, dynamic>>;
      final ledger = results[4] as PaginatedResponse<Map<String, dynamic>>;
      setState(() {
        _overview = results[0] as Map<String, dynamic>;
        _perks = results[1] as Map<String, dynamic>;
        _closures = results[2] as List<Map<String, dynamic>>;
        _awards = awards.items;
        _lastAwardPage = awards.lastPage;
        if (ledgerRequest == _ledgerRequest) {
          _ledger = ledger.items;
          _ledgerPage = ledger.currentPage;
          _lastLedgerPage = ledger.lastPage;
        }
      });
    } catch (error) {
      if (mounted && _gymId == gymId && request == _overviewRequest) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted && _gymId == gymId && request == _overviewRequest) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadLedger() async {
    final request = ++_ledgerRequest;
    final gymId = _gymId;
    if (gymId == null) return;
    setState(() => _ledgerLoading = true);
    try {
      final ledger = await widget.repository.fetchRewardLedger(
        gymId,
        page: _ledgerPage,
        search: _ledgerSearch,
      );
      if (!mounted || _gymId != gymId || request != _ledgerRequest) return;
      setState(() {
        _ledger = ledger.items;
        _ledgerPage = ledger.currentPage;
        _lastLedgerPage = ledger.lastPage;
      });
    } catch (error) {
      if (mounted && _gymId == gymId && request == _ledgerRequest) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted && _gymId == gymId && request == _ledgerRequest) {
        setState(() => _ledgerLoading = false);
      }
    }
  }

  Future<void> _run(Future<void> Function() action, String message) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addPerk() async {
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController();
    final description = TextEditingController();
    final points = TextEditingController();
    final claimLimit = TextEditingController();
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [title, description, points, claimLimit],

        child: MemberTaskSheet(
          title: 'Add perk',
          formKey: formKey,
          sections: [
            Text(
              'Members unlock perks with 30-day gym points.',
              style: Theme.of(sheetContext).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            MemberSheetPanel(
              title: "Perk details",
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: title,
                    maxLength: 80,
                    decoration: const InputDecoration(labelText: 'Title *'),
                    validator: (value) => (value?.trim().isEmpty ?? true)
                        ? 'Enter a perk title'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextFormField(
                    controller: description,
                    maxLength: 300,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'What the gym provides *',
                    ),
                    validator: (value) => (value?.trim().isEmpty ?? true)
                        ? 'Describe what the gym provides'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextFormField(
                    controller: points,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '30-day gym points to unlock *',
                    ),
                    validator: (value) {
                      final parsed = int.tryParse(value?.trim() ?? '');
                      if (parsed == null || parsed < 1 || parsed > 100000) {
                        return 'Enter between 1 and 100,000 points';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextFormField(
                    controller: claimLimit,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Claim limit (optional)',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return null;
                      final parsed = int.tryParse(text);
                      if (parsed == null || parsed < 1 || parsed > 100000) {
                        return 'Enter between 1 and 100,000';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ],
          footer: GradientButton(
            label: 'Create Perk',
            icon: Icons.add_rounded,
            expanded: true,
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              final parsedLimit = int.tryParse(claimLimit.text.trim());
              Navigator.pop(sheetContext, {
                'title': title.text.trim(),
                'description': description.text.trim(),
                'required_points': int.parse(points.text.trim()),
                if (parsedLimit != null) 'claim_limit': parsedLimit,
              });
            },
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      await _run(
        () => widget.repository.createRewardPerk(_gymId!, result),
        'Perk created.',
      );
    }
  }

  Future<void> _editWeeklyOff(Map<String, dynamic> branch) async {
    final selected = (branch['weekly_off'] as List? ?? const [])
        .map((day) => day.toString().toLowerCase())
        .toSet();
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => MemberTaskSheet(
          title: 'Weekly closed days',
          sections: [
            Text(
              'Closed days do not break attendance streaks.',
              style: Theme.of(sheetContext).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            MemberSheetPanel(
              title: "${branch['name'] ?? 'Branch'}",
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._days.map(
                    (day) => Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_title(day)),
                        value: selected.contains(day),
                        onChanged: (value) => update(() {
                          value == true
                              ? selected.add(day)
                              : selected.remove(day);
                        }),
                      ),
                    ),
                  ),
                  Text(
                    'To reopen a day, also check the branch opening hours.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
          footer: GradientButton(
            label: 'Save Days',
            icon: Icons.check_rounded,
            expanded: true,
            onPressed: () => Navigator.pop(sheetContext, selected),
          ),
        ),
      ),
    );
    if (result == null) return;
    await _run(
      () => widget.repository.saveRewardWeeklyOff(
        _gymId!,
        (branch['id'] as num).toInt(),
        _days.where(result.contains).toList(),
      ),
      'Weekly closed days saved.',
    );
  }

  Future<void> _addClosure() async {
    final form = GlobalKey<FormState>();
    final reason = TextEditingController();
    DateTime? selectedDate;
    String? dateError;
    int? branchId;
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [reason],
        child: StatefulBuilder(
          builder: (context, update) => MemberTaskSheet(
            title: 'Mark a date closed',
            formKey: form,
            sections: [
              Text(
                'Closed dates are skipped when calculating attendance streaks.',
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              MemberSheetPanel(
                title: "Closure details",
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final date = await showDatePicker(
                          currentDate: indiaToday(),
                          context: context,
                          firstDate: indiaNow(),
                          lastDate: indiaNow().add(const Duration(days: 730)),
                          initialDate: selectedDate ?? indiaNow(),
                        );
                        if (date != null) {
                          update(() {
                            selectedDate = date;
                            dateError = null;
                          });
                        }
                      },
                      icon: const Icon(Icons.calendar_today_rounded),
                      label: Text(
                        selectedDate == null
                            ? 'Choose closure date *'
                            : DateFormat('dd MMM yyyy').format(selectedDate!),
                      ),
                    ),
                    if (dateError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        dateError!,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: AppColors.error),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    DropdownButtonFormField<int?>(
                      initialValue: branchId,
                      decoration: const InputDecoration(
                        labelText: 'Applies to',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('All branches'),
                        ),
                        ..._branches.map(
                          (branch) => DropdownMenuItem(
                            value: (branch['id'] as num).toInt(),
                            child: Text(branch['name']?.toString() ?? 'Branch'),
                          ),
                        ),
                      ],
                      onChanged: (value) => update(() => branchId = value),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: reason,
                      maxLength: 200,
                      decoration: const InputDecoration(labelText: 'Reason *'),
                      validator: (value) => (value?.trim().isEmpty ?? true)
                          ? 'Enter a reason'
                          : null,
                    ),
                  ],
                ),
              ),
            ],
            footer: GradientButton(
              label: 'Mark Closed',
              icon: Icons.check_rounded,
              expanded: true,
              onPressed: () {
                final validForm = form.currentState!.validate();
                if (selectedDate == null) {
                  update(() => dateError = 'Select a closure date.');
                  return;
                }
                if (!validForm) {
                  return;
                }
                Navigator.pop(sheetContext, {
                  'closed_on': DateFormat('yyyy-MM-dd').format(selectedDate!),
                  'branch_id': branchId,
                  'reason': reason.text.trim(),
                });
              },
            ),
          ),
        ),
      ),
    );
    if (result != null) {
      await _run(
        () => widget.repository.createRewardClosure(_gymId!, result),
        'Closure saved.',
      );
    }
  }

  Future<void> _removeClosure(Map<String, dynamic> closure) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const ConfirmationDialog(
        title: 'Remove this closure?',
        message:
            'Attendance rewards for this date will be recalculated. An audit entry will remain.',
        confirmLabel: 'Remove closure',
      ),
    );
    if (confirmed == true) {
      await _run(
        () => widget.repository.removeRewardClosure(
          _gymId!,
          (closure['id'] as num).toInt(),
        ),
        'Closure removed.',
      );
    }
  }

  Future<void> _awardMember() async {
    final gymId = _gymId;
    if (gymId == null) return;
    final form = GlobalKey<FormState>();
    final search = TextEditingController();
    final reason = TextEditingController();
    final points = TextEditingController();
    final reference = _newUuid();
    List<Map<String, dynamic>> matches = const [];
    Map<String, dynamic>? member;
    String achievementType = 'milestone';
    bool searching = false;
    bool searched = false;
    String? searchError;

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [search, reason, points],
        child: StatefulBuilder(
          builder: (context, update) {
            Future<void> findMembers() async {
              final query = search.text.trim();
              if (searching || query.isEmpty) return;
              update(() {
                searching = true;
                searchError = null;
                matches = const [];
              });
              try {
                final found = await widget.repository.searchRewardMembers(
                  gymId,
                  query,
                );
                if (context.mounted) update(() => matches = found);
              } catch (error) {
                if (context.mounted) {
                  update(() => searchError = userFacingError(error));
                }
              } finally {
                if (context.mounted) {
                  update(() {
                    searching = false;
                    searched = true;
                  });
                }
              }
            }

            final selected = member;
            return MemberTaskSheet(
              title: 'Award points',
              formKey: form,
              sections: [
                if (selected != null) ...[
                  MemberSheetRecipient(
                    member: selected,
                    detail: selected['monthly_remaining_points'] == null
                        ? null
                        : '${selected['monthly_remaining_points']} points available this month',
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () => update(() {
                        member = null;
                        searched = false;
                        search.clear();
                      }),
                      child: const Text('Change member'),
                    ),
                  ),
                ] else
                  MemberSheetPanel(
                    title: 'Find an active member',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        TextField(
                          controller: search,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => findMembers(),
                          decoration: InputDecoration(
                            labelText: 'Search members',
                            suffixIcon: IconButton(
                              tooltip: 'Search members',
                              onPressed: searching ? null : findMembers,
                              icon: const Icon(Icons.search_rounded),
                            ),
                          ),
                        ),
                        if (searching) const LinearProgressIndicator(),
                        if (searchError case final error?)
                          Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          )
                        else if (searched && !searching && matches.isEmpty)
                          const Text('No matching active members.'),
                        for (final option in matches)
                          Material(
                            type: MaterialType.transparency,
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: AttendanceMemberAvatar(
                                member: option,
                                name: option['name']?.toString() ?? 'Member',
                              ),
                              title: Text(
                                option['name']?.toString() ?? 'Member',
                              ),
                              subtitle:
                                  option['monthly_remaining_points'] == null
                                  ? null
                                  : Text(
                                      '${option['monthly_remaining_points']} points available this month',
                                    ),
                              onTap: () => update(() {
                                member = option;
                                matches = const [];
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Achievement',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: achievementType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Achievement type',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'milestone',
                            child: Text('Milestone'),
                          ),
                          DropdownMenuItem(
                            value: 'challenge',
                            child: Text('Challenge'),
                          ),
                          DropdownMenuItem(
                            value: 'community',
                            child: Text('Community'),
                          ),
                          DropdownMenuItem(
                            value: 'other',
                            child: Text('Other'),
                          ),
                        ],
                        onChanged: (value) => update(
                          () => achievementType = value ?? 'milestone',
                        ),
                      ),
                      TextFormField(
                        controller: points,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Points',
                          helperText: '1 to 50 points per award',
                        ),
                        validator: (value) {
                          final count = int.tryParse(value?.trim() ?? '');
                          if (count == null || count < 1 || count > 50) {
                            return 'Enter 1 to 50 points';
                          }
                          final remaining =
                              selected?['monthly_remaining_points'];
                          if (selected != null &&
                              count > ((remaining as num?)?.toInt() ?? 0)) {
                            return 'Exceeds member monthly limit';
                          }
                          return null;
                        },
                      ),
                      TextFormField(
                        controller: reason,
                        maxLength: 200,
                        decoration: const InputDecoration(
                          labelText: 'What did they achieve?',
                        ),
                        validator: (value) => (value?.trim().length ?? 0) < 5
                            ? 'Use at least 5 characters'
                            : null,
                      ),
                    ],
                  ),
                ),
              ],
              footer: GradientButton(
                label: 'Award points',
                icon: Icons.stars_outlined,
                expanded: true,
                onPressed: selected == null
                    ? null
                    : () {
                        if (!form.currentState!.validate()) return;
                        Navigator.pop(sheetContext, {
                          'member_id': selected['id'],
                          'points': int.parse(points.text.trim()),
                          'achievement_type': achievementType,
                          'reason': reason.text.trim(),
                          'reference': reference,
                        });
                      },
              ),
            );
          },
        ),
      ),
    );
    if (result != null && mounted) {
      await _run(
        () => widget.repository.awardRewardAchievement(gymId, result),
        'Achievement points awarded.',
      );
    }
  }

  Future<void> _reverseAward(Map<String, dynamic> award) async {
    final form = GlobalKey<FormState>();
    final reason = TextEditingController();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [reason],

        child: MemberTaskSheet(
          title: 'Reverse award',
          formKey: form,
          sections: [
            Text(
              'Enter a reason for the award history.',
              style: Theme.of(sheetContext).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            MemberSheetPanel(
              title: "Reversal reason",
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: reason,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'Reason for reversal *',
                    ),
                    validator: (value) => (value?.trim().length ?? 0) < 5
                        ? 'Use at least 5 characters'
                        : null,
                  ),
                ],
              ),
            ),
          ],
          footer: GradientButton(
            label: 'Reverse Points',
            icon: Icons.undo_rounded,
            expanded: true,
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(sheetContext, reason.text.trim());
              }
            },
          ),
        ),
      ),
    );
    if (result != null) {
      await _run(
        () => widget.repository.reverseRewardAchievement(
          _gymId!,
          (award['id'] as num).toInt(),
          result,
        ),
        'Award reversed.',
      );
    }
  }

  Widget _programOverview() {
    final summary = _overview['summary'] as Map? ?? const {};
    final status = _overview['enabled'] != true
        ? 'Platform paused'
        : (_rewardsActive ? 'Active' : 'Gym paused');
    return MemberSheetPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              const AttendanceEntryIcon(icon: Icons.stars_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Rewards program',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    StatusBadge(
                      label: status,
                      color: _rewardsActive
                          ? AppColors.success
                          : AppColors.warning,
                    ),
                  ],
                ),
              ),
              AdminHeaderActionButton(
                tooltip: 'Rewards settings',
                icon: Icons.settings_outlined,
                onTap: () {
                  if (!_saving) _openRewardSettings();
                },
              ),
            ],
          ),
          AdminMetricStrip(
            metrics: [
              (
                label: 'Active members',
                value: '${summary['active_members'] ?? '—'}',
              ),
              (label: 'Gym points', value: '${summary['gym_points'] ?? '—'}'),
              (
                label: 'Owner awards',
                value: '${summary['owner_awards'] ?? '—'}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  bool get _rewardsActive =>
      _overview['enabled'] == true && _overview['gym_enabled'] == true;

  Future<void> _openRewardSettings() async {
    final currentGym = _gymId;
    if (currentGym == null) return;
    var selectedGym = currentGym;
    var enabled = _overview['gym_enabled'] == true;
    final result = await showModalBottomSheet<({int gymId, bool enabled})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => MemberTaskSheet(
          title: 'Rewards settings',
          sections: [
            if (widget.appUser.gyms.length > 1) ...[
              DropdownButtonFormField<int>(
                initialValue:
                    widget.appUser.gyms.any((gym) => gym['id'] == selectedGym)
                    ? selectedGym
                    : null,
                decoration: const InputDecoration(labelText: 'Gym'),
                isExpanded: true,
                items: [
                  for (final gym in widget.appUser.gyms)
                    if (gym['id'] is num)
                      DropdownMenuItem(
                        value: (gym['id'] as num).toInt(),
                        child: Text(
                          gym['name']?.toString() ?? 'Gym',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                ],
                onChanged: (value) {
                  if (value != null) update(() => selectedGym = value);
                },
              ),
              const SizedBox(height: 12),
            ],
            if (selectedGym == currentGym)
              MemberSheetPanel(
                child: Material(
                  type: MaterialType.transparency,
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable rewards for this gym'),
                    subtitle: const Text(
                      'Members start earning points once rewards launch on the platform.',
                    ),
                    value: enabled,
                    onChanged: (value) => update(() => enabled = value),
                  ),
                ),
              ),
            if (_overview['timezone'] case final zone?) ...[
              const SizedBox(height: 12),
              Text(
                'Rewards use $zone.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
          footer: GradientButton(
            label: selectedGym == currentGym ? 'Save settings' : 'Switch gym',
            icon: Icons.check_rounded,
            expanded: true,
            onPressed: () => Navigator.pop(sheetContext, (
              gymId: selectedGym,
              enabled: enabled,
            )),
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (result.gymId != currentGym) {
      setState(() {
        _gymId = result.gymId;
        _awardPage = 1;
        _ledgerPage = 1;
      });
      await _load();
    } else if (result.enabled != (_overview['gym_enabled'] == true)) {
      await _run(
        () => widget.repository.updateGymRewardsEnabled(
          currentGym,
          result.enabled,
        ),
        'Gym rewards setting saved.',
      );
    }
  }

  Widget _tabs(
    List<String> labels,
    int selected,
    ValueChanged<int> onChanged,
  ) => AtlasPillTabBar(
    surface: AppColors.surfaceOverlay,
    borderColor: AppColors.stroke,
    expand: true,
    children: [
      for (var index = 0; index < labels.length; index++)
        AtlasPillTab(
          label: labels[index],
          active: selected == index,
          compact: true,
          activeColor: AppColors.primary,
          activeBorderColor: AppColors.primaryBright,
          inactiveColor: AppColors.textSecondary,
          onTap: () => onChanged(index),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final (actionLabel, actionIcon, action) = switch (_section) {
      0 => ('Award points', Icons.stars_outlined, _awardMember),
      2 => ('Add perk', Icons.card_giftcard_outlined, _addPerk),
      3 => ('Mark a date closed', Icons.event_busy_outlined, _addClosure),
      _ => (null, null, null),
    };
    return SafeArea(
      top: false,
      child: AsyncStateView(
        isLoading: _loading,
        error: _error,
        onRetry: _load,
        loadingChild: const LoadingState(label: 'Loading rewards…'),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _programOverview(),
              const SizedBox(height: 16),
              _tabs(
                const ['Points', 'Referrals', 'Perks', 'Closures'],
                _section,
                (index) => setState(() => _section = index),
              ),
              if (_section == 0) ...[
                const SizedBox(height: 12),
                _tabs(
                  const ['Leaderboard', 'Award History', 'Points Ledger'],
                  _pointsTab,
                  (index) => setState(() => _pointsTab = index),
                ),
              ],
              const SizedBox(height: 16),
              if (actionLabel != null) ...[
                GradientButton(
                  label: actionLabel,
                  icon: actionIcon,
                  expanded: true,
                  onPressed: _saving || (_section == 0 && !_rewardsActive)
                      ? null
                      : action,
                ),
                const SizedBox(height: 12),
              ],
              ...switch (_section) {
                1 => _referralsContent(context),
                2 => _perkContent(context),
                3 => _closureContent(context),
                _ => switch (_pointsTab) {
                  1 => _historyContent(context),
                  2 => _ledgerContent(context),
                  _ => _leaderboardContent(context),
                },
              },
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDisablePerk(Map<dynamic, dynamic> perk) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: 'Disable "${perk['title'] ?? 'perk'}"?',
        message:
            'Members will no longer be able to claim this perk. Existing claims remain unaffected.',
        confirmLabel: 'Disable Perk',
      ),
    );
    if (confirmed != true) return;
    await _run(
      () => widget.repository.disableRewardPerk(
        _gymId!,
        (perk['id'] as num).toInt(),
      ),
      'Perk disabled.',
    );
  }

  Future<void> _confirmFulfillClaim(Map<dynamic, dynamic> claim) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: 'Mark claim fulfilled?',
        message:
            'Confirm that ${claim['member_name'] ?? 'the member'} received "${claim['perk_title'] ?? 'the perk'}".',
        confirmLabel: 'Fulfill Claim',
      ),
    );
    if (confirmed != true) return;
    await _run(
      () => widget.repository.fulfillRewardPerkClaim(
        _gymId!,
        (claim['id'] as num).toInt(),
      ),
      'Claim marked fulfilled.',
    );
  }

  Widget _heading(BuildContext context, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Semantics(
      header: true,
      child: Text(label, style: Theme.of(context).textTheme.titleLarge),
    ),
  );

  Widget _record({
    required String title,
    required IconData icon,
    required String badge,
    required Widget details,
    String? subtitle,
    Widget? leading,
    Color? badgeColor,
    String? actionLabel,
    VoidCallback? action,
    VoidCallback? onTap,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AttendanceEntryCard(
      title: title,
      subtitle: subtitle,
      icon: icon,
      leading: leading,
      onTap: onTap,
      badge: StatusBadge(label: badge, color: badgeColor),
      details: details,
      actions: actionLabel == null
          ? null
          : Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _saving ? null : action,
                child: Text(actionLabel),
              ),
            ),
    ),
  );

  Widget _pager(
    int page,
    int last,
    ValueChanged<int> jump, {
    bool busy = false,
  }) => Wrap(
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      TextButton(
        onPressed: !busy && page > 1 ? () => jump(page - 1) : null,
        child: const Text('Previous'),
      ),
      Text('$page / $last'),
      TextButton(
        onPressed: !busy && page < last ? () => jump(page + 1) : null,
        child: const Text('Next'),
      ),
    ],
  );

  List<Widget> _perkContent(BuildContext context) {
    final perks = (_perks['perks'] as List? ?? const []).whereType<Map>();
    final claims = (_perks['claims'] as List? ?? const []).whereType<Map>();
    return [
      _heading(context, 'Gym-funded perks'),
      if (perks.isEmpty)
        const EmptyState(
          title: 'No perks yet',
          message: 'Add a perk for members to unlock with their gym points.',
          icon: Icons.card_giftcard_outlined,
        ),
      for (final perk in perks)
        _record(
          title: perk['title']?.toString() ?? 'Perk',
          icon: Icons.card_giftcard_outlined,
          badge: (perk['is_active'] == true || perk['is_active'] == 1)
              ? 'Active'
              : 'Inactive',
          details: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              AdminMetricStrip(
                metrics: [
                  if (perk['required_points'] case final points?)
                    (label: 'Points to unlock', value: '$points'),
                  if (perk['claim_limit'] case final limit?)
                    (label: 'Claim limit', value: '$limit'),
                ],
              ),
              if (perk['description']?.toString().trim().isNotEmpty ?? false)
                Text(perk['description'].toString()),
            ],
          ),
          actionLabel: (perk['is_active'] == true || perk['is_active'] == 1)
              ? 'Disable perk'
              : null,
          action: () => _confirmDisablePerk(perk),
        ),
      const SizedBox(height: 12),
      _heading(context, 'Member claims'),
      if (claims.isEmpty)
        const EmptyState(
          title: 'No claims yet',
          message: 'Perks claimed by members appear here.',
          icon: Icons.redeem_outlined,
        ),
      for (final claim in claims)
        _record(
          title: claim['member_name']?.toString() ?? 'Member',
          icon: Icons.redeem_outlined,
          badge: _title(claim['status']?.toString() ?? 'Unknown'),
          details: Text(claim['perk_title']?.toString() ?? 'Gym perk'),
          actionLabel: claim['status'] == 'pending' ? 'Fulfill claim' : null,
          action: () => _confirmFulfillClaim(claim),
        ),
    ];
  }

  List<Widget> _closureContent(BuildContext context) => [
    _heading(context, 'Weekly closed days'),
    if (_branches.isEmpty)
      const EmptyState(
        title: 'No branches available',
        message: 'Weekly schedules appear once a gym branch is available.',
        icon: Icons.storefront_outlined,
      ),
    for (final branch in _branches)
      _record(
        title: branch['name']?.toString() ?? 'Branch',
        icon: Icons.storefront_outlined,
        badge: 'Weekly',
        details: Text(
          (branch['weekly_off'] as List? ?? const []).isEmpty
              ? 'No weekly closed days'
              : (branch['weekly_off'] as List)
                    .map((day) => _title(day.toString()))
                    .join(', '),
        ),
        actionLabel: 'Edit closed days',
        action: () => _editWeeklyOff(branch),
        onTap: _saving ? null : () => _editWeeklyOff(branch),
      ),
    const SizedBox(height: 12),
    _heading(context, 'Special closures'),
    if (_closures.isEmpty)
      const EmptyState(
        title: 'No upcoming closures',
        message: 'Mark a holiday or other closed date when needed.',
        icon: Icons.event_busy_outlined,
      ),
    for (final closure in _closures)
      _record(
        title: prettyDate(closure['closed_on']),
        subtitle:
            _branches
                .where((b) => b['id'] == closure['branch_id'])
                .firstOrNull?['name']
                ?.toString() ??
            'All branches',
        icon: Icons.event_busy_outlined,
        badge: 'Closed',
        details: Text(closure['reason']?.toString() ?? 'Special closure'),
        actionLabel: 'Remove closure',
        action: () => _removeClosure(closure),
      ),
  ];

  List<Widget> _historyContent(BuildContext context) => [
    _heading(context, 'Achievement awards'),
    if (_awards.isEmpty)
      const EmptyState(
        title: 'No achievement awards yet',
        message: 'Member achievements and milestones appear here.',
        icon: Icons.history_rounded,
      ),
    for (final award in _awards)
      _record(
        title: award['member_name']?.toString() ?? 'Member',
        subtitle: [
          if (award['awarded_by_name'] case final name?) 'By $name',
          if (award['local_date'] != null) prettyDate(award['local_date']),
        ].join(' · '),
        icon: Icons.stars_outlined,
        badge: award['reversed'] == true
            ? 'Reversed'
            : '${award['gym_points'] ?? '—'} pts',
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(award['description']?.toString() ?? 'Achievement award'),
            if (award['reversed'] == true)
              Text(
                [
                  award['reversal_reason'] ?? 'Reversed',
                  if (award['reversed_by_name'] case final name?) 'By $name',
                ].join(' · '),
              ),
          ],
        ),
        actionLabel: award['reversed'] == true ? null : 'Reverse award',
        action: () => _reverseAward(award),
      ),
    if (_lastAwardPage > 1)
      _pager(_awardPage, _lastAwardPage, (page) {
        setState(() => _awardPage = page);
        _load();
      }),
  ];

  List<Widget> _leaderboardContent(BuildContext context) {
    final standings = (_overview['leaderboard'] as List? ?? const [])
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
    return [
      _heading(context, '30-day standings'),
      if (standings.isEmpty)
        EmptyState(
          title: 'No ranked members',
          message: _rewardsActive
              ? 'Active members appear here when they earn gym points in the last 30 days.'
              : 'Rewards are paused. Standings show any points earned by active members in the last 30 days.',
          icon: Icons.leaderboard_outlined,
        )
      else
        MemberSheetPanel(
          child: Column(
            children: [
              for (final (index, member) in standings.indexed) ...[
                if (index != 0)
                  const Divider(height: 16, color: AppColors.stroke),
                _standingRow(context, member, index),
              ],
            ],
          ),
        ),
    ];
  }

  Widget _standingRow(
    BuildContext context,
    Map<String, dynamic> member,
    int index,
  ) {
    final name = member['display_name']?.toString() ?? 'Member';
    final score = (member['points'] as num?)?.toInt();
    final text = Theme.of(context).textTheme;
    final lead = index == 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: lead
          ? BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '${member['rank'] ?? index + 1}',
              style: text.labelLarge,
              textAlign: TextAlign.center,
            ),
          ),
          AttendanceMemberAvatar(member: member, name: name),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: text.titleSmall),
                if (member['visit_days'] case final days?)
                  Text('$days visit days', style: text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              score == null
                  ? '—'
                  : '${NumberFormat.decimalPattern().format(score)} pts',
              textAlign: TextAlign.end,
              style: text.labelLarge,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _referralsContent(BuildContext context) {
    final conversions =
        ((_overview['conversions'] ?? _overview['referrals']) as List? ??
                const [])
            .whereType<Map>();
    final summary = _overview['summary'] as Map? ?? _overview;
    final total =
        summary['referrals'] ??
        summary['referral_conversions'] ??
        summary['conversions_count'];
    return [
      _heading(
        context,
        total == null
            ? 'Referral conversions'
            : 'Referral conversions ($total)',
      ),
      if (conversions.isEmpty)
        const EmptyState(
          title: 'No referral conversions yet',
          message: 'Converted referrals and bonus points appear here.',
          icon: Icons.group_add_outlined,
        ),
      for (final item in conversions) ...[
        _record(
          title:
              (item['invitee_name'] ??
                      item['referee_name'] ??
                      ((item['invitee'] ?? item['referee']) as Map?)?['name'] ??
                      'Referred member')
                  .toString(),
          subtitle:
              'Invited by ${item['inviter_name'] ?? (item['inviter'] as Map?)?['name'] ?? 'Unknown'}',
          icon: Icons.group_add_outlined,
          badge: _title(item['status']?.toString() ?? 'Converted'),
          details: AdminMetricStrip(
            metrics: [
              if ((item['points_awarded'] ??
                      item['gym_points'] ??
                      item['points'])
                  case final points?)
                (label: 'Bonus points', value: '$points'),
              if ((item['awarded_at'] ??
                      item['converted_at'] ??
                      item['created_at'])
                  case final date?)
                (label: 'Converted', value: prettyDate(date)),
            ],
          ),
        ),
      ],
    ];
  }

  void _searchLedger([String? value]) {
    setState(() {
      _ledgerSearch = (value ?? _ledgerSearchController.text).trim();
      _ledgerPage = 1;
    });
    _loadLedger();
  }

  List<Widget> _ledgerContent(BuildContext context) => [
    _heading(context, 'Gym points ledger'),
    Row(
      children: [
        Expanded(
          child: TextField(
            controller: _ledgerSearchController,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: _searchLedger,
            decoration: InputDecoration(
              labelText: 'Search ledger',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _ledgerSearchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear ledger search',
                      onPressed: () {
                        _ledgerSearchController.clear();
                        _searchLedger('');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        AdminHeaderActionButton(
          tooltip: 'Apply ledger search',
          icon: Icons.arrow_forward_rounded,
          onTap: _searchLedger,
        ),
      ],
    ),
    const SizedBox(height: 12),
    if (_ledgerLoading) const LinearProgressIndicator(minHeight: 2),
    if (_ledger.isEmpty && !_ledgerLoading)
      const EmptyState(
        title: 'No ledger events found',
        message: 'Point credits and reversals appear here.',
        icon: Icons.receipt_long_outlined,
      ),
    for (final entry in _ledger) _ledgerRecord(entry),
    if (_lastLedgerPage > 1)
      _pager(_ledgerPage, _lastLedgerPage, (page) {
        setState(() => _ledgerPage = page);
        _loadLedger();
      }, busy: _ledgerLoading),
  ];

  Widget _ledgerRecord(Map<String, dynamic> entry) {
    final raw = entry['gym_points'] ?? entry['points'];
    final points = raw is num ? raw.toInt() : int.tryParse('$raw');
    final reversed =
        entry['reversed'] == true ||
        entry['is_reversed'] == true ||
        entry['reversed_at'] != null;
    final actor =
        entry['actor_name'] ??
        entry['awarded_by_name'] ??
        (entry['actor'] as Map?)?['name'];
    final name =
        (entry['member_name'] ?? (entry['member'] as Map?)?['name'] ?? 'Member')
            .toString();
    final kind =
        (entry['type'] ??
                entry['source_type'] ??
                entry['event_type'] ??
                'Reward')
            .toString();
    final date =
        entry['earned_at'] ??
        entry['created_at'] ??
        entry['occurred_at'] ??
        entry['local_date'];
    return _record(
      title: name,
      subtitle: _title(kind.replaceAll('_', ' ')),
      icon: Icons.receipt_long_outlined,
      badge: reversed
          ? 'Reversed'
          : points == null
          ? 'Unknown'
          : '${points > 0 ? '+' : ''}$points pts',
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          AdminMetricStrip(
            metrics: [
              if (points != null) (label: 'Points', value: '$points'),
              if (actor != null) (label: 'Recorded by', value: '$actor'),
              if (date != null)
                (label: 'Recorded on', value: prettyDateTime(date)),
            ],
          ),
          if (entry['description']?.toString().trim().isNotEmpty ?? false)
            Text(entry['description'].toString()),
        ],
      ),
    );
  }

  String _title(String value) =>
      value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

  String _newUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
