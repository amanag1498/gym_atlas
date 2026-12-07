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
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

Map<String, dynamic> _feeMap(Object? value) =>
    Map<String, dynamic>.from(value as Map? ?? const {});

int? _feeInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

double _feeDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

String? _feeText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

bool _feeBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = value?.toString().trim().toLowerCase() ?? '';
  return text == 'true' || text == '1' || text == 'yes';
}

bool _isFeePermissionDenied(Object? error) {
  final text = error?.toString().toLowerCase() ?? '';
  return text.contains('403') ||
      text.contains('forbidden') ||
      text.contains('unauthorized');
}

String _formatFeeCurrency(Object? raw) {
  final value = _feeDouble(raw);
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: 'Rs ',
    decimalDigits: value == value.truncateToDouble() ? 0 : 2,
  ).format(value);
}

String _formatFeeTimestamp(Object? raw) {
  final text = _feeText(raw);
  if (text == null) return '--';
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return text;
  return DateFormat('dd MMM, hh:mm a').format(parsed.toLocal());
}

enum _CustomFeeTab { overrides, withDues, auditLog }

enum _CustomFeeCardAction { adjust, details, member }

class GymCustomFeesWorkspace extends StatefulWidget {
  const GymCustomFeesWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
    required this.onOpenMemberDetail,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Future<void> Function(Map<String, dynamic>) onOpenMemberDetail;

  @override
  State<GymCustomFeesWorkspace> createState() => _GymCustomFeesWorkspaceState();
}

class _GymCustomFeesWorkspaceState extends State<GymCustomFeesWorkspace> {
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _auditLogs = const [];
  List<Map<String, dynamic>> _branches = const [];

  bool _loading = true;
  bool _loadingAudits = false;
  String? _error;
  bool _permissionDenied = false;

  _CustomFeeTab _selectedTab = _CustomFeeTab.overrides;
  int? _branchFilter;
  bool _discountedOnly = false;
  bool _ptOnly = false;

  bool get _canEditCustomFee => widget.appUser.hasAnyPermission(const [
    'edit_custom_fee',
    'payment.manage',
  ]);

