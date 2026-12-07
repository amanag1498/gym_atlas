import 'package:gym_flutter_core/india_time.dart';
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
import 'billing_workspace.dart';
import 'compensation_workspace.dart';
import 'custom_fees_workspace.dart';
import 'team_roster_summary.dart';

Map<String, dynamic> _mMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

int? _mInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

double _mDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

String? _mText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

bool _mBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = value?.toString().trim().toLowerCase() ?? '';
  return text == 'true' || text == '1' || text == 'yes';
}

bool _isMembershipPermissionDenied(Object? error) {
  final text = error?.toString().toLowerCase() ?? '';
  return text.contains('403') ||
      text.contains('forbidden') ||
      text.contains('unauthorized');
}

String _formatCurrency(Object? raw) {
  final value = _mDouble(raw);
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: 'Rs ',
    decimalDigits: value == value.truncateToDouble() ? 0 : 2,
  ).format(value);
}

String _formatShortDate(Object? raw) {
  final text = _mText(raw);
  if (text == null) return '--';
  final parsed = tryParseIndiaDate(text);
  if (parsed == null) return text;
  return DateFormat('dd MMM yyyy').format(inIndia(parsed));
}

String _formatCompactDate(Object? raw) {
  final text = _mText(raw);
  if (text == null) return '--';
  final parsed = tryParseIndiaDate(text);
  if (parsed == null) return text;
  return DateFormat('dd MMM').format(inIndia(parsed));
}

