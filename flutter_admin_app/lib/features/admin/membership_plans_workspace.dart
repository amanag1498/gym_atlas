import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'team_roster_summary.dart';

Map<String, dynamic> _planMap(Object? value) =>
    Map<String, dynamic>.from(value as Map? ?? const {});

int? _planInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

double _planDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

String? _planText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

bool _planBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = value?.toString().trim().toLowerCase() ?? '';
  return text == 'true' || text == '1' || text == 'yes';
}

bool _isPlanPermissionDenied(Object? error) {
  final text = error?.toString().toLowerCase() ?? '';
  return text.contains('403') ||
      text.contains('forbidden') ||
      text.contains('unauthorized');
}

String _formatPlanPrice(Object? raw, {bool freeAsLabel = false}) {
  final value = _planDouble(raw);
  if (freeAsLabel && value <= 0) {
    return 'Free';
  }
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: 'Rs ',
    decimalDigits: value == value.truncateToDouble() ? 0 : 2,
  ).format(value);
}

int _billingPeriodMultiplier(String period) {
  return switch (period) {
    'day' => 1,
    'week' => 7,
    'month' => 30,
    'quarter' => 90,
    'year' => 365,
    _ => 1,
  };
}

String _billingCadenceLabel(Map<String, dynamic> plan) {
  final billingType =
      (plan['billing_type']?.toString() ?? 'paid').trim().toLowerCase();
  final period =
      (plan['billing_period']?.toString() ?? 'month').trim().toLowerCase();
  final count = (_planInt(plan['billing_interval_count']) ?? 1).clamp(1, 24);
  final days = _planInt(plan['duration_days']) ?? 0;

  if (period == 'custom') {
    final base = days > 0 ? '$days-day custom' : 'Custom cycle';
    return billingType == 'free' ? '$base (Free)' : base;
  }

  final unit = switch (period) {
    'day' => count == 1 ? 'Daily' : 'Every $count days',
    'week' => count == 1 ? 'Weekly' : 'Every $count weeks',
    'month' => count == 1 ? 'Monthly' : 'Every $count months',
    'quarter' => count == 1 ? 'Quarterly' : 'Every $count quarters',
    'year' => count == 1 ? 'Yearly' : 'Every $count years',
    _ => 'Standard',
  };

  return billingType == 'free' ? '$unit · Free tier' : unit;
}

String _planBranchLabel(
  Map<String, dynamic> plan,
  List<Map<String, dynamic>> branches,
) {
  final branchMap = _planMap(plan['branch']);
  final directName = _planText(branchMap['name']);
  if (directName != null) return directName;

  final branchId = _planInt(plan['branch_id']) ?? _planInt(branchMap['id']);
  if (branchId == null) return 'Gym-wide';

  for (final branch in branches) {
    if (_planInt(branch['id']) == branchId) {
      return _planText(branch['name']) ?? 'Branch #$branchId';
    }
  }
  return 'Branch #$branchId';
}

enum _PlanStageTab { all, active, inactive }

enum _PlanCardAction { details, edit, toggleStatus }

enum _PlanPtFilter { all, included, standard }

class GymMembershipPlansWorkspace extends StatefulWidget {
  const GymMembershipPlansWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<GymMembershipPlansWorkspace> createState() =>
      _GymMembershipPlansWorkspaceState();
}

