import 'dart:math';

import 'package:flutter/material.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';
import 'reward_goal_form_sheet.dart';

enum _RewardsSection {
  leaderboard('Leaderboard', Icons.leaderboard_outlined),
  goals('Goals', Icons.flag_outlined),
  awards('Award history', Icons.history_rounded),
  ledger('Points ledger', Icons.receipt_long_outlined),
  referrals('Referrals', Icons.group_add_outlined),
  perks('Perks', Icons.card_giftcard_outlined),
  closures('Closures', Icons.event_busy_outlined);

  const _RewardsSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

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
  _RewardsSection _section = _RewardsSection.leaderboard;
  int _overviewRequest = 0;
  int _ledgerRequest = 0;
  int _awardPage = 1;
  int _lastAwardPage = 1;
  int _ledgerPage = 1;
  int _lastLedgerPage = 1;
  String _ledgerSearch = '';
  String? _ledgerType;
  String _claimsFilter = 'all';
  final TextEditingController _ledgerSearchController = TextEditingController();
  int? _gymId;
  Map<String, dynamic> _overview = const {};
  Map<String, dynamic> _perks = const {};
  List<Map<String, dynamic>> _gymGoals = const [];
  List<Map<String, dynamic>> _globalGoals = const [];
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
          sourceType: _ledgerType,
          search: _ledgerSearch,
        ),
        widget.repository.fetchRewardGoals(gymId),
      ]);
      if (!mounted || _gymId != gymId || request != _overviewRequest) return;
      final awards = results[3] as PaginatedResponse<Map<String, dynamic>>;
      final ledger = results[4] as PaginatedResponse<Map<String, dynamic>>;
      final goalsData = results[5] as Map<String, dynamic>;
      setState(() {
        _overview = results[0] as Map<String, dynamic>;
        _perks = results[1] as Map<String, dynamic>;
        _closures = results[2] as List<Map<String, dynamic>>;
        _awards = awards.items;
        _lastAwardPage = awards.lastPage;
        _gymGoals = (goalsData['goals'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _globalGoals = (goalsData['global_goals'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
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
        sourceType: _ledgerType,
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
    var searching = false;
    var searched = false;
    var initialized = false;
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
            Future<void> findMembers({bool allowEmpty = false}) async {
              final query = search.text.trim();
              if (searching || (!allowEmpty && query.isEmpty)) return;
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

            if (!initialized) {
              initialized = true;
              Future.microtask(() {
                if (context.mounted) {
                  findMembers(allowEmpty: true);
                }
              });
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
                          onSubmitted: (_) => findMembers(allowEmpty: true),
                          decoration: InputDecoration(
                            labelText: 'Search members',
                            suffixIcon: IconButton(
                              tooltip: 'Search members',
                              onPressed: searching
                                  ? null
                                  : () => findMembers(allowEmpty: true),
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
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final preset in const [10, 20, 30, 50])
                            ActionChip(
                              label: Text('+$preset pts'),
                              onPressed: () {
                                points.text = '$preset';
                                update(() {});
                              },
                            ),
                        ],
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

  int get _pendingClaimsCount {
    final fromPerks = _perks['pending_claims_count'];
    if (fromPerks is num) return fromPerks.toInt();
    final fromSummary = (_overview['summary'] as Map?)?['pending_claims'];
    if (fromSummary is num) return fromSummary.toInt();
    final claims = (_perks['claims'] as List? ?? const []).whereType<Map>();
    return claims.where((c) => c['status'] == 'pending').length;
  }

  Widget _summary() {
    final summary = _overview['summary'] as Map? ?? const {};
    final pending = _pendingClaimsCount;
    return _surface(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: AdminMetricStrip(
          metrics: [
            (label: 'Gym points', value: _number(summary['gym_points'])),
            (
              label: 'Active members',
              value: _number(summary['active_members']),
            ),
            (label: 'Awards', value: _number(summary['owner_awards'])),
            if (pending > 0)
              (label: 'Pending claims', value: _number(pending)),
          ],
        ),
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

  Widget _navigation() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: PopupMenuButton<_RewardsSection>(
              tooltip: 'Switch rewards section',
              initialValue: _section,
              padding: EdgeInsets.zero,
              onSelected: (section) => setState(() => _section = section),
              itemBuilder: (_) => [
                for (final section in _RewardsSection.values)
                  PopupMenuItem(
                    value: section,
                    child: Row(
                      children: [
                        Icon(section.icon, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            section == _RewardsSection.perks &&
                                    _pendingClaimsCount > 0
                                ? '${section.label} ($_pendingClaimsCount pending)'
                                : section.label,
                          ),
                        ),
                        if (section == _section)
                          const Icon(Icons.check_rounded, size: 18),
                      ],
                    ),
                  ),
              ],
              child: _surface(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(_section.icon, size: 20, color: AppColors.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _section.label,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      if (_pendingClaimsCount > 0 &&
                          _section != _RewardsSection.perks) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$_pendingClaimsCount pending',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.warning,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      const Icon(Icons.expand_more_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            tooltip: 'Refresh rewards',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _saving ? null : _load,
          ),
          const SizedBox(width: 6),
          IconButton.outlined(
            tooltip: 'Rewards settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _saving ? null : _openRewardSettings,
          ),
        ],
      ),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final section in _RewardsSection.values) ...[
              ChoiceChip(
                avatar: Icon(
                  section.icon,
                  size: 16,
                  color: _section == section
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
                label: Text(
                  section == _RewardsSection.perks && _pendingClaimsCount > 0
                      ? '${section.label} ($_pendingClaimsCount)'
                      : section.label,
                ),
                selected: _section == section,
                onSelected: (_) => setState(() => _section = section),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    ],
  );

  Widget _sectionHeader(
    String title, {
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: theme.titleMedium),
                ),
                if (subtitle != null) Text(subtitle, style: theme.bodySmall),
              ],
            ),
          ),
          if (actionLabel != null) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 144),
              child: FilledButton(
                onPressed: _saving ? null : onAction,
                child: Text(actionLabel, textAlign: TextAlign.center),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(label: 'Loading rewards…'),
      child: Column(
        children: [
          _navigation(),
          const SizedBox(height: 16),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                key: ValueKey(_section),
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.only(bottom: 24),
                children: switch (_section) {
                  _RewardsSection.leaderboard => _leaderboardContent(),
                  _RewardsSection.goals => _goalsContent(),
                  _RewardsSection.awards => _historyContent(),
                  _RewardsSection.ledger => _ledgerContent(),
                  _RewardsSection.referrals => _referralsContent(),
                  _RewardsSection.perks => _perkContent(),
                  _RewardsSection.closures => _closureContent(),
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );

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

  Widget _surface({required Widget child}) => Material(
    color: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: AppColors.stroke),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  Widget _records(Iterable<Widget> rows, {required String emptyMessage}) =>
      _surface(
        child: rows.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  emptyMessage,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, row) in rows.indexed) ...[
                    if (index != 0)
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    row,
                  ],
                ],
              ),
      );

  Widget _record({
    required String title,
    String? value,
    Color? valueColor,
    List<String> details = const [],
    String? actionLabel,
    VoidCallback? action,
  }) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(title, style: theme.titleSmall)),
              if (value != null) ...[
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: theme.labelLarge?.copyWith(color: valueColor),
                  ),
                ),
              ],
            ],
          ),
          for (final line in details)
            if (line.trim().isNotEmpty) Text(line, style: theme.bodySmall),
          if (actionLabel != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: _saving ? null : action,
                child: Text(actionLabel),
              ),
            ),
        ],
      ),
    );
  }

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

  Future<void> _addOrEditGoal([Map<String, dynamic>? initialGoal]) async {
    final gymId = _gymId;
    if (gymId == null) return;
    final payload = await showRewardGoalFormSheet(
      context,
      isGlobal: false,
      initialGoal: initialGoal,
    );
    if (payload == null || !mounted) return;
    if (initialGoal == null) {
      await _run(
        () => widget.repository.createRewardGoal(gymId, payload),
        'Gym goal created.',
      );
    } else {
      await _run(
        () => widget.repository.updateRewardGoal(
          gymId,
          (initialGoal['id'] as num).toInt(),
          payload,
        ),
        'Gym goal updated.',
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
      () => widget.repository.deleteRewardGoal(
        _gymId!,
        (goal['id'] as num).toInt(),
      ),
      'Gym goal updated.',
    );
  }

  List<Widget> _goalsContent() {
    final theme = Theme.of(context).textTheme;
    return [
      _sectionHeader(
        'Gym goals',
        subtitle: 'Custom gym challenges award Gym points only',
        actionLabel: 'Add goal',
        onAction: () => _addOrEditGoal(),
      ),
      _records(
        _gymGoals.map((goal) {
          final active = goal['is_active'] == true;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        goal['title']?.toString() ?? 'Goal',
                        style: theme.titleSmall,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      active ? 'Active' : 'Paused',
                      style: theme.labelLarge?.copyWith(
                        color: active
                            ? AppColors.success
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                Text(
                  rewardGoalSummaryLine(goal, isGlobal: false),
                  style: theme.bodySmall,
                ),
                if (goal['description']?.toString().trim().isNotEmpty == true)
                  Text(goal['description'].toString(), style: theme.bodySmall),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: _saving ? null : () => _addOrEditGoal(goal),
                      child: const Text('Edit'),
                    ),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => _run(
                              () => widget.repository.toggleRewardGoal(
                                _gymId!,
                                (goal['id'] as num).toInt(),
                              ),
                              active ? 'Gym goal paused.' : 'Gym goal resumed.',
                            ),
                      child: Text(active ? 'Pause' : 'Resume'),
                    ),
                    TextButton(
                      onPressed: _saving ? null : () => _deleteGoal(goal),
                      child: const Text('Remove'),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
        emptyMessage: 'No custom gym goals added yet.',
      ),
      const SizedBox(height: 24),
      _sectionHeader(
        'Platform goals',
        subtitle: 'Global challenges managed by platform admins',
      ),
      _records(
        _globalGoals.map(
          (goal) => _record(
            title: goal['title']?.toString() ?? 'Global goal',
            value: 'Global',
            valueColor: AppColors.primary,
            details: [rewardGoalSummaryLine(goal, isGlobal: true)],
          ),
        ),
        emptyMessage: 'No active platform goals right now.',
      ),
    ];
  }

  List<Widget> _perkContent() {
    final perks = (_perks['perks'] as List? ?? const []).whereType<Map>();
    final allClaims = (_perks['claims'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final filteredClaims = switch (_claimsFilter) {
      'pending' =>
        allClaims.where((c) => c['status'] == 'pending').toList(),
      'fulfilled' =>
        allClaims.where((c) => c['status'] == 'fulfilled').toList(),
      _ => allClaims,
    };
    final pendingCount =
        allClaims.where((c) => c['status'] == 'pending').length;

    return [
      _sectionHeader(
        'Gym-funded perks',
        subtitle: 'Unlocked by members with active 30-day gym points',
        actionLabel: 'Add perk',
        onAction: _addPerk,
      ),
      _records(
        perks.map((perk) {
          final active = perk['is_active'] == true || perk['is_active'] == 1;
          final claimsCount = (perk['claims_count'] as num?)?.toInt();
          final pendingPerkClaims =
              (perk['pending_claims_count'] as num?)?.toInt() ?? 0;
          final limit = (perk['claim_limit'] as num?)?.toInt();
          final capacityText = limit != null
              ? '${claimsCount ?? 0} / ${_number(limit)} claimed'
              : (claimsCount != null && claimsCount > 0
                    ? '${_number(claimsCount)} claimed'
                    : null);
          return _record(
            title: perk['title']?.toString() ?? 'Perk',
            value: active ? 'Active' : 'Inactive',
            valueColor: active ? AppColors.success : AppColors.textSecondary,
            details: [
              [
                if (perk['required_points'] case final points?)
                  '${_number(points)} points',
                if (capacityText != null) capacityText,
                if (pendingPerkClaims > 0) '$pendingPerkClaims pending',
              ].join(' · '),
              if (perk['description'] case final description?)
                description.toString(),
            ],
            actionLabel: active ? 'Disable perk' : null,
            action: () => _confirmDisablePerk(perk),
          );
        }),
        emptyMessage: 'No perks yet.',
      ),
      const SizedBox(height: 24),
      _sectionHeader(
        'Member claims',
        subtitle: pendingCount > 0
            ? '$pendingCount pending desk fulfillment'
            : null,
      ),
      if (allClaims.isNotEmpty) ...[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final filter in const [
              (value: 'all', label: 'All claims'),
              (value: 'pending', label: 'Pending'),
              (value: 'fulfilled', label: 'Fulfilled'),
            ])
              FilterChip(
                label: Text(
                  filter.value == 'pending' && pendingCount > 0
                      ? '${filter.label} ($pendingCount)'
                      : filter.label,
                ),
                selected: _claimsFilter == filter.value,
                onSelected: (_) =>
                    setState(() => _claimsFilter = filter.value),
              ),
          ],
        ),
        const SizedBox(height: 10),
      ],
      _records(
        filteredClaims.map((claim) {
          final isPending = claim['status'] == 'pending';
          final isFulfilled = claim['status'] == 'fulfilled';
          return _record(
            title: claim['member_name']?.toString() ?? 'Member',
            value: _title(claim['status']?.toString() ?? 'Unknown'),
            valueColor: isFulfilled
                ? AppColors.success
                : isPending
                ? AppColors.warning
                : AppColors.textSecondary,
            details: [
              claim['perk_title']?.toString() ?? 'Gym perk',
              [
                if (claim['member_email'] case final email?)
                  email.toString(),
                if (claim['created_at'] != null)
                  'Requested ${prettyDate(claim['created_at'])}',
                if (claim['fulfilled_at'] != null)
                  'Fulfilled ${prettyDate(claim['fulfilled_at'])}',
              ].join(' · '),
            ],
            actionLabel: isPending ? 'Fulfill claim' : null,
            action: () => _confirmFulfillClaim(claim),
          );
        }),
        emptyMessage: _claimsFilter == 'all'
            ? 'No member claims yet.'
            : 'No $_claimsFilter claims found.',
      ),
    ];
  }

  List<Widget> _closureContent() => [
    _sectionHeader('Weekly closed days'),
    _records(
      _branches.map((branch) {
        final days = branch['weekly_off'] as List? ?? const [];
        return _record(
          title: branch['name']?.toString() ?? 'Branch',
          details: [
            if (days.isEmpty)
              'Open every day'
            else
              days.map((day) => _title(day.toString())).join(', '),
          ],
          actionLabel: 'Edit closed days',
          action: () => _editWeeklyOff(branch),
        );
      }),
      emptyMessage: 'No branches available.',
    ),
    const SizedBox(height: 24),
    _sectionHeader(
      'Special closures',
      actionLabel: 'Add closure',
      onAction: _addClosure,
    ),
    _records(
      _closures.map(
        (closure) => _record(
          title: prettyDate(closure['closed_on']),
          details: [
            _branches
                    .where((b) => b['id'] == closure['branch_id'])
                    .firstOrNull?['name']
                    ?.toString() ??
                'All branches',
            if (closure['reason'] case final reason?) reason.toString(),
          ],
          actionLabel: 'Remove closure',
          action: () => _removeClosure(closure),
        ),
      ),
      emptyMessage: 'No upcoming closures.',
    ),
  ];

  List<Widget> _historyContent() => [
    _sectionHeader(
      'Achievement awards',
      actionLabel: _rewardsActive ? 'Award points' : null,
      onAction: _awardMember,
    ),
    _records(
      _awards.map(
        (award) => _record(
          title: award['member_name']?.toString() ?? 'Member',
          value: award['reversed'] == true
              ? 'Reversed'
              : '${_number(award['gym_points'])} pts',
          valueColor: award['reversed'] == true
              ? AppColors.textSecondary
              : AppColors.primary,
          details: [
            award['description']?.toString() ?? 'Achievement award',
            [
              if (award['awarded_by_name'] case final name?) 'By $name',
              if (award['local_date'] != null) prettyDate(award['local_date']),
            ].join(' · '),
            if (award['reversed'] == true)
              [
                if (award['reversal_reason'] case final reason?) reason,
                if (award['reversed_by_name'] case final name?)
                  'Reversed by $name',
              ].join(' · '),
          ],
          actionLabel: award['reversed'] == true ? null : 'Reverse award',
          action: () => _reverseAward(award),
        ),
      ),
      emptyMessage: 'No achievement awards yet.',
    ),
    if (_lastAwardPage > 1)
      _pager(_awardPage, _lastAwardPage, (page) {
        setState(() => _awardPage = page);
        _load();
      }),
  ];

  List<Widget> _leaderboardContent() {
    final standings = (_overview['leaderboard'] as List? ?? const [])
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry));
    final pendingClaims = _pendingClaimsCount;
    final awardsThisMonth = _overview['awards_this_month'];
    final monthlyLimit = _overview['monthly_member_limit'];
    return [
      _summary(),
      if (awardsThisMonth != null || monthlyLimit != null) ...[
        const SizedBox(height: 10),
        Text(
          '${_number(awardsThisMonth)} awards this month · Max ${_number(_overview['award_limit'] ?? 50)} pts/award · ${_number(monthlyLimit ?? 100)} monthly limit per member',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
      ],
      if (pendingClaims > 0) ...[
        const SizedBox(height: 12),
        Material(
          color: AppColors.warning.withValues(alpha: 0.10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: AppColors.warning.withValues(alpha: 0.32)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.card_giftcard_rounded,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$pendingClaims perk ${pendingClaims == 1 ? 'claim' : 'claims'} waiting for fulfillment',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _section = _RewardsSection.perks;
                    _claimsFilter = 'pending';
                  }),
                  child: const Text('Review'),
                ),
              ],
            ),
          ),
        ),
      ],
      if (!_rewardsActive) ...[
        const SizedBox(height: 12),
        Material(
          color: AppColors.error.withValues(alpha: 0.08),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: AppColors.error.withValues(alpha: 0.25)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.pause_circle_outline_rounded,
                  color: AppColors.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _overview['enabled'] == true
                        ? 'Gym rewards are paused for this club.'
                        : 'Platform rewards are currently paused.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_overview['enabled'] == true)
                  TextButton(
                    onPressed: _saving ? null : _openRewardSettings,
                    child: const Text('Enable'),
                  ),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: 20),
      _sectionHeader(
        'Standings',
        subtitle: 'Last 30 days',
        actionLabel: _rewardsActive ? 'Award points' : null,
        onAction: _awardMember,
      ),
      _records(
        standings.indexed.map((entry) => _standingRow(entry.$2, entry.$1)),
        emptyMessage: 'No members have earned points in this period.',
      ),
    ];
  }

  Widget _standingRow(Map<String, dynamic> member, int index) {
    final theme = Theme.of(context).textTheme;
    final name = member['display_name']?.toString() ?? 'Member';
    final rank = (member['rank'] as num?)?.toInt() ?? index + 1;
    final score = _number(member['points']);
    final rankColor = switch (rank) {
      1 => AppColors.warning,
      2 => AppColors.textSecondary,
      3 => const Color(0xFFB45309),
      _ => AppColors.textSecondary,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: rank <= 3
                  ? rankColor.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$rank',
              textAlign: TextAlign.center,
              style: theme.labelLarge?.copyWith(
                color: rank <= 3 ? rankColor : AppColors.textSecondary,
                fontWeight: FontWeight.w800,
              ),
              semanticsLabel: 'Rank $rank',
            ),
          ),
          const SizedBox(width: 6),
          AttendanceMemberAvatar(member: member, name: name),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(name, style: theme.titleSmall),
                if (member['visit_days'] case final days?)
                  Text(
                    '$days visit ${days == 1 ? 'day' : 'days'}',
                    style: theme.bodySmall,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 84),
            child: Text(
              score == '—' ? score : '$score pts',
              textAlign: TextAlign.end,
              style: theme.labelLarge?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _referralsContent() {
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
      _sectionHeader(
        'Converted referrals',
        subtitle: total == null ? null : '${_number(total)} total',
      ),
      _records(
        conversions.map((item) {
          final points =
              item['points_awarded'] ?? item['gym_points'] ?? item['points'];
          final date =
              item['awarded_at'] ?? item['converted_at'] ?? item['created_at'];
          return _record(
            title:
                (item['invitee_name'] ??
                        item['referee_name'] ??
                        ((item['invitee'] ?? item['referee'])
                            as Map?)?['name'] ??
                        'Referred member')
                    .toString(),
            value: points == null ? null : '+${_number(points)} pts',
            valueColor: AppColors.success,
            details: [
              [
                if ((item['inviter_name'] ?? (item['inviter'] as Map?)?['name'])
                    case final inviter?)
                  'Invited by $inviter',
                if (date != null) prettyDate(date),
              ].join(' · '),
            ],
          );
        }),
        emptyMessage: 'No converted referrals yet.',
      ),
    ];
  }

  void _searchLedger([String? value]) {
    setState(() {
      _ledgerSearch = (value ?? _ledgerSearchController.text).trim();
      _ledgerPage = 1;
    });
    _loadLedger();
  }

  List<Widget> _ledgerContent() => [
    TextField(
      controller: _ledgerSearchController,
      textInputAction: TextInputAction.search,
      onChanged: (_) => setState(() {}),
      onSubmitted: _searchLedger,
      decoration: InputDecoration(
        labelText: 'Search ledger',
        prefixIcon: IconButton(
          tooltip: 'Apply ledger search',
          icon: const Icon(Icons.search_rounded),
          onPressed: _searchLedger,
        ),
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
    const SizedBox(height: 10),
    SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final filter in const [
            (value: null, label: 'All activity'),
            (value: 'attendance', label: 'Visits'),
            (value: 'workout', label: 'Workouts'),
            (value: 'owner_achievement', label: 'Achievements'),
            (value: 'gym_referral', label: 'Referrals'),
          ]) ...[
            ChoiceChip(
              label: Text(filter.label),
              selected: _ledgerType == filter.value,
              onSelected: _ledgerLoading
                  ? null
                  : (_) {
                      setState(() {
                        _ledgerType = filter.value;
                        _ledgerPage = 1;
                      });
                      _loadLedger();
                    },
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    ),
    const SizedBox(height: 12),
    if (_ledgerLoading) const LinearProgressIndicator(minHeight: 2),
    if (!_ledgerLoading || _ledger.isNotEmpty)
      _records(
        _ledger.map(_ledgerRecord),
        emptyMessage: 'No matching point transactions.',
      ),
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
      value: reversed
          ? 'Reversed'
          : points == null
          ? null
          : '${points > 0 ? '+' : ''}${_number(points)} pts',
      valueColor: points != null && points > 0 && !reversed
          ? AppColors.primary
          : AppColors.textSecondary,
      details: [
        [
          _title(kind.replaceAll('_', ' ')),
          if (date != null) prettyDateTime(date),
        ].join(' · '),
        if (entry['description'] case final description?)
          description.toString(),
        if (actor != null) 'Recorded by $actor',
        if (reversed && points != null) '${_number(points)} pts',
      ],
    );
  }

  String _number(Object? value) {
    final number = value is num ? value : num.tryParse(value?.toString() ?? '');
    return number == null ? '—' : NumberFormat.decimalPattern().format(number);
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
