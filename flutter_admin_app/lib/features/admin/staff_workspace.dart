import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'gym_media_manager.dart';
import 'team_roster_summary.dart';

Map<String, dynamic> _staffMap(Object? value) =>
    Map<String, dynamic>.from(value as Map? ?? const {});

int? _staffId(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

bool _isStaffPermissionDenied(Object? error) {
  final message = error?.toString().toLowerCase() ?? '';
  return message.contains('403') ||
      message.contains('forbidden') ||
      message.contains('unauthorized');
}

class _StaffPermissionSpec {
  const _StaffPermissionSpec({
    required this.key,
    required this.shortLabel,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.equivalents,
  });

  final String key;
  final String shortLabel;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<String> equivalents;
}

const List<_StaffPermissionSpec> _kStaffPermissionSpecs = <_StaffPermissionSpec>[
  _StaffPermissionSpec(
    key: 'manage_attendance',
    shortLabel: 'Attendance',
    title: 'Manage Attendance & Devices',
    subtitle: 'Manual check-ins, corrections, and terminal status',
    icon: Icons.qr_code_scanner_rounded,
    equivalents: ['manage_attendance', 'attendance.manage'],
  ),
  _StaffPermissionSpec(
    key: 'manage_members',
    shortLabel: 'Members',
    title: 'Manage Members & Self-Enrollment',
    subtitle: 'Member profiles, enrollments, and QR links',
    icon: Icons.groups_rounded,
    equivalents: ['manage_members', 'member.manage', 'membership.manage'],
  ),
  _StaffPermissionSpec(
    key: 'view_billing',
    shortLabel: 'View Billing',
    title: 'View Billing & Pending Dues',
    subtitle: 'Inspect invoices, payment history, and open dues',
    icon: Icons.receipt_long_rounded,
    equivalents: ['view_billing', 'payment.view', 'payment.manage'],
  ),
  _StaffPermissionSpec(
    key: 'collect_payment',
    shortLabel: 'Collect Payments',
    title: 'Collect Payments & Payouts',
    subtitle: 'Record receipts, renewals, and settlement entries',
    icon: Icons.payments_rounded,
    equivalents: ['collect_payment', 'payment.manage'],
  ),
  _StaffPermissionSpec(
    key: 'edit_custom_fee',
    shortLabel: 'Custom Fees',
    title: 'Edit Custom Fees & Discounts',
    subtitle: 'Adjust member-specific discounts and PT add-ons',
    icon: Icons.tune_rounded,
    equivalents: ['edit_custom_fee', 'payment.manage'],
  ),
  _StaffPermissionSpec(
    key: 'manage_trainers',
    shortLabel: 'Trainers',
    title: 'Manage Trainers & Assignments',
    subtitle: 'Coaching roster and member-trainer assignments',
    icon: Icons.fitness_center_rounded,
    equivalents: ['manage_trainers', 'trainer.manage'],
  ),
  _StaffPermissionSpec(
    key: 'send_announcements',
    shortLabel: 'Announcements',
    title: 'Send Announcements & Campaigns',
    subtitle: 'Publish club notices and outreach updates',
    icon: Icons.campaign_rounded,
    equivalents: [
      'send_announcements',
      'announcement.manage',
      'notification.manage',
    ],
  ),
  _StaffPermissionSpec(
    key: 'view_reports',
    shortLabel: 'Reports',
    title: 'View Reports & Audit Logs',
    subtitle: 'Revenue, attendance trends, and activity logs',
    icon: Icons.analytics_rounded,
    equivalents: ['view_reports', 'report.view', 'audit.view'],
  ),
  _StaffPermissionSpec(
    key: 'manage_staff',
    shortLabel: 'Staff & Settings',
    title: 'Manage Staff & Gym Settings',
    subtitle: 'Front-desk accounts and operational policies',
    icon: Icons.badge_rounded,
    equivalents: ['manage_staff', 'staff.manage', 'gym.settings.manage'],
  ),
];

String _permissionShortLabel(String key) {
  for (final spec in _kStaffPermissionSpecs) {
    if (spec.key == key) return spec.shortLabel;
  }
  return key
      .split('_')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}

bool _isBranchManagerRecord(Map<String, dynamic> staff) {
  final roles = (staff['roles'] as List<dynamic>? ?? const [])
      .map((entry) => entry.toString())
      .toList();
  if (roles.contains('branch_manager')) return true;
  return staff['role']?.toString() == 'branch_manager';
}

List<Map<String, dynamic>> _scopedStaffBranches(
  Map<String, dynamic> staff,
  int? activeGymId,
  List<Map<String, dynamic>> gymBranches,
) {
  final rawBranches = (staff['branches'] as List<dynamic>? ?? const [])
      .map(_staffMap)
      .where(
        (branch) =>
            activeGymId == null ||
            branch['gym_id'] == null ||
            _staffId(branch['gym_id']) == activeGymId,
      )
      .toList();
  if (rawBranches.isNotEmpty) return rawBranches;

  final assignments = (staff['staff_assignments'] as List<dynamic>? ?? const [])
      .map(_staffMap)
      .where(
        (assignment) =>
            activeGymId == null || _staffId(assignment['gym_id']) == activeGymId,
      )
      .toList();
  final assignedIds = assignments
      .map((entry) => _staffId(entry['branch_id']))
      .whereType<int>()
      .toSet();
  return gymBranches
      .where((branch) => assignedIds.contains(_staffId(branch['id'])))
      .toList();
}

List<String> _scopedStaffPermissions(
  Map<String, dynamic> staff,
  int? activeGymId,
) {
  final direct = (staff['custom_permissions'] as List<dynamic>? ?? const [])
      .map((entry) => entry.toString())
      .where((entry) => entry.isNotEmpty);
  final assignments = (staff['staff_assignments'] as List<dynamic>? ?? const [])
      .map(_staffMap)
      .where(
        (assignment) =>
            activeGymId == null || _staffId(assignment['gym_id']) == activeGymId,
      );
  final scoped = assignments.expand(
    (assignment) =>
        (assignment['custom_permissions'] as List<dynamic>? ?? const [])
            .map((entry) => entry.toString())
            .where((entry) => entry.isNotEmpty),
  );
  return <String>{...direct, ...scoped}.toList();
}

enum _StaffStatusTab { all, active, inactive }

class GymStaffWorkspace extends StatefulWidget {
  const GymStaffWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<GymStaffWorkspace> createState() => _GymStaffWorkspaceState();
}

class _GymStaffWorkspaceState extends State<GymStaffWorkspace> {
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _branches = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _busy = false;
  String? _error;
  int _page = 1;
  int _lastPage = 1;
  _StaffStatusTab _selectedTab = _StaffStatusTab.all;
  String _selectedRoleFilter = '';
  int? _selectedBranchFilter;

  bool get _hasMore => _page < _lastPage;

  bool get _canManageStaff =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.activeRole == 'platform_admin' ||
      widget.appUser.hasAnyPermission(const ['staff.manage', 'manage_staff']);

  bool get _hasExtraFilters =>
      _selectedRoleFilter.isNotEmpty || _selectedBranchFilter != null;

  @override
  void initState() {
    super.initState();
    _selectedBranchFilter = widget.repository.activeBranchId;
    _loadInitial();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
      _page = 1;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection(
          '/gym/staff',
          page: 1,
          perPage: 100,
        ),
      ]);
      if (!mounted) return;
      final branches = results[0].items;
      final staffPage = results[1];
      setState(() {
        _branches = branches;
        if (_selectedBranchFilter != null &&
            !branches.any(
              (b) => _staffId(b['id']) == _selectedBranchFilter,
            )) {
          _selectedBranchFilter = null;
        }
        _items = staffPage.items;
        _page = staffPage.currentPage;
        _lastPage = staffPage.lastPage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadStaff({bool reset = true}) async {
    if (!reset && (_loading || _loadingMore || !_hasMore)) return;
    final nextPage = reset ? 1 : _page + 1;
    setState(() {
      if (reset) {
        _loading = true;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final response = await widget.repository.fetchCollection(
        '/gym/staff',
        page: nextPage,
        perPage: 100,
      );
      if (!mounted) return;
      setState(() {
        _items = reset ? response.items : [..._items, ...response.items];
        _page = response.currentPage;
        _lastPage = response.lastPage;
      });
    } catch (error) {
      if (!mounted) return;
      if (reset) {
        setState(() => _error = userFacingError(error));
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _filteredItems() {
    final query = _searchController.text.trim().toLowerCase();
    final activeGymId = widget.repository.activeGymId;
    return _items.where((item) {
      final isActive = item['is_active'] != false;
      if (_selectedTab == _StaffStatusTab.active && !isActive) return false;
      if (_selectedTab == _StaffStatusTab.inactive && isActive) return false;

      final isManager = _isBranchManagerRecord(item);
      if (_selectedRoleFilter == 'branch_manager' && !isManager) return false;
      if (_selectedRoleFilter == 'gym_staff' && isManager) return false;

      if (_selectedBranchFilter != null) {
        final staffBranches = _scopedStaffBranches(
          item,
          activeGymId,
          _branches,
        );
        final matchesBranch = staffBranches.any(
          (branch) => _staffId(branch['id']) == _selectedBranchFilter,
        );
        if (!matchesBranch) return false;
      }

      if (query.isNotEmpty) {
        final haystack =
            '${item['name'] ?? ''} ${item['email'] ?? ''} ${item['phone'] ?? ''}'
                .toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _openCreateOrEditSheet([Map<String, dynamic>? staffItem]) async {
    Map<String, dynamic> prefill = staffItem ?? const {};
    final id = _staffId(staffItem?['id']);
    if (id != null) {
      setState(() => _busy = true);
      try {
        final detail = await widget.repository.fetchStaffDetail(id);
        if (detail.isNotEmpty) prefill = detail;
      } catch (_) {
        // Fall back to list payload when detail endpoint is unavailable.
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    if (!mounted) return;
    final saved = await showStaffFormSheet(
      context,
      appUser: widget.appUser,
      repository: widget.repository,
      branches: _branches,
      prefill: prefill,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            id == null
                ? 'Staff member added successfully.'
                : 'Staff member updated successfully.',
          ),
        ),
      );
      await _loadStaff(reset: true);
    }
  }

  Future<void> _toggleStaffStatus(Map<String, dynamic> item) async {
    final staffId = _staffId(item['id']);
    if (staffId == null || _busy) return;
    final activate = item['is_active'] == false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: activate ? 'Activate Staff' : 'Deactivate Staff',
        message:
            '${activate ? 'Activate' : 'Deactivate'} ${item['name'] ?? 'this staff member'}?',
        confirmLabel: activate ? 'Activate' : 'Deactivate',
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (activate) {
        await widget.repository.activateStaff(staffId);
      } else {
        await widget.repository.deactivateStaff(staffId);
      }
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Staff'} updated successfully.'),
        ),
      );
      await _loadStaff(reset: true);
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(userFacingError(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteStaff(Map<String, dynamic> item) async {
    final staffId = _staffId(item['id']);
    if (staffId == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: 'Remove Staff Member',
        message:
            'Remove ${item['name'] ?? 'this staff member'} from the gym staff roster?',
        confirmLabel: 'Remove',
        isDestructive: true,
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await widget.repository.deleteStaff(staffId);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Staff'} removed successfully.'),
        ),
      );
      await _loadStaff(reset: true);
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(userFacingError(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFilters() async {
    var roleFilter = _selectedRoleFilter;
    var branchFilter = _selectedBranchFilter;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, updateSheet) {
          final theme = Theme.of(context).textTheme;
          return DecoratedBox(
            decoration: const BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  24,
                  24,
                  24,
                  24 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: AppColors.textSecondary.withValues(
                            alpha: 0.18,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Staff filters',
                            style: theme.headlineSmall,
                          ),
                        ),
                        const AdminSheetCloseButton(
                          tooltip: 'Close staff filters',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Filter team members by operating role or assigned branch.',
                      style: theme.bodyMedium,
                    ),
                    const SizedBox(height: 20),
                    DropdownButtonFormField<String>(
                      initialValue: roleFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Operating role',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                      items: const [
                        DropdownMenuItem(value: '', child: Text('All roles')),
                        DropdownMenuItem(
                          value: 'branch_manager',
                          child: Text('Branch Manager'),
                        ),
                        DropdownMenuItem(
                          value: 'gym_staff',
                          child: Text('Gym Staff'),
                        ),
                      ],
                      onChanged: (value) =>
                          updateSheet(() => roleFilter = value ?? ''),
                    ),
                    if (_branches.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      DropdownButtonFormField<int>(
                        initialValue: branchFilter ?? 0,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Assigned branch',
                          prefixIcon: Icon(Icons.storefront_outlined),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('All branches'),
                          ),
                          for (final branch in _branches)
                            if (_staffId(branch['id']) != null)
                              DropdownMenuItem(
                                value: _staffId(branch['id'])!,
                                child: Text(
                                  branch['name']?.toString() ?? 'Branch',
                                ),
                              ),
                        ],
                        onChanged: (value) => updateSheet(
                          () => branchFilter = value == 0 ? null : value,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () => Navigator.pop(sheetContext, false),
                            child: const Text(
                              'Clear filters',
                              textAlign: TextAlign.center,
                            ),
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
      _selectedRoleFilter = applied ? roleFilter : '';
      _selectedBranchFilter = applied ? branchFilter : null;
    });
  }

  Widget _buildOverview(BuildContext context) {
    final totalCount = _loading && _items.isEmpty ? null : _items.length;
    final activeCount = _loading && _items.isEmpty
        ? null
        : _items.where((item) => item['is_active'] != false).length;
    final managerCount = _loading && _items.isEmpty
        ? null
        : _items.where(_isBranchManagerRecord).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TeamRosterSummary(metrics: {
          'Total staff': totalCount,
          'Active': activeCount,
          'Managers': managerCount,
        }),
        const Divider(height: 1, color: AppColors.stroke),
        const SizedBox(height: 12),
        if (_canManageStaff) ...[
          GradientButton(
            label: 'Add staff member',
            icon: Icons.person_add_alt_1_rounded,
            expanded: true,
            onPressed: _busy ? null : () => _openCreateOrEditSheet(),
          ),
          const SizedBox(height: 12),
        ],
        AtlasPillTabBar(
          surface: AppColors.surfaceOverlay,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            _buildTab(_StaffStatusTab.all, 'All', Icons.groups_rounded),
            _buildTab(
              _StaffStatusTab.active,
              'Active',
              Icons.verified_user_outlined,
            ),
            _buildTab(
              _StaffStatusTab.inactive,
              'Inactive',
              Icons.pause_circle_outline_rounded,
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  AtlasPillTab _buildTab(_StaffStatusTab tab, String label, IconData icon) {
    return AtlasPillTab(
      label: label,
      icon: icon,
      active: _selectedTab == tab,
      activeColor: AppColors.primary,
      activeBorderColor: AppColors.primaryBright,
      inactiveColor: AppColors.textSecondary,
      compact: true,
      onTap: () {
        if (_selectedTab == tab) return;
        setState(() => _selectedTab = tab);
      },
    );
  }

  Widget _buildSearchBar() {
    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _searchController,
            builder: (context, value, _) => TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search name, email, or phone',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: value.text.isEmpty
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
        ),
        const SizedBox(width: 8),
        AdminHeaderActionButton(
          icon: _hasExtraFilters
              ? Icons.filter_alt_rounded
              : Icons.tune_rounded,
          tooltip: _hasExtraFilters ? 'Staff filters applied' : 'Staff filters',
          onTap: _openFilters,
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context, {required bool filtering}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.badge_outlined,
              size: 21,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            filtering ? 'No matching staff members' : 'No staff members yet',
            style: Theme.of(context).textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            filtering
                ? 'Try adjusting your search, tab, or branch filter.'
                : 'Add front-desk staff or branch managers to delegate daily gym operations.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isStaffPermissionDenied(_error)) {
      return const EmptyState(
        title: 'Permission denied',
        message:
            'The current role does not have permission to view or manage gym staff.',
        icon: Icons.lock_outline_rounded,
      );
    }

    final visibleItems = _filteredItems();
    final filtering =
        _searchController.text.trim().isNotEmpty ||
        _selectedTab != _StaffStatusTab.all ||
        _hasExtraFilters;
    final sectionTitle = switch (_selectedTab) {
      _StaffStatusTab.all => 'Staff roster',
      _StaffStatusTab.active => 'Active staff',
      _StaffStatusTab.inactive => 'Inactive staff',
    };

    return RefreshIndicator(
      onRefresh: _loadInitial,
      color: AppColors.primary,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildOverview(context)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(sectionTitle, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  _buildSearchBar(),
                ],
              ),
            ),
          ),
          if (_loading && _items.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingState(label: 'Loading staff roster…'),
            )
          else if (_error != null && _items.isEmpty)
            SliverToBoxAdapter(
              child: ErrorState(message: _error!, onRetry: _loadInitial),
            )
          else if (visibleItems.isEmpty)
            SliverToBoxAdapter(
              child: _buildEmptyState(context, filtering: filtering),
            )
          else
            SliverList.builder(
              itemCount: visibleItems.length,
              itemBuilder: (context, index) {
                final item = visibleItems[index];
                return _StaffEntryCard(
                  item: item,
                  activeGymId: widget.repository.activeGymId,
                  gymBranches: _branches,
                  busy: _busy,
                  onEdit: _canManageStaff
                      ? () => _openCreateOrEditSheet(item)
                      : null,
                  onToggleStatus: _canManageStaff
                      ? () => _toggleStaffStatus(item)
                      : null,
                  onDelete: _canManageStaff ? () => _deleteStaff(item) : null,
                );
              },
            ),
          if (_hasMore && _error == null)
            SliverToBoxAdapter(
              child: Center(
                child: GradientButton(
                  label: 'Load more staff',
                  icon: Icons.expand_more_rounded,
                  variant: GradientButtonVariant.secondary,
                  loading: _loadingMore,
                  onPressed: () => _loadStaff(reset: false),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }
}

class _StaffEntryCard extends StatelessWidget {
  const _StaffEntryCard({
    required this.item,
    required this.activeGymId,
    required this.gymBranches,
    this.busy = false,
    this.onEdit,
    this.onToggleStatus,
    this.onDelete,
  });

  final Map<String, dynamic> item;
  final int? activeGymId;
  final List<Map<String, dynamic>> gymBranches;
  final bool busy;
  final VoidCallback? onEdit;
  final VoidCallback? onToggleStatus;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final isActive = item['is_active'] != false;
    final isManager = _isBranchManagerRecord(item);
    final roleLabel = isManager ? 'Branch Manager' : 'Gym Staff';
    final branches = _scopedStaffBranches(item, activeGymId, gymBranches);
    final branchNames = branches
        .map((branch) => branch['name']?.toString().trim() ?? '')
        .where((name) => name.isNotEmpty)
        .toList();
    final branchSummary = branchNames.isEmpty
        ? 'All gym branches'
        : branchNames.length == 1
        ? branchNames.first
        : '${branchNames.first} +${branchNames.length - 1}';
    final permissions = _scopedStaffPermissions(item, activeGymId);

    final contactParts = <String>[
      if (item['email']?.toString().trim().isNotEmpty == true)
        item['email'].toString().trim(),
      if (item['phone']?.toString().trim().isNotEmpty == true)
        item['phone'].toString().trim(),
    ];

    final hasActions =
        onEdit != null || onToggleStatus != null || onDelete != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: item['name']?.toString() ?? 'Staff member',
        subtitle: contactParts.isEmpty ? null : contactParts.join(' · '),
        icon: isManager ? Icons.manage_accounts_rounded : Icons.badge_rounded,
        badge: StatusBadge(
          label: isActive ? 'Active' : 'Inactive',
          color: isActive ? AppColors.success : AppColors.warning,
        ),
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _metricCell(theme, 'Role', roleLabel),
                  const VerticalDivider(width: 1, color: AppColors.stroke),
                  const SizedBox(width: 12),
                  _metricCell(theme, 'Branch scope', branchSummary),
                ],
              ),
            ),
            const Divider(height: 16, color: AppColors.stroke),
            if (permissions.isEmpty)
              Text(
                isManager
                    ? 'Branch manager operational access'
                    : 'Standard front-desk access',
                style: theme.bodySmall,
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final permission in permissions)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Text(
                        _permissionShortLabel(permission),
                        style: theme.labelSmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
        actions: !hasActions
            ? null
            : Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                runSpacing: 4,
                children: [
                  if (onEdit != null)
                    TextButton.icon(
                      onPressed: busy ? null : onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('Edit'),
                    ),
                  if (onToggleStatus != null)
                    TextButton.icon(
                      onPressed: busy ? null : onToggleStatus,
                      icon: const Icon(
                        Icons.power_settings_new_rounded,
                        size: 17,
                      ),
                      label: Text(isActive ? 'Deactivate' : 'Activate'),
                    ),
                  if (onDelete != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.error,
                      ),
                      onPressed: busy ? null : onDelete,
                      icon: const Icon(Icons.delete_outline_rounded, size: 17),
                      label: const Text('Delete'),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _metricCell(TextTheme theme, String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.titleSmall,
          ),
        ],
      ),
    );
  }
}

Future<bool?> showStaffFormSheet(
  BuildContext context, {
  required AppUser appUser,
  required AdminRepository repository,
  List<Map<String, dynamic>>? branches,
  Map<String, dynamic> prefill = const {},
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) => _StaffFormSheet(
    appUser: appUser,
    repository: repository,
    initialBranches: branches,
    prefill: prefill,
  ),
);

class _StaffFormSheet extends StatefulWidget {
  const _StaffFormSheet({
    required this.appUser,
    required this.repository,
    required this.initialBranches,
    required this.prefill,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final List<Map<String, dynamic>>? initialBranches;
  final Map<String, dynamic> prefill;

  @override
  State<_StaffFormSheet> createState() => _StaffFormSheetState();
}

class _StaffFormSheetState extends State<_StaffFormSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _passwordController;
  late final TextEditingController _confirmPasswordController;
  late final TextEditingController _lookupController;

  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _eligibleUsers = const [];
  Map<String, dynamic>? _selectedEligibleUser;
  final Set<int> _selectedBranchIds = <int>{};
  final Set<String> _selectedPermissions = <String>{};

  late String _userMode;
  late String _role;
  Uint8List? _pickedPhotoBytes;
  bool _loadingBranches = true;
  bool _lookupBusy = false;
  bool _saving = false;
  bool _obscurePassword = true;
  String? _lookupError;
  String? _submitError;

  bool get _isEditing => _staffId(widget.prefill['id']) != null;

  List<String> get _roleOptions => widget.appUser.activeRole == 'gym_owner'
      ? const ['gym_staff', 'branch_manager']
      : const ['gym_staff'];

  List<_StaffPermissionSpec> get _availablePermissions {
    if (widget.appUser.activeRole == 'gym_owner' ||
        (widget.appUser.activeRole == 'branch_manager' &&
            widget.appUser.permissions.isEmpty)) {
      return _kStaffPermissionSpecs;
    }
    return _kStaffPermissionSpecs
        .where(
          (spec) => widget.appUser.hasAnyPermission(spec.equivalents),
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    final activeGymId = widget.repository.activeGymId;
    final scopedAssignments =
        (widget.prefill['staff_assignments'] as List<dynamic>? ?? const [])
            .map(_staffMap)
            .where(
              (assignment) =>
                  activeGymId == null ||
                  _staffId(assignment['gym_id']) == activeGymId,
            )
            .toList();

    _userMode = _isEditing
        ? 'new'
        : (widget.prefill['existing_user_id'] != null ? 'existing' : 'new');
    final initialRole = _isBranchManagerRecord(widget.prefill)
        ? 'branch_manager'
        : (widget.prefill['role']?.toString() ?? 'gym_staff');
    _role = _roleOptions.contains(initialRole)
        ? initialRole
        : _roleOptions.first;

    _nameController = TextEditingController(
      text: widget.prefill['name']?.toString() ?? '',
    );
    _emailController = TextEditingController(
      text: widget.prefill['email']?.toString() ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.prefill['phone']?.toString() ?? '',
    );
    _passwordController = TextEditingController();
    _confirmPasswordController = TextEditingController();
    _lookupController = TextEditingController();

    final seededBranches = <int>{
      ...((widget.prefill['branch_ids'] as List<dynamic>? ?? const [])
          .map(_staffId)
          .whereType<int>()),
      ...((widget.prefill['branches'] as List<dynamic>? ?? const [])
          .map(_staffMap)
          .where(
            (branch) =>
                activeGymId == null ||
                branch['gym_id'] == null ||
                _staffId(branch['gym_id']) == activeGymId,
          )
          .map((branch) => _staffId(branch['id']))
          .whereType<int>()),
      ...(scopedAssignments
          .map((entry) => _staffId(entry['branch_id']))
          .whereType<int>()),
    };
    if (!_isEditing &&
        seededBranches.isEmpty &&
        widget.repository.activeBranchId != null) {
      seededBranches.add(widget.repository.activeBranchId!);
    }
    _selectedBranchIds.addAll(seededBranches);

    _selectedPermissions.addAll(
      _scopedStaffPermissions(widget.prefill, activeGymId),
    );

    final providedBranches = widget.initialBranches;
    if (providedBranches != null && providedBranches.isNotEmpty) {
      _branches = providedBranches;
      _loadingBranches = false;
    } else {
      _loadBranches();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _lookupController.dispose();
    super.dispose();
  }

  Future<void> _loadBranches() async {
    setState(() => _loadingBranches = true);
    try {
      final response = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      if (!mounted) return;
      setState(() => _branches = response.items);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitError = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loadingBranches = false);
    }
  }

  Future<void> _searchExistingUsers() async {
    final query = _lookupController.text.trim();
    if (query.length < 2) {
      setState(
        () => _lookupError =
            'Enter at least 2 characters (name, email, or phone) to search.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _lookupBusy = true;
      _lookupError = null;
    });
    try {
      final users = await widget.repository.searchEligibleUsers(
        targetType: 'staff',
        query: query,
      );
      if (!mounted) return;
      setState(() {
        _eligibleUsers = users;
        if (users.isEmpty) {
          _lookupError = 'No eligible Gym Atlas users matched "$query".';
        } else if (users.length == 1) {
          _selectedEligibleUser = users.first;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _lookupError = userFacingError(error));
    } finally {
      if (mounted) setState(() => _lookupBusy = false);
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _submitError = null);

    if (_userMode == 'existing' && !_isEditing) {
      if (_staffId(_selectedEligibleUser?['id']) == null) {
        setState(
          () => _submitError =
              'Search and select an existing Gym Atlas user to continue.',
        );
        return;
      }
    } else if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    if (_role == 'branch_manager' && _selectedBranchIds.isEmpty) {
      setState(
        () => _submitError = 'Select at least one branch for a branch manager.',
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final staffId = _staffId(widget.prefill['id']);
      final payload = <String, dynamic>{
        'role': _role,
        'branch_ids': _selectedBranchIds.toList(),
        'custom_permissions': _selectedPermissions.toList(),
      };

      if (_userMode == 'existing' && !_isEditing) {
        payload['existing_user_id'] = _staffId(_selectedEligibleUser!['id']);
      } else {
        payload['name'] = _nameController.text.trim();
        payload['email'] = _emailController.text.trim();
        if (_phoneController.text.trim().isNotEmpty) {
          payload['phone'] = _phoneController.text.trim();
        }
        if (_passwordController.text.trim().isNotEmpty) {
          payload['password'] = _passwordController.text.trim();
          payload['password_confirmation'] = _confirmPasswordController.text
              .trim();
        }
      }

      if (staffId == null) {
        await widget.repository.createStaff(
          payload,
          profilePhotoBytes: _pickedPhotoBytes,
        );
      } else {
        await widget.repository.updateStaff(
          staffId,
          payload,
          profilePhotoBytes: _pickedPhotoBytes,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitError = userFacingError(error);
        _saving = false;
      });
    }
  }

  Widget _buildIdentitySection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isEditing) ...[
          AtlasPillTabBar(
            surface: AppColors.surfaceSoft,
            borderColor: AppColors.stroke,
            expand: true,
            children: [
              AtlasPillTab(
                label: 'New account',
                icon: Icons.person_add_alt_1_rounded,
                active: _userMode == 'new',
                activeColor: AppColors.primary,
                activeBorderColor: AppColors.primaryBright,
                inactiveColor: AppColors.textSecondary,
                compact: true,
                onTap: _saving
                    ? () {}
                    : () => setState(() {
                        _userMode = 'new';
                        _lookupError = null;
                      }),
              ),
              AtlasPillTab(
                label: 'Existing user',
                icon: Icons.person_search_rounded,
                active: _userMode == 'existing',
                activeColor: AppColors.primary,
                activeBorderColor: AppColors.primaryBright,
                inactiveColor: AppColors.textSecondary,
                compact: true,
                onTap: _saving
                    ? () {}
                    : () => setState(() {
                        _userMode = 'existing';
                        _submitError = null;
                      }),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (_userMode == 'existing' && !_isEditing) ...[
          if (_selectedEligibleUser != null)
            Material(
              color: AppColors.primary.withValues(alpha: 0.06),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: AppColors.primary.withValues(alpha: 0.30),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: AttendanceMemberTile(
                member: _selectedEligibleUser!,
                selected: true,
                trailing: TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() => _selectedEligibleUser = null),
                  child: const Text('Change'),
                ),
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lookupController,
                    enabled: !_saving && !_lookupBusy,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _searchExistingUsers(),
                    decoration: const InputDecoration(
                      labelText: 'Find existing Gym Atlas user',
                      hintText: 'Name, email, or phone',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AdminHeaderActionButton(
                  icon: _lookupBusy
                      ? Icons.hourglass_top_rounded
                      : Icons.arrow_forward_rounded,
                  tooltip: 'Search eligible users',
                  onTap: _lookupBusy ? () {} : _searchExistingUsers,
                ),
              ],
            ),
            if (_lookupError != null) ...[
              const SizedBox(height: 8),
              Text(
                _lookupError!,
                style: theme.bodySmall?.copyWith(color: AppColors.error),
              ),
            ],
            if (_eligibleUsers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Material(
                color: AppColors.surfaceSoft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.stroke),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < _eligibleUsers.length; i++) ...[
                      AttendanceMemberTile(
                        member: _eligibleUsers[i],
                        onTap: () => setState(() {
                          _selectedEligibleUser = _eligibleUsers[i];
                          _submitError = null;
                        }),
                      ),
                      if (i < _eligibleUsers.length - 1)
                        const Divider(height: 1, color: AppColors.stroke),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ] else ...[
          AdminProfilePhotoField(
            label: 'staff photo',
            selectedBytes: _pickedPhotoBytes,
            existingUrl: widget.prefill['avatar']?.toString(),
            onPicked: (bytes) => setState(() => _pickedPhotoBytes = bytes),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _nameController,
            enabled: !_saving,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Full name',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
            validator: (value) => (value ?? '').trim().isEmpty
                ? 'Staff name is required'
                : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _emailController,
            enabled: !_saving,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email address',
              prefixIcon: Icon(Icons.alternate_email_rounded),
            ),
            validator: (value) {
              final text = (value ?? '').trim();
              if (text.isEmpty) return 'Email address is required';
              if (!text.contains('@')) return 'Enter a valid email address';
              return null;
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _phoneController,
            enabled: !_saving,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Phone (optional)',
              prefixIcon: Icon(Icons.phone_outlined),
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _passwordController,
            enabled: !_saving,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: _isEditing
                  ? 'New password (optional)'
                  : 'Password (optional)',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                ),
              ),
            ),
            validator: (value) {
              final text = (value ?? '').trim();
              if (text.isNotEmpty && text.length < 8) {
                return 'Password must be at least 8 characters';
              }
              return null;
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _confirmPasswordController,
            enabled: !_saving,
            obscureText: _obscurePassword,
            decoration: const InputDecoration(
              labelText: 'Confirm password',
              prefixIcon: Icon(Icons.verified_user_outlined),
            ),
            validator: (value) {
              final pwd = _passwordController.text.trim();
              final confirm = (value ?? '').trim();
              if (pwd.isNotEmpty && confirm != pwd) {
                return 'Passwords do not match';
              }
              return null;
            },
          ),
        ],
      ],
    );
  }

  Widget _buildRoleSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Operating role', style: theme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Choose how this team member operates across your gym.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _roleOptions.length; i++) ...[
          () {
            final option = _roleOptions[i];
            final selected = _role == option;
            final isManager = option == 'branch_manager';
            return InkWell(
              onTap: _saving ? null : () => setState(() => _role = option),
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
                        isManager
                            ? Icons.manage_accounts_rounded
                            : Icons.badge_rounded,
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
                            isManager ? 'Branch Manager' : 'Gym Staff',
                            style: theme.titleSmall?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isManager
                                ? 'Leads assigned branches, floor staff, and daily reports'
                                : 'Handles front-desk check-ins, members, and granted tasks',
                            style: theme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: selected
                          ? AppColors.primary
                          : AppColors.strokeStrong,
                    ),
                  ],
                ),
              ),
            );
          }(),
          if (i < _roleOptions.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildBranchSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final validBranches = _branches
        .where((branch) => _staffId(branch['id']) != null)
        .toList();
    final allBranchIds = validBranches
        .map((branch) => _staffId(branch['id'])!)
        .toSet();
    final allSelected =
        allBranchIds.isNotEmpty &&
        _selectedBranchIds.containsAll(allBranchIds);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Branch scope', style: theme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    _role == 'branch_manager'
                        ? 'Select at least one branch to manage'
                        : 'Assign specific branches or leave empty for gym-wide desk scope',
                    style: theme.bodySmall,
                  ),
                ],
              ),
            ),
            if (validBranches.length > 1)
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        if (allSelected) {
                          _selectedBranchIds.clear();
                        } else {
                          _selectedBranchIds
                            ..clear()
                            ..addAll(allBranchIds);
                        }
                      }),
                child: Text(allSelected ? 'Clear' : 'Select all'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loadingBranches && validBranches.isEmpty)
          const LoadingState(label: 'Loading branches…')
        else if (validBranches.isEmpty)
          Text(
            'No branches configured yet for this gym.',
            style: theme.bodySmall,
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final branch in validBranches)
                () {
                  final id = _staffId(branch['id'])!;
                  final selected = _selectedBranchIds.contains(id);
                  return InkWell(
                    onTap: _saving
                        ? null
                        : () => setState(() {
                            selected
                                ? _selectedBranchIds.remove(id)
                                : _selectedBranchIds.add(id);
                          }),
                    borderRadius: BorderRadius.circular(14),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.primary.withValues(alpha: 0.10)
                            : AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected
                              ? AppColors.primary
                              : AppColors.stroke,
                          width: selected ? 1.4 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.storefront_outlined,
                            size: 16,
                            color: selected
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              branch['name']?.toString() ?? 'Branch',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.labelLarge?.copyWith(
                                color: selected
                                    ? AppColors.primary
                                    : AppColors.textPrimary,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }(),
            ],
          ),
      ],
    );
  }

  Widget _buildPermissionsSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final available = _availablePermissions;
    final allKeys = available.map((spec) => spec.key).toSet();
    final allGranted =
        allKeys.isNotEmpty && _selectedPermissions.containsAll(allKeys);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Permissions', style: theme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    'Grant desk and floor capabilities for this staff member.',
                    style: theme.bodySmall,
                  ),
                ],
              ),
            ),
            if (available.isNotEmpty)
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        if (allGranted) {
                          _selectedPermissions.clear();
                        } else {
                          _selectedPermissions
                            ..clear()
                            ..addAll(allKeys);
                        }
                      }),
                child: Text(allGranted ? 'Clear' : 'Grant all'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (available.isEmpty)
          Text(
            'Your current role cannot grant additional staff permissions.',
            style: theme.bodySmall,
          )
        else
          Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.stroke),
            ),
            child: Column(
              children: [
                for (var i = 0; i < available.length; i++) ...[
                  () {
                    final spec = available[i];
                    final selected = _selectedPermissions.contains(spec.key);
                    return InkWell(
                      onTap: _saving
                          ? null
                          : () => setState(() {
                              selected
                                  ? _selectedPermissions.remove(spec.key)
                                  : _selectedPermissions.add(spec.key);
                            }),
                      borderRadius: BorderRadius.vertical(
                        top: i == 0 ? const Radius.circular(18) : Radius.zero,
                        bottom: i == available.length - 1
                            ? const Radius.circular(18)
                            : Radius.zero,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: selected
                                    ? AppColors.primary.withValues(alpha: 0.12)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: selected
                                      ? AppColors.primary.withValues(
                                          alpha: 0.24,
                                        )
                                      : AppColors.stroke,
                                ),
                              ),
                              child: Icon(
                                spec.icon,
                                size: 17,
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
                                    spec.title,
                                    style: theme.titleSmall?.copyWith(
                                      color: AppColors.textPrimary,
                                      fontWeight: selected
                                          ? FontWeight.w800
                                          : FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(spec.subtitle, style: theme.bodySmall),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 20,
                              color: selected
                                  ? AppColors.primary
                                  : AppColors.strokeStrong,
                            ),
                          ],
                        ),
                      ),
                    );
                  }(),
                  if (i < available.length - 1)
                    const Divider(
                      height: 1,
                      indent: 58,
                      color: AppColors.stroke,
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final sheetTitle = _isEditing ? 'Edit staff member' : 'Add staff member';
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
                    _buildRoleSection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildBranchSection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildPermissionsSection(context),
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
                    : (_isEditing ? 'Save changes' : 'Add staff member'),
                icon: _isEditing
                    ? Icons.check_rounded
                    : Icons.person_add_alt_1_rounded,
                expanded: true,
                loading: _saving,
                onPressed: _saving ? null : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