class _GymMembershipPlansWorkspaceState
    extends State<GymMembershipPlansWorkspace> {
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _plans = const [];
  List<Map<String, dynamic>> _branches = const [];
  Map<String, dynamic> _gymProfile = const {};

  bool _loading = true;
  String? _error;
  bool _permissionDenied = false;
  bool _busy = false;

  _PlanStageTab _selectedTab = _PlanStageTab.all;

  /// `null` = All scopes, `-1` = Gym-wide plans, `> 0` = specific branch ID.
  int? _branchScopeFilter;
  String _billingTypeFilter = '';
  _PlanPtFilter _ptFilter = _PlanPtFilter.all;

  bool get _canManagePlans =>
      widget.appUser.hasAnyPermission(const ['membership_plan.manage']);

  int get _activeFilterCount =>
      (_branchScopeFilter != null ? 1 : 0) +
      (_billingTypeFilter.isNotEmpty ? 1 : 0) +
      (_ptFilter != _PlanPtFilter.all ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _loadWorkspace();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadWorkspace() async {
    setState(() {
      _loading = true;
      _error = null;
      _permissionDenied = false;
    });

    try {
      final results = await Future.wait<Object?>([
        widget.repository.fetchCollection(
          '/gym/membership-plans',
          page: 1,
          perPage: 100,
        ),
        widget.repository
            .fetchCollection('/gym/branches', page: 1, perPage: 100)
            .catchError(
              (_) => PaginatedResponse<Map<String, dynamic>>(
                items: const [],
                currentPage: 1,
                lastPage: 1,
                total: 0,
              ),
            ),
        widget.repository.fetchGymProfile().catchError((_) => const <String, dynamic>{}),
      ]);

      if (!mounted) return;
      final plansResponse = results[0] as PaginatedResponse<Map<String, dynamic>>;
      final branchesResponse =
          results[1] as PaginatedResponse<Map<String, dynamic>>;
      final gymProfile = Map<String, dynamic>.from(
        results[2] as Map<String, dynamic>? ?? const {},
      );

      setState(() {
        _plans = plansResponse.items;
        _branches = branchesResponse.items;
        _gymProfile = gymProfile;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permissionDenied = _isPlanPermissionDenied(error);
        _error = userFacingError(error);
      });
    }
  }

  List<Map<String, dynamic>> _filteredPlans() {
    final query = _searchController.text.trim().toLowerCase();
    return _plans.where((plan) {
      final status = (plan['status']?.toString() ?? 'active').toLowerCase();
      switch (_selectedTab) {
        case _PlanStageTab.all:
          break;
        case _PlanStageTab.active:
          if (status != 'active') return false;
        case _PlanStageTab.inactive:
          if (status != 'inactive') return false;
      }

      final branchMap = _planMap(plan['branch']);
      final branchId = _planInt(plan['branch_id']) ?? _planInt(branchMap['id']);
      if (_branchScopeFilter == -1 && branchId != null) {
        return false;
      }
      if ((_branchScopeFilter ?? 0) > 0 && branchId != _branchScopeFilter) {
        return false;
      }

      if (_billingTypeFilter.isNotEmpty) {
        final billingType =
            (plan['billing_type']?.toString() ?? 'paid').toLowerCase();
        if (billingType != _billingTypeFilter) return false;
      }

      final ptIncluded = _planBool(plan['pt_included']);
      switch (_ptFilter) {
        case _PlanPtFilter.all:
          break;
        case _PlanPtFilter.included:
          if (!ptIncluded) return false;
        case _PlanPtFilter.standard:
          if (ptIncluded) return false;
      }

      if (query.isNotEmpty) {
        final branchLabel = _planBranchLabel(plan, _branches);
        final cadenceLabel = _billingCadenceLabel(plan);
        final haystack = [
          _planText(plan['name']),
          _planText(plan['description']),
          _planText(plan['code']),
          branchLabel,
          cadenceLabel,
          _planBool(plan['pt_included']) ? 'pt personal training' : null,
        ].whereType<String>().join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }

      return true;
    }).toList();
  }

  void _clearSearchAndFilters() {
    _searchController.clear();
    setState(() {
      _branchScopeFilter = null;
      _billingTypeFilter = '';
      _ptFilter = _PlanPtFilter.all;
    });
  }

  Future<void> _openFilterSheet() async {
    var branchDraft = _branchScopeFilter;
    var billingDraft = _billingTypeFilter;
    var ptDraft = _ptFilter;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceSoft,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, updateSheet) {
          final theme = Theme.of(context).textTheme;
          final validBranches =
              _branches.where((b) => _planInt(b['id']) != null).toList();
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.viewInsetsOf(context).bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Plan filters',
                            style: theme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const AdminSheetCloseButton(),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: branchDraft ?? 0,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Branch scope',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 0,
                          child: Text('All branches & gym-wide'),
                        ),
                        const DropdownMenuItem(
                          value: -1,
                          child: Text('Gym-wide plans only'),
                        ),
                        for (final branch in validBranches)
                          DropdownMenuItem(
                            value: _planInt(branch['id'])!,
                            child: Text(
                              _planText(branch['name']) ?? 'Branch',
                            ),
                          ),
                      ],
                      onChanged: (value) => updateSheet(
                        () => branchDraft = value == 0 ? null : value,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('Billing type', style: theme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _FilterChoicePill(
                          label: 'All billing',
                          selected: billingDraft.isEmpty,
                          onTap: () => updateSheet(() => billingDraft = ''),
                        ),
                        _FilterChoicePill(
                          label: 'Paid',
                          selected: billingDraft == 'paid',
                          onTap: () => updateSheet(() => billingDraft = 'paid'),
                        ),
                        _FilterChoicePill(
                          label: 'Free tier',
                          selected: billingDraft == 'free',
                          onTap: () => updateSheet(() => billingDraft = 'free'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Personal training', style: theme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _FilterChoicePill(
                          label: 'All plans',
                          selected: ptDraft == _PlanPtFilter.all,
                          onTap: () =>
                              updateSheet(() => ptDraft = _PlanPtFilter.all),
                        ),
                        _FilterChoicePill(
                          label: 'PT included',
                          selected: ptDraft == _PlanPtFilter.included,
                          onTap: () => updateSheet(
                            () => ptDraft = _PlanPtFilter.included,
                          ),
                        ),
                        _FilterChoicePill(
                          label: 'Standard only',
                          selected: ptDraft == _PlanPtFilter.standard,
                          onTap: () => updateSheet(
                            () => ptDraft = _PlanPtFilter.standard,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 46),
                            ),
                            onPressed: () => Navigator.pop(sheetContext, false),
                            child: const Text('Clear filters'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GradientButton(
                            label: 'Apply filters',
                            icon: Icons.check_rounded,
                            expanded: true,
                            onPressed: () => Navigator.pop(sheetContext, true),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (!mounted || applied == null) return;
    setState(() {
      if (applied) {
        _branchScopeFilter = branchDraft;
        _billingTypeFilter = billingDraft;
        _ptFilter = ptDraft;
      } else {
        _branchScopeFilter = null;
        _billingTypeFilter = '';
        _ptFilter = _PlanPtFilter.all;
      }
    });
  }

  Future<void> _openCreatePlan() async {
    if (!_canManagePlans || _busy) return;
    final saved = await showMembershipPlanFormSheet(
      context,
      appUser: widget.appUser,
      repository: widget.repository,
      branches: _branches,
      gymProfile: _gymProfile,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Membership plan created.')),
        );
      await _loadWorkspace();
    }
  }

  Future<void> _openEditPlan(Map<String, dynamic> plan) async {
    if (!_canManagePlans || _busy) return;
    final saved = await showMembershipPlanFormSheet(
      context,
      appUser: widget.appUser,
      repository: widget.repository,
      branches: _branches,
      gymProfile: _gymProfile,
      prefill: plan,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Membership plan updated.')),
        );
      await _loadWorkspace();
    }
  }

  Future<void> _openPlanDetails(Map<String, dynamic> plan) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _MembershipPlanDetailSheet(
        plan: plan,
        branches: _branches,
        canManage: _canManagePlans,
        onEdit: () async {
          Navigator.of(context).pop();
          await _openEditPlan(plan);
        },
        onToggleStatus: () async {
          Navigator.of(context).pop();
          await _confirmTogglePlanStatus(plan);
        },
      ),
    );
  }

  Future<void> _confirmTogglePlanStatus(Map<String, dynamic> plan) async {
    if (!_canManagePlans || _busy) return;
    final planId = _planInt(plan['id']);
    if (planId == null) return;

    final status = (plan['status']?.toString() ?? 'active').toLowerCase();
    final isActive = status == 'active';
    final planName = _planText(plan['name']) ?? 'this plan';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ConfirmationDialog(
        title: isActive ? 'Deactivate plan?' : 'Activate plan?',
        message: isActive
            ? 'Deactivating "$planName" pauses new enrollments while keeping existing member subscriptions intact.'
            : 'Activating "$planName" makes it selectable again for new member enrollments.',
        confirmLabel: isActive ? 'Deactivate' : 'Activate',
        isDestructive: isActive,
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      if (isActive) {
        await widget.repository.deactivateMembershipPlan(planId);
      } else {
        await widget.repository.activateMembershipPlan(planId);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isActive ? 'Plan deactivated.' : 'Plan activated.',
            ),
          ),
        );
      await _loadWorkspace();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(userFacingError(error))));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Widget _buildOverview(BuildContext context, int filteredCount) {
    final theme = Theme.of(context).textTheme;
    final waiting = _loading && _plans.isEmpty;

    final totalCount = waiting ? null : _plans.length;
    final activeCount = waiting
        ? null
        : _plans
              .where(
                (p) =>
                    (p['status']?.toString() ?? 'active').toLowerCase() ==
                    'active',
              )
              .length;
    final enrollmentCount = waiting
        ? null
        : _plans.fold<int>(
            0,
            (sum, p) => sum + (_planInt(p['active_subscriptions_count']) ?? 0),
          );

    final sectionTitle = switch (_selectedTab) {
      _PlanStageTab.all => 'Plan catalog',
      _PlanStageTab.active => 'Active plans',
      _PlanStageTab.inactive => 'Inactive plans',
    };

    final hasQueryOrFilter =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;
    final countSubtitle = waiting
        ? 'Syncing plans…'
        : hasQueryOrFilter
        ? '$filteredCount matching of ${_plans.length} plans'
        : '${_plans.length} total plans';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TeamRosterSummary(
          metrics: {
            'Total plans': totalCount,
            'Active': activeCount,
            'Enrollments': enrollmentCount,
          },
        ),
        const Divider(height: 1, color: AppColors.stroke),
        if (_canManagePlans) ...[
          const SizedBox(height: 12),
          GradientButton(
            label: 'Create plan',
            icon: Icons.add_rounded,
            expanded: true,
            onPressed: _busy ? null : _openCreatePlan,
          ),
        ],
        const SizedBox(height: 12),
        AtlasPillTabBar(
          surface: AppColors.surfaceOverlay,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            _buildStageTab(
              _PlanStageTab.all,
              'All',
              Icons.layers_rounded,
            ),
            _buildStageTab(
              _PlanStageTab.active,
              'Active',
              Icons.check_circle_outline_rounded,
            ),
            _buildStageTab(
              _PlanStageTab.inactive,
              'Inactive',
              Icons.pause_circle_outline_rounded,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(sectionTitle, style: theme.titleLarge),
                  const SizedBox(height: 2),
                  Text(countSubtitle, style: theme.bodySmall),
                ],
              ),
            ),
            if (hasQueryOrFilter)
              TextButton(
                onPressed: _clearSearchAndFilters,
                child: const Text('Reset'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search plans, branch, cycle…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            AdminHeaderActionButton(
              icon: Icons.tune_rounded,
              tooltip: 'Filter plans',
              count: _activeFilterCount,
              onTap: _openFilterSheet,
            ),
          ],
        ),
      ],
    );
  }

  AtlasPillTab _buildStageTab(
    _PlanStageTab tab,
    String label,
    IconData icon,
  ) {
    return AtlasPillTab(
      label: label,
      icon: icon,
      active: _selectedTab == tab,
      activeColor: AppColors.primary,
      activeBorderColor: AppColors.primaryBright,
      inactiveColor: AppColors.textSecondary,
      compact: true,
      onTap: () => setState(() => _selectedTab = tab),
    );
  }

  Widget _buildPlanCard(BuildContext context, Map<String, dynamic> plan) {
    final theme = Theme.of(context).textTheme;
    final status = (plan['status']?.toString() ?? 'active').toLowerCase();
    final isActive = status == 'active';
    final billingType =
        (plan['billing_type']?.toString() ?? 'paid').toLowerCase();
    final isFree = billingType == 'free';
    final ptIncluded = _planBool(plan['pt_included']);
    final durationDays = _planInt(plan['duration_days']) ?? 0;
    final subscriptionsCount =
        _planInt(plan['active_subscriptions_count']) ?? 0;
    final joiningFee = _planDouble(plan['joining_fee']);
    final branchLabel = _planBranchLabel(plan, _branches);
    final cadenceLabel = _billingCadenceLabel(plan);
    final description = _planText(plan['description']);

    final priceDisplay =
        isFree ? 'Free' : _formatPlanPrice(plan['plan_price']);
    final durationDisplay = durationDays > 0 ? '$durationDays d' : '--';

    return AttendanceEntryCard(
      icon: ptIncluded
          ? Icons.workspace_premium_rounded
          : Icons.card_membership_rounded,
      title: _planText(plan['name']) ?? 'Untitled plan',
      subtitle: '$branchLabel · $cadenceLabel',
      badge: StatusBadge(label: isActive ? 'Active' : 'Inactive'),
      onTap: () => _openPlanDetails(plan),
      trailing: PopupMenuButton<_PlanCardAction>(
        tooltip: 'Plan actions',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(
          Icons.more_horiz_rounded,
          color: AppColors.textSecondary,
        ),
        onSelected: (action) {
          switch (action) {
            case _PlanCardAction.details:
              _openPlanDetails(plan);
            case _PlanCardAction.edit:
              _openEditPlan(plan);
            case _PlanCardAction.toggleStatus:
              _confirmTogglePlanStatus(plan);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: _PlanCardAction.details,
            child: Row(
              children: [
                Icon(Icons.visibility_outlined, size: 18),
                SizedBox(width: 10),
                Text('View details'),
              ],
            ),
          ),
          if (_canManagePlans)
            const PopupMenuItem(
              value: _PlanCardAction.edit,
              child: Row(
                children: [
                  Icon(Icons.edit_outlined, size: 18),
                  SizedBox(width: 10),
                  Text('Edit plan'),
                ],
              ),
            ),
          if (_canManagePlans)
            PopupMenuItem(
              value: _PlanCardAction.toggleStatus,
              child: Row(
                children: [
                  Icon(
                    isActive
                        ? Icons.pause_circle_outline_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 18,
                    color: isActive ? AppColors.error : AppColors.success,
                  ),
                  const SizedBox(width: 10),
                  Text(isActive ? 'Deactivate' : 'Activate'),
                ],
              ),
            ),
        ],
      ),
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.stroke.withValues(alpha: 0.7),
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _PlanCardMetric(label: 'Price', value: priceDisplay),
                  ),
                  const VerticalDivider(
                    width: 16,
                    thickness: 1,
                    color: AppColors.stroke,
                  ),
                  Expanded(
                    child: _PlanCardMetric(
                      label: 'Duration',
                      value: durationDisplay,
                    ),
                  ),
                  const VerticalDivider(
                    width: 16,
                    thickness: 1,
                    color: AppColors.stroke,
                  ),
                  Expanded(
                    child: _PlanCardMetric(
                      label: 'Members',
                      value: '$subscriptionsCount',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _PlanTagPill(
                icon: isFree
                    ? Icons.card_giftcard_rounded
                    : Icons.payments_outlined,
                label: isFree ? 'Free tier' : 'Paid plan',
                highlighted: false,
              ),
              if (ptIncluded)
                const _PlanTagPill(
                  icon: Icons.fitness_center_rounded,
                  label: 'PT included',
                  highlighted: true,
                ),
              if (!isFree && joiningFee > 0)
                _PlanTagPill(
                  icon: Icons.receipt_long_outlined,
                  label: 'Joining ${_formatPlanPrice(joiningFee)}',
                  highlighted: false,
                ),
            ],
          ),
          if (description != null) ...[
            const SizedBox(height: 8),
            Text(
              description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredPlans = _filteredPlans();
    final hasActiveFilters =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: RefreshIndicator(
        onRefresh: _loadWorkspace,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: _buildOverview(context, filteredPlans.length),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 14)),
            if (_loading && _plans.isEmpty)
              const SliverToBoxAdapter(
                child: LoadingState(label: 'Loading membership plans…'),
              )
            else if (_permissionDenied)
              const SliverToBoxAdapter(
                child: EmptyState(
                  title: 'Membership plans restricted',
                  message:
                      'Your current role does not have permission to view gym membership plans.',
                  icon: Icons.lock_outline_rounded,
                ),
              )
            else if (_error != null && _plans.isEmpty)
              SliverToBoxAdapter(
                child: ErrorState(
                  message: _error!,
                  onRetry: _loadWorkspace,
                ),
              )
            else if (filteredPlans.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  title: hasActiveFilters
                      ? 'No membership plans match'
                      : 'No membership plans yet',
                  message: hasActiveFilters
                      ? 'Try adjusting the search text, tab, or filter selections.'
                      : 'Create your first gym membership plan to start enrolling members.',
                  icon: Icons.card_membership_rounded,
                  action: hasActiveFilters
                      ? OutlinedButton(
                          onPressed: _clearSearchAndFilters,
                          child: const Text('Clear filters'),
                        )
                      : (_canManagePlans
                            ? GradientButton(
                                label: 'Create plan',
                                icon: Icons.add_rounded,
                                onPressed: _openCreatePlan,
                              )
                            : null),
                ),
              )
            else
              SliverList.builder(
                itemCount: filteredPlans.length,
                itemBuilder: (context, index) => Padding(
                  padding: EdgeInsets.only(
                    bottom: index == filteredPlans.length - 1 ? 28 : 12,
                  ),
                  child: _buildPlanCard(context, filteredPlans[index]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlanCardMetric extends StatelessWidget {
  const _PlanCardMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.bodySmall?.copyWith(
            color: AppColors.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.titleSmall?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _PlanTagPill extends StatelessWidget {
  const _PlanTagPill({
    required this.icon,
    required this.label,
    required this.highlighted,
  });

  final IconData icon;
  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final fg = highlighted ? AppColors.primary : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: highlighted
            ? AppColors.primary.withValues(alpha: 0.10)
            : AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: highlighted
              ? AppColors.primary.withValues(alpha: 0.24)
              : AppColors.stroke,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.labelSmall?.copyWith(
              color: highlighted ? AppColors.primary : AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChoicePill extends StatelessWidget {
  const _FilterChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.10)
              : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.stroke,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 16,
              color: selected ? AppColors.primary : AppColors.textMuted,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.labelLarge?.copyWith(
                color: selected ? AppColors.primary : AppColors.textPrimary,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MembershipPlanDetailSheet extends StatelessWidget {
  const _MembershipPlanDetailSheet({
    required this.plan,
    required this.branches,
    required this.canManage,
    required this.onEdit,
    required this.onToggleStatus,
  });

  final Map<String, dynamic> plan;
  final List<Map<String, dynamic>> branches;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final status = (plan['status']?.toString() ?? 'active').toLowerCase();
    final isActive = status == 'active';
    final billingType =
        (plan['billing_type']?.toString() ?? 'paid').toLowerCase();
    final isFree = billingType == 'free';
    final ptIncluded = _planBool(plan['pt_included']);
    final durationDays = _planInt(plan['duration_days']) ?? 0;
    final intervalCount = _planInt(plan['billing_interval_count']) ?? 1;
    final period =
        (plan['billing_period']?.toString() ?? 'month').trim().toLowerCase();
    final enrollments = _planInt(plan['active_subscriptions_count']) ?? 0;
    final branchLabel = _planBranchLabel(plan, branches);
    final cadenceLabel = _billingCadenceLabel(plan);
    final description = _planText(plan['description']);
    final planCode = _planText(plan['code']);

    return AttendanceSheetFrame(
      title: 'Plan details',
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.stroke),
                  ),
                  child: Row(
                    children: [
                      AttendanceEntryIcon(
                        icon: ptIncluded
                            ? Icons.workspace_premium_rounded
                            : Icons.card_membership_rounded,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _planText(plan['name']) ?? 'Untitled plan',
                              style: theme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '$branchLabel · $cadenceLabel',
                              style: theme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusBadge(label: isActive ? 'Active' : 'Inactive'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _DetailMetricTile(
                        label: 'Plan price',
                        value: isFree
                            ? 'Free'
                            : _formatPlanPrice(plan['plan_price']),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DetailMetricTile(
                        label: 'Joining fee',
                        value: isFree
                            ? 'Rs 0'
                            : _formatPlanPrice(plan['joining_fee']),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _DetailMetricTile(
                        label: 'Duration',
                        value: durationDays > 0 ? '$durationDays days' : '--',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DetailMetricTile(
                        label: 'Active members',
                        value: '$enrollments',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text('Plan configuration', style: theme.titleMedium),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.stroke),
                  ),
                  child: Column(
                    children: [
                      _DetailInfoRow(label: 'Branch scope', value: branchLabel),
                      const Divider(height: 18, color: AppColors.stroke),
                      _DetailInfoRow(
                        label: 'Billing type',
                        value: isFree ? 'Free tier' : 'Paid subscription',
                      ),
                      const Divider(height: 18, color: AppColors.stroke),
                      _DetailInfoRow(
                        label: 'Billing period',
                        value:
                            '$intervalCount × ${period.isEmpty ? 'custom' : period}',
                      ),
                      const Divider(height: 18, color: AppColors.stroke),
                      _DetailInfoRow(
                        label: 'Personal training',
                        value: ptIncluded ? 'Included' : 'Not included',
                      ),
                      if (planCode != null) ...[
                        const Divider(height: 18, color: AppColors.stroke),
                        _DetailInfoRow(label: 'Plan code', value: planCode),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text('Description', style: theme.titleMedium),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.stroke),
                  ),
                  child: Text(
                    description ?? 'No plan description added yet.',
                    style: theme.bodyMedium?.copyWith(
                      color: description == null
                          ? AppColors.textMuted
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (canManage) ...[
            const Divider(height: 1, color: AppColors.stroke),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        foregroundColor:
                            isActive ? AppColors.error : AppColors.success,
                      ),
                      onPressed: onToggleStatus,
                      child: Text(isActive ? 'Deactivate' : 'Activate'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Edit plan',
                      icon: Icons.edit_outlined,
                      expanded: true,
                      onPressed: onEdit,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailMetricTile extends StatelessWidget {
  const _DetailMetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.bodySmall?.copyWith(
              color: AppColors.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  const _DetailInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.bodyMedium?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

Future<bool?> showMembershipPlanFormSheet(
  BuildContext context, {
  required AppUser appUser,
  required AdminRepository repository,
  List<Map<String, dynamic>>? branches,
  Map<String, dynamic> gymProfile = const {},
  Map<String, dynamic> prefill = const {},
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) => _MembershipPlanFormSheet(
    appUser: appUser,
    repository: repository,
    initialBranches: branches,
    initialGymProfile: gymProfile,
    prefill: prefill,
  ),
);

class _MembershipPlanFormSheet extends StatefulWidget {
  const _MembershipPlanFormSheet({
    required this.appUser,
    required this.repository,
    required this.initialBranches,
    required this.initialGymProfile,
    required this.prefill,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final List<Map<String, dynamic>>? initialBranches;
  final Map<String, dynamic> initialGymProfile;
  final Map<String, dynamic> prefill;

  @override
  State<_MembershipPlanFormSheet> createState() =>
      _MembershipPlanFormSheetState();
}

class _MembershipPlanFormSheetState extends State<_MembershipPlanFormSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _intervalCountController;
  late final TextEditingController _durationDaysController;
  late final TextEditingController _priceController;
  late final TextEditingController _joiningFeeController;

  List<Map<String, dynamic>> _branches = const [];
  Map<String, dynamic> _gymProfile = const {};

  late String _billingType;
  late String _billingPeriod;
  late bool _ptIncluded;
  late String _status;
  int? _selectedBranchId;

  bool _loadingOptions = true;
  String? _optionsError;
  bool _saving = false;
  String? _submitError;

  bool get _isEditing => _planInt(widget.prefill['id']) != null;

  bool get _canCreateGymWidePlan => const [
    'gym_owner',
    'platform_admin',
  ].contains(widget.appUser.activeRole);

  @override
  void initState() {
    super.initState();

    final prefill = widget.prefill;
    final rawBillingType =
        (prefill['billing_type']?.toString() ?? 'paid').trim().toLowerCase();
    _billingType = rawBillingType == 'free' ? 'free' : 'paid';

    final rawPeriod =
        (prefill['billing_period']?.toString() ?? 'month').trim().toLowerCase();
    _billingPeriod = const [
      'day',
      'week',
      'month',
      'quarter',
      'year',
      'custom',
    ].contains(rawPeriod)
        ? rawPeriod
        : 'month';

    _ptIncluded = _planBool(prefill['pt_included']);
    final rawStatus =
        (prefill['status']?.toString() ?? 'active').trim().toLowerCase();
    _status = rawStatus == 'inactive' ? 'inactive' : 'active';

    final intervalCount =
        (_planInt(prefill['billing_interval_count']) ?? 1).clamp(1, 24);
    final prefillDuration = _planInt(prefill['duration_days']);
    final initialDuration = prefillDuration != null && prefillDuration > 0
        ? prefillDuration
        : (_billingPeriod == 'custom'
              ? 45
              : _billingPeriodMultiplier(_billingPeriod) * intervalCount);

    _nameController = TextEditingController(
      text: prefill['name']?.toString() ?? '',
    );
    _descriptionController = TextEditingController(
      text: prefill['description']?.toString() ?? '',
    );
    _intervalCountController = TextEditingController(text: '$intervalCount');
    _durationDaysController = TextEditingController(text: '$initialDuration');

    final prefillPrice = _planDouble(prefill['plan_price']);
    _priceController = TextEditingController(
      text: prefillPrice > 0 ? _formatNumericInput(prefillPrice) : '',
    );
    final prefillJoiningFee = _planDouble(prefill['joining_fee']);
    _joiningFeeController = TextEditingController(
      text: prefillJoiningFee > 0 ? _formatNumericInput(prefillJoiningFee) : '0',
    );

    final prefillBranchMap = _planMap(prefill['branch']);
    _selectedBranchId =
        _planInt(prefill['branch_id']) ??
        _planInt(prefillBranchMap['id']) ??
        (_isEditing
            ? null
            : (_canCreateGymWidePlan ? null : widget.repository.activeBranchId));

    _gymProfile = widget.initialGymProfile;
    if (widget.initialBranches != null) {
      _branches = widget.initialBranches!;
      _loadingOptions = false;
      _ensureDefaultBranch();
    } else {
      _loadOptions();
    }
  }

  String _formatNumericInput(double value) {
    if (value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  void _ensureDefaultBranch() {
    if (!_canCreateGymWidePlan && _selectedBranchId == null) {
      for (final branch in _branches) {
        final id = _planInt(branch['id']);
        if (id != null) {
          _selectedBranchId = id;
          break;
        }
      }
    }
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _optionsError = null;
    });
    try {
      final results = await Future.wait<Object?>([
        widget.repository.fetchCollection('/gym/branches', page: 1, perPage: 100),
        if (_gymProfile.isEmpty)
          widget.repository
              .fetchGymProfile()
              .catchError((_) => const <String, dynamic>{})
        else
          Future<Map<String, dynamic>>.value(_gymProfile),
      ]);
      if (!mounted) return;
      final branchesResp =
          results[0] as PaginatedResponse<Map<String, dynamic>>;
      setState(() {
        _branches = branchesResp.items;
        _gymProfile = Map<String, dynamic>.from(
          results[1] as Map<String, dynamic>? ?? const {},
        );
        _loadingOptions = false;
        _ensureDefaultBranch();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingOptions = false;
        _optionsError = userFacingError(error);
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _intervalCountController.dispose();
    _durationDaysController.dispose();
    _priceController.dispose();
    _joiningFeeController.dispose();
    super.dispose();
  }

  void _syncDurationFromBilling() {
    if (_billingPeriod == 'custom') return;
    final count = (int.tryParse(_intervalCountController.text.trim()) ?? 1)
        .clamp(1, 24);
    final duration = _billingPeriodMultiplier(_billingPeriod) * count;
    _durationDaysController.text = '$duration';
  }

  int? _resolveGymId() {
    final fromPrefill = _planInt(widget.prefill['gym_id']);
    if (fromPrefill != null) return fromPrefill;

    final fromProfile = _planInt(_gymProfile['id']);
    if (fromProfile != null) return fromProfile;

    for (final gym in widget.appUser.gyms) {
      final id = _planInt(gym['id']);
      if (id != null) return id;
    }

    for (final branch in _branches) {
      if (_selectedBranchId == null ||
          _planInt(branch['id']) == _selectedBranchId) {
        final id = _planInt(branch['gym_id']);
        if (id != null) return id;
      }
    }
    return null;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _submitError = null);

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    if (!_canCreateGymWidePlan && _selectedBranchId == null) {
      setState(() => _submitError = 'Select a branch for this membership plan.');
      return;
    }

    final gymId = _resolveGymId();
    if (gymId == null) {
      setState(
        () => _submitError = 'Unable to resolve active gym workspace ID.',
      );
      return;
    }

    final intervalCount =
        (int.tryParse(_intervalCountController.text.trim()) ?? 1).clamp(1, 24);
    final durationDays = int.tryParse(_durationDaysController.text.trim()) ?? 0;
    final planPrice = _billingType == 'free'
        ? 0
        : (num.tryParse(_priceController.text.trim()) ?? 0);
    final joiningFee = _billingType == 'free'
        ? 0
        : (num.tryParse(_joiningFeeController.text.trim()) ?? 0);

    final payload = <String, dynamic>{
      'gym_id': gymId,
      'branch_id': _selectedBranchId,
      'name': _nameController.text.trim(),
      'billing_type': _billingType,
      'billing_period': _billingPeriod,
      'billing_interval_count': intervalCount,
      'duration_days': durationDays,
      'plan_price': planPrice,
      'joining_fee': joiningFee,
      'pt_included': _ptIncluded,
      'description': _descriptionController.text.trim(),
      'status': _status,
    };

    setState(() => _saving = true);
    try {
      final existingId = _planInt(widget.prefill['id']);
      if (existingId != null) {
        await widget.repository.updateMembershipPlan(existingId, payload);
      } else {
        await widget.repository.createMembershipPlan(payload);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = userFacingError(error);
      });
    }
  }

  Widget _buildIdentitySection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Plan identity', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          'Give members a recognizable plan title and summary.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _nameController,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Plan name',
            hintText: 'e.g., Quarterly Transformation',
            prefixIcon: Icon(Icons.card_membership_rounded),
          ),
          validator: (value) {
            if ((value ?? '').trim().isEmpty) {
              return 'Plan name is required';
            }
            return null;
          },
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _descriptionController,
          enabled: !_saving,
          minLines: 2,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Description (optional)',
            hintText: 'Perks, access hours, locker or coaching benefits',
            prefixIcon: Icon(Icons.notes_rounded),
          ),
        ),
      ],
    );
  }

  Widget _buildBranchSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final validBranches =
        _branches.where((b) => _planInt(b['id']) != null).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Branch scope', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          _canCreateGymWidePlan
              ? 'Publish across all branches or scope to a single branch.'
              : 'Select the branch where this plan is offered.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (_loadingOptions && validBranches.isEmpty)
          const LoadingState(label: 'Loading branches…')
        else if (_optionsError != null)
          ErrorState(message: _optionsError!, onRetry: _loadOptions)
        else if (validBranches.isEmpty && !_canCreateGymWidePlan)
          Text(
            'No branches configured yet for this gym.',
            style: theme.bodySmall,
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_canCreateGymWidePlan)
                _SheetChoicePill(
                  label: 'Gym-wide plan',
                  icon: Icons.apartment_rounded,
                  selected: _selectedBranchId == null,
                  enabled: !_saving,
                  onTap: () => setState(() => _selectedBranchId = null),
                ),
              for (final branch in validBranches)
                () {
                  final id = _planInt(branch['id'])!;
                  return _SheetChoicePill(
                    label: _planText(branch['name']) ?? 'Branch',
                    icon: Icons.storefront_outlined,
                    selected: _selectedBranchId == id,
                    enabled: !_saving,
                    onTap: () => setState(() => _selectedBranchId = id),
                  );
                }(),
            ],
          ),
      ],
    );
  }

  Widget _buildBillingSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    const periodOptions = <(String value, String label, IconData icon)>[
      ('month', 'Monthly', Icons.calendar_view_month_rounded),
      ('quarter', 'Quarterly', Icons.date_range_rounded),
      ('year', 'Yearly', Icons.event_repeat_rounded),
      ('week', 'Weekly', Icons.calendar_view_week_rounded),
      ('day', 'Daily', Icons.today_rounded),
      ('custom', 'Custom', Icons.tune_rounded),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Billing & cycle', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          'Configure pricing tier, renewal cadence, and validity days.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        AtlasPillTabBar(
          surface: AppColors.surfaceSoft,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            AtlasPillTab(
              label: 'Paid plan',
              icon: Icons.payments_outlined,
              active: _billingType == 'paid',
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () {
                if (!_saving) setState(() => _billingType = 'paid');
              },
            ),
            AtlasPillTab(
              label: 'Free tier',
              icon: Icons.card_giftcard_rounded,
              active: _billingType == 'free',
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () {
                if (!_saving) setState(() => _billingType = 'free');
              },
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text('Billing cadence', style: theme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in periodOptions)
              _SheetChoicePill(
                label: option.$2,
                icon: option.$3,
                selected: _billingPeriod == option.$1,
                enabled: !_saving,
                onTap: () => setState(() {
                  _billingPeriod = option.$1;
                  _syncDurationFromBilling();
                }),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: _intervalCountController,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                onChanged: (_) => _syncDurationFromBilling(),
                decoration: const InputDecoration(
                  labelText: 'Interval count',
                  hintText: '1',
                  prefixIcon: Icon(Icons.repeat_rounded),
                ),
                validator: (value) {
                  final parsed = int.tryParse((value ?? '').trim());
                  if (parsed == null || parsed < 1 || parsed > 24) {
                    return 'Enter 1 to 24';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _durationDaysController,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Duration (days)',
                  hintText: '30',
                  prefixIcon: Icon(Icons.timelapse_rounded),
                ),
                validator: (value) {
                  final parsed = int.tryParse((value ?? '').trim());
                  if (parsed == null || parsed < 1 || parsed > 1825) {
                    return 'Enter 1 to 1825';
                  }
                  return null;
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_billingType == 'paid')
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _priceController,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Plan price (Rs)',
                    hintText: '2499',
                    prefixIcon: Icon(Icons.currency_rupee_rounded),
                  ),
                  validator: (value) {
                    if (_billingType == 'free') return null;
                    final parsed = double.tryParse((value ?? '').trim());
                    if (parsed == null || parsed <= 0) {
                      return 'Enter price > 0';
                    }
                    return null;
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _joiningFeeController,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Joining fee (Rs)',
                    hintText: '0',
                    prefixIcon: Icon(Icons.receipt_long_outlined),
                  ),
                  validator: (value) {
                    if (_billingType == 'free') return null;
                    final raw = (value ?? '').trim();
                    if (raw.isEmpty) return null;
                    final parsed = double.tryParse(raw);
                    if (parsed == null || parsed < 0) {
                      return 'Must be >= 0';
                    }
                    return null;
                  },
                ),
              ),
            ],
          )
        else
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Free tier sets plan price and joining fee to Rs 0.',
                    style: theme.bodySmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPerksAndStatusSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    const statusOptions =
        <({String value, String title, String subtitle, IconData icon})>[
          (
            value: 'active',
            title: 'Active',
            subtitle: 'Immediately selectable for new member enrollments',
            icon: Icons.check_circle_outline_rounded,
          ),
          (
            value: 'inactive',
            title: 'Inactive',
            subtitle: 'Paused for new signups while keeping existing members',
            icon: Icons.pause_circle_outline_rounded,
          ),
        ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Training & availability', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          'Mark coaching access and catalog availability.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: _saving
              ? null
              : () => setState(() => _ptIncluded = !_ptIncluded),
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _ptIncluded
                  ? AppColors.primary.withValues(alpha: 0.07)
                  : AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _ptIncluded ? AppColors.primary : AppColors.stroke,
                width: _ptIncluded ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _ptIncluded
                        ? AppColors.primary.withValues(alpha: 0.14)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _ptIncluded
                          ? AppColors.primary.withValues(alpha: 0.24)
                          : AppColors.stroke,
                    ),
                  ),
                  child: Icon(
                    Icons.fitness_center_rounded,
                    size: 19,
                    color: _ptIncluded
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Personal training included',
                        style: theme.titleSmall?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Includes dedicated trainer sessions with this plan.',
                        style: theme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  _ptIncluded
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 22,
                  color:
                      _ptIncluded ? AppColors.primary : AppColors.strokeStrong,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < statusOptions.length; i++) ...[
          () {
            final option = statusOptions[i];
            final selected = _status == option.value;
            return InkWell(
              onTap: _saving
                  ? null
                  : () => setState(() => _status = option.value),
              borderRadius: BorderRadius.circular(16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.primary.withValues(alpha: 0.07)
                      : AppColors.surfaceSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected ? AppColors.primary : AppColors.stroke,
                    width: selected ? 1.4 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.primary.withValues(alpha: 0.14)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? AppColors.primary.withValues(alpha: 0.24)
                              : AppColors.stroke,
                        ),
                      ),
                      child: Icon(
                        option.icon,
                        size: 19,
                        color: selected
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            option.title,
                            style: theme.titleSmall?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(option.subtitle, style: theme.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color:
                          selected ? AppColors.primary : AppColors.strokeStrong,
                    ),
                  ],
                ),
              ),
            );
          }(),
          if (i < statusOptions.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final sheetTitle = _isEditing ? 'Edit plan' : 'Create plan';
    return PopScope(
      canPop: !_saving,
      child: AttendanceSheetFrame(
        title: sheetTitle,
        busy: _saving,
        child: Column(
          children: [
            Expanded(
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  children: [
                    _buildIdentitySection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildBranchSection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildBillingSection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildPerksAndStatusSection(context),
                    if (_submitError != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _submitError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: AppColors.stroke),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: GradientButton(
                label: _saving
                    ? 'Saving…'
                    : (_isEditing ? 'Save changes' : 'Create plan'),
                icon: _isEditing ? Icons.check_rounded : Icons.add_rounded,
                expanded: true,
                loading: _saving,
                onPressed: _saving || _loadingOptions || _optionsError != null
                    ? null
                    : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetChoicePill extends StatelessWidget {
  const _SheetChoicePill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.10)
              : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.stroke,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.check_circle_rounded : icon,
              size: 16,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.labelLarge?.copyWith(
                color: selected ? AppColors.primary : AppColors.textPrimary,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