  int get _activeFilterCount =>
      (_branchFilter != null ? 1 : 0) +
      (_discountedOnly ? 1 : 0) +
      (_ptOnly ? 1 : 0);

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
          '/gym/custom-fees',
          page: 1,
          perPage: 100,
          queryParameters: {
            if (_branchFilter != null) 'branch_id': _branchFilter,
          },
        ),
        widget.repository
            .fetchCollection('/gym/branches', page: 1, perPage: 100)
            .catchError(
              (_) => const PaginatedResponse<Map<String, dynamic>>(
                items: [],
                currentPage: 1,
                lastPage: 1,
                total: 0,
              ),
            ),
        widget.repository
            .fetchCustomFeeAuditLogs(branchId: _branchFilter)
            .catchError((_) => const <Map<String, dynamic>>[]),
      ]);

      if (!mounted) return;
      final feesResponse =
          results[0] as PaginatedResponse<Map<String, dynamic>>;
      final branchesResponse =
          results[1] as PaginatedResponse<Map<String, dynamic>>;
      final audits = results[2] as List<Map<String, dynamic>>;

      setState(() {
        _items = feesResponse.items;
        _branches = branchesResponse.items;
        _auditLogs = audits;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permissionDenied = _isFeePermissionDenied(error);
        _error = userFacingError(error);
      });
    }
  }

  Future<void> _reloadAuditsOnly() async {
    setState(() => _loadingAudits = true);
    try {
      final audits = await widget.repository.fetchCustomFeeAuditLogs(
        branchId: _branchFilter,
      );
      if (!mounted) return;
      setState(() {
        _auditLogs = audits;
        _loadingAudits = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingAudits = false);
    }
  }

  List<Map<String, dynamic>> _filteredItems() {
    final query = _searchController.text.trim().toLowerCase();
    return _items.where((item) {
      final due = _feeDouble(item['due_amount']);
      if (_selectedTab == _CustomFeeTab.withDues && due <= 0) {
        return false;
      }

      if (_branchFilter != null) {
        final branchMap = _feeMap(item['branch']);
        final itemBranchId =
            _feeInt(item['branch_id']) ?? _feeInt(branchMap['id']);
        if (itemBranchId != _branchFilter) return false;
      }

      if (_discountedOnly) {
        final discount = _feeDouble(item['discount_amount']);
        final waived = _feeBool(item['joining_fee_waived']);
        if (discount <= 0 && !waived) return false;
      }

      if (_ptOnly && _feeDouble(item['pt_custom_fee']) <= 0) {
        return false;
      }

      if (query.isNotEmpty) {
        final member = _feeMap(item['member']);
        final plan = _feeMap(item['membership_plan']);
        final branch = _feeMap(item['branch']);
        final haystack = [
          _feeText(member['name']),
          _feeText(member['email']),
          _feeText(member['phone']),
          _feeText(plan['name']),
          _feeText(branch['name']),
          _feeText(item['custom_fee_reason']),
        ].whereType<String>().join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }

      return true;
    }).toList();
  }

  List<Map<String, dynamic>> _filteredAudits() {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return _auditLogs;
    return _auditLogs.where((log) {
      final changer = _feeMap(log['changer']);
      final newVals = _feeMap(log['new_values']);
      final haystack = [
        _feeText(log['reason']),
        _feeText(log['changed_by_name']),
        _feeText(changer['name']),
        _feeText(newVals['custom_fee_reason']),
        _feeInt(log['member_id'])?.toString(),
        _feeInt(log['member_membership_id'])?.toString(),
      ].whereType<String>().join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  void _clearSearchAndFilters() {
    final branchChanged = _branchFilter != null;
    _searchController.clear();
    setState(() {
      _branchFilter = null;
      _discountedOnly = false;
      _ptOnly = false;
    });
    if (branchChanged) {
      _loadWorkspace();
    }
  }

  Future<void> _openFilterSheet() async {
    var branchDraft = _branchFilter;
    var discountedDraft = _discountedOnly;
    var ptDraft = _ptOnly;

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
          final validBranches = _branches
              .where((b) => _feeInt(b['id']) != null)
              .toList();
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
                            'Custom fee filters',
                            style: theme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const AdminSheetCloseButton(),
                      ],
                    ),
                    if (validBranches.isNotEmpty) ...[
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
                            child: Text('All branches'),
                          ),
                          for (final branch in validBranches)
                            DropdownMenuItem(
                              value: _feeInt(branch['id'])!,
                              child: Text(_feeText(branch['name']) ?? 'Branch'),
                            ),
                        ],
                        onChanged: (value) => updateSheet(
                          () => branchDraft = value == 0 ? null : value,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text('Pricing rules', style: theme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _FeeFilterPill(
                          label: 'Discounted / waived',
                          selected: discountedDraft,
                          onTap: () => updateSheet(
                            () => discountedDraft = !discountedDraft,
                          ),
                        ),
                        _FeeFilterPill(
                          label: 'PT fee add-on',
                          selected: ptDraft,
                          onTap: () => updateSheet(() => ptDraft = !ptDraft),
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
    final nextBranch = applied ? branchDraft : null;
    final branchChanged = nextBranch != _branchFilter;
    setState(() {
      _branchFilter = nextBranch;
      _discountedOnly = applied ? discountedDraft : false;
      _ptOnly = applied ? ptDraft : false;
    });
    if (branchChanged) {
      await _loadWorkspace();
    }
  }

  Future<void> _openAdjustFeeSheet({Map<String, dynamic>? item}) async {
    if (!_canEditCustomFee) return;
    final member = _feeMap(item?['member']);
    final prefill = item == null
        ? const <String, dynamic>{}
        : <String, dynamic>{
            'member_id': _feeInt(item['member_id']) ?? _feeInt(member['id']),
            'member_membership_id': _feeInt(item['id']),
          };
    final saved = await showCustomFeeFormSheet(
      context,
      appUser: widget.appUser,
      repository: widget.repository,
      prefill: prefill,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Custom fee override saved.')),
        );
      await _loadWorkspace();
    }
  }

  Future<void> _openDetailSheet(Map<String, dynamic> item) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _CustomFeeDetailSheet(
        item: item,
        canEdit: _canEditCustomFee,
        onEdit: () async {
          Navigator.of(context).pop();
          await _openAdjustFeeSheet(item: item);
        },
        onOpenMember: () async {
          Navigator.of(context).pop();
          await _openLinkedMember(item);
        },
      ),
    );
  }

  Future<void> _openLinkedMember(Map<String, dynamic> item) async {
    final member = _feeMap(item['member']);
    final memberId = _feeInt(item['member_id']) ?? _feeInt(member['id']);
    if (memberId == null) return;
    await widget.onOpenMemberDetail({
      'id': memberId,
      'name': _feeText(member['name']) ?? 'Member',
      'email': _feeText(member['email']) ?? '',
      'member_profile': {'current_membership_id': _feeInt(item['id'])},
    });
  }

  Widget _buildOverview(BuildContext context, int visibleCount) {
    final theme = Theme.of(context).textTheme;
    final waiting = _loading && _items.isEmpty;
    final overridesCount = waiting ? null : _items.length;
    final withDuesCount = waiting
        ? null
        : _items.where((e) => _feeDouble(e['due_amount']) > 0).length;
    final ptAddOnCount = waiting
        ? null
        : _items.where((e) => _feeDouble(e['pt_custom_fee']) > 0).length;

    final sectionTitle = switch (_selectedTab) {
      _CustomFeeTab.overrides => 'Custom fee overrides',
      _CustomFeeTab.withDues => 'Pending custom dues',
      _CustomFeeTab.auditLog => 'Fee override audit log',
    };
    final hasQueryOrFilter =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;
    final subtitle = waiting
        ? 'Syncing fee rules…'
        : _selectedTab == _CustomFeeTab.auditLog
        ? '$visibleCount audit entries'
        : hasQueryOrFilter
        ? '$visibleCount matching of ${_items.length}'
        : '${_items.length} overridden memberships';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TeamRosterSummary(
          metrics: {
            'Overrides': overridesCount,
            'With dues': withDuesCount,
            'PT add-ons': ptAddOnCount,
          },
        ),
        const Divider(height: 1, color: AppColors.stroke),
        if (_canEditCustomFee) ...[
          const SizedBox(height: 12),
          GradientButton(
            label: 'Apply custom fee',
            icon: Icons.tune_rounded,
            expanded: true,
            onPressed: () => _openAdjustFeeSheet(),
          ),
        ],
        const SizedBox(height: 12),
        AtlasPillTabBar(
          surface: AppColors.surfaceOverlay,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            AtlasPillTab(
              label: 'Overrides',
              icon: Icons.tune_rounded,
              active: _selectedTab == _CustomFeeTab.overrides,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () =>
                  setState(() => _selectedTab = _CustomFeeTab.overrides),
            ),
            AtlasPillTab(
              label: 'With dues',
              icon: Icons.payments_outlined,
              active: _selectedTab == _CustomFeeTab.withDues,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () =>
                  setState(() => _selectedTab = _CustomFeeTab.withDues),
            ),
            AtlasPillTab(
              label: 'Audit log',
              icon: Icons.history_rounded,
              active: _selectedTab == _CustomFeeTab.auditLog,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () {
                setState(() => _selectedTab = _CustomFeeTab.auditLog);
                if (_auditLogs.isEmpty && !_loadingAudits) {
                  _reloadAuditsOnly();
                }
              },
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
                  Text(subtitle, style: theme.bodySmall),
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
                  hintText: _selectedTab == _CustomFeeTab.auditLog
                      ? 'Search reason or changed by…'
                      : 'Search member, plan, reason…',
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
              tooltip: 'Filter custom fees',
              count: _activeFilterCount,
              onTap: _openFilterSheet,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFeeCard(BuildContext context, Map<String, dynamic> item) {
    final theme = Theme.of(context).textTheme;
    final member = _feeMap(item['member']);
    final plan = _feeMap(item['membership_plan']);
    final branch = _feeMap(item['branch']);
    final audit = _feeMap(item['latest_custom_fee_audit_log']);

    final memberName = _feeText(member['name']) ?? 'Member';
    final planName = _feeText(plan['name']) ?? 'Membership plan';
    final branchName = _feeText(branch['name']) ?? 'Gym-wide';
    final originalPrice = _feeDouble(item['default_plan_price']);
    final finalPayable = _feeDouble(item['final_payable_amount']);
    final due = _feeDouble(item['due_amount']);
    final ptFee = _feeDouble(item['pt_custom_fee']);
    final discountAmount = _feeDouble(item['discount_amount']);
    final discountType = _feeText(item['discount_type']) ?? 'none';
    final customEnabled = _feeBool(item['custom_fee_enabled']);
    final joiningWaived = _feeBool(item['joining_fee_waived']);
    final reason = _feeText(item['custom_fee_reason']);
    final changedBy =
        _feeText(audit['changed_by_name']) ??
        _feeText(_feeMap(audit['changer'])['name']);

    return AttendanceEntryCard(
      icon: Icons.tune_rounded,
      title: memberName,
      subtitle: '$planName · $branchName',
      badge: StatusBadge(label: due > 0 ? 'Due' : 'Settled'),
      onTap: () => _openDetailSheet(item),
      trailing: PopupMenuButton<_CustomFeeCardAction>(
        tooltip: 'Custom fee actions',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(
          Icons.more_horiz_rounded,
          color: AppColors.textSecondary,
        ),
        onSelected: (action) {
          switch (action) {
            case _CustomFeeCardAction.details:
              _openDetailSheet(item);
            case _CustomFeeCardAction.adjust:
              _openAdjustFeeSheet(item: item);
            case _CustomFeeCardAction.member:
              _openLinkedMember(item);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: _CustomFeeCardAction.details,
            child: Row(
              children: [
                Icon(Icons.visibility_outlined, size: 18),
                SizedBox(width: 10),
                Text('View breakdown'),
              ],
            ),
          ),
          if (_canEditCustomFee)
            const PopupMenuItem(
              value: _CustomFeeCardAction.adjust,
              child: Row(
                children: [
                  Icon(Icons.edit_outlined, size: 18),
                  SizedBox(width: 10),
                  Text('Adjust fee'),
                ],
              ),
            ),
          const PopupMenuItem(
            value: _CustomFeeCardAction.member,
            child: Row(
              children: [
                Icon(Icons.person_outline_rounded, size: 18),
                SizedBox(width: 10),
                Text('Member profile'),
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
                    child: _FeeMetricCell(
                      label: 'Original',
                      value: _formatFeeCurrency(originalPrice),
                    ),
                  ),
                  const VerticalDivider(
                    width: 16,
                    thickness: 1,
                    color: AppColors.stroke,
                  ),
                  Expanded(
                    child: _FeeMetricCell(
                      label: 'Final',
                      value: _formatFeeCurrency(finalPayable),
                    ),
                  ),
                  const VerticalDivider(
                    width: 16,
                    thickness: 1,
                    color: AppColors.stroke,
                  ),
                  Expanded(
                    child: _FeeMetricCell(
                      label: 'Due',
                      value: _formatFeeCurrency(due),
                      highlightColor: due > 0
                          ? AppColors.warning
                          : AppColors.success,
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
              if (customEnabled)
                _FeeTagPill(
                  icon: Icons.edit_note_rounded,
                  label:
                      'Base ${_formatFeeCurrency(item['custom_fee_amount'])}',
                  highlighted: true,
                ),
              if (discountAmount > 0 && discountType != 'none')
                _FeeTagPill(
                  icon: Icons.discount_outlined,
                  label: discountType == 'percentage'
                      ? '${discountAmount.toStringAsFixed(discountAmount == discountAmount.truncateToDouble() ? 0 : 1)}% off'
                      : '${_formatFeeCurrency(discountAmount)} off',
                  highlighted: false,
                ),
              if (joiningWaived)
                const _FeeTagPill(
                  icon: Icons.card_giftcard_rounded,
                  label: 'Joining waived',
                  highlighted: false,
                ),
              if (ptFee > 0)
                _FeeTagPill(
                  icon: Icons.fitness_center_rounded,
                  label: 'PT +${_formatFeeCurrency(ptFee)}',
                  highlighted: true,
                ),
            ],
          ),
          if (reason != null || changedBy != null) ...[
            const SizedBox(height: 8),
            Text(
              [
                if (reason != null) reason,
                if (changedBy != null) 'Updated by $changedBy',
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAuditCard(BuildContext context, Map<String, dynamic> log) {
    final theme = Theme.of(context).textTheme;
    final changer = _feeMap(log['changer']);
    final oldVals = _feeMap(log['old_values']);
    final newVals = _feeMap(log['new_values']);
    final changerName =
        _feeText(log['changed_by_name']) ??
        _feeText(changer['name']) ??
        'Staff';
    final reason =
        _feeText(log['reason']) ?? _feeText(newVals['custom_fee_reason']);
    final memberId = _feeInt(log['member_id']);
    final membershipId = _feeInt(log['member_membership_id']);

    final oldPayable = oldVals['final_payable_amount'];
    final newPayable = newVals['final_payable_amount'];
    final newPt = _feeDouble(newVals['pt_custom_fee']);

    return AttendanceEntryCard(
      icon: Icons.history_rounded,
      title: 'Updated by $changerName',
      subtitle: [
        if (memberId != null) 'Member #$memberId',
        if (membershipId != null) 'Membership #$membershipId',
        _formatFeeTimestamp(log['changed_at']),
      ].join(' · '),
      badge: const StatusBadge(label: 'Audit'),
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (oldPayable != null || newPayable != null)
                _FeeTagPill(
                  icon: Icons.swap_horiz_rounded,
                  label:
                      '${_formatFeeCurrency(oldPayable)} -> ${_formatFeeCurrency(newPayable)}',
                  highlighted: true,
                ),
              if (newPt > 0)
                _FeeTagPill(
                  icon: Icons.fitness_center_rounded,
                  label: 'PT ${_formatFeeCurrency(newPt)}',
                  highlighted: false,
                ),
            ],
          ),
          if (reason != null) ...[
            const SizedBox(height: 8),
            Text(
              reason,
              style: theme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _filteredItems();
    final visibleAudits = _filteredAudits();
    final showingAudit = _selectedTab == _CustomFeeTab.auditLog;
    final visibleCount = showingAudit
        ? visibleAudits.length
        : visibleItems.length;
    final hasActiveFilters =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;

    return RefreshIndicator(
      onRefresh: _loadWorkspace,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildOverview(context, visibleCount)),
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
          if (_loading && _items.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingState(label: 'Loading custom fee overrides…'),
            )
          else if (_permissionDenied)
            const SliverToBoxAdapter(
              child: EmptyState(
                title: 'Custom fees restricted',
                message:
                    'Your current role does not have permission to view custom fee overrides.',
                icon: Icons.lock_outline_rounded,
              ),
            )
          else if (_error != null && _items.isEmpty)
            SliverToBoxAdapter(
              child: ErrorState(message: _error!, onRetry: _loadWorkspace),
            )
          else if (showingAudit)
            if (_loadingAudits)
              const SliverToBoxAdapter(
                child: LoadingState(label: 'Loading fee audit log…'),
              )
            else if (visibleAudits.isEmpty)
              const SliverToBoxAdapter(
                child: EmptyState(
                  title: 'No audit logs found',
                  message:
                      'Changes to custom fees, waivers, or PT overrides will appear here.',
                  icon: Icons.history_rounded,
                ),
              )
            else
              SliverList.builder(
                itemCount: visibleAudits.length,
                itemBuilder: (context, index) => Padding(
                  padding: EdgeInsets.only(
                    bottom: index == visibleAudits.length - 1 ? 28 : 12,
                  ),
                  child: _buildAuditCard(context, visibleAudits[index]),
                ),
              )
          else if (visibleItems.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                title: hasActiveFilters
                    ? 'No custom fees match'
                    : 'No custom fee overrides yet',
                message: hasActiveFilters
                    ? 'Try adjusting the search text, tab, or filter selections.'
                    : 'Apply a custom base fee, discount, or PT trainer fee on any active membership.',
                icon: Icons.tune_rounded,
                action: hasActiveFilters
                    ? OutlinedButton(
                        onPressed: _clearSearchAndFilters,
                        child: const Text('Clear filters'),
                      )
                    : (_canEditCustomFee
                          ? GradientButton(
                              label: 'Apply custom fee',
                              icon: Icons.tune_rounded,
                              onPressed: () => _openAdjustFeeSheet(),
                            )
                          : null),
              ),
            )
          else
            SliverList.builder(
              itemCount: visibleItems.length,
              itemBuilder: (context, index) => Padding(
                padding: EdgeInsets.only(
                  bottom: index == visibleItems.length - 1 ? 28 : 12,
                ),
                child: _buildFeeCard(context, visibleItems[index]),
              ),
            ),
        ],
      ),
    );
  }
}

class _FeeMetricCell extends StatelessWidget {
  const _FeeMetricCell({
    required this.label,
    required this.value,
    this.highlightColor,
  });

  final String label;
  final String value;
  final Color? highlightColor;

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
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: theme.titleSmall?.copyWith(
              color: highlightColor ?? AppColors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _FeeTagPill extends StatelessWidget {
  const _FeeTagPill({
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

class _FeeFilterPill extends StatelessWidget {
  const _FeeFilterPill({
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

class _CustomFeeDetailSheet extends StatelessWidget {
  const _CustomFeeDetailSheet({
    required this.item,
    required this.canEdit,
    required this.onEdit,
    required this.onOpenMember,
  });

  final Map<String, dynamic> item;
  final bool canEdit;
  final VoidCallback onEdit;
  final VoidCallback onOpenMember;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final member = _feeMap(item['member']);
    final plan = _feeMap(item['membership_plan']);
    final branch = _feeMap(item['branch']);
    final audit = _feeMap(item['latest_custom_fee_audit_log']);

    final due = _feeDouble(item['due_amount']);
    final originalPrice = _feeDouble(item['default_plan_price']);
    final finalPayable = _feeDouble(item['final_payable_amount']);
    final amountPaid = _feeDouble(item['amount_paid']);
    final customAmount = _feeDouble(item['custom_fee_amount']);
    final discountAmount = _feeDouble(item['discount_amount']);
    final discountType = _feeText(item['discount_type']) ?? 'none';
    final ptFee = _feeDouble(item['pt_custom_fee']);
    final partialMonthFee = _feeDouble(item['partial_month_fee']);
    final customJoiningFee = _feeDouble(item['custom_joining_fee']);
    final reason = _feeText(item['custom_fee_reason']);
    final changedBy =
        _feeText(audit['changed_by_name']) ??
        _feeText(_feeMap(audit['changer'])['name']);

    return AttendanceSheetFrame(
      title: 'Fee breakdown',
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
                      const AttendanceEntryIcon(icon: Icons.tune_rounded),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _feeText(member['name']) ?? 'Member',
                              style: theme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_feeText(plan['name']) ?? 'Membership'} · ${_feeText(branch['name']) ?? 'Gym-wide'}',
                              style: theme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusBadge(label: due > 0 ? 'Due' : 'Settled'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _DetailStatTile(
                        label: 'Final payable',
                        value: _formatFeeCurrency(finalPayable),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DetailStatTile(
                        label: 'Paid / Due',
                        value:
                            '${_formatFeeCurrency(amountPaid)} · ${_formatFeeCurrency(due)}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text('Pricing ledger', style: theme.titleMedium),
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
                      _BreakdownLine(
                        label: 'Default plan price',
                        value: _formatFeeCurrency(originalPrice),
                      ),
                      const Divider(height: 18, color: AppColors.stroke),
                      _BreakdownLine(
                        label: 'Custom base fee',
                        value: _feeBool(item['custom_fee_enabled'])
                            ? _formatFeeCurrency(customAmount)
                            : 'Standard price',
                      ),
                      const Divider(height: 18, color: AppColors.stroke),
                      _BreakdownLine(
                        label: 'Discount',
                        value: discountType == 'none' || discountAmount <= 0
                            ? 'None'
                            : (discountType == 'percentage'
                                  ? '$discountAmount%'
                                  : _formatFeeCurrency(discountAmount)),
                      ),
                      const Divider(height: 18, color: AppColors.stroke),
                      _BreakdownLine(
                        label: 'Joining fee',
                        value: _feeBool(item['joining_fee_waived'])
                            ? 'Waived'
                            : _formatFeeCurrency(customJoiningFee),
                      ),
                      const Divider(height: 18, color: AppColors.stroke),
                      _BreakdownLine(
                        label: 'Partial month fee',
                        value: _formatFeeCurrency(partialMonthFee),
                      ),
                      const Divider(height: 18, color: AppColors.stroke),
                      _BreakdownLine(
                        label: 'PT trainer add-on',
                        value: _formatFeeCurrency(ptFee),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text('Override reason & audit', style: theme.titleMedium),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.stroke),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reason ?? 'No reason specified.',
                        style: theme.bodyMedium,
                      ),
                      if (changedBy != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Last updated by $changedBy · ${_formatFeeTimestamp(audit['changed_at'])}',
                          style: theme.bodySmall?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.stroke),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: onOpenMember,
                    child: const Text('Member profile'),
                  ),
                ),
                if (canEdit) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Adjust fee',
                      icon: Icons.edit_outlined,
                      expanded: true,
                      onPressed: onEdit,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailStatTile extends StatelessWidget {
  const _DetailStatTile({required this.label, required this.value});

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
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: theme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _BreakdownLine extends StatelessWidget {
  const _BreakdownLine({required this.label, required this.value});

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

Future<bool?> showCustomFeeFormSheet(
  BuildContext context, {
  required AppUser appUser,
  required AdminRepository repository,
  Map<String, dynamic> prefill = const {},
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) => _CustomFeeFormSheet(
    appUser: appUser,
    repository: repository,
    prefill: prefill,
  ),
);

class _CustomFeeFormSheet extends StatefulWidget {
  const _CustomFeeFormSheet({
    required this.appUser,
    required this.repository,
    required this.prefill,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Map<String, dynamic> prefill;

  @override
  State<_CustomFeeFormSheet> createState() => _CustomFeeFormSheetState();
}

class _CustomFeeFormSheetState extends State<_CustomFeeFormSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _customAmountController;
  late final TextEditingController _discountAmountController;
  late final TextEditingController _customJoiningFeeController;
  late final TextEditingController _partialMonthFeeController;
  late final TextEditingController _ptFeeController;
  late final TextEditingController _amountPaidController;
  late final TextEditingController _dueDateController;
  late final TextEditingController _reasonController;

  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _memberships = const [];
  List<Map<String, dynamic>> _auditHistory = const [];
  Map<String, dynamic> _selectedMembershipDetail = const {};

  int? _selectedMemberId;
  int? _selectedMembershipId;
  String? _memberDisplayName;

  bool _customFeeEnabled = false;
  String _discountType = 'none';
  bool _joiningFeeWaived = false;
  bool _canEdit = true;

  bool _loadingScope = true;
  bool _loadingMembership = false;
  String? _scopeError;
  bool _saving = false;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    final p = widget.prefill;
    _selectedMemberId = _feeInt(p['member_id']);
    _selectedMembershipId = _feeInt(p['member_membership_id']);
    _customFeeEnabled = _feeBool(p['custom_fee_enabled']);
    final rawDiscountType = (_feeText(p['discount_type']) ?? 'none')
        .toLowerCase();
    _discountType =
        const ['none', 'fixed', 'percentage'].contains(rawDiscountType)
        ? rawDiscountType
        : 'none';
    _joiningFeeWaived = _feeBool(p['joining_fee_waived']);

    _customAmountController = TextEditingController(
      text: _numText(p['custom_fee_amount']),
    );
    _discountAmountController = TextEditingController(
      text: _numText(p['discount_amount']),
    );
    _customJoiningFeeController = TextEditingController(
      text: _numText(p['custom_joining_fee']),
    );
    _partialMonthFeeController = TextEditingController(
      text: _numText(p['partial_month_fee']),
    );
    _ptFeeController = TextEditingController(
      text: _numText(p['pt_custom_fee']),
    );
    _amountPaidController = TextEditingController(
      text: _numText(p['amount_paid']),
    );
    _dueDateController = TextEditingController(
      text: _feeText(p['due_date']) ?? '',
    );
    _reasonController = TextEditingController(
      text: _feeText(p['custom_fee_reason']) ?? '',
    );

    _loadInitialScope();
  }

  String _numText(Object? value) {
    final d = _feeDouble(value);
    if (d == 0 && value == null) return '0';
    return d == d.truncateToDouble() ? d.toInt().toString() : d.toString();
  }

  @override
  void dispose() {
    _customAmountController.dispose();
    _discountAmountController.dispose();
    _customJoiningFeeController.dispose();
    _partialMonthFeeController.dispose();
    _ptFeeController.dispose();
    _amountPaidController.dispose();
    _dueDateController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialScope() async {
    setState(() {
      _loadingScope = true;
      _scopeError = null;
    });

    try {
      if (_selectedMemberId != null) {
        await _loadMemberScope(
          _selectedMemberId!,
          preferredMembershipId: _selectedMembershipId,
        );
      } else {
        final membersResp = await widget.repository.fetchCollection(
          '/gym/members',
          perPage: 100,
        );
        if (!mounted) return;
        setState(() {
          _members = membersResp.items;
          _canEdit = widget.appUser.hasAnyPermission(const [
            'edit_custom_fee',
            'payment.manage',
          ]);
          _loadingScope = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingScope = false;
        _scopeError = userFacingError(error);
      });
    }
  }

  Future<void> _loadMemberScope(
    int memberId, {
    int? preferredMembershipId,
  }) async {
    setState(() {
      _loadingScope = true;
      _scopeError = null;
    });
    try {
      final payload = await widget.repository.fetchMemberCustomFee(
        memberId,
        membershipId: preferredMembershipId,
      );
      if (!mounted) return;
      final memberships = (payload['memberships'] as List<dynamic>? ?? const [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      final selectedId =
          preferredMembershipId ??
          _feeInt(payload['selected_membership_id']) ??
          (memberships.isNotEmpty ? _feeInt(memberships.first['id']) : null);

      setState(() {
        _selectedMemberId = memberId;
        _memberships = memberships;
        _selectedMembershipId = selectedId;
        _memberDisplayName = _feeText(_feeMap(payload['member'])['name']);
        _canEdit =
            payload['can_edit_custom_fee'] == true ||
            widget.appUser.hasAnyPermission(const [
              'edit_custom_fee',
              'payment.manage',
            ]);
        _loadingScope = false;
      });

      if (selectedId != null) {
        await _loadMembershipDetail(selectedId);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingScope = false;
        _scopeError = userFacingError(error);
      });
    }
  }

  Future<void> _loadMembershipDetail(int membershipId) async {
    setState(() {
      _loadingMembership = true;
      _selectedMembershipDetail = const {};
      _auditHistory = const [];
      _submitError = null;
    });
    try {
      final detail = await widget.repository.fetchMembershipDetail(
        membershipId,
      );
      if (!mounted || _selectedMembershipId != membershipId) return;
      final membership = _feeMap(detail['member_membership'] ?? detail);
      final audits =
          (detail['custom_fee_audit_logs'] as List<dynamic>? ?? const [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();

      setState(() {
        _selectedMembershipDetail = membership;
        _auditHistory = audits;
        _customFeeEnabled = _feeBool(membership['custom_fee_enabled']);
        final rawDiscount = (_feeText(membership['discount_type']) ?? 'none')
            .toLowerCase();
        _discountType =
            const ['none', 'fixed', 'percentage'].contains(rawDiscount)
            ? rawDiscount
            : 'none';
        _joiningFeeWaived = _feeBool(membership['joining_fee_waived']);
        _customAmountController.text = _numText(
          membership['custom_fee_amount'],
        );
        _discountAmountController.text = _numText(
          membership['discount_amount'],
        );
        _customJoiningFeeController.text = _numText(
          membership['custom_joining_fee'],
        );
        _partialMonthFeeController.text = _numText(
          membership['partial_month_fee'],
        );
        _ptFeeController.text = _numText(membership['pt_custom_fee']);
        _amountPaidController.text = _numText(membership['amount_paid']);
        final rawDue = _feeText(membership['due_date']) ?? '';
        final parsedDue = DateTime.tryParse(rawDue);
        _dueDateController.text = parsedDue != null
            ? DateFormat('yyyy-MM-dd').format(parsedDue)
            : rawDue;
        _reasonController.text =
            _feeText(membership['custom_fee_reason']) ?? '';
        _loadingMembership = false;
      });
    } catch (error) {
      if (!mounted || _selectedMembershipId != membershipId) return;
      setState(() {
        _loadingMembership = false;
        _submitError = userFacingError(error);
      });
    }
  }

  double _previewFinalPayable() {
    final plan = _feeMap(_selectedMembershipDetail['membership_plan']);
    final defaultBase = _feeDouble(
      _selectedMembershipDetail['default_plan_price'] ?? plan['plan_price'],
    );
    final customBase =
        double.tryParse(_customAmountController.text.trim()) ?? 0;
    final basePrice = _customFeeEnabled && customBase > 0
        ? customBase
        : defaultBase;

    final rawDiscount =
        double.tryParse(_discountAmountController.text.trim()) ?? 0;
    final discount = switch (_discountType) {
      'fixed' => rawDiscount.clamp(0, basePrice).toDouble(),
      'percentage' =>
        ((basePrice * rawDiscount.clamp(0, 100)) / 100).toDouble(),
      _ => 0.0,
    };

    final joining = _joiningFeeWaived
        ? 0.0
        : (double.tryParse(_customJoiningFeeController.text.trim()) ??
              _feeDouble(plan['joining_fee']));
    final partial =
        double.tryParse(_partialMonthFeeController.text.trim()) ?? 0;
    final pt = double.tryParse(_ptFeeController.text.trim()) ?? 0;
    final total = basePrice - discount + joining + partial + pt;
    return total < 0 ? 0 : total;
  }

  Future<void> _pickDueDate() async {
    if (_saving) return;
    final parsed = DateTime.tryParse(_dueDateController.text.trim());
    final picked = await showDatePicker(
      context: context,
      initialDate: parsed ?? DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dueDateController.text = DateFormat('yyyy-MM-dd').format(picked);
    });
  }

  Future<void> _submit() async {
    if (_saving || !_canEdit) return;
    setState(() => _submitError = null);

    if (_selectedMembershipId == null) {
      setState(
        () => _submitError =
            'Select a member and membership before saving fee overrides.',
      );
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);

    try {
      final dueDateText = _dueDateController.text.trim();
      final payload = <String, dynamic>{
        'member_membership_id': _selectedMembershipId,
        'custom_fee_enabled': _customFeeEnabled,
        'custom_fee_amount':
            double.tryParse(_customAmountController.text.trim()) ?? 0,
        'discount_type': _discountType,
        'discount_amount':
            double.tryParse(_discountAmountController.text.trim()) ?? 0,
        'custom_joining_fee':
            double.tryParse(_customJoiningFeeController.text.trim()) ?? 0,
        'joining_fee_waived': _joiningFeeWaived,
        'partial_month_fee':
            double.tryParse(_partialMonthFeeController.text.trim()) ?? 0,
        'pt_custom_fee': double.tryParse(_ptFeeController.text.trim()) ?? 0,
        'amount_paid': double.tryParse(_amountPaidController.text.trim()) ?? 0,
        'due_date': dueDateText.isEmpty ? null : dueDateText,
        'custom_fee_reason': _reasonController.text.trim(),
      };

      if (_selectedMemberId != null) {
        await widget.repository.updateMemberCustomFee(
          _selectedMemberId!,
          payload,
        );
      } else {
        await widget.repository.updateCustomFee(
          _selectedMembershipId!,
          payload,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = userFacingError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final rosterMember = _feeMap(widget.prefill['roster_member']);
    final previewPayable = _previewFinalPayable();
    final paidAmount = double.tryParse(_amountPaidController.text.trim()) ?? 0;
    final previewDue = (previewPayable - paidAmount) < 0
        ? 0.0
        : (previewPayable - paidAmount);

    return MemberTaskSheet(
      title: 'Custom fee override',
      busy: _saving,
      formKey: _formKey,
      sections: [
        if (rosterMember.isNotEmpty) ...[
          MemberSheetRecipient(member: rosterMember),
          const SizedBox(height: 16),
        ],
        MemberSheetPanel(
          title: 'Membership',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_loadingScope)
                const LoadingState(label: 'Loading pricing context…')
              else if (_scopeError != null)
                ErrorState(message: _scopeError!, onRetry: _loadInitialScope)
              else ...[
                if (_members.isNotEmpty) ...[
                  DropdownButtonFormField<int>(
                    initialValue:
                        _members.any(
                          (m) => _feeInt(m['id']) == _selectedMemberId,
                        )
                        ? _selectedMemberId
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Member',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                    items: [
                      for (final member in _members)
                        if (_feeInt(member['id']) != null)
                          DropdownMenuItem(
                            value: _feeInt(member['id'])!,
                            child: Text(_feeText(member['name']) ?? 'Member'),
                          ),
                    ],
                    onChanged: _saving
                        ? null
                        : (memberId) {
                            if (memberId != null) {
                              _loadMemberScope(memberId);
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                ] else if (rosterMember.isEmpty &&
                    _memberDisplayName != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.stroke),
                    ),
                    child: Row(
                      children: [
                        const AttendanceEntryIcon(
                          icon: Icons.person_outline_rounded,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _memberDisplayName!,
                            style: theme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_memberships.isNotEmpty)
                  DropdownButtonFormField<int>(
                    key: ValueKey((_selectedMemberId, _selectedMembershipId)),
                    initialValue:
                        _memberships.any(
                          (m) => _feeInt(m['id']) == _selectedMembershipId,
                        )
                        ? _selectedMembershipId
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Membership',
                      prefixIcon: Icon(Icons.workspace_premium_outlined),
                    ),
                    items: [
                      for (final m in _memberships)
                        if (_feeInt(m['id']) != null)
                          DropdownMenuItem(
                            value: _feeInt(m['id'])!,
                            child: Text(
                              '${_feeText(_feeMap(m['membership_plan'])['name']) ?? 'Plan'} · ${_feeText(m['status']) ?? '--'}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: _saving
                        ? null
                        : (membershipId) {
                            if (membershipId != null) {
                              setState(
                                () => _selectedMembershipId = membershipId,
                              );
                              _loadMembershipDetail(membershipId);
                            }
                          },
                  )
                else if (_selectedMemberId != null)
                  const EmptyState(
                    title: 'No memberships available',
                    message:
                        'Assign a membership plan before applying custom pricing.',
                    icon: Icons.workspace_premium_outlined,
                  ),
              ],
              if (_loadingMembership) ...[
                const SizedBox(height: 12),
                const LoadingState(label: 'Syncing fee breakdown…'),
              ],
            ],
          ),
        ),
        if (_selectedMembershipDetail.isNotEmpty && !_loadingMembership) ...[
          const SizedBox(height: 16),
          MemberSheetPanel(
            title: 'Pricing and discounts',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SheetToggleCard(
                  icon: Icons.tune_rounded,
                  title: 'Enable custom base fee',
                  subtitle:
                      'Override standard plan price for this membership cycle',
                  value: _customFeeEnabled,
                  enabled: !_saving && _canEdit,
                  onChanged: (v) => setState(() => _customFeeEnabled = v),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _customAmountController,
                  enabled: !_saving && _canEdit,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Custom amount (Rs)',
                    prefixIcon: Icon(Icons.currency_rupee_rounded),
                  ),
                ),
                const SizedBox(height: 14),
                Text('Discount type', style: theme.labelLarge),
                const SizedBox(height: 8),
                AtlasPillTabBar(
                  surface: AppColors.surfaceSoft,
                  borderColor: AppColors.stroke,
                  expand: true,
                  children: [
                    AtlasPillTab(
                      label: 'None',
                      icon: Icons.block_rounded,
                      active: _discountType == 'none',
                      activeColor: AppColors.primary,
                      activeBorderColor: AppColors.primaryBright,
                      inactiveColor: AppColors.textSecondary,
                      compact: true,
                      onTap: () {
                        if (!_saving && _canEdit) {
                          setState(() => _discountType = 'none');
                        }
                      },
                    ),
                    AtlasPillTab(
                      label: 'Fixed',
                      icon: Icons.money_off_rounded,
                      active: _discountType == 'fixed',
                      activeColor: AppColors.primary,
                      activeBorderColor: AppColors.primaryBright,
                      inactiveColor: AppColors.textSecondary,
                      compact: true,
                      onTap: () {
                        if (!_saving && _canEdit) {
                          setState(() => _discountType = 'fixed');
                        }
                      },
                    ),
                    AtlasPillTab(
                      label: 'Percent %',
                      icon: Icons.percent_rounded,
                      active: _discountType == 'percentage',
                      activeColor: AppColors.primary,
                      activeBorderColor: AppColors.primaryBright,
                      inactiveColor: AppColors.textSecondary,
                      compact: true,
                      onTap: () {
                        if (!_saving && _canEdit) {
                          setState(() => _discountType = 'percentage');
                        }
                      },
                    ),
                  ],
                ),
                if (_discountType != 'none') ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _discountAmountController,
                    enabled: !_saving && _canEdit,
                    onChanged: (_) => setState(() {}),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: _discountType == 'percentage'
                          ? 'Discount percentage (%)'
                          : 'Discount amount (Rs)',
                      prefixIcon: const Icon(Icons.discount_outlined),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _SheetToggleCard(
                  icon: Icons.card_giftcard_rounded,
                  title: 'Waive joining fee',
                  subtitle: 'Set joining fee to Rs 0 for this enrollment',
                  value: _joiningFeeWaived,
                  enabled: !_saving && _canEdit,
                  onChanged: (v) => setState(() => _joiningFeeWaived = v),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _customJoiningFeeController,
                        enabled: !_saving && _canEdit && !_joiningFeeWaived,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Custom joining fee',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _partialMonthFeeController,
                        enabled: !_saving && _canEdit,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Partial month fee',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _ptFeeController,
                  enabled: !_saving && _canEdit,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'PT custom trainer fee (Rs)',
                    prefixIcon: Icon(Icons.fitness_center_rounded),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MemberSheetPanel(
            title: 'Settlement and reason',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _amountPaidController,
                        enabled: !_saving && _canEdit,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Paid amount',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _dueDateController,
                        enabled: !_saving && _canEdit,
                        readOnly: true,
                        onTap: _pickDueDate,
                        decoration: const InputDecoration(
                          labelText: 'Due date',
                          suffixIcon: Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _reasonController,
                  enabled: !_saving && _canEdit,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Reason',
                    hintText: 'Document why pricing is adjusted for audit log',
                    prefixIcon: Icon(Icons.notes_rounded),
                  ),
                  validator: (value) {
                    if (_customFeeEnabled && (value ?? '').trim().isEmpty) {
                      return 'Enter a reason for the custom fee override';
                    }
                    return null;
                  },
                ),
                if (_selectedMembershipDetail.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.2),
                      ),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        children: [
                          Expanded(
                            child: _FeeMetricCell(
                              label: 'Final payable',
                              value: _formatFeeCurrency(previewPayable),
                              highlightColor: AppColors.primary,
                            ),
                          ),
                          const VerticalDivider(
                            width: 16,
                            color: AppColors.stroke,
                          ),
                          Expanded(
                            child: _FeeMetricCell(
                              label: 'Paid',
                              value: _formatFeeCurrency(paidAmount),
                            ),
                          ),
                          const VerticalDivider(
                            width: 16,
                            color: AppColors.stroke,
                          ),
                          Expanded(
                            child: _FeeMetricCell(
                              label: 'Due',
                              value: _formatFeeCurrency(previewDue),
                              highlightColor: previewDue > 0
                                  ? AppColors.warning
                                  : AppColors.success,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (_auditHistory.isNotEmpty) ...[
          const SizedBox(height: 16),
          MemberSheetPanel(
            title: 'Recent fee changes',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final log in _auditHistory.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.stroke),
                      ),
                      child: Text(
                        '${_feeText(log['changed_by_name']) ?? 'Staff'} · ${_feeText(log['reason']) ?? 'Fee updated'} (${_formatFeeTimestamp(log['changed_at'])})',
                        style: theme.bodySmall,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (!_canEdit) ...[
          const SizedBox(height: 14),
          const EmptyState(
            title: 'View-only fee permission',
            message:
                'Edit Custom Fees permission is required to modify custom fees.',
            icon: Icons.lock_outline_rounded,
          ),
        ],
        if (_submitError != null) ...[
          const SizedBox(height: 14),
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
      footer: GradientButton(
        label: _saving ? 'Saving…' : 'Save fee override',
        icon: Icons.check_rounded,
        expanded: true,
        loading: _saving,
        onPressed:
            _saving ||
                _loadingScope ||
                _loadingMembership ||
                !_canEdit ||
                _selectedMembershipDetail.isEmpty
            ? null
            : _submit,
      ),
    );
  }
}

class _SheetToggleCard extends StatelessWidget {
  const _SheetToggleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return InkWell(
      onTap: enabled ? () => onChanged(!value) : null,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: value
              ? AppColors.primary.withValues(alpha: 0.07)
              : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: value ? AppColors.primary : AppColors.stroke,
            width: value ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: value
                    ? AppColors.primary.withValues(alpha: 0.14)
                    : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: value
                      ? AppColors.primary.withValues(alpha: 0.24)
                      : AppColors.stroke,
                ),
              ),
              child: Icon(
                icon,
                size: 19,
                color: value ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: theme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              value
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 22,
              color: value ? AppColors.primary : AppColors.strokeStrong,
            ),
          ],
        ),
      ),
    );
  }
}