DateTime? _parseDateOnly(Object? raw) {
  final text = _mText(raw);
  if (text == null) return null;
  final parsed = tryParseIndiaDate(text);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

int? _daysUntilExpiry(Map<String, dynamic> item) {
  final expiry = _parseDateOnly(item['expiry_date']);
  if (expiry == null) return null;
  final now = indiaNow();
  final today = DateTime(now.year, now.month, now.day);
  return expiry.difference(today).inDays;
}

bool _isExpiredMembership(Map<String, dynamic> item) {
  final status = (_mText(item['status']) ?? 'active').toLowerCase();
  if (status == 'expired') return true;
  if (status == 'active') {
    final days = _daysUntilExpiry(item);
    return days != null && days < 0;
  }
  return false;
}

bool _isExpiringSoonMembership(Map<String, dynamic> item) {
  final status = (_mText(item['status']) ?? 'active').toLowerCase();
  if (status != 'active') return false;
  final days = _daysUntilExpiry(item);
  return days != null && days >= 0 && days <= 7;
}

bool _isActiveMembership(Map<String, dynamic> item) {
  final status = (_mText(item['status']) ?? 'active').toLowerCase();
  return status == 'active' && !_isExpiredMembership(item);
}

Map<String, dynamic> _normalizedMember(Map<String, dynamic> raw) {
  final copy = Map<String, dynamic>.from(raw);
  final currentAvatar = _mText(copy['avatar']);
  if (currentAvatar == null) {
    final fallback =
        _mText(copy['profile_photo_url']) ?? _mText(copy['photo_url']);
    if (fallback != null) {
      copy['avatar'] = fallback;
    }
  }
  return copy;
}

enum _MembershipTab { all, active, expiring, expired }

enum _AssignMode { scheduleNext, replaceCurrent }

enum _MembershipCardAction {
  collect,
  customFee,
  renew,
  extend,
  freeze,
  reactivate,
  commissions,
  member,
  cancel,
}

class GymMembershipsWorkspace extends StatefulWidget {
  const GymMembershipsWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
    required this.onOpenMemberDetail,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Future<void> Function(Map<String, dynamic>) onOpenMemberDetail;

  @override
  State<GymMembershipsWorkspace> createState() =>
      _GymMembershipsWorkspaceState();
}

class _GymMembershipsWorkspaceState extends State<GymMembershipsWorkspace> {
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _plans = const [];

  bool _loading = true;
  bool _loadingMore = false;
  int _page = 1;
  int _lastPage = 1;
  String? _error;
  bool _permissionDenied = false;

  _MembershipTab _selectedTab = _MembershipTab.all;
  int? _branchFilter;
  int? _planFilter;
  bool _frozenOnly = false;
  bool _cancelledOnly = false;
  bool _withDuesOnly = false;
  bool _overdueOnly = false;
  bool _customFeeOnly = false;
  bool _includeRenewedHistory = false;

  bool get _canManage => widget.appUser.hasAnyPermission(const [
    'membership.manage',
    'manage_members',
  ]);

  bool get _canCollectPayment => widget.appUser.hasAnyPermission(const [
    'payment.manage',
    'collect_payment',
  ]);

  bool get _canEditCustomFee => widget.appUser.hasAnyPermission(const [
    'edit_custom_fee',
    'payment.manage',
  ]);

  int get _activeFilterCount =>
      (_branchFilter != null ? 1 : 0) +
      (_planFilter != null ? 1 : 0) +
      (_frozenOnly ? 1 : 0) +
      (_cancelledOnly ? 1 : 0) +
      (_withDuesOnly ? 1 : 0) +
      (_overdueOnly ? 1 : 0) +
      (_customFeeOnly ? 1 : 0) +
      (_includeRenewedHistory ? 1 : 0);

  Set<int> get _activeMemberIds {
    final ids = <int>{};
    for (final item in _items) {
      final status = (_mText(item['status']) ?? 'active').toLowerCase();
      if (status == 'frozen' ||
          (status == 'active' && !_isExpiredMembership(item))) {
        final memberId =
            _mInt(item['member_id']) ?? _mInt(_mMap(item['member'])['id']);
        if (memberId != null) ids.add(memberId);
      }
    }
    return ids;
  }

  bool _isSupersededExpired(Map<String, dynamic> item) {
    if (!_isExpiredMembership(item)) return false;
    if (_mInt(item['renewed_by_membership_id']) != null ||
        _mBool(item['is_renewed']) ||
        _mBool(item['has_newer_operational_cycle'])) {
      return true;
    }
    final memberId =
        _mInt(item['member_id']) ?? _mInt(_mMap(item['member'])['id']);
    return memberId != null && _activeMemberIds.contains(memberId);
  }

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
      _loadingMore = false;
      _page = 1;
      _lastPage = 1;
      _error = null;
      _permissionDenied = false;
    });

    try {
      final results = await Future.wait<PaginatedResponse<Map<String, dynamic>>>(
        [
          widget.repository.fetchCollection(
            '/gym/memberships',
            page: 1,
            perPage: 50,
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
              .fetchCollection('/gym/membership-plans', page: 1, perPage: 100)
              .catchError(
                (_) => const PaginatedResponse<Map<String, dynamic>>(
                  items: [],
                  currentPage: 1,
                  lastPage: 1,
                  total: 0,
                ),
              ),
        ],
      );

      if (!mounted) return;
      setState(() {
        _items = results[0].items;
        _page = results[0].currentPage;
        _lastPage = results[0].lastPage;
        _branches = results[1].items;
        _plans = results[2].items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _permissionDenied = _isMembershipPermissionDenied(error);
        _error = userFacingError(error);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _lastPage) return;
    setState(() => _loadingMore = true);
    try {
      final response = await widget.repository.fetchCollection(
        '/gym/memberships',
        page: _page + 1,
        perPage: 50,
        queryParameters: {
          if (_branchFilter != null) 'branch_id': _branchFilter,
        },
      );
      if (!mounted) return;
      final existingIds = _items.map((e) => _mInt(e['id'])).toSet();
      final appended = response.items
          .where((e) => !existingIds.contains(_mInt(e['id'])))
          .toList();
      setState(() {
        _items = [..._items, ...appended];
        _page = response.currentPage;
        _lastPage = response.lastPage;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loadingMore = false);
      }
    }
  }

  List<Map<String, dynamic>> _filteredItems() {
    final query = _searchController.text.trim().toLowerCase();
    return _items.where((item) {
      final status = (_mText(item['status']) ?? 'active').toLowerCase();
      switch (_selectedTab) {
        case _MembershipTab.all:
          break;
        case _MembershipTab.active:
          if (!_isActiveMembership(item)) return false;
          break;
        case _MembershipTab.expiring:
          if (!_isExpiringSoonMembership(item)) return false;
          break;
        case _MembershipTab.expired:
          if (!_isExpiredMembership(item)) return false;
          if (!_includeRenewedHistory && _isSupersededExpired(item)) {
            return false;
          }
          break;
      }

      if (_branchFilter != null) {
        final branchMap = _mMap(item['branch']);
        final itemBranchId =
            _mInt(item['branch_id']) ?? _mInt(branchMap['id']);
        if (itemBranchId != _branchFilter) return false;
      }

      if (_planFilter != null) {
        final planMap = _mMap(item['membership_plan']);
        final itemPlanId =
            _mInt(item['membership_plan_id']) ?? _mInt(planMap['id']);
        if (itemPlanId != _planFilter) return false;
      }

      if (_frozenOnly && status != 'frozen') return false;
      if (_cancelledOnly && status != 'cancelled') return false;
      if (_withDuesOnly && _mDouble(item['due_amount']) <= 0) return false;
      if (_overdueOnly &&
          (_mText(item['payment_status']) ?? '').toLowerCase() != 'overdue') {
        return false;
      }
      if (_customFeeOnly &&
          !_mBool(item['custom_fee_enabled']) &&
          _mDouble(item['pt_custom_fee']) <= 0) {
        return false;
      }

      if (query.isNotEmpty) {
        final member = _mMap(item['member']);
        final plan = _mMap(item['membership_plan']);
        final branch = _mMap(item['branch']);
        final haystack = [
          _mText(member['name']),
          _mText(member['email']),
          _mText(member['phone']),
          _mText(plan['name']),
          _mText(branch['name']),
          _mText(item['status']),
          _mText(item['payment_status']),
        ].whereType<String>().join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }

      return true;
    }).toList();
  }

  void _clearSearchAndFilters() {
    final branchChanged = _branchFilter != null;
    _searchController.clear();
    setState(() {
      _branchFilter = null;
      _planFilter = null;
      _frozenOnly = false;
      _cancelledOnly = false;
      _withDuesOnly = false;
      _overdueOnly = false;
      _customFeeOnly = false;
      _includeRenewedHistory = false;
    });
    if (branchChanged) {
      _loadWorkspace();
    }
  }

  Future<void> _openFilterSheet() async {
    var branchDraft = _branchFilter;
    var planDraft = _planFilter;
    var frozenDraft = _frozenOnly;
    var cancelledDraft = _cancelledOnly;
    var duesDraft = _withDuesOnly;
    var overdueDraft = _overdueOnly;
    var customFeeDraft = _customFeeOnly;
    var includeRenewedDraft = _includeRenewedHistory;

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
              .where((b) => _mInt(b['id']) != null)
              .toList();
          final validPlans = _plans
              .where((p) => _mInt(p['id']) != null)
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
                            'Membership filters',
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
                              value: _mInt(branch['id'])!,
                              child: Text(_mText(branch['name']) ?? 'Branch'),
                            ),
                        ],
                        onChanged: (value) => updateSheet(
                          () => branchDraft = value == 0 ? null : value,
                        ),
                      ),
                    ],
                    if (validPlans.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: planDraft ?? 0,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Membership plan',
                          prefixIcon: Icon(Icons.workspace_premium_outlined),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('All plans'),
                          ),
                          for (final plan in validPlans)
                            DropdownMenuItem(
                              value: _mInt(plan['id'])!,
                              child: Text(_mText(plan['name']) ?? 'Plan'),
                            ),
                        ],
                        onChanged: (value) => updateSheet(
                          () => planDraft = value == 0 ? null : value,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text('Status & billing', style: theme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _MembershipFilterPill(
                          label: 'Frozen',
                          selected: frozenDraft,
                          onTap: () => updateSheet(() {
                            frozenDraft = !frozenDraft;
                            if (frozenDraft) cancelledDraft = false;
                          }),
                        ),
                        _MembershipFilterPill(
                          label: 'Cancelled',
                          selected: cancelledDraft,
                          onTap: () => updateSheet(() {
                            cancelledDraft = !cancelledDraft;
                            if (cancelledDraft) frozenDraft = false;
                          }),
                        ),
                        _MembershipFilterPill(
                          label: 'With dues',
                          selected: duesDraft,
                          onTap: () =>
                              updateSheet(() => duesDraft = !duesDraft),
                        ),
                        _MembershipFilterPill(
                          label: 'Overdue',
                          selected: overdueDraft,
                          onTap: () =>
                              updateSheet(() => overdueDraft = !overdueDraft),
                        ),
                        _MembershipFilterPill(
                          label: 'Custom fee',
                          selected: customFeeDraft,
                          onTap: () => updateSheet(
                            () => customFeeDraft = !customFeeDraft,
                          ),
                        ),
                        _MembershipFilterPill(
                          label: 'Include renewed history',
                          selected: includeRenewedDraft,
                          onTap: () => updateSheet(
                            () => includeRenewedDraft = !includeRenewedDraft,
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
    final nextBranch = applied ? branchDraft : null;
    final branchChanged = nextBranch != _branchFilter;
    setState(() {
      _branchFilter = nextBranch;
      _planFilter = applied ? planDraft : null;
      _frozenOnly = applied ? frozenDraft : false;
      _cancelledOnly = applied ? cancelledDraft : false;
      _withDuesOnly = applied ? duesDraft : false;
      _overdueOnly = applied ? overdueDraft : false;
      _customFeeOnly = applied ? customFeeDraft : false;
      _includeRenewedHistory = applied ? includeRenewedDraft : false;
    });
    if (branchChanged) {
      await _loadWorkspace();
    }
  }

  Future<void> _openAssignSheet() async {
    if (!_canManage) return;
    final saved = await showAssignMembershipSheet(
      context,
      appUser: widget.appUser,
      repository: widget.repository,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Membership assigned.')));
      await _loadWorkspace();
    }
  }

  Future<void> _openCollectPayment(Map<String, dynamic> item) async {
    final member = _normalizedMember(_mMap(item['member']));
    final memberId = _mInt(item['member_id']) ?? _mInt(member['id']);
    final membershipId = _mInt(item['id']);
    if (memberId == null || membershipId == null) return;
    final saved = await showCollectPaymentSheet(
      context,
      appUser: widget.appUser,
      repository: widget.repository,
      prefill: {
        'member_id': memberId,
        'member_membership_id': membershipId,
        if (member.isNotEmpty) 'roster_member': member,
      },
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Payment recorded.')));
      await _loadWorkspace();
    }
  }

  Future<void> _openCustomFee(Map<String, dynamic> item) async {
    final member = _normalizedMember(_mMap(item['member']));
    final memberId = _mInt(item['member_id']) ?? _mInt(member['id']);
    final membershipId = _mInt(item['id']);
    if (memberId == null || membershipId == null) return;
    final saved = await showCustomFeeFormSheet(
      context,
      appUser: widget.appUser,
      repository: widget.repository,
      prefill: {
        'member_id': memberId,
        'member_membership_id': membershipId,
        if (member.isNotEmpty) 'roster_member': member,
      },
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

  Future<void> _openEditCommissions(Map<String, dynamic> item) async {
    final updated = await showEditMembershipCommissionsSheet(
      context: context,
      repository: widget.repository,
      membership: item,
    );
    if (updated && mounted) {
      await _loadWorkspace();
    }
  }

  Future<void> _openRenewSheet(Map<String, dynamic> item) async {
    final renewed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) =>
          _RenewMembershipSheet(repository: widget.repository, membership: item),
    );
    if (renewed == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Membership renewed.')));
      await _loadWorkspace();
    }
  }

  Future<void> _openExtendSheet(Map<String, dynamic> item) async {
    final extended = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) =>
          _ExtendMembershipSheet(repository: widget.repository, membership: item),
    );
    if (extended == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Membership extended.')));
      await _loadWorkspace();
    }
  }

  Future<void> _openLifecycleAction(
    Map<String, dynamic> item,
    String action,
  ) async {
    final performed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _LifecycleActionSheet(
        repository: widget.repository,
        membership: item,
        action: action,
      ),
    );
    if (performed == true && mounted) {
      final pastTense = switch (action) {
        'freeze' => 'frozen',
        'reactivate' => 'reactivated',
        'cancel' => 'cancelled',
        _ => '${action}d',
      };
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Membership $pastTense successfully.')),
        );
      await _loadWorkspace();
    }
  }

  Future<void> _openLinkedMember(Map<String, dynamic> item) async {
    final member = _normalizedMember(_mMap(item['member']));
    final memberId = _mInt(item['member_id']) ?? _mInt(member['id']);
    if (memberId == null) return;
    await widget.onOpenMemberDetail({
      'id': memberId,
      'name': _mText(member['name']) ?? 'Member',
      'email': _mText(member['email']) ?? '',
      if (_mText(member['avatar']) != null) 'avatar': member['avatar'],
      'member_profile': {'current_membership_id': _mInt(item['id'])},
    });
  }

  Future<void> _openDetailSheet(Map<String, dynamic> item) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => _MembershipDetailSheet(
        repository: widget.repository,
        initialMembership: item,
        isSuperseded: _isSupersededExpired(item),
        canManage: _canManage,
        canCollectPayment: _canCollectPayment,
        canEditCustomFee: _canEditCustomFee,
        onCollectPayment: () {
          Navigator.of(sheetContext).pop();
          _openCollectPayment(item);
        },
        onEditCustomFee: () {
          Navigator.of(sheetContext).pop();
          _openCustomFee(item);
        },
        onEditCommissions: () {
          Navigator.of(sheetContext).pop();
          _openEditCommissions(item);
        },
        onRenew: () {
          Navigator.of(sheetContext).pop();
          _openRenewSheet(item);
        },
        onExtend: () {
          Navigator.of(sheetContext).pop();
          _openExtendSheet(item);
        },
        onFreeze: () {
          Navigator.of(sheetContext).pop();
          _openLifecycleAction(item, 'freeze');
        },
        onReactivate: () {
          Navigator.of(sheetContext).pop();
          _openLifecycleAction(item, 'reactivate');
        },
        onCancel: () {
          Navigator.of(sheetContext).pop();
          _openLifecycleAction(item, 'cancel');
        },
        onOpenMember: () {
          Navigator.of(sheetContext).pop();
          _openLinkedMember(item);
        },
      ),
    );
  }

  (String, Color) _statusBadgeInfo(Map<String, dynamic> item) {
    final status = (_mText(item['status']) ?? 'active').toLowerCase();
    if (status == 'cancelled') return ('Cancelled', AppColors.error);
    if (status == 'frozen') return ('Frozen', AppColors.info);
    if (_isSupersededExpired(item)) return ('Renewed', AppColors.info);
    if (_isExpiredMembership(item)) return ('Expired', AppColors.error);
    if (_isExpiringSoonMembership(item)) return ('Expiring', AppColors.warning);
    return ('Active', AppColors.success);
  }

  double? _validityProgress(Map<String, dynamic> item) {
    final start = _parseDateOnly(item['start_date']);
    final expiry = _parseDateOnly(item['expiry_date']);
    if (start == null || expiry == null) return null;
    final totalDays = expiry.difference(start).inDays;
    if (totalDays <= 0) return null;
    final now = indiaNow();
    final today = DateTime(now.year, now.month, now.day);
    final elapsed = today.difference(start).inDays;
    return (elapsed / totalDays).clamp(0.0, 1.0);
  }

  Widget _buildOverview(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final waiting = _loading && _items.isEmpty;
    final activeCount = waiting
        ? null
        : _items.where(_isActiveMembership).length;
    final expiringCount = waiting
        ? null
        : _items.where(_isExpiringSoonMembership).length;
    final withDuesCount = waiting
        ? null
        : _items.where((e) => _mDouble(e['due_amount']) > 0).length;

    final sectionTitle = switch (_selectedTab) {
      _MembershipTab.all => 'All memberships',
      _MembershipTab.active => 'Active memberships',
      _MembershipTab.expiring => 'Expiring soon',
      _MembershipTab.expired => 'Expired memberships',
    };
    final hasQueryOrFilter =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TeamRosterSummary(
          metrics: {
            'Active': activeCount,
            'Expiring': expiringCount,
            'With dues': withDuesCount,
          },
        ),
        const Divider(height: 1, color: AppColors.stroke),
        if (_canManage) ...[
          const SizedBox(height: 12),
          GradientButton(
            label: 'Assign membership',
            icon: Icons.card_membership_rounded,
            expanded: true,
            onPressed: _openAssignSheet,
          ),
        ],
        const SizedBox(height: 12),
        AtlasPillTabBar(
          surface: AppColors.surfaceOverlay,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            AtlasPillTab(
              label: 'All',
              icon: Icons.view_list_rounded,
              active: _selectedTab == _MembershipTab.all,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () => setState(() => _selectedTab = _MembershipTab.all),
            ),
            AtlasPillTab(
              label: 'Active',
              icon: Icons.verified_rounded,
              active: _selectedTab == _MembershipTab.active,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () => setState(() => _selectedTab = _MembershipTab.active),
            ),
            AtlasPillTab(
              label: 'Expiring',
              icon: Icons.schedule_rounded,
              active: _selectedTab == _MembershipTab.expiring,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () =>
                  setState(() => _selectedTab = _MembershipTab.expiring),
            ),
            AtlasPillTab(
              label: 'Expired',
              icon: Icons.event_busy_rounded,
              active: _selectedTab == _MembershipTab.expired,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () =>
                  setState(() => _selectedTab = _MembershipTab.expired),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: Text(sectionTitle, style: theme.titleLarge)),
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
                  hintText: 'Search member, plan, branch…',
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
              tooltip: 'Filter memberships',
              count: _activeFilterCount,
              onTap: _openFilterSheet,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMembershipCard(BuildContext context, Map<String, dynamic> item) {
    final member = _normalizedMember(_mMap(item['member']));
    final plan = _mMap(item['membership_plan']);
    final branch = _mMap(item['branch']);
    final profileBranch = _mMap(_mMap(member['member_profile'])['branch']);

    final memberName = _mText(member['name']) ?? 'Member';
    final planName = _mText(plan['name']) ?? 'Membership plan';
    final branchName =
        _mText(branch['name']) ?? _mText(profileBranch['name']) ?? 'Gym-wide';

    final status = (_mText(item['status']) ?? 'active').toLowerCase();
    final isSuperseded = _isSupersededExpired(item);
    final (badgeLabel, badgeColor) = _statusBadgeInfo(item);

    final payable = _mDouble(item['final_payable_amount']);
    final paid = _mDouble(item['amount_paid']);
    final due = _mDouble(item['due_amount']);
    final paymentStatus = (_mText(item['payment_status']) ?? 'pending')
        .toLowerCase();
    final daysLeft = _daysUntilExpiry(item);
    final ptFee = _mDouble(item['pt_custom_fee']);
    final customEnabled = _mBool(item['custom_fee_enabled']);
    final pausedDays =
        _mInt(item['current_paused_days']) ?? _mInt(item['total_paused_days']);
    final progress = _isActiveMembership(item) ? _validityProgress(item) : null;

    final String expiryTag;
    final bool expiryWarning;
    if (isSuperseded) {
      expiryTag = 'Past cycle · ${_formatCompactDate(item['expiry_date'])}';
      expiryWarning = false;
    } else if (daysLeft == null) {
      expiryTag = 'Expiry ${_formatCompactDate(item['expiry_date'])}';
      expiryWarning = false;
    } else if (daysLeft < 0) {
      expiryTag = 'Expired ${daysLeft.abs()}d ago';
      expiryWarning = true;
    } else if (daysLeft == 0) {
      expiryTag = 'Expires today';
      expiryWarning = true;
    } else if (daysLeft <= 7) {
      expiryTag = '$daysLeft d left · ${_formatCompactDate(item['expiry_date'])}';
      expiryWarning = true;
    } else {
      expiryTag = 'Until ${_formatCompactDate(item['expiry_date'])}';
      expiryWarning = false;
    }

    return AttendanceEntryCard(
      icon: Icons.card_membership_rounded,
      leading: AttendanceMemberAvatar(member: member, name: memberName),
      title: memberName,
      subtitle: '$planName · $branchName',
      onTap: () => _openDetailSheet(item),
      badge: StatusBadge(label: badgeLabel, color: badgeColor),
      trailing: PopupMenuButton<_MembershipCardAction>(
        tooltip: 'Membership actions',
        onSelected: (action) {
          switch (action) {
            case _MembershipCardAction.collect:
              _openCollectPayment(item);
            case _MembershipCardAction.customFee:
              _openCustomFee(item);
            case _MembershipCardAction.renew:
              _openRenewSheet(item);
            case _MembershipCardAction.extend:
              _openExtendSheet(item);
            case _MembershipCardAction.freeze:
              _openLifecycleAction(item, 'freeze');
            case _MembershipCardAction.reactivate:
              _openLifecycleAction(item, 'reactivate');
            case _MembershipCardAction.commissions:
              _openEditCommissions(item);
            case _MembershipCardAction.member:
              _openLinkedMember(item);
            case _MembershipCardAction.cancel:
              _openLifecycleAction(item, 'cancel');
          }
        },
        itemBuilder: (_) => [
          if (_canCollectPayment && due > 0)
            const PopupMenuItem(
              value: _MembershipCardAction.collect,
              child: Row(
                children: [
                  Icon(Icons.payments_outlined, size: 18),
                  SizedBox(width: 10),
                  Text('Collect payment'),
                ],
              ),
            ),
          if (_canEditCustomFee)
            const PopupMenuItem(
              value: _MembershipCardAction.customFee,
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 18),
                  SizedBox(width: 10),
                  Text('Adjust custom fee'),
                ],
              ),
            ),
          if (_canManage && !isSuperseded) ...[
            const PopupMenuItem(
              value: _MembershipCardAction.renew,
              child: Row(
                children: [
                  Icon(Icons.autorenew_rounded, size: 18),
                  SizedBox(width: 10),
                  Text('Renew membership'),
                ],
              ),
            ),
            const PopupMenuItem(
              value: _MembershipCardAction.extend,
              child: Row(
                children: [
                  Icon(Icons.add_circle_outline_rounded, size: 18),
                  SizedBox(width: 10),
                  Text('Extend validity'),
                ],
              ),
            ),
            if (status == 'active')
              const PopupMenuItem(
                value: _MembershipCardAction.freeze,
                child: Row(
                  children: [
                    Icon(Icons.ac_unit_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Freeze membership'),
                  ],
                ),
              ),
            if (status == 'frozen')
              const PopupMenuItem(
                value: _MembershipCardAction.reactivate,
                child: Row(
                  children: [
                    Icon(Icons.play_circle_outline_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Reactivate'),
                  ],
                ),
              ),
            const PopupMenuItem(
              value: _MembershipCardAction.commissions,
              child: Row(
                children: [
                  Icon(Icons.pie_chart_outline_rounded, size: 18),
                  SizedBox(width: 10),
                  Text('Edit commissions'),
                ],
              ),
            ),
          ],
          const PopupMenuItem(
            value: _MembershipCardAction.member,
            child: Row(
              children: [
                Icon(Icons.person_outline_rounded, size: 18),
                SizedBox(width: 10),
                Text('Member profile'),
              ],
            ),
          ),
          if (_canManage && !isSuperseded && status != 'cancelled')
            const PopupMenuItem(
              value: _MembershipCardAction.cancel,
              child: Row(
                children: [
                  Icon(Icons.cancel_outlined, size: 18, color: AppColors.error),
                  SizedBox(width: 10),
                  Text(
                    'Cancel membership',
                    style: TextStyle(color: AppColors.error),
                  ),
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
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.stroke.withValues(alpha: 0.7),
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _MembershipMetricCell(
                      label: 'Payable',
                      value: _formatCurrency(payable),
                    ),
                  ),
                  const VerticalDivider(
                    width: 14,
                    thickness: 1,
                    color: AppColors.stroke,
                  ),
                  Expanded(
                    child: _MembershipMetricCell(
                      label: 'Paid',
                      value: _formatCurrency(paid),
                      highlightColor: AppColors.primary,
                    ),
                  ),
                  const VerticalDivider(
                    width: 14,
                    thickness: 1,
                    color: AppColors.stroke,
                  ),
                  Expanded(
                    child: _MembershipMetricCell(
                      label: 'Due',
                      value: _formatCurrency(due),
                      highlightColor: due > 0
                          ? (paymentStatus == 'overdue'
                                ? AppColors.error
                                : AppColors.warning)
                          : AppColors.success,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: AppColors.stroke.withValues(alpha: 0.45),
                valueColor: AlwaysStoppedAnimation<Color>(
                  _isExpiringSoonMembership(item)
                      ? AppColors.warning
                      : AppColors.primary,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _MembershipTagPill(
                icon: Icons.event_outlined,
                label: expiryTag,
                highlighted: expiryWarning,
                toneColor: expiryWarning ? badgeColor : null,
              ),
              _MembershipTagPill(
                icon: due > 0
                    ? Icons.schedule_rounded
                    : Icons.check_circle_outline_rounded,
                label: due > 0
                    ? (paymentStatus == 'overdue' ? 'Overdue' : 'Due')
                    : 'Paid',
                highlighted: due > 0,
                toneColor: due > 0
                    ? (paymentStatus == 'overdue'
                          ? AppColors.error
                          : AppColors.warning)
                    : AppColors.success,
              ),
              if (customEnabled)
                const _MembershipTagPill(
                  icon: Icons.tune_rounded,
                  label: 'Custom fee',
                  highlighted: true,
                ),
              if (ptFee > 0)
                _MembershipTagPill(
                  icon: Icons.fitness_center_rounded,
                  label: 'PT +${_formatCurrency(ptFee)}',
                  highlighted: true,
                ),
              if (status == 'frozen' && (pausedDays ?? 0) > 0)
                _MembershipTagPill(
                  icon: Icons.ac_unit_rounded,
                  label: 'Paused ${pausedDays}d',
                  highlighted: true,
                  toneColor: AppColors.info,
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _filteredItems();
    final hasActiveFilters =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;

    return RefreshIndicator(
      onRefresh: _loadWorkspace,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildOverview(context)),
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
          if (_loading && _items.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingState(label: 'Loading memberships…'),
            )
          else if (_permissionDenied)
            const SliverToBoxAdapter(
              child: EmptyState(
                title: 'Memberships restricted',
                message:
                    'Your current role does not have permission to view memberships.',
                icon: Icons.lock_outline_rounded,
              ),
            )
          else if (_error != null && _items.isEmpty)
            SliverToBoxAdapter(
              child: ErrorState(message: _error!, onRetry: _loadWorkspace),
            )
          else if (visibleItems.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                title: hasActiveFilters || _selectedTab != _MembershipTab.all
                    ? 'No memberships match'
                    : 'No memberships yet',
                message: hasActiveFilters || _selectedTab != _MembershipTab.all
                    ? 'Try adjusting your search, tab, or filter selections.'
                    : 'Assign a plan to start tracking renewals, coverage dates, and collections.',
                icon: Icons.card_membership_rounded,
                action: hasActiveFilters
                    ? OutlinedButton(
                        onPressed: _clearSearchAndFilters,
                        child: const Text('Clear filters'),
                      )
                    : (_canManage && _selectedTab == _MembershipTab.all
                          ? GradientButton(
                              label: 'Assign membership',
                              icon: Icons.card_membership_rounded,
                              onPressed: _openAssignSheet,
                            )
                          : null),
              ),
            )
          else
            SliverList.builder(
              itemCount: visibleItems.length + (_page < _lastPage ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= visibleItems.length) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 28, top: 4),
                    child: Center(
                      child: OutlinedButton.icon(
                        onPressed: _loadingMore ? null : _loadMore,
                        icon: _loadingMore
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.expand_more_rounded),
                        label: Text(
                          _loadingMore ? 'Loading more…' : 'Load more',
                        ),
                      ),
                    ),
                  );
                }
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: index == visibleItems.length - 1 &&
                            _page >= _lastPage
                        ? 28
                        : 12,
                  ),
                  child: _buildMembershipCard(context, visibleItems[index]),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _MembershipMetricCell extends StatelessWidget {
  const _MembershipMetricCell({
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.labelSmall?.copyWith(
            color: AppColors.textMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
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

class _MembershipTagPill extends StatelessWidget {
  const _MembershipTagPill({
    required this.icon,
    required this.label,
    required this.highlighted,
    this.toneColor,
  });

  final IconData icon;
  final String label;
  final bool highlighted;
  final Color? toneColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final activeTone = toneColor ?? AppColors.primary;
    final fg = highlighted ? activeTone : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: highlighted
            ? activeTone.withValues(alpha: 0.08)
            : Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: highlighted
              ? activeTone.withValues(alpha: 0.28)
              : AppColors.stroke,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.labelSmall?.copyWith(
              color: highlighted ? fg : AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _MembershipFilterPill extends StatelessWidget {
  const _MembershipFilterPill({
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
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? AppColors.primaryBright : AppColors.stroke,
          ),
        ),
        child: Text(
          label,
          style: theme.labelLarge?.copyWith(
            color: selected ? Colors.white : AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _MembershipDetailSheet extends StatefulWidget {
  const _MembershipDetailSheet({
    required this.repository,
    required this.initialMembership,
    this.isSuperseded = false,
    required this.canManage,
    required this.canCollectPayment,
    required this.canEditCustomFee,
    required this.onCollectPayment,
    required this.onEditCustomFee,
    required this.onEditCommissions,
    required this.onRenew,
    required this.onExtend,
    required this.onFreeze,
    required this.onReactivate,
    required this.onCancel,
    required this.onOpenMember,
  });

  final AdminRepository repository;
  final Map<String, dynamic> initialMembership;
  final bool isSuperseded;
  final bool canManage;
  final bool canCollectPayment;
  final bool canEditCustomFee;
  final VoidCallback onCollectPayment;
  final VoidCallback onEditCustomFee;
  final VoidCallback onEditCommissions;
  final VoidCallback onRenew;
  final VoidCallback onExtend;
  final VoidCallback onFreeze;
  final VoidCallback onReactivate;
  final VoidCallback onCancel;
  final VoidCallback onOpenMember;

  @override
  State<_MembershipDetailSheet> createState() => _MembershipDetailSheetState();
}

class _MembershipDetailSheetState extends State<_MembershipDetailSheet> {
  late Map<String, dynamic> _membership;
  bool _refreshingDetail = false;

  @override
  void initState() {
    super.initState();
    _membership = widget.initialMembership;
    _fetchLatestDetail();
  }

  Future<void> _fetchLatestDetail() async {
    final id = _mInt(_membership['id']);
    if (id == null) return;
    setState(() => _refreshingDetail = true);
    try {
      final response = await widget.repository.fetchMembershipDetail(id);
      if (!mounted) return;
      final nested = _mMap(response['member_membership']);
      final next = nested.isNotEmpty ? nested : response;
      if (next.isNotEmpty) {
        setState(() {
          _membership = {..._membership, ...next};
          _refreshingDetail = false;
        });
      } else {
        setState(() => _refreshingDetail = false);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _refreshingDetail = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final member = _normalizedMember(_mMap(_membership['member']));
    final plan = _mMap(_membership['membership_plan']);
    final branch = _mMap(_membership['branch']);
    final memberName = _mText(member['name']) ?? 'Membership detail';
    final planName = _mText(plan['name']) ?? 'Membership plan';
    final branchName = _mText(branch['name']) ?? 'Gym-wide';
    final status = (_mText(_membership['status']) ?? 'active').toLowerCase();

    final finalPayable = _mDouble(_membership['final_payable_amount']);
    final amountPaid = _mDouble(_membership['amount_paid']);
    final due = _mDouble(_membership['due_amount']);
    final paymentStatus = (_mText(_membership['payment_status']) ?? 'pending')
        .replaceAll('_', ' ');
    final ptFee = _mDouble(_membership['pt_custom_fee']);
    final customEnabled = _mBool(_membership['custom_fee_enabled']);
    final totalPaused = _mInt(_membership['total_paused_days']) ?? 0;

    final allocations =
        (_membership['commission_allocations'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();

    final isSuperseded =
        widget.isSuperseded ||
        (_isExpiredMembership(_membership) &&
            (_mInt(_membership['renewed_by_membership_id']) != null ||
                _mBool(_membership['is_renewed']) ||
                _mBool(_membership['has_newer_operational_cycle'])));

    final (badgeLabel, badgeColor) = switch (status) {
      'cancelled' => ('Cancelled', AppColors.error),
      'frozen' => ('Frozen', AppColors.info),
      _ when isSuperseded => ('Renewed', AppColors.info),
      _ when _isExpiredMembership(_membership) => ('Expired', AppColors.error),
      _ when _isExpiringSoonMembership(_membership) => (
        'Expiring',
        AppColors.warning,
      ),
      _ => ('Active', AppColors.success),
    };

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Membership overview',
                    style: theme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (_refreshingDetail)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                const AdminSheetCloseButton(),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.stroke),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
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
                      AttendanceMemberAvatar(member: member, name: memberName),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              memberName,
                              style: theme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$planName · $branchName',
                              style: theme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusBadge(label: badgeLabel, color: badgeColor),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.stroke),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      children: [
                        Expanded(
                          child: _MembershipMetricCell(
                            label: 'Payable',
                            value: _formatCurrency(finalPayable),
                          ),
                        ),
                        const VerticalDivider(
                          width: 16,
                          thickness: 1,
                          color: AppColors.stroke,
                        ),
                        Expanded(
                          child: _MembershipMetricCell(
                            label: 'Paid',
                            value: _formatCurrency(amountPaid),
                            highlightColor: AppColors.primary,
                          ),
                        ),
                        const VerticalDivider(
                          width: 16,
                          thickness: 1,
                          color: AppColors.stroke,
                        ),
                        Expanded(
                          child: _MembershipMetricCell(
                            label: 'Due',
                            value: _formatCurrency(due),
                            highlightColor: due > 0
                                ? AppColors.warning
                                : AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text('Schedule & billing', style: theme.titleMedium),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.stroke),
                  ),
                  child: Column(
                    children: [
                      _DetailLine(
                        label: 'Start date',
                        value: _formatShortDate(_membership['start_date']),
                      ),
                      const Divider(height: 16, color: AppColors.stroke),
                      _DetailLine(
                        label: 'Expiry date',
                        value: _formatShortDate(_membership['expiry_date']),
                      ),
                      const Divider(height: 16, color: AppColors.stroke),
                      _DetailLine(
                        label: 'Payment status',
                        value:
                            paymentStatus[0].toUpperCase() +
                            paymentStatus.substring(1),
                      ),
                      if (_mText(_membership['due_date']) != null) ...[
                        const Divider(height: 16, color: AppColors.stroke),
                        _DetailLine(
                          label: 'Due date',
                          value: _formatShortDate(_membership['due_date']),
                        ),
                      ],
                      if (customEnabled) ...[
                        const Divider(height: 16, color: AppColors.stroke),
                        const _DetailLine(
                          label: 'Custom fee',
                          value: 'Applied',
                        ),
                      ],
                      if (ptFee > 0) ...[
                        const Divider(height: 16, color: AppColors.stroke),
                        _DetailLine(
                          label: 'PT add-on',
                          value: _formatCurrency(ptFee),
                        ),
                      ],
                      if (totalPaused > 0) ...[
                        const Divider(height: 16, color: AppColors.stroke),
                        _DetailLine(
                          label: 'Total paused',
                          value: '$totalPaused days',
                        ),
                      ],
                    ],
                  ),
                ),
                if (allocations.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Commission allocations', style: theme.titleMedium),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.stroke),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < allocations.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 16, color: AppColors.stroke),
                          _AllocationRow(allocation: allocations[i]),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (isSuperseded) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.info.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.info.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.history_rounded,
                          size: 18,
                          color: AppColors.info,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'This past cycle has already been renewed into a newer membership.',
                            style: theme.bodySmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Text('Quick actions', style: theme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (widget.canManage && !isSuperseded) ...[
                      _SheetActionButton(
                        icon: Icons.autorenew_rounded,
                        label: 'Renew',
                        onPressed: widget.onRenew,
                      ),
                      _SheetActionButton(
                        icon: Icons.add_circle_outline_rounded,
                        label: 'Extend',
                        onPressed: widget.onExtend,
                      ),
                      if (status == 'active')
                        _SheetActionButton(
                          icon: Icons.ac_unit_rounded,
                          label: 'Freeze',
                          onPressed: widget.onFreeze,
                        ),
                      if (status == 'frozen')
                        _SheetActionButton(
                          icon: Icons.play_circle_outline_rounded,
                          label: 'Reactivate',
                          onPressed: widget.onReactivate,
                        ),
                    ],
                    if (widget.canEditCustomFee)
                      _SheetActionButton(
                        icon: Icons.tune_rounded,
                        label: 'Custom fee',
                        onPressed: widget.onEditCustomFee,
                      ),
                    if (widget.canManage)
                      _SheetActionButton(
                        icon: Icons.pie_chart_outline_rounded,
                        label: 'Commissions',
                        onPressed: widget.onEditCommissions,
                      ),
                    if (widget.canManage &&
                        !isSuperseded &&
                        status != 'cancelled')
                      _SheetActionButton(
                        icon: Icons.cancel_outlined,
                        label: 'Cancel',
                        destructive: true,
                        onPressed: widget.onCancel,
                      ),
                  ],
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
                    onPressed: widget.onOpenMember,
                    child: const Text('Member profile'),
                  ),
                ),
                if (widget.canCollectPayment && due > 0) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Collect payment',
                      icon: Icons.payments_rounded,
                      expanded: true,
                      onPressed: widget.onCollectPayment,
                    ),
                  ),
                ] else if (widget.canManage && !isSuperseded) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Renew plan',
                      icon: Icons.autorenew_rounded,
                      expanded: true,
                      onPressed: widget.onRenew,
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

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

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
        Text(
          value,
          style: theme.bodyMedium?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _AllocationRow extends StatelessWidget {
  const _AllocationRow({required this.allocation});

  final Map<String, dynamic> allocation;

  @override
  Widget build(BuildContext context) {
    final recipient = _mMap(allocation['recipient']);
    final name =
        _mText(recipient['name']) ??
        _mText(allocation['recipient_name']) ??
        'Recipient #${allocation['recipient_user_id'] ?? '--'}';
    final calcType =
        _mText(allocation['calculation_type']) ??
        _mText(allocation['share_type']) ??
        _mText(allocation['allocation_type']) ??
        'fixed';
    final shareValue = allocation['value'] ?? allocation['share_value'] ?? 0;
    final expectedAmount =
        allocation['expected_commission_amount'] ??
        allocation['allocated_amount'] ??
        allocation['amount'] ??
        0;
    final shareLabel = calcType == 'percentage'
        ? '$shareValue% (${_formatCurrency(expectedAmount)})'
        : _formatCurrency(
            _mDouble(expectedAmount) != 0 ? expectedAmount : shareValue,
          );
    return _DetailLine(label: name, value: shareLabel);
  }
}

class _SheetActionButton extends StatelessWidget {
  const _SheetActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final fg = destructive ? AppColors.error : AppColors.textPrimary;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: fg,
        side: BorderSide(
          color: destructive
              ? AppColors.error.withValues(alpha: 0.35)
              : AppColors.stroke,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        minimumSize: const Size(0, 40),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 17, color: fg),
      label: Text(label),
    );
  }
}

class _RenewMembershipSheet extends StatefulWidget {
  const _RenewMembershipSheet({
    required this.repository,
    required this.membership,
  });

  final AdminRepository repository;
  final Map<String, dynamic> membership;

  @override
  State<_RenewMembershipSheet> createState() => _RenewMembershipSheetState();
}

class _RenewMembershipSheetState extends State<_RenewMembershipSheet> {
  late final TextEditingController _startDateController;
  late final TextEditingController _dueDateController;
  late final TextEditingController _amountPaidController;
  late final TextEditingController _notesController;

  String _paymentMode = 'cash';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final expiry = _parseDateOnly(widget.membership['expiry_date']);
    final now = indiaNow();
    final today = DateTime(now.year, now.month, now.day);
    final initialStart = expiry != null && !expiry.isBefore(today)
        ? expiry.add(const Duration(days: 1))
        : today;
    _startDateController = TextEditingController(
      text: DateFormat('yyyy-MM-dd').format(initialStart),
    );
    _dueDateController = TextEditingController();
    _amountPaidController = TextEditingController(text: '0');
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _startDateController.dispose();
    _dueDateController.dispose();
    _amountPaidController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final now = indiaNow();
    final initial = tryParseIndiaDate(controller.text.trim()) ?? now;
    final picked = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: initial,
      firstDate: DateTime(1940),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null && mounted) {
      setState(() {
        controller.text = DateFormat('yyyy-MM-dd').format(picked);
      });
    }
  }

  Future<void> _submit() async {
    final membershipId = _mInt(widget.membership['id']);
    if (membershipId == null) return;
    final paid = double.tryParse(_amountPaidController.text.trim()) ?? 0;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.renewMembership(membershipId, {
        'start_date': _startDateController.text.trim(),
        'due_date': _dueDateController.text.trim().isEmpty
            ? null
            : _dueDateController.text.trim(),
        'amount_paid': paid,
        if (paid > 0) 'initial_payment_mode': _paymentMode,
        'notes': _notesController.text.trim(),
      });
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = userFacingError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final member = _normalizedMember(_mMap(widget.membership['member']));
    final plan = _mMap(widget.membership['membership_plan']);
    final memberName = _mText(member['name']) ?? 'Member';
    final planName = _mText(plan['name']) ?? 'Membership plan';
    final hasPayment =
        (double.tryParse(_amountPaidController.text.trim()) ?? 0) > 0;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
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
                      'Renew membership',
                      style: theme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const AdminSheetCloseButton(),
                ],
              ),
              const SizedBox(height: 10),
              _SheetMemberBanner(
                member: member,
                title: memberName,
                subtitle:
                    '$planName · Expires ${_formatShortDate(widget.membership['expiry_date'])}',
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _startDateController,
                      readOnly: true,
                      onTap: _saving
                          ? null
                          : () => _pickDate(_startDateController),
                      decoration: const InputDecoration(
                        labelText: 'Start date',
                        suffixIcon: Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _dueDateController,
                      readOnly: true,
                      onTap: _saving
                          ? null
                          : () => _pickDate(_dueDateController),
                      decoration: InputDecoration(
                        labelText: 'Due date',
                        suffixIcon: _dueDateController.text.trim().isEmpty
                            ? const Icon(
                                Icons.calendar_today_outlined,
                                size: 18,
                              )
                            : IconButton(
                                onPressed: _saving
                                    ? null
                                    : () => setState(
                                        () => _dueDateController.clear(),
                                      ),
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountPaidController,
                enabled: !_saving,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount paid now (Rs)',
                  prefixIcon: Icon(Icons.currency_rupee_rounded),
                ),
              ),
              if (hasPayment) ...[
                const SizedBox(height: 12),
                Text('Payment mode', style: theme.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in const ['cash', 'upi', 'card', 'bank'])
                      _MembershipFilterPill(
                        label: mode.toUpperCase(),
                        selected: _paymentMode == mode,
                        onTap: () {
                          if (!_saving) setState(() => _paymentMode = mode);
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesController,
                enabled: !_saving,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: theme.bodySmall?.copyWith(color: AppColors.error),
                ),
              ],
              const SizedBox(height: 18),
              GradientButton(
                label: 'Renew membership',
                icon: Icons.autorenew_rounded,
                loading: _saving,
                expanded: true,
                onPressed: _saving ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExtendMembershipSheet extends StatefulWidget {
  const _ExtendMembershipSheet({
    required this.repository,
    required this.membership,
  });

  final AdminRepository repository;
  final Map<String, dynamic> membership;

  @override
  State<_ExtendMembershipSheet> createState() => _ExtendMembershipSheetState();
}

class _ExtendMembershipSheetState extends State<_ExtendMembershipSheet> {
  late final TextEditingController _daysController;
  late final TextEditingController _dueDateController;
  late final TextEditingController _notesController;

  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _daysController = TextEditingController(text: '7');
    _dueDateController = TextEditingController(
      text: _mText(widget.membership['due_date']) ?? '',
    );
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _daysController.dispose();
    _dueDateController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDueDate() async {
    final now = indiaNow();
    final initial = tryParseIndiaDate(_dueDateController.text.trim()) ?? now;
    final picked = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: initial,
      firstDate: DateTime(1940),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null && mounted) {
      setState(() {
        _dueDateController.text = DateFormat('yyyy-MM-dd').format(picked);
      });
    }
  }

  Future<void> _submit() async {
    final membershipId = _mInt(widget.membership['id']);
    if (membershipId == null) return;
    final days = int.tryParse(_daysController.text.trim()) ?? 7;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.extendMembership(membershipId, {
        'extra_days': days,
        'due_date': _dueDateController.text.trim().isEmpty
            ? null
            : _dueDateController.text.trim(),
        'notes': _notesController.text.trim(),
      });
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = userFacingError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final member = _normalizedMember(_mMap(widget.membership['member']));
    final plan = _mMap(widget.membership['membership_plan']);
    final memberName = _mText(member['name']) ?? 'Member';
    final planName = _mText(plan['name']) ?? 'Membership plan';
    final currentDays = int.tryParse(_daysController.text.trim());

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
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
                      'Extend validity',
                      style: theme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const AdminSheetCloseButton(),
                ],
              ),
              const SizedBox(height: 10),
              _SheetMemberBanner(
                member: member,
                title: memberName,
                subtitle:
                    '$planName · Expires ${_formatShortDate(widget.membership['expiry_date'])}',
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in const [7, 15, 30])
                    _MembershipFilterPill(
                      label: '+$preset days',
                      selected: currentDays == preset,
                      onTap: () {
                        if (!_saving) {
                          setState(() => _daysController.text = '$preset');
                        }
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _daysController,
                enabled: !_saving,
                onChanged: (_) => setState(() {}),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Extra days',
                  prefixIcon: Icon(Icons.add_circle_outline_rounded),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _dueDateController,
                readOnly: true,
                onTap: _saving ? null : _pickDueDate,
                decoration: InputDecoration(
                  labelText: 'Due date (optional)',
                  suffixIcon: _dueDateController.text.trim().isEmpty
                      ? const Icon(Icons.calendar_today_outlined, size: 18)
                      : IconButton(
                          onPressed: _saving
                              ? null
                              : () => setState(() => _dueDateController.clear()),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesController,
                enabled: !_saving,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: theme.bodySmall?.copyWith(color: AppColors.error),
                ),
              ],
              const SizedBox(height: 18),
              GradientButton(
                label: 'Extend membership',
                icon: Icons.check_rounded,
                loading: _saving,
                expanded: true,
                onPressed: _saving ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LifecycleActionSheet extends StatefulWidget {
  const _LifecycleActionSheet({
    required this.repository,
    required this.membership,
    required this.action,
  });

  final AdminRepository repository;
  final Map<String, dynamic> membership;
  final String action;

  @override
  State<_LifecycleActionSheet> createState() => _LifecycleActionSheetState();
}

class _LifecycleActionSheetState extends State<_LifecycleActionSheet> {
  final TextEditingController _notesController = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final membershipId = _mInt(widget.membership['id']);
    if (membershipId == null) return;
    final notes = _notesController.text.trim();
    final optionalNotes = notes.isEmpty ? null : notes;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      switch (widget.action) {
        case 'freeze':
          await widget.repository.freezeMembership(
            membershipId,
            notes: optionalNotes,
          );
          break;
        case 'reactivate':
          await widget.repository.reactivateMembership(
            membershipId,
            notes: optionalNotes,
          );
          break;
        case 'cancel':
          await widget.repository.cancelMembership(
            membershipId,
            notes: optionalNotes,
          );
          break;
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = userFacingError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final member = _normalizedMember(_mMap(widget.membership['member']));
    final plan = _mMap(widget.membership['membership_plan']);
    final memberName = _mText(member['name']) ?? 'Member';
    final planName = _mText(plan['name']) ?? 'Membership plan';
    final isCancel = widget.action == 'cancel';
    final (title, subtitle, buttonLabel) = switch (widget.action) {
      'freeze' => (
        'Freeze membership',
        'Pause membership days until it is reactivated.',
        'Freeze now',
      ),
      'reactivate' => (
        'Reactivate membership',
        'Resume an active frozen membership.',
        'Reactivate now',
      ),
      'cancel' => (
        'Cancel membership',
        'End this membership immediately. Past billing history remains intact.',
        'Cancel membership',
      ),
      _ => ('Update membership', '', 'Confirm'),
    };

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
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
                      title,
                      style: theme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const AdminSheetCloseButton(),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: theme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              _SheetMemberBanner(
                member: member,
                title: memberName,
                subtitle:
                    '$planName · Expires ${_formatShortDate(widget.membership['expiry_date'])}',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _notesController,
                enabled: !_saving,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: theme.bodySmall?.copyWith(color: AppColors.error),
                ),
              ],
              const SizedBox(height: 18),
              if (isCancel)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.error,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                  ),
                  onPressed: _saving ? null : _submit,
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(buttonLabel),
                )
              else
                GradientButton(
                  label: buttonLabel,
                  icon: Icons.check_rounded,
                  loading: _saving,
                  expanded: true,
                  onPressed: _saving ? null : _submit,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetMemberBanner extends StatelessWidget {
  const _SheetMemberBanner({
    required this.member,
    required this.title,
    required this.subtitle,
  });

  final Map<String, dynamic> member;
  final String title;
  final String subtitle;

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
      child: Row(
        children: [
          AttendanceMemberAvatar(member: member, name: title),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: theme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool?> showAssignMembershipSheet(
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
  clipBehavior: Clip.antiAlias,
  backgroundColor: Theme.of(context).colorScheme.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (_) => _AssignMembershipSheet(
    appUser: appUser,
    repository: repository,
    prefill: prefill,
  ),
);

class _AssignMembershipSheet extends StatefulWidget {
  const _AssignMembershipSheet({
    required this.appUser,
    required this.repository,
    required this.prefill,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Map<String, dynamic> prefill;

  @override
  State<_AssignMembershipSheet> createState() => _AssignMembershipSheetState();
}

class _AssignMembershipSheetState extends State<_AssignMembershipSheet> {
  final _formKey = GlobalKey<FormState>();
  final _adjustments = ExpansibleController();
  late final Map<String, TextEditingController> _fields;

  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _plans = const [];
  List<Map<String, dynamic>> _recipients = const [];
  List<Map<String, dynamic>> _commissions = const [];
  List<Map<String, dynamic>> _memberMemberships = const [];
  int _recipientRequest = 0;
  int _membershipRequest = 0;
  bool _recipientsRequested = false;

  int? _memberId;
  int? _branchId;
  int? _planId;
  String _status = 'active';
  String _paymentMode = 'cash';
  String _discountType = 'none';
  _AssignMode _assignMode = _AssignMode.scheduleNext;
  bool _customPrice = false;
  bool _waiveJoiningFee = false;
  bool _loading = true;
  bool _loadingMemberMemberships = false;
  bool _pickingMember = false;
  bool _saving = false;
  String? _loadError;
  String? _submitError;

  static const _statuses = {
    'active': 'Active',
    'expired': 'Expired',
    'frozen': 'Frozen',
    'cancelled': 'Cancelled',
  };

  Map<String, dynamic> get _lockedMember =>
      _mMap(widget.prefill['roster_member']);
  bool get _memberLocked => _memberId != null && _lockedMember.isNotEmpty;
  Map<String, dynamic>? get _member => _memberLocked
      ? _normalizedMember(_lockedMember)
      : _members
            .where((member) => _mInt(member['id']) == _memberId)
            .firstOrNull;

  int? get _memberBranch => _mInt(
    _mMap(_member?['member_profile'])['branch_id'] ?? _member?['branch_id'],
  );

  List<Map<String, dynamic>> get _availablePlans => _plans.where((plan) {
    final branch = _mInt(plan['branch_id']);
    return _mInt(plan['id']) != null &&
        (branch == null || _branchId == null || branch == _branchId);
  }).toList();

  Map<String, dynamic>? get _plan =>
      _availablePlans.where((plan) => _mInt(plan['id']) == _planId).firstOrNull;

  List<Map<String, dynamic>> get _sortedMemberMemberships {
    final list = List<Map<String, dynamic>>.from(_memberMemberships);
    list.sort((a, b) {
      final expA = _parseDateOnly(a['expiry_date']);
      final expB = _parseDateOnly(b['expiry_date']);
      if (expA != null && expB != null) {
        final cmp = expB.compareTo(expA);
        if (cmp != 0) return cmp;
      } else if (expB != null) {
        return 1;
      } else if (expA != null) {
        return -1;
      }
      return (_mInt(b['id']) ?? 0).compareTo(_mInt(a['id']) ?? 0);
    });
    return list;
  }

  List<Map<String, dynamic>> get _operationalMemberships =>
      _sortedMemberMemberships.where((item) {
        final status = (_mText(item['status']) ?? '').toLowerCase();
        if (status == 'frozen') return true;
        if (status == 'active') return !_isExpiredMembership(item);
        return false;
      }).toList();

  Map<String, dynamic>? get _currentOperational =>
      _operationalMemberships.firstOrNull;

  Map<String, dynamic>? get _latestMembership =>
      _sortedMemberMemberships.firstOrNull;

  DateTime _nextCycleStartDate(Map<String, dynamic> membership) {
    final now = indiaNow();
    final today = DateTime(now.year, now.month, now.day);
    final expiry = _parseDateOnly(membership['expiry_date']);
    if (expiry != null && !expiry.isBefore(today)) {
      return expiry.add(const Duration(days: 1));
    }
    return today;
  }

  String _nextCycleStartDateString(Map<String, dynamic> membership) =>
      DateFormat('yyyy-MM-dd').format(_nextCycleStartDate(membership));

  @override
  void initState() {
    super.initState();
    final prefill = widget.prefill;
    _memberId = _mInt(prefill['member_id']);
    _branchId = _mInt(prefill['branch_id']) ?? widget.repository.activeBranchId;
    _planId = _mInt(prefill['membership_plan_id']);
    final status = _mText(prefill['status']);
    if (_statuses.containsKey(status)) _status = status!;
    _pickingMember = _memberId == null;
    _customPrice = _mBool(prefill['custom_fee_enabled']);
    _waiveJoiningFee = _mBool(prefill['joining_fee_waived']);
    _discountType = switch (prefill['discount_type']) {
      'fixed' => 'fixed',
      'percentage' => 'percentage',
      _ => 'none',
    };
    _fields = {
      for (final key in [
        'start_date',
        'due_date',
        'amount_paid',
        'custom_fee_amount',
        'custom_joining_fee',
        'partial_month_fee',
        'pt_custom_fee',
        'discount_amount',
        'custom_fee_reason',
      ])
        key: TextEditingController(
          text:
              _mText(prefill[key]) ??
              (key == 'start_date'
                  ? DateFormat('yyyy-MM-dd').format(indiaNow())
                  : ''),
        ),
    };
    _loadOptions();
  }

  @override
  void dispose() {
    _adjustments.dispose();
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      const noMembers = PaginatedResponse<Map<String, dynamic>>(
        items: [],
        currentPage: 1,
        lastPage: 1,
        total: 0,
      );
      final results = await Future.wait([
        _memberLocked
            ? Future.value(noMembers)
            : widget.repository.fetchCollection('/gym/members', perPage: 100),
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection(
          '/gym/membership-plans',
          perPage: 100,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _members = results[0].items.map(_normalizedMember).toList();
        _branches = results[1].items
            .where((branch) => _mInt(branch['id']) != null)
            .toList();
        _plans = results[2].items;
        _branchId =
            _memberBranch ??
            _branchId ??
            (_branches.length == 1 ? _mInt(_branches.single['id']) : null);
        if (_plan == null) _planId = null;
        if (_member == null) _pickingMember = true;
        _loading = false;
      });
      if (_amount('pt_custom_fee') > 0) _loadRecipients();
      if (_memberId != null) {
        await _loadMemberMemberships(_memberId!);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = userFacingError(error);
      });
    }
  }

  Future<void> _loadRecipients() async {
    _recipientsRequested = true;
    final request = ++_recipientRequest;
    try {
      final recipients = await widget.repository.fetchCommissionRecipients(
        branchId: _branchId,
      );
      if (mounted && request == _recipientRequest) {
        setState(() => _recipients = recipients);
      }
    } catch (_) {
      if (request == _recipientRequest) _recipientsRequested = false;
    }
  }

  void _selectBranch(int? branch) {
    if (_branchId == branch) return;
    setState(() {
      _branchId = branch;
      if (_plan == null) _planId = null;
      _recipients = [];
      _commissions = [];
      _recipientRequest++;
      _recipientsRequested = false;
    });
    if (_amount('pt_custom_fee') > 0) _loadRecipients();
  }

  Future<void> _loadMemberMemberships(int memberId) async {
    final request = ++_membershipRequest;
    setState(() {
      _loadingMemberMemberships = true;
      _memberMemberships = const [];
    });
    try {
      final response = await widget.repository
          .fetchCollection(
            '/gym/memberships',
            page: 1,
            perPage: 20,
            queryParameters: {'member_id': memberId},
          )
          .catchError(
            (_) => const PaginatedResponse<Map<String, dynamic>>(
              items: [],
              currentPage: 1,
              lastPage: 1,
              total: 0,
            ),
          );
      if (!mounted || request != _membershipRequest || _memberId != memberId) {
        return;
      }
      setState(() {
        _memberMemberships = response.items;
        _loadingMemberMemberships = false;
        _applyExistingMembershipDefaults();
      });
    } catch (_) {
      if (mounted && request == _membershipRequest && _memberId == memberId) {
        setState(() => _loadingMemberMemberships = false);
      }
    }
  }

  void _applyExistingMembershipDefaults() {
    final current = _currentOperational;
    if (current != null) {
      final currentBranchId =
          _mInt(current['branch_id']) ?? _mInt(_mMap(current['branch'])['id']);
      if (currentBranchId != null &&
          _branches.any((b) => _mInt(b['id']) == currentBranchId)) {
        _branchId = currentBranchId;
      }
      final currentPlanId =
          _mInt(current['membership_plan_id']) ??
          _mInt(_mMap(current['membership_plan'])['id']);
      if (widget.prefill['membership_plan_id'] == null &&
          currentPlanId != null &&
          _availablePlans.any((p) => _mInt(p['id']) == currentPlanId)) {
        _planId = currentPlanId;
      }
      _assignMode = _AssignMode.scheduleNext;
      if (widget.prefill['joining_fee_waived'] == null) {
        _waiveJoiningFee = true;
      }
      if (_mText(widget.prefill['start_date']) == null) {
        _fields['start_date']!.text = _nextCycleStartDateString(current);
      }
      return;
    }

    final latest = _latestMembership;
    if (latest != null) {
      final latestPlanId =
          _mInt(latest['membership_plan_id']) ??
          _mInt(_mMap(latest['membership_plan'])['id']);
      if (widget.prefill['membership_plan_id'] == null &&
          latestPlanId != null &&
          _availablePlans.any((p) => _mInt(p['id']) == latestPlanId)) {
        _planId = latestPlanId;
      }
      if (widget.prefill['joining_fee_waived'] == null) {
        _waiveJoiningFee = true;
      }
      if (_mText(widget.prefill['start_date']) == null) {
        _fields['start_date']!.text = DateFormat(
          'yyyy-MM-dd',
        ).format(indiaNow());
      }
      return;
    }

    if (widget.prefill['joining_fee_waived'] == null) {
      _waiveJoiningFee = false;
    }
  }

  void _setAssignMode(_AssignMode mode) {
    final current = _currentOperational;
    setState(() {
      _assignMode = mode;
      _submitError = null;
      if (mode == _AssignMode.scheduleNext && current != null) {
        _fields['start_date']!.text = _nextCycleStartDateString(current);
      } else if (mode == _AssignMode.replaceCurrent) {
        _fields['start_date']!.text = DateFormat(
          'yyyy-MM-dd',
        ).format(indiaNow());
      }
    });
  }

  void _selectMember(Map<String, dynamic> member) {
    final id = _mInt(member['id']);
    setState(() {
      _memberId = id;
      _pickingMember = false;
      _submitError = null;
      _assignMode = _AssignMode.scheduleNext;
      if (widget.prefill['joining_fee_waived'] == null) {
        _waiveJoiningFee = false;
      }
    });
    if (_memberBranch case final branch?) _selectBranch(branch);
    if (id != null) {
      _loadMemberMemberships(id);
    }
  }

  String _planSummary(Map<String, dynamic> plan) {
    final days = _mInt(plan['duration_days']);
    return [
      _mDouble(plan['plan_price']) == 0
          ? 'Free'
          : _formatCurrency(plan['plan_price']),
      if (days != null && days > 0) '$days ${days == 1 ? 'day' : 'days'}',
      if (_mInt(plan['branch_id']) == null) 'All branches',
    ].join(' · ');
  }

  Future<void> _pickPlan() async {
    FocusScope.of(context).unfocus();
    final plans = _availablePlans;
    var query = '';
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) {
          final theme = Theme.of(context).textTheme;
          final visible = plans
              .where(
                (plan) =>
                    (_mText(plan['name']) ?? '').toLowerCase().contains(query),
              )
              .toList();
          return AttendanceSheetFrame(
            title: 'Choose membership plan',
            dividerColor: AppColors.stroke,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search plans',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onChanged: (value) =>
                        update(() => query = value.trim().toLowerCase()),
                  ),
                ),
                Expanded(
                  child: visible.isEmpty
                      ? const Center(
                          child: EmptyState(
                            title: 'No matching plans',
                            message: 'Try clearing the search filter.',
                            icon: Icons.workspace_premium_outlined,
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: visible.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final plan = visible[index];
                            final id = _mInt(plan['id'])!;
                            final isSelected = id == _planId;
                            final price = _mDouble(plan['plan_price']);
                            final days = _mInt(plan['duration_days']);
                            final subtitleParts = [
                              if (days != null && days > 0)
                                '$days ${days == 1 ? 'day' : 'days'}',
                              if (_mInt(plan['branch_id']) == null)
                                'All branches',
                            ];
                            return Material(
                              color: isSelected
                                  ? AppColors.primary.withValues(alpha: 0.06)
                                  : AppColors.surfaceSoft,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: isSelected
                                      ? AppColors.primary
                                      : AppColors.stroke,
                                  width: isSelected ? 1.4 : 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => Navigator.of(sheetContext).pop(id),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? AppColors.primary
                                                    .withValues(alpha: 0.14)
                                              : Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: isSelected
                                                ? AppColors.primary
                                                      .withValues(alpha: 0.3)
                                                : AppColors.stroke,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.workspace_premium_rounded,
                                          size: 20,
                                          color: isSelected
                                              ? AppColors.primary
                                              : AppColors.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              _mText(plan['name']) ??
                                                  'Membership plan',
                                              style: theme.titleSmall?.copyWith(
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            if (subtitleParts.isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                subtitleParts.join(' · '),
                                                style: theme.bodySmall,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            price == 0
                                                ? 'Free'
                                                : _formatCurrency(price),
                                            style: theme.titleSmall?.copyWith(
                                              color: isSelected
                                                  ? AppColors.primary
                                                  : AppColors.textPrimary,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          if (isSelected)
                                            const Padding(
                                              padding: EdgeInsets.only(top: 2),
                                              child: Icon(
                                                Icons.check_circle_rounded,
                                                size: 16,
                                                color: AppColors.primary,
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
                ),
              ],
            ),
          );
        },
      ),
    );
    if (mounted && selected != null) setState(() => _planId = selected);
  }

  String _read(String key) => _fields[key]!.text.trim();
  double _amount(String key) {
    final amount = double.tryParse(_read(key));
    return amount == null || !amount.isFinite || amount < 0 ? 0 : amount;
  }

  double _round(double amount) => double.parse(amount.toStringAsFixed(2));

  DateTime? get _start => tryParseIndiaDate(_read('start_date'));

  DateTime? get _expiry {
    final start = _start;
    final plan = _plan;
    if (start == null || plan == null) return null;
    final days = _mInt(plan['duration_days']);
    if (days != null && days > 0) {
      return DateTime(start.year, start.month, start.day + days);
    }
    final months = _mInt(plan['duration_months']);
    return months != null && months > 0
        ? DateTime(start.year, start.month + months, start.day)
        : null;
  }

  ({
    double base,
    double joining,
    double discount,
    double partial,
    double training,
    double total,
    double paid,
  })
  get _pricing {
    final base = _round(
      _customPrice
          ? _amount('custom_fee_amount')
          : _mDouble(_plan?['plan_price']),
    );
    final joining = _round(
      _waiveJoiningFee
          ? 0
          : _read('custom_joining_fee').isEmpty
          ? _mDouble(_plan?['joining_fee'])
          : _amount('custom_joining_fee'),
    );
    final discountAmount = _round(_amount('discount_amount'));
    final discount = switch (_discountType) {
      'fixed' => discountAmount,
      'percentage' => _round(base * discountAmount / 100),
      _ => 0.0,
    };
    final partial = _round(_amount('partial_month_fee'));
    final training = _round(_amount('pt_custom_fee'));
    return (
      base: base,
      joining: joining,
      discount: discount,
      partial: partial,
      training: training,
      total: _round(base + joining + partial + training - discount),
      paid: _round(_amount('amount_paid')),
    );
  }

  Future<void> _pickDate(String key) async {
    final now = indiaNow();
    final first = key == 'due_date' ? _start ?? DateTime(1940) : DateTime(1940);
    final initial =
        tryParseIndiaDate(_read(key)) ??
        (key == 'due_date' ? _expiry : null) ??
        now;
    final selected = initial.isBefore(first) ? first : initial;
    final horizon = DateTime(now.year + 10);
    final picked = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: selected,
      firstDate: first,
      lastDate: selected.isAfter(horizon) ? selected : horizon,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _fields[key]!.text = DateFormat('yyyy-MM-dd').format(picked);
      final currentDue = tryParseIndiaDate(_read('due_date'));
      if (key == 'start_date' &&
          currentDue != null &&
          currentDue.isBefore(picked)) {
        _fields['due_date']!.clear();
      }
    });
  }

  Future<void> _submit() async {
    final memberId = _memberId;
    final branchId = _branchId;
    final planId = _mInt(_plan?['id']);
    if (_saving || memberId == null || branchId == null || planId == null) {
      return;
    }
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      if (!_adjustments.isExpanded) _adjustments.expand();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = invalid.first;
        if (field.mounted) Scrollable.ensureVisible(field.context);
      });
      return;
    }
    final gymId =
        _mInt(widget.prefill['gym_id']) ??
        widget.repository.activeGymId ??
        _mInt(_plan?['gym_id']) ??
        _mInt(widget.appUser.gyms.firstOrNull?['id']);
    if (gymId == null) {
      setState(() => _submitError = 'No gym is selected.');
      return;
    }
    FocusScope.of(context).unfocus();
    final expiry = _expiry;
    final startDateOnly = _parseDateOnly(_read('start_date'));
    final expiryDateOnly = expiry == null
        ? null
        : DateTime(expiry.year, expiry.month, expiry.day);
    final operational = _operationalMemberships;
    final hasCurrent = _currentOperational != null;

    if (hasCurrent &&
        _assignMode == _AssignMode.scheduleNext &&
        startDateOnly != null &&
        expiryDateOnly != null) {
      for (final existing in operational) {
        final exStart = _parseDateOnly(existing['start_date']);
        final exExpiry = _parseDateOnly(existing['expiry_date']);
        if (exStart != null &&
            exExpiry != null &&
            !startDateOnly.isAfter(exExpiry) &&
            !expiryDateOnly.isBefore(exStart)) {
          final nextDay = DateFormat(
            'dd MMM yyyy',
          ).format(exExpiry.add(const Duration(days: 1)));
          setState(() {
            _submitError =
                'Start date overlaps the active membership ending ${_formatShortDate(existing['expiry_date'])}. Pick $nextDay or switch to Replace current.';
          });
          return;
        }
      }
    }

    final pricing = _pricing;
    final replaceExisting = hasCurrent && _assignMode == _AssignMode.replaceCurrent;
    final payload = <String, dynamic>{
      'gym_id': gymId,
      'branch_id': branchId,
      'member_id': memberId,
      'membership_plan_id': planId,
      'start_date': _read('start_date'),
      'expiry_date': expiry == null
          ? null
          : DateFormat('yyyy-MM-dd').format(expiry),
      'due_date': _read('due_date').isEmpty ? null : _read('due_date'),
      'amount_paid': pricing.paid,
      if (pricing.paid > 0) 'initial_payment_mode': _paymentMode,
      'status': _status,
      if (replaceExisting) 'replace_existing': true,
      'custom_fee_enabled': _customPrice,
      if (_customPrice) 'custom_fee_amount': pricing.base,
      'discount_type': _discountType,
      'discount_amount': _discountType == 'none'
          ? 0
          : _amount('discount_amount'),
      if (!_waiveJoiningFee && _read('custom_joining_fee').isNotEmpty)
        'custom_joining_fee': pricing.joining,
      'joining_fee_waived': _waiveJoiningFee,
      'partial_month_fee': pricing.partial,
      'pt_custom_fee': pricing.training,
      if (_read('custom_fee_reason').isNotEmpty)
        'custom_fee_reason': _read('custom_fee_reason'),
      if (pricing.training > 0 && _commissions.isNotEmpty)
        'commissions': _commissions,
    };
    setState(() {
      _saving = true;
      _submitError = null;
    });
    try {
      await widget.repository.assignMembershipForMember(memberId, payload);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      final msg = error.toString().toLowerCase();
      if (replaceExisting &&
          msg.contains('already has an active membership cycle')) {
        try {
          for (final existing in operational) {
            final exId = _mInt(existing['id']);
            if (exId != null) {
              await widget.repository.cancelMembership(
                exId,
                notes: 'Replaced with new membership assignment',
              );
            }
          }
          await widget.repository.assignMembershipForMember(memberId, payload);
          if (mounted) Navigator.of(context).pop(true);
          return;
        } catch (retryError) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _submitError = userFacingError(retryError);
          });
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = userFacingError(error);
      });
    }
  }

  Widget _money(
    String label,
    String key, {
    bool required = false,
    double? max,
    String? overMax,
    bool percent = false,
  }) => TextFormField(
    controller: _fields[key],
    enabled: !_saving,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: label,
      prefixText: percent ? null : 'Rs ',
      suffixText: percent ? '%' : null,
    ),
    onChanged: (value) {
      if (key == 'pt_custom_fee' && !_recipientsRequested && _amount(key) > 0) {
        _loadRecipients();
      }
      setState(() {});
    },
    validator: (value) {
      final raw = value?.trim() ?? '';
      if (raw.isEmpty) return required ? 'Enter an amount' : null;
      final amount = double.tryParse(raw);
      if (amount == null || !amount.isFinite || amount < 0) {
        return 'Enter a non-negative amount';
      }
      return max != null && _round(amount) > max ? overMax : null;
    },
  );

  Widget _buildMemberAndBranchSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final member = _member;
    final assignedBranch = _memberBranch;
    final branch = _branches
        .where((item) => _mInt(item['id']) == _branchId)
        .firstOrNull;
    final lockedName = _mText(_lockedMember['name']) ?? 'Member';
    final lockedIdentity = [
      _mText(_lockedMember['email']),
      _mText(_lockedMember['phone']),
    ].whereType<String>().join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _AssignSectionHeader(
          title: 'Member & branch',
          subtitle: 'Confirm member scope before choosing a plan.',
        ),
        const SizedBox(height: 12),
        if (_memberLocked) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.stroke),
            ),
            child: Row(
              children: [
                AttendanceMemberAvatar(
                  member: _normalizedMember(_lockedMember),
                  name: lockedName,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lockedName,
                        style: theme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (lockedIdentity.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(lockedIdentity, style: theme.bodySmall),
                      ],
                    ],
                  ),
                ),
                if (assignedBranch != null && branch != null) ...[
                  const SizedBox(width: 8),
                  _MembershipTagPill(
                    icon: Icons.storefront_outlined,
                    label: _mText(branch['name']) ?? 'Branch',
                    highlighted: true,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ] else ...[
          AttendanceMemberField(
            member: member,
            onTap: _saving
                ? null
                : () => setState(() => _pickingMember = true),
          ),
          const SizedBox(height: 12),
        ],
        if (assignedBranch != null && branch != null && !_memberLocked)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.stroke),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.storefront_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _mText(branch['name']) ?? 'Assigned branch',
                    style: theme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const StatusBadge(label: 'Assigned'),
              ],
            ),
          )
        else if (assignedBranch == null || branch == null)
          DropdownButtonFormField<int>(
            key: ValueKey(_branchId),
            initialValue: branch == null ? null : _branchId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Branch',
              prefixIcon: Icon(Icons.storefront_outlined),
            ),
            items: [
              for (final b in _branches)
                if (assignedBranch == null || _mInt(b['id']) == assignedBranch)
                  DropdownMenuItem(
                    value: _mInt(b['id'])!,
                    child: Text(
                      _mText(b['name']) ?? 'Branch',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
            ],
            onChanged: _saving ? null : _selectBranch,
          ),
        if (assignedBranch != null && branch == null) ...[
          const SizedBox(height: 8),
          Text(
            'The assigned branch is unavailable in this workspace.',
            style: theme.bodySmall?.copyWith(color: AppColors.warning),
          ),
        ],
        if (_memberId != null) _buildExistingMembershipSection(context),
      ],
    );
  }

  Widget _buildPlanSelectorSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final plan = _plan;
    final isSelected = plan != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _AssignSectionHeader(
          title: 'Membership plan',
          subtitle: 'Select a package to configure cycle dates and payment.',
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _saving || _availablePlans.isEmpty ? null : _pickPlan,
          style: OutlinedButton.styleFrom(
            backgroundColor: isSelected
                ? AppColors.primary.withValues(alpha: 0.05)
                : Colors.white,
            side: BorderSide(
              color: isSelected ? AppColors.primary : AppColors.stroke,
              width: isSelected ? 1.4 : 1,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.all(14),
            minimumSize: const Size(0, 64),
            alignment: AlignmentDirectional.centerStart,
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary.withValues(alpha: 0.12)
                      : AppColors.surfaceSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? AppColors.primary.withValues(alpha: 0.28)
                        : AppColors.stroke,
                  ),
                ),
                child: Icon(
                  Icons.workspace_premium_rounded,
                  size: 20,
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      _mText(plan?['name']) ?? 'Choose membership plan',
                      style: theme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      plan != null
                          ? _planSummary(plan)
                          : 'Tap to browse active branch plans',
                      style: theme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isSelected)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    'Change',
                    style: theme.labelSmall?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
            ],
          ),
        ),
        if (_availablePlans.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'No plans are available for this branch.',
            style: theme.bodySmall?.copyWith(color: AppColors.warning),
          ),
        ],
      ],
    );
  }

  Widget _buildAdjustments(double base, double training) {
    final theme = Theme.of(context).textTheme;
    final percent = _discountType == 'percentage';
    return Material(
      color: AppColors.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        controller: _adjustments,
        maintainState: true,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.tune_rounded, color: AppColors.primary),
        title: Text(
          'Pricing adjustments',
          style: theme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          'Optional custom rate, waiver, discount, or PT fee',
          style: theme.bodySmall,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: AppColors.stroke),
            ),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: const Text('Override plan price'),
              value: _customPrice,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _customPrice = value),
            ),
          ),
          if (_customPrice) ...[
            const SizedBox(height: 12),
            _money('Custom plan price', 'custom_fee_amount', required: true),
          ],
          const SizedBox(height: 12),
          AtlasPillTabBar(
            surface: Colors.white,
            borderColor: AppColors.stroke,
            expand: true,
            children: [
              AtlasPillTab(
                label: 'No discount',
                active: _discountType == 'none',
                activeColor: AppColors.primary,
                activeBorderColor: AppColors.primaryBright,
                inactiveColor: AppColors.textSecondary,
                compact: true,
                onTap: () {
                  if (!_saving) setState(() => _discountType = 'none');
                },
              ),
              AtlasPillTab(
                label: 'Fixed',
                active: _discountType == 'fixed',
                activeColor: AppColors.primary,
                activeBorderColor: AppColors.primaryBright,
                inactiveColor: AppColors.textSecondary,
                compact: true,
                onTap: () {
                  if (!_saving) setState(() => _discountType = 'fixed');
                },
              ),
              AtlasPillTab(
                label: 'Percent',
                active: _discountType == 'percentage',
                activeColor: AppColors.primary,
                activeBorderColor: AppColors.primaryBright,
                inactiveColor: AppColors.textSecondary,
                compact: true,
                onTap: () {
                  if (!_saving) setState(() => _discountType = 'percentage');
                },
              ),
            ],
          ),
          if (_discountType != 'none') ...[
            const SizedBox(height: 12),
            _money(
              percent ? 'Discount percent' : 'Discount amount',
              'discount_amount',
              percent: percent,
              max: percent ? 100 : base,
              overMax: percent
                  ? 'Enter 100% or less'
                  : 'Discount exceeds the plan price',
            ),
          ],
          const SizedBox(height: 12),
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: AppColors.stroke),
            ),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: const Text('Waive joining fee'),
              value: _waiveJoiningFee,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _waiveJoiningFee = value),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (!_waiveJoiningFee) ...[
                Expanded(
                  child: _money(
                    'Joining fee override',
                    'custom_joining_fee',
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: _money(
                  'Partial month fee',
                  'partial_month_fee',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _money('Personal training fee (optional)', 'pt_custom_fee'),
          const SizedBox(height: 12),
          TextFormField(
            controller: _fields['custom_fee_reason'],
            enabled: !_saving,
            decoration: const InputDecoration(
              labelText: 'Adjustment reason',
              prefixIcon: Icon(Icons.notes_rounded),
            ),
            validator: (value) =>
                _customPrice && (value?.trim().isEmpty ?? true)
                ? 'Enter a reason for the custom plan price'
                : null,
          ),
          if (training > 0) ...[
            const SizedBox(height: 12),
            CommissionAllocationsEditor(
              key: ValueKey(_branchId),
              recipients: _recipients,
              commissionableExtra: training,
              allocations: _commissions,
              onChanged: (value) => setState(() => _commissions = value),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildExistingMembershipSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    if (_loadingMemberMemberships) {
      return const Padding(
        padding: EdgeInsets.only(top: 12),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    final current = _currentOperational;
    if (current != null) {
      final status = (_mText(current['status']) ?? 'active').toLowerCase();
      final isFrozen = status == 'frozen';
      final planName =
          _mText(_mMap(current['membership_plan'])['name']) ??
          'Membership plan';
      final nextStart = _formatShortDate(_nextCycleStartDateString(current));
      final expiryLabel = _formatShortDate(current['expiry_date']);
      final due = _mDouble(current['due_amount']);
      final isReplace = _assignMode == _AssignMode.replaceCurrent;

      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: (isFrozen ? AppColors.info : AppColors.primary)
                .withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: (isFrozen ? AppColors.info : AppColors.primary)
                  .withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isFrozen
                              ? 'Current frozen membership'
                              : 'Current active membership',
                          style: theme.labelMedium?.copyWith(
                            color: isFrozen
                                ? AppColors.info
                                : AppColors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          planName,
                          style: theme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_formatShortDate(current['start_date'])} → $expiryLabel',
                          style: theme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge(
                    label: isFrozen ? 'Frozen' : 'Active',
                    color: isFrozen ? AppColors.info : AppColors.success,
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.stroke),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: _MembershipMetricCell(
                          label: 'Payable',
                          value: _formatCurrency(
                            current['final_payable_amount'],
                          ),
                        ),
                      ),
                      const VerticalDivider(
                        width: 12,
                        thickness: 1,
                        color: AppColors.stroke,
                      ),
                      Expanded(
                        child: _MembershipMetricCell(
                          label: 'Paid',
                          value: _formatCurrency(current['amount_paid']),
                          highlightColor: AppColors.primary,
                        ),
                      ),
                      const VerticalDivider(
                        width: 12,
                        thickness: 1,
                        color: AppColors.stroke,
                      ),
                      Expanded(
                        child: _MembershipMetricCell(
                          label: 'Due',
                          value: _formatCurrency(due),
                          highlightColor: due > 0
                              ? AppColors.warning
                              : AppColors.success,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: _AssignChoicePill(
                      icon: Icons.event_available_rounded,
                      label: 'Queue next cycle',
                      selected: !isReplace,
                      enabled: !_saving,
                      onTap: () => _setAssignMode(_AssignMode.scheduleNext),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _AssignChoicePill(
                      icon: Icons.swap_horiz_rounded,
                      label: 'Replace current',
                      selected: isReplace,
                      enabled: !_saving,
                      onTap: () => _setAssignMode(_AssignMode.replaceCurrent),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (isReplace ? AppColors.warning : AppColors.primary)
                        .withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      isReplace
                          ? Icons.warning_amber_rounded
                          : Icons.event_available_rounded,
                      size: 16,
                      color: isReplace ? AppColors.warning : AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isReplace
                            ? 'Cancels current plan (ends $expiryLabel) and starts the new plan immediately.'
                            : 'Starts $nextStart after current plan ends on $expiryLabel.',
                        style: theme.bodySmall?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final latest = _latestMembership;
    if (latest != null) {
      final planName =
          _mText(_mMap(latest['membership_plan'])['name']) ?? 'Previous plan';
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.stroke),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.history_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Previous plan: $planName (ended ${_formatShortDate(latest['expiry_date'])})',
                  style: theme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final profileExpiry = _mText(
      _mMap(_member?['member_profile'])['membership_expires_on'],
    );
    if (profileExpiry != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.stroke),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Profile shows membership ends ${_formatShortDate(profileExpiry)} (no active plan record linked yet).',
                  style: theme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildScheduleSection(BuildContext context, DateTime? expiry) {
    final theme = Theme.of(context).textTheme;
    final startValue = tryParseIndiaDate(_read('start_date'));
    final durationDays = _mInt(_plan?['duration_days']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _AssignSectionHeader(
          title: 'Membership dates & status',
          subtitle: 'Cycle duration updates expiry automatically.',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Material(
                color: AppColors.surfaceSoft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: AppColors.stroke),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _saving ? null : () => _pickDate('start_date'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.calendar_today_outlined,
                              size: 14,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Start date',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.labelSmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          startValue == null
                              ? 'Choose date'
                              : DateFormat('d MMM yyyy').format(startValue),
                          style: theme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.22),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.event_available_rounded,
                          size: 14,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Ends on',
                            style: theme.labelSmall?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (durationDays != null && durationDays > 0)
                          Text(
                            '${durationDays}d',
                            style: theme.labelSmall?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      expiry == null
                          ? '--'
                          : DateFormat('d MMM yyyy').format(expiry),
                      style: theme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Status',
          style: theme.labelMedium?.copyWith(
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in _statuses.entries)
              _AssignChoicePill(
                icon: switch (entry.key) {
                  'active' => Icons.verified_outlined,
                  'frozen' => Icons.ac_unit_rounded,
                  'expired' => Icons.event_busy_outlined,
                  _ => Icons.cancel_outlined,
                },
                label: entry.value,
                selected: _status == entry.key,
                enabled: !_saving,
                onTap: () => setState(() => _status = entry.key),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildPaymentSection(
    BuildContext context,
    double total,
    double paid,
    DateTime? expiry,
  ) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _AssignSectionHeader(
          title: 'Payment & collection',
          subtitle: 'Record an initial payment or keep balance as due.',
        ),
        const SizedBox(height: 12),
        _money(
          'Amount paid now',
          'amount_paid',
          max: total,
          overMax: 'Amount paid exceeds the total',
        ),
        if (total > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MembershipFilterPill(
                label: 'Pay in full',
                selected: _round(paid) == _round(total),
                onTap: () {
                  if (!_saving) {
                    setState(() {
                      _fields['amount_paid']!.text = total.toStringAsFixed(2);
                    });
                  }
                },
              ),
              _MembershipFilterPill(
                label: '50%',
                selected: _round(paid) == _round(total * 0.5),
                onTap: () {
                  if (!_saving) {
                    setState(() {
                      _fields['amount_paid']!.text = (total * 0.5)
                          .toStringAsFixed(2);
                    });
                  }
                },
              ),
              _MembershipFilterPill(
                label: 'Rs 0',
                selected: _round(paid) == 0,
                onTap: () {
                  if (!_saving) {
                    setState(() {
                      _fields['amount_paid']!.text = '0';
                    });
                  }
                },
              ),
            ],
          ),
        ],
        if (paid > 0) ...[
          const SizedBox(height: 12),
          Text(
            'Payment method',
            style: theme.labelMedium?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final method in const [
                ('cash', 'Cash', Icons.payments_outlined),
                ('upi', 'UPI', Icons.qr_code_rounded),
                ('card', 'Card', Icons.credit_card_rounded),
                ('bank', 'Bank transfer', Icons.account_balance_outlined),
              ])
                _AssignChoicePill(
                  icon: method.$3,
                  label: method.$2,
                  selected: _paymentMode == method.$1,
                  enabled: !_saving,
                  onTap: () => setState(() => _paymentMode = method.$1),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        TextFormField(
          controller: _fields['due_date'],
          readOnly: true,
          onTap: _saving ? null : () => _pickDate('due_date'),
          decoration: InputDecoration(
            labelText: 'Due date (optional)',
            prefixIcon: const Icon(Icons.event_note_outlined),
            suffixIcon: _read('due_date').isEmpty
                ? const Icon(Icons.calendar_month_outlined, size: 20)
                : IconButton(
                    tooltip: 'Clear due date',
                    onPressed: _saving
                        ? null
                        : () => setState(_fields['due_date']!.clear),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
          ),
        ),
        if (_read('due_date').isEmpty && expiry != null) ...[
          const SizedBox(height: 6),
          Text(
            'Payment is due on ${DateFormat('d MMM yyyy').format(expiry)}.',
            style: theme.bodySmall,
          ),
        ],
      ],
    );
  }

  Widget _buildPriceBreakdownSection(
    BuildContext context,
    ({
      double base,
      double joining,
      double discount,
      double partial,
      double training,
      double total,
      double paid,
    })
    pricing,
  ) {
    final balanceDue = (pricing.total - pricing.paid).clamp(
      0.0,
      double.infinity,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _AssignSectionHeader(
          title: 'Price breakdown',
          subtitle: 'Live calculation including joining fees and overrides.',
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.stroke),
          ),
          child: Column(
            children: [
              _DetailLine(
                label: 'Plan price',
                value: _formatCurrency(pricing.base),
              ),
              const SizedBox(height: 8),
              _DetailLine(
                label: 'Joining fee',
                value: _formatCurrency(pricing.joining),
              ),
              if (pricing.discount > 0) ...[
                const SizedBox(height: 8),
                _DetailLine(
                  label: 'Discount',
                  value: '−${_formatCurrency(pricing.discount)}',
                ),
              ],
              if (pricing.partial > 0) ...[
                const SizedBox(height: 8),
                _DetailLine(
                  label: 'Partial month fee',
                  value: _formatCurrency(pricing.partial),
                ),
              ],
              if (pricing.training > 0) ...[
                const SizedBox(height: 8),
                _DetailLine(
                  label: 'Personal training',
                  value: _formatCurrency(pricing.training),
                ),
              ],
              const Divider(height: 20, color: AppColors.stroke),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.stroke),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: _MembershipMetricCell(
                          label: 'Total',
                          value: _formatCurrency(pricing.total),
                        ),
                      ),
                      const VerticalDivider(
                        width: 14,
                        thickness: 1,
                        color: AppColors.stroke,
                      ),
                      Expanded(
                        child: _MembershipMetricCell(
                          label: 'Paid',
                          value: _formatCurrency(pricing.paid),
                          highlightColor: AppColors.primary,
                        ),
                      ),
                      const VerticalDivider(
                        width: 14,
                        thickness: 1,
                        color: AppColors.stroke,
                      ),
                      Expanded(
                        child: _MembershipMetricCell(
                          label: 'Balance due',
                          value: _formatCurrency(balanceDue),
                          highlightColor: balanceDue > 0
                              ? AppColors.warning
                              : AppColors.success,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _loadError != null || _pickingMember) {
      return PopScope(
        canPop: !_saving,
        child: AttendanceSheetFrame(
          title: 'Assign membership',
          busy: _saving,
          dividerColor: AppColors.stroke,
          child: _loading
              ? const LoadingState(label: 'Loading membership options…')
              : _loadError != null
              ? ErrorState(message: _loadError!, onRetry: _loadOptions)
              : AttendanceMemberList(
                  members: _members,
                  selectedId: _memberId,
                  onSelected: _selectMember,
                ),
        ),
      );
    }

    final plan = _plan;
    final pricing = _pricing;
    final expiry = _expiry;
    final theme = Theme.of(context);
    final balanceDue = (pricing.total - pricing.paid).clamp(
      0.0,
      double.infinity,
    );
    final submitLabel = _saving
        ? 'Assigning…'
        : (_currentOperational == null
              ? 'Assign membership'
              : (_assignMode == _AssignMode.replaceCurrent
                    ? 'Replace & assign'
                    : 'Schedule next cycle'));

    return PopScope(
      canPop: !_saving,
      child: AttendanceSheetFrame(
        title: 'Assign membership',
        busy: _saving,
        dividerColor: AppColors.stroke,
        child: Column(
          children: [
            Expanded(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildMemberAndBranchSection(context),
                      const SizedBox(height: 20),
                      const Divider(height: 1, color: AppColors.stroke),
                      const SizedBox(height: 20),
                      _buildPlanSelectorSection(context),
                      if (plan != null) ...[
                        const SizedBox(height: 20),
                        const Divider(height: 1, color: AppColors.stroke),
                        const SizedBox(height: 20),
                        _buildScheduleSection(context, expiry),
                        const SizedBox(height: 20),
                        const Divider(height: 1, color: AppColors.stroke),
                        const SizedBox(height: 20),
                        _buildPaymentSection(
                          context,
                          pricing.total,
                          pricing.paid,
                          expiry,
                        ),
                        const SizedBox(height: 16),
                        _buildAdjustments(pricing.base, pricing.training),
                        const SizedBox(height: 20),
                        const Divider(height: 1, color: AppColors.stroke),
                        const SizedBox(height: 20),
                        _buildPriceBreakdownSection(context, pricing),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1, color: AppColors.stroke),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    if (plan != null)
                      _DetailLine(
                        label: 'Balance after payment',
                        value: _formatCurrency(balanceDue),
                      ),
                    if (_submitError case final error?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    GradientButton(
                      label: submitLabel,
                      icon: Icons.check_rounded,
                      loading: _saving,
                      expanded: true,
                      onPressed:
                          _saving ||
                              plan == null ||
                              _memberId == null ||
                              !_branches.any(
                                (branch) => _mInt(branch['id']) == _branchId,
                              )
                          ? null
                          : _submit,
                    ),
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

class _AssignSectionHeader extends StatelessWidget {
  const _AssignSectionHeader({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(subtitle, style: theme.bodySmall),
      ],
    );
  }
}

class _AssignChoicePill extends StatelessWidget {
  const _AssignChoicePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.10)
          : AppColors.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.stroke,
          width: selected ? 1.4 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? Icons.check_circle_rounded : icon,
                size: 15,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.labelMedium?.copyWith(
                    color: selected ? AppColors.primary : AppColors.textPrimary,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
