import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';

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

  static const _tabLabels = <String>[
    'Closures',
    'Award',
    'Award History',
    'Perks',
    'Leaderboard',
    'Referrals',
    'Points Ledger',
  ];

  bool _loading = true;
  bool _saving = false;
  bool _ledgerLoading = false;
  String? _error;
  int _tab = 0;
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
      if (!mounted || _gymId != gymId) return;
      final awards = results[3] as PaginatedResponse<Map<String, dynamic>>;
      final ledger = results[4] as PaginatedResponse<Map<String, dynamic>>;
      setState(() {
        _overview = results[0] as Map<String, dynamic>;
        _perks = results[1] as Map<String, dynamic>;
        _closures = results[2] as List<Map<String, dynamic>>;
        _awards = awards.items;
        _lastAwardPage = awards.lastPage;
        _ledger = ledger.items;
        _ledgerPage = ledger.currentPage;
        _lastLedgerPage = ledger.lastPage;
      });
    } catch (error) {
      if (mounted && _gymId == gymId) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted && _gymId == gymId) setState(() => _loading = false);
    }
  }

  Future<void> _loadLedger() async {
    final gymId = _gymId;
    if (gymId == null) return;
    setState(() => _ledgerLoading = true);
    try {
      final ledger = await widget.repository.fetchRewardLedger(
        gymId,
        page: _ledgerPage,
        search: _ledgerSearch,
      );
      if (!mounted || _gymId != gymId) return;
      setState(() {
        _ledger = ledger.items;
        _ledgerPage = ledger.currentPage;
        _lastLedgerPage = ledger.lastPage;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _ledgerLoading = false);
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
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [title, description, points, claimLimit],
        child: FitModalSurface(
          title: 'Add Gym Perk',
          subtitle: 'Members unlock perks with rolling 30-day gym points.',
          icon: Icons.card_giftcard_rounded,
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
                  const SizedBox(height: AppSpacing.md),
                  GradientButton(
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
                ],
              ),
            ),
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
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => FitModalSurface(
          title: '${branch['name']} · Weekly Closed Days',
          subtitle: 'Closed days do not break member attendance streaks.',
          icon: Icons.edit_calendar_rounded,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ..._days.map(
                    (day) => CheckboxListTile(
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
                  Text(
                    'To reopen a day, also check the branch opening hours.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  GradientButton(
                    label: 'Save Days',
                    icon: Icons.check_rounded,
                    expanded: true,
                    onPressed: () => Navigator.pop(sheetContext, selected),
                  ),
                ],
              ),
            ),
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
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [reason],
        child: StatefulBuilder(
          builder: (context, update) => FitModalSurface(
            title: 'Mark a Gym Closure',
            subtitle:
                'A closed date is skipped when calculating attendance streaks.',
            icon: Icons.event_busy_rounded,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final date = await showDatePicker(
                          context: context,
                          firstDate: DateTime.now(),
                          lastDate: DateTime.now().add(
                            const Duration(days: 730),
                          ),
                          initialDate: selectedDate ?? DateTime.now(),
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
                    const SizedBox(height: AppSpacing.md),
                    GradientButton(
                      label: 'Mark Closed',
                      icon: Icons.check_rounded,
                      expanded: true,
                      onPressed: () {
                        final validForm = form.currentState!.validate();
                        if (selectedDate == null) {
                          update(() => dateError = 'Select a closure date.');
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Please choose a closure date.'),
                            ),
                          );
                          return;
                        }
                        if (!validForm) {
                          return;
                        }
                        Navigator.pop(sheetContext, {
                          'closed_on': DateFormat(
                            'yyyy-MM-dd',
                          ).format(selectedDate!),
                          'branch_id': branchId,
                          'reason': reason.text.trim(),
                        });
                      },
                    ),
                  ],
                ),
              ),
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
    final form = GlobalKey<FormState>();
    final search = TextEditingController();
    final reason = TextEditingController();
    final points = TextEditingController();
    List<Map<String, dynamic>> matches = const [];
    Map<String, dynamic>? member;
    String achievementType = 'milestone';
    bool searching = false;
    final reference = _newUuid();
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [search, reason, points],
        child: StatefulBuilder(
          builder: (context, update) => FitModalSurface(
            title: 'Reward an Achievement',
            subtitle:
                'Award 1-50 points. Up to 100 owner-awarded points per member each IST month.',
            icon: Icons.stars_rounded,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.80,
              ),
              child: Form(
                key: form,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        controller: search,
                        decoration: InputDecoration(
                          labelText: 'Find an active member',
                          suffixIcon: IconButton(
                            tooltip: 'Search members',
                            onPressed: searching
                                ? null
                                : () async {
                                    update(() => searching = true);
                                    try {
                                      final found = await widget.repository
                                          .searchRewardMembers(
                                            _gymId!,
                                            search.text.trim(),
                                          );
                                      update(() => matches = found);
                                    } catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              userFacingError(error),
                                            ),
                                          ),
                                        );
                                      }
                                    } finally {
                                      update(() => searching = false);
                                    }
                                  },
                            icon: const Icon(Icons.search_rounded),
                          ),
                        ),
                        onFieldSubmitted: (_) async {
                          update(() => searching = true);
                          try {
                            final found = await widget.repository
                                .searchRewardMembers(
                                  _gymId!,
                                  search.text.trim(),
                                );
                            update(() => matches = found);
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(userFacingError(error))),
                              );
                            }
                          } finally {
                            update(() => searching = false);
                          }
                        },
                      ),
                      if (searching) const LinearProgressIndicator(),
                      if (matches.isNotEmpty)
                        SizedBox(
                          height: min(190, matches.length * 58).toDouble(),
                          child: ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (context, index) {
                              final option = matches[index];
                              return ListTile(
                                dense: true,
                                title: Text(
                                  option['name']?.toString() ?? 'Member',
                                ),
                                subtitle: Text(
                                  '${option['monthly_remaining_points']} points available this month',
                                ),
                                selected: option['id'] == member?['id'],
                                onTap: () => update(() {
                                  member = option;
                                  matches = const [];
                                }),
                              );
                            },
                          ),
                        ),
                      if (member != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: StatusBadge(
                            label:
                                '${member!['name']} · ${member!['monthly_remaining_points']} pts left',
                            color: AppColors.success,
                          ),
                        ),
                      const SizedBox(height: AppSpacing.sm),
                      DropdownButtonFormField<String>(
                        initialValue: achievementType,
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
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        controller: points,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Points *',
                        ),
                        validator: (value) {
                          final count = int.tryParse(value?.trim() ?? '');
                          if (count == null || count < 1 || count > 50) {
                            return 'Enter 1 to 50 points';
                          }
                          if (member != null &&
                              count >
                                  ((member!['monthly_remaining_points'] as num?)
                                          ?.toInt() ??
                                      0)) {
                            return 'Exceeds member monthly limit';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        controller: reason,
                        maxLength: 200,
                        decoration: const InputDecoration(
                          labelText: 'What did they achieve? *',
                        ),
                        validator: (value) => (value?.trim().length ?? 0) < 5
                            ? 'Use at least 5 characters'
                            : null,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      GradientButton(
                        label: 'Award Points',
                        icon: Icons.stars_rounded,
                        expanded: true,
                        onPressed: () {
                          if (member == null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Select a member first.'),
                              ),
                            );
                            return;
                          }
                          if (!form.currentState!.validate()) return;
                          Navigator.pop(sheetContext, {
                            'member_id': member!['id'],
                            'points': int.parse(points.text.trim()),
                            'achievement_type': achievementType,
                            'reason': reason.text.trim(),
                            'reference': reference,
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (result != null) {
      await _run(
        () => widget.repository.awardRewardAchievement(_gymId!, result),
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
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [reason],
        child: FitModalSurface(
          title: 'Reverse Award?',
          subtitle: 'Record an audited reason for reversing these points.',
          icon: Icons.undo_rounded,
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                const SizedBox(height: AppSpacing.md),
                GradientButton(
                  label: 'Reverse Points',
                  icon: Icons.undo_rounded,
                  expanded: true,
                  onPressed: () {
                    if (form.currentState!.validate()) {
                      Navigator.pop(sheetContext, reason.text.trim());
                    }
                  },
                ),
              ],
            ),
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

  Widget _buildOverviewKpis() {
    final summary = Map<String, dynamic>.from(
      _overview['summary'] as Map? ?? _overview,
    );
    final conversions = (_overview['conversions'] as List? ?? const []);
    final activeMembers =
        summary['active_members'] ??
        summary['active_members_count'] ??
        _overview['active_members'] ??
        0;
    final rollingPoints =
        summary['gym_points'] ??
        summary['rolling_30d_points'] ??
        summary['gym_points_30d'] ??
        summary['points_30d'] ??
        summary['total_30d_points'] ??
        0;
    final ownerAwards =
        summary['owner_awards'] ??
        summary['owner_awards_30d'] ??
        _overview['awards_this_month'] ??
        0;
    final referralConversions =
        summary['referrals'] ??
        summary['referral_conversions'] ??
        summary['conversions_count'] ??
        conversions.length;

    final cards = <Widget>[
      StatCard(
        label: 'Active Members',
        value: '$activeMembers',
        icon: Icons.groups_rounded,
        color: AppColors.primary,
      ),
      StatCard(
        label: '30d Gym Points',
        value: '$rollingPoints',
        icon: Icons.bolt_rounded,
        color: AppColors.accentPurple,
      ),
      StatCard(
        label: 'Owner Awards',
        value: '$ownerAwards',
        icon: Icons.stars_rounded,
        color: AppColors.accentAmber,
      ),
      StatCard(
        label: 'Referral Conversions',
        value: '$referralConversions',
        icon: Icons.share_rounded,
        color: AppColors.success,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900
            ? 4
            : constraints.maxWidth >= 540
            ? 2
            : 1;
        final width =
            (constraints.maxWidth - (columns - 1) * AppSpacing.sm) / columns;
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: cards
              .map((card) => SizedBox(width: width, child: card))
              .toList(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(label: 'Loading rewards...'),
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Member Rewards',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (widget.appUser.gyms.length > 1) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue:
                          widget.appUser.gyms.any(
                            (g) => (g['id'] as num?)?.toInt() == _gymId,
                          )
                          ? _gymId
                          : null,
                      decoration: const InputDecoration(labelText: 'Gym'),
                      items: widget.appUser.gyms
                          .map(
                            (gym) => DropdownMenuItem<int>(
                              value: (gym['id'] as num).toInt(),
                              child: Text(gym['name']?.toString() ?? 'Gym'),
                            ),
                          )
                          .toList(),
                      onChanged: _saving
                          ? null
                          : (value) {
                              if (value == null) return;
                              setState(() {
                                _gymId = value;
                                _awardPage = 1;
                                _ledgerPage = 1;
                              });
                              _load();
                            },
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    _overview['enabled'] == true &&
                            _overview['gym_enabled'] == true
                        ? 'Manage closed days, recognize achievements, and track points & referrals.'
                        : 'Rewards are off for members. You can prepare closure days now; points will start only after the release launch gate is enabled.',
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable rewards for this gym'),
                    subtitle: const Text(
                      'Points begin only after the platform launch gate is enabled. Earlier activity is not backfilled.',
                    ),
                    value: _overview['gym_enabled'] == true,
                    onChanged: _saving
                        ? null
                        : (value) => _run(
                            () => widget.repository.updateGymRewardsEnabled(
                              _gymId!,
                              value,
                            ),
                            'Gym rewards setting saved.',
                          ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Times and reward dates use ${_overview['timezone'] ?? 'Asia/Kolkata'}.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    '${_overview['awards_this_month'] ?? 0} achievement awards this month · up to ${_overview['award_limit'] ?? 50} points per award',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _buildOverviewKpis(),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: List<Widget>.generate(
                _tabLabels.length,
                (index) => ChoiceChip(
                  label: Text(_tabLabels[index]),
                  selected: _tab == index,
                  onSelected: (_) => setState(() => _tab = index),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_tab == 0) ..._closureContent(context),
            if (_tab == 1) ..._awardContent(context),
            if (_tab == 2) ..._historyContent(context),
            if (_tab == 3) ..._perkContent(context),
            if (_tab == 4) ..._leaderboardContent(context),
            if (_tab == 5) ..._referralsContent(context),
            if (_tab == 6) ..._ledgerContent(context),
          ],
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

  List<Widget> _perkContent(BuildContext context) {
    final perks = (_perks['perks'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final claims = (_perks['claims'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    return [
      PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Gym funded perks',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                GradientButton(
                  label: 'Add perk',
                  icon: Icons.add_rounded,
                  onPressed: _saving ? null : _addPerk,
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Members unlock a perk with rolling 30 day gym points. Claiming does not spend points or change rankings.',
            ),
            const SizedBox(height: 12),
            if (perks.isEmpty)
              const Text('No perks yet.')
            else
              ...perks.map((perk) {
                final active =
                    perk['is_active'] == true || perk['is_active'] == 1;
                final limit = perk['claim_limit'];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(perk['title']?.toString() ?? 'Perk'),
                  subtitle: Text(
                    [
                      '${perk['required_points']} points',
                      if (limit != null) 'limit $limit',
                      if ((perk['description']?.toString() ?? '')
                          .trim()
                          .isNotEmpty)
                        perk['description'].toString(),
                    ].join(' · '),
                  ),
                  trailing: active
                      ? OutlinedButton(
                          onPressed: _saving
                              ? null
                              : () => _confirmDisablePerk(perk),
                          child: const Text('Disable'),
                        )
                      : const StatusBadge(label: 'Inactive'),
                );
              }),
          ],
        ),
      ),
      const SizedBox(height: 12),
      PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Member claims',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (claims.isEmpty)
              const Text('No claims yet.')
            else
              ...claims.map(
                (claim) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${claim['member_name']} · ${claim['perk_title']}',
                  ),
                  subtitle: Text(claim['status']?.toString() ?? ''),
                  trailing: claim['status'] == 'pending'
                      ? FilledButton(
                          onPressed: _saving
                              ? null
                              : () => _confirmFulfillClaim(claim),
                          child: const Text('Fulfill'),
                        )
                      : StatusBadge(
                          label: claim['status']?.toString() ?? 'fulfilled',
                        ),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _closureContent(BuildContext context) => [
    PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Weekly closed days',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (_branches.isEmpty)
            const Text('Add a branch to manage weekly hours.'),
          ..._branches.map(
            (branch) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(branch['name']?.toString() ?? 'Branch'),
              subtitle: Text(
                (branch['weekly_off'] as List? ?? const []).isEmpty
                    ? 'No weekly closed days'
                    : (branch['weekly_off'] as List)
                          .map((day) => _title(day.toString()))
                          .join(', '),
              ),
              trailing: const Icon(Icons.edit_calendar_rounded),
              onTap: _saving ? null : () => _editWeeklyOff(branch),
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 12),
    PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Holiday and special closures',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              GradientButton(
                label: 'Mark a date closed',
                icon: Icons.add_rounded,
                onPressed: _saving ? null : _addClosure,
              ),
            ],
          ),
          if (_closures.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('No upcoming closures.'),
            ),
          ..._closures.map((closure) {
            final branch = _branches
                .where((b) => b['id'] == closure['branch_id'])
                .firstOrNull;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${closure['closed_on']?.toString().split('T').first ?? ''} · ${branch?['name'] ?? 'All branches'}',
              ),
              subtitle: Text(closure['reason']?.toString() ?? ''),
              trailing: IconButton(
                tooltip: 'Remove closure',
                onPressed: _saving ? null : () => _removeClosure(closure),
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.error,
                ),
              ),
            );
          }),
        ],
      ),
    ),
  ];

  List<Widget> _awardContent(BuildContext context) => [
    PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recognize a member',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Choose an active gym member, achievement type, points, and a clear reason. Awards are recorded with your account and can be reversed in Award History.',
          ),
          const SizedBox(height: 12),
          GradientButton(
            label: 'Award points',
            icon: Icons.stars_rounded,
            onPressed:
                _saving ||
                    _overview['enabled'] != true ||
                    _overview['gym_enabled'] != true
                ? null
                : _awardMember,
          ),
          if (_overview['enabled'] != true || _overview['gym_enabled'] != true)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Awards become available when rewards are launched.'),
            ),
        ],
      ),
    ),
  ];

  List<Widget> _historyContent(BuildContext context) => [
    PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Achievement award history',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (_awards.isEmpty)
            const EmptyState(
              title: 'No achievement awards yet',
              message:
                  'Owner-recognized achievements and milestones will appear here.',
              icon: Icons.history_rounded,
            )
          else
            ..._awards.map(
              (award) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${award['member_name'] ?? 'Member'} · ${award['gym_points'] ?? 0} points',
                ),
                subtitle: Text(
                  '${award['description'] ?? ''}\nBy ${award['awarded_by_name'] ?? 'Owner'} · ${award['local_date']?.toString().split('T').first ?? ''}${award['reversed'] == true ? '\n${award['reversal_reason'] ?? 'Reversed'} · ${award['reversed_by_name'] ?? 'Owner'}' : ''}',
                ),
                isThreeLine: true,
                trailing: award['reversed'] == true
                    ? const StatusBadge(
                        label: 'Reversed',
                        color: AppColors.error,
                      )
                    : TextButton(
                        onPressed: _saving ? null : () => _reverseAward(award),
                        child: const Text('Reverse'),
                      ),
              ),
            ),
          if (_lastAwardPage > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _awardPage > 1
                      ? () {
                          _awardPage--;
                          _load();
                        }
                      : null,
                  child: const Text('Previous'),
                ),
                Text('$_awardPage / $_lastAwardPage'),
                TextButton(
                  onPressed: _awardPage < _lastAwardPage
                      ? () {
                          _awardPage++;
                          _load();
                        }
                      : null,
                  child: const Text('Next'),
                ),
              ],
            ),
        ],
      ),
    ),
  ];

  List<Widget> _leaderboardContent(BuildContext context) {
    final leaderboard =
        (_overview['leaderboard'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();

    if (leaderboard.isEmpty) {
      return const [
        EmptyState(
          title: 'Leaderboard is empty',
          message:
              'Rolling 30-day gym point rankings and member visit streaks will show up here.',
          icon: Icons.leaderboard_rounded,
        ),
      ];
    }

    return [
      PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Rolling 30-Day Leaderboard',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            ...leaderboard.asMap().entries.map((entry) {
              final index = entry.key;
              final item = entry.value;
              final rank = item['rank'] ?? (index + 1);
              final name =
                  item['display_name']?.toString() ??
                  item['member_name']?.toString() ??
                  item['name']?.toString() ??
                  'Member';
              final points =
                  item['rolling_30d_points'] ??
                  item['gym_points_30d'] ??
                  item['gym_points'] ??
                  item['points'] ??
                  0;
              final visitDays = item['visit_days'];

              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: AppColors.primary.withValues(alpha: 0.14),
                  foregroundColor: AppColors.primaryBright,
                  child: Text(
                    '#$rank',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                title: Text(name),
                subtitle: visitDays != null
                    ? Text(
                        '$visitDays visit day${visitDays == 1 ? '' : 's'} in 30d',
                      )
                    : null,
                trailing: StatusBadge(
                  label: '$points pts',
                  color: AppColors.primaryBright,
                ),
              );
            }),
          ],
        ),
      ),
    ];
  }

  List<Widget> _referralsContent(BuildContext context) {
    final conversions =
        ((_overview['conversions'] ?? _overview['referrals'])
                    as List<dynamic>? ??
                const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();

    if (conversions.isEmpty) {
      return const [
        EmptyState(
          title: 'No referral conversions yet',
          message:
              'Converted member referrals and awarded bonus points will appear here.',
          icon: Icons.group_add_rounded,
        ),
      ];
    }

    return conversions.map((item) {
      final inviterMap = item['inviter'] as Map?;
      final inviteeMap = item['invitee'] as Map? ?? item['referee'] as Map?;
      final inviter =
          item['inviter_name']?.toString() ??
          inviterMap?['name']?.toString() ??
          'Inviter';
      final referee =
          item['invitee_name']?.toString() ??
          item['referee_name']?.toString() ??
          inviteeMap?['name']?.toString() ??
          'Referee';
      final status = item['status']?.toString() ?? 'converted';
      final rawPoints =
          item['points_awarded'] ?? item['gym_points'] ?? item['points'];
      final convertedDate = prettyDate(
        item['awarded_at'] ?? item['converted_at'] ?? item['created_at'],
      );
      final subtitle = <String>[
        if (rawPoints != null) '$rawPoints pts awarded',
        'Converted $convertedDate',
      ].join(' · ');

      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: PremiumCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$inviter -> $referee',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              StatusBadge(label: status),
            ],
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _ledgerContent(BuildContext context) {
    return [
      PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gym Points Ledger',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ledgerSearchController,
                    decoration: InputDecoration(
                      labelText: 'Search member, source, or reason',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _ledgerSearch.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              onPressed: () {
                                _ledgerSearchController.clear();
                                setState(() {
                                  _ledgerSearch = '';
                                  _ledgerPage = 1;
                                });
                                _loadLedger();
                              },
                              icon: const Icon(Icons.clear_rounded),
                            )
                          : null,
                    ),
                    onSubmitted: (value) {
                      setState(() {
                        _ledgerSearch = value.trim();
                        _ledgerPage = 1;
                      });
                      _loadLedger();
                    },
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                OutlinedButton(
                  onPressed: _ledgerLoading
                      ? null
                      : () {
                          setState(() {
                            _ledgerSearch = _ledgerSearchController.text.trim();
                            _ledgerPage = 1;
                          });
                          _loadLedger();
                        },
                  child: const Text('Search'),
                ),
              ],
            ),
            if (_ledgerLoading) ...[
              const SizedBox(height: AppSpacing.xs),
              const LinearProgressIndicator(minHeight: 2),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      if (_ledger.isEmpty)
        const EmptyState(
          title: 'No ledger events found',
          message: 'All gym point credits and reversals are logged here.',
          icon: Icons.receipt_long_rounded,
        )
      else
        ..._ledger.map((entry) {
          final rawPts = entry['gym_points'] ?? entry['points'] ?? 0;
          final pts = rawPts is num
              ? rawPts.toInt()
              : int.tryParse(rawPts.toString()) ?? 0;
          final sign = pts >= 0 ? '+' : '';
          final sourceType = (entry['type'] ??
                  entry['source_type'] ??
                  entry['event_type'] ??
                  'reward')
              .toString()
              .replaceAll('_', ' ');
          final memberMap = entry['member'] as Map?;
          final actorMap = entry['actor'] as Map?;
          final memberName =
              entry['member_name']?.toString() ??
              memberMap?['name']?.toString() ??
              'Member';
          final actorName =
              entry['actor_name']?.toString() ??
              entry['awarded_by_name']?.toString() ??
              actorMap?['name']?.toString();
          final isReversed =
              entry['reversed'] == true ||
              entry['is_reversed'] == true ||
              entry['reversed_at'] != null;
          final timestamp = prettyDateTime(
            entry['earned_at'] ??
                entry['created_at'] ??
                entry['occurred_at'] ??
                entry['local_date'],
          );

          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: PremiumCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          memberName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            _title(sourceType),
                            if (actorName != null && actorName.isNotEmpty)
                              'By $actorName',
                            timestamp,
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if ((entry['description']?.toString() ?? '')
                            .trim()
                            .isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            entry['description'].toString(),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$sign$pts pts',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: pts >= 0
                                  ? AppColors.success
                                  : AppColors.error,
                            ),
                      ),
                      if (isReversed) ...[
                        const SizedBox(height: 4),
                        const StatusBadge(
                          label: 'Reversed',
                          color: AppColors.error,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      if (_lastLedgerPage > 1)
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            OutlinedButton(
              onPressed: _ledgerPage > 1 && !_ledgerLoading
                  ? () {
                      setState(() => _ledgerPage--);
                      _loadLedger();
                    }
                  : null,
              child: const Text('Previous'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: Text('$_ledgerPage / $_lastLedgerPage'),
            ),
            OutlinedButton(
              onPressed: _ledgerPage < _lastLedgerPage && !_ledgerLoading
                  ? () {
                      setState(() => _ledgerPage++);
                      _loadLedger();
                    }
                  : null,
              child: const Text('Next'),
            ),
          ],
        ),
    ];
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
