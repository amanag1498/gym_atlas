import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart'
    show PrivacyConsentDialog, PrivacyRequestsDialog;
import 'package:gym_flutter_core/metric_trend_chart.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/user_facing_error.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/models/session_models.dart';
import '../../core/widgets/common_widgets.dart';
import '../auth/session_controller.dart';
import 'admin_repository.dart';
import 'diet_plans_workspace.dart';
import 'communications_workspace.dart';
import 'notification_preferences_sheet.dart';
import 'gym_media_manager.dart';
import 'gym_operations_workspace.dart';
import 'gym_rewards_workspace.dart';
import 'compensation_workspace.dart';
import 'self_enrollment_workspace.dart';
import 'member_import_sheet.dart';
import 'attendance_corrections_sheet.dart';
import 'admin_file_export.dart';

Map<String, dynamic> _recordMap(Object? value) {
  return Map<String, dynamic>.from(value as Map? ?? const {});
}

int? _paymentMembershipMemberId(Map<String, dynamic> membership) =>
    (membership['member_id'] as num?)?.toInt() ??
    (_recordMap(membership['member'])['id'] as num?)?.toInt();

bool _isPermissionError(Object? error) {
  final message = error?.toString().toLowerCase() ?? '';
  return message.contains('403') ||
      message.contains('permission') ||
      message.contains('forbidden') ||
      message.contains('not authorized');
}

bool _hasAnyAdminPermission(AppUser appUser, List<String> permissions) {
  if (appUser.activeRole == 'gym_owner') {
    return true;
  }
  if (appUser.activeRole == 'branch_manager' && appUser.permissions.isEmpty) {
    return true;
  }

  return appUser.hasAnyPermission(permissions);
}

class AdminShellScreen extends StatefulWidget {
  const AdminShellScreen({
    super.key,
    this.initialDestinationTitle,
    this.repository,
  });

  final String? initialDestinationTitle;
  final AdminRepository? repository;

  @override
  State<AdminShellScreen> createState() => _AdminShellScreenState();
}

class _AdminShellScreenState extends State<AdminShellScreen> {
  late AdminRepository _repository;
  bool _initialized = false;
  String _selectedTitle = 'Dashboard';
  bool _initialDestinationApplied = false;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _dashboard = const {};
  List<Map<String, dynamic>> _contextGyms = const [];
  List<Map<String, dynamic>> _contextBranches = const [];
  int? _selectedGymId;
  int? _selectedBranchId;
  int _scopeRevision = 0;
  int _dashboardRequest = 0;
  int _contextRequest = 0;
  bool _contextReady = false;
  String? _contextError;
  Map<String, dynamic>? _scopePermissions;
  Set<String> _directPermissions = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = context.read<SessionController>();
    _repository =
        widget.repository ?? AdminRepository(session.authenticatedClient);
    if (!_initialized) {
      _initialized = true;
      _initializeScopeAndLoad();
    }
  }

  @override
  void didUpdateWidget(covariant AdminShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextDestination = widget.initialDestinationTitle;
    if (nextDestination != oldWidget.initialDestinationTitle &&
        nextDestination != null &&
        nextDestination.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.initialDestinationTitle == nextDestination) {
          _openDashboardSection(nextDestination);
        }
      });
    }
  }

  List<Map<String, dynamic>> _branchesForGym(
    int? gymId,
    List<Map<String, dynamic>> gyms,
  ) {
    for (final gym in gyms) {
      if (gym['id'] == gymId) {
        return (gym['branches'] as List? ?? const [])
            .whereType<Map>()
            .map((branch) => Map<String, dynamic>.from(branch))
            .toList();
      }
    }
    return const [];
  }

  Future<bool> _refreshGymContext({bool restore = false}) async {
    final session = context.read<SessionController>();
    final user = session.user;
    if (user == null) return false;
    final request = ++_contextRequest;
    if (!user.isGymSideAdmin) {
      setState(() => _contextReady = true);
      return true;
    }
    final saved = restore ? await session.readWorkspaceScope(user) : null;
    if (!mounted || request != _contextRequest) return false;

    try {
      final ctx = await _repository.fetchGymContext();
      if (!mounted || request != _contextRequest) return false;

      final gyms = (ctx['gyms'] as List? ?? const [])
          .whereType<Map>()
          .map((gym) => Map<String, dynamic>.from(gym))
          .toList();
      var gymId = _selectedGymId ?? saved?.gymId;
      if (!gyms.any((gym) => gym['id'] == gymId)) {
        gymId = gyms.isEmpty ? null : (gyms.first['id'] as num?)?.toInt();
      }
      final branches = _branchesForGym(gymId, gyms);
      var branchId = gymId == (_selectedGymId ?? saved?.gymId)
          ? _selectedBranchId ?? saved?.branchId
          : null;
      if (!branches.any((branch) => branch['id'] == branchId)) {
        branchId = null;
      }
      if (branches.length == 1 && user.activeRole != 'gym_owner') {
        branchId = (branches.single['id'] as num?)?.toInt();
      }
      _repository.setScope(gymId: gymId, branchId: branchId);
      setState(() {
        if (_selectedGymId != gymId || _selectedBranchId != branchId) {
          _dashboardRequest++;
          _scopeRevision++;
          _dashboard = const {};
          _loading = true;
        }
        _contextGyms = gyms;
        _contextBranches = branches;
        _scopePermissions = ctx['scope_permissions'] is Map
            ? _recordMap(ctx['scope_permissions'])
            : null;
        _directPermissions = (ctx['direct_permissions'] as List? ?? const [])
            .whereType<String>()
            .toSet();
        _selectedGymId = gymId;
        _selectedBranchId = branchId;
        _contextError = null;
        _contextReady = true;
      });
      return gymId != null;
    } catch (error) {
      if (mounted && request == _contextRequest) {
        setState(() => _contextError = userFacingError(error));
      }
      return false;
    }
  }

  Future<void> _initializeScopeAndLoad() async {
    if (await _refreshGymContext(restore: true) && mounted) {
      await _loadDashboard();
    }
  }

  void _selectGymScope(int? gymId) {
    if (gymId == _selectedGymId ||
        !_contextGyms.any((gym) => gym['id'] == gymId)) {
      return;
    }
    final user = context.read<SessionController>().user;
    final branches = _branchesForGym(gymId, _contextGyms);
    final branchId = user?.activeRole != 'gym_owner' && branches.length == 1
        ? (branches.single['id'] as num?)?.toInt()
        : null;
    _selectScope(gymId, branchId, branches);
  }

  void _selectBranchScope(int? branchId) {
    if (branchId == _selectedBranchId ||
        (branchId != null &&
            !_contextBranches.any((branch) => branch['id'] == branchId))) {
      return;
    }
    _selectScope(_selectedGymId, branchId, _contextBranches);
  }

  void _selectScope(
    int? gymId,
    int? branchId,
    List<Map<String, dynamic>> branches,
  ) {
    final session = context.read<SessionController>();
    _repository.setScope(gymId: gymId, branchId: branchId);
    setState(() {
      _selectedGymId = gymId;
      _selectedBranchId = branchId;
      _contextBranches = branches;
      _scopeRevision++;
      _dashboard = const {};
      _loading = true;
      _error = null;
    });
    final user = session.user;
    if (user != null) session.saveWorkspaceScope(user, gymId, branchId);
    _loadDashboard();
  }

  Future<void> _refreshActiveWorkspace() async {
    if (await _refreshGymContext() && mounted) {
      setState(() => _scopeRevision++);
      await _loadDashboard();
    }
  }

  Future<void> _loadDashboard() async {
    if (!mounted) return;
    final session = context.read<SessionController>();
    final request = ++_dashboardRequest;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final dashboard = await _repository.fetchDashboard(
        session.user?.activeRole ?? '',
      );
      if (!mounted || request != _dashboardRequest) return;
      setState(() {
        _dashboard = dashboard;
        _loading = false;
      });
    } catch (exception) {
      if (!mounted || request != _dashboardRequest) return;
      setState(() {
        _error = userFacingError(exception);
        _loading = false;
      });
    }
  }

  Future<void> _openNotificationPreferences() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => AdminNotificationPreferencesSheet(
        title: 'Gym operations alert preferences',
        subtitle:
            'Control renewal, dues, lead, and retention alerts for your current operating role.',
        onLoad: _repository.fetchNotificationPreferences,
        onSave: _repository.updateNotificationPreferences,
      ),
    );

    if (changed == true && mounted) {
      await _loadDashboard();
    }
  }

  Future<void> _openPrivacyConsents() async {
    try {
      final state = await _repository.fetchPrivacyConsents();
      if (!mounted) return;
      final items = (state['items'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .where(
            (item) =>
                item['required'] == true ||
                const {
                  'photos',
                  'notifications',
                  'whatsapp',
                }.contains(item['purpose']),
          )
          .toList();
      final session = context.read<SessionController>();
      await showDialog<void>(
        context: context,
        builder: (_) => PrivacyConsentDialog(
          appName: 'Gym Atlas Admin',
          items: items,
          onGrant: (purpose) async {
            await _repository.grantPrivacyConsent(purpose);
          },
          onWithdraw: (purpose) async {
            final updated = await _repository.withdrawPrivacyConsent(purpose);
            final remaining = (updated['items'] as List<dynamic>? ?? const [])
                .whereType<Map>()
                .toList();
            final missingRequired = remaining.any(
              (entry) => entry['required'] == true && entry['granted'] != true,
            );
            if (missingRequired) {
              await session.logout();
            }
          },
        ),
      );
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _openPrivacyRequests() async {
    await showDialog<void>(
      context: context,
      builder: (_) => PrivacyRequestsDialog(
        fetchRequests: _repository.fetchMyPrivacyRequests,
        submitRequest: _repository.submitMyPrivacyRequest,
      ),
    );
  }

  List<_AdminDestination> _destinations(String role) {
    return const [
      _AdminDestination('Dashboard', Icons.space_dashboard_rounded),
      _AdminDestination(
        'Gym Profile',
        Icons.store_mall_directory_rounded,
        formType: _AdminFormType.gymProfile,
      ),
      _AdminDestination(
        'Branches',
        Icons.location_city_rounded,
        endpoint: '/gym/branches',
        formType: _AdminFormType.branch,
      ),
      _AdminDestination(
        'Staff',
        Icons.badge_rounded,
        endpoint: '/gym/staff',
        formType: _AdminFormType.staff,
      ),
      _AdminDestination(
        'Trainers',
        Icons.fitness_center_rounded,
        endpoint: '/gym/trainers',
        formType: _AdminFormType.trainer,
      ),
      _AdminDestination(
        'Members',
        Icons.groups_rounded,
        endpoint: '/gym/members',
        formType: _AdminFormType.member,
      ),
      _AdminDestination('Self-Enrollment QR', Icons.qr_code_2_rounded),
      _AdminDestination('Diet Plans', Icons.restaurant_menu_rounded),
      _AdminDestination(
        'Membership Plans',
        Icons.workspace_premium_rounded,
        endpoint: '/gym/membership-plans',
        formType: _AdminFormType.plan,
      ),
      _AdminDestination(
        'Memberships',
        Icons.receipt_long_rounded,
        endpoint: '/gym/memberships',
        formType: _AdminFormType.membershipAssign,
      ),
      _AdminDestination(
        'Custom Fees',
        Icons.tune_rounded,
        endpoint: '/gym/custom-fees',
      ),
      _AdminDestination(
        'Payments',
        Icons.payments_rounded,
        endpoint: '/gym/payments',
        formType: _AdminFormType.payment,
      ),
      _AdminDestination(
        'Dues',
        Icons.warning_amber_rounded,
        formType: _AdminFormType.payment,
      ),
      _AdminDestination(
        'Salary & Commission',
        Icons.account_balance_wallet_rounded,
      ),
      _AdminDestination(
        'Attendance',
        Icons.qr_code_scanner_rounded,
        formType: _AdminFormType.attendance,
      ),
      _AdminDestination('Events', Icons.event_available_rounded),
      _AdminDestination('Rewards', Icons.emoji_events_rounded),
      _AdminDestination('Biometric Devices', Icons.fingerprint_rounded),
      _AdminDestination('Smart Attendance', Icons.bluetooth_searching_rounded),
      _AdminDestination(
        'Trial Requests',
        Icons.flag_rounded,
        endpoint: '/gym/trial-requests',
      ),
      _AdminDestination(
        'Announcements',
        Icons.campaign_rounded,
        endpoint: '/gym/announcements',
        formType: _AdminFormType.announcement,
      ),
      _AdminDestination('Communications', Icons.forum_rounded),
      _AdminDestination(
        'Notifications',
        Icons.notifications_active_rounded,
        endpoint: '/notifications',
      ),
      _AdminDestination(
        'Scheduled Reminders',
        Icons.alarm_rounded,
        endpoint: '/gym/scheduled-reminders',
      ),
      _AdminDestination('Reports', Icons.analytics_rounded),
      _AdminDestination('Settings', Icons.settings_rounded),
      _AdminDestination('Audit Logs', Icons.history_rounded),
      _AdminDestination(
        'Public Listing',
        Icons.travel_explore_rounded,
        formType: _AdminFormType.publicListing,
      ),
    ];
  }

  bool _isDestinationAllowed(AppUser user, _AdminDestination destination) {
    if (user.activeRole == 'gym_owner' || user.activeRole == 'platform_admin') {
      return true;
    }

    if (destination.title == 'Notifications' ||
        destination.title == 'Dashboard') {
      return user.activeRole == 'branch_manager' ||
          user.activeRole == 'gym_staff';
    }

    if (user.activeRole != 'branch_manager' && user.activeRole != 'gym_staff') {
      return false;
    }
    final isStaff = user.activeRole == 'gym_staff';
    final canViewReports =
        user.hasAnyPermission(['gym.dashboard.view', 'view_reports']) &&
        (!isStaff || _hasScopePermission(user, 'view_reports'));

    switch (destination.title) {
      case 'Branches':
        return user.hasAnyPermission(['branch.view', 'branch.manage']);
      case 'Staff':
        return user.hasAnyPermission(['staff.manage', 'manage_staff']);
      case 'Trainers':
        return user.hasAnyPermission(['trainer.view', 'trainer.manage']);
      case 'Members':
        return user.hasAnyPermission(['member.view', 'member.manage']);
      case 'Self-Enrollment QR':
        return user.hasAnyPermission(['member.manage', 'manage_members']);
      case 'Diet Plans':
        return user.hasAnyPermission(['diet_plan.view', 'diet_plan.manage']);
      case 'Membership Plans':
        return user.hasAnyPermission([
          'membership_plan.view',
          'membership_plan.manage',
        ]);
      case 'Memberships':
      case 'Custom Fees':
        return user.hasAnyPermission([
          'membership.view',
          'membership.manage',
          'payment.view',
          'payment.manage',
          'view_billing',
          'collect_payment',
          'manage_members',
        ]);
      case 'Payments':
      case 'Dues':
        return _hasScopePermission(user, 'view_billing');
      case 'Salary & Commission':
        return user.hasAnyPermission([
          'payment.view',
          'payment.manage',
          'view_billing',
        ]);
      case 'Attendance':
        if (isStaff && _scopePermissions != null) {
          return _hasScopePermission(user, 'manage_attendance') ||
              _directPermissions.contains('attendance.view') ||
              _directPermissions.contains('attendance.manage');
        }
        return user.hasAnyPermission([
          'attendance.view',
          'attendance.manage',
          'manage_attendance',
        ]);
      case 'Events':
        return user.hasPermission('event.view');
      case 'Biometric Devices':
      case 'Smart Attendance':
        return user.hasAnyPermission([
          'attendance.manage',
          'manage_attendance',
        ]);
      case 'Trial Requests':
        return user.hasAnyPermission([
          'trial_request.view',
          'trial_request.manage',
        ]);
      case 'Announcements':
        return user.hasAnyPermission([
          'announcement.view',
          'announcement.manage',
          'send_announcements',
        ]);
      case 'Communications':
        return user.hasPermission('communications.view');
      case 'Scheduled Reminders':
        return user.hasPermission('notification.manage');
      case 'Reports':
      case 'Audit Logs':
        return canViewReports;
      case 'Settings':
        return isStaff
            ? _hasScopePermission(user, 'view_reports') ||
                  _hasScopePermission(user, 'manage_staff')
            : user.hasAnyPermission(['gym.dashboard.view', 'staff.manage']);
      default:
        return false;
    }
  }

  bool _hasScopePermission(AppUser user, String permission) {
    final scopes = _scopePermissions;
    if (scopes == null) return user.hasPermission(permission);
    final gym = _recordMap(scopes['$_selectedGymId']);
    final branches = _recordMap(gym['branches']);
    final scoped = _selectedBranchId == null
        ? gym['gym']
        : branches['$_selectedBranchId'];
    return scoped is List && scoped.contains(permission);
  }

  bool _canCollectInScope(AppUser user) =>
      user.activeRole == 'gym_owner' ||
      _hasScopePermission(user, 'collect_payment');

  bool _canManageAttendanceInScope(AppUser user) {
    if (user.activeRole == 'gym_owner') return true;
    if (user.activeRole == 'gym_staff' && _scopePermissions != null) {
      return _hasScopePermission(user, 'manage_attendance') ||
          _directPermissions.contains('attendance.manage');
    }
    return user.hasAnyPermission(['attendance.manage', 'manage_attendance']);
  }

  List<_AdminDestination> _visibleDestinations(AppUser user) {
    return _destinations(
      user.activeRole,
    ).where((destination) => _isDestinationAllowed(user, destination)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final user = session.user;
    if (user == null) {
      return const SizedBox.shrink();
    }

    final destinations = _visibleDestinations(user);
    if (!_initialDestinationApplied) {
      _initialDestinationApplied = true;
      final requestedDestination = widget.initialDestinationTitle;
      if (requestedDestination != null) {
        final requestedIndex = destinations.indexWhere(
          (destination) => destination.title == requestedDestination,
        );
        if (requestedIndex >= 0) _selectedTitle = requestedDestination;
      }
    }
    final selected =
        destinations
            .where((destination) => destination.title == _selectedTitle)
            .firstOrNull ??
        destinations.firstOrNull ??
        const _AdminDestination('Dashboard', Icons.space_dashboard_rounded);
    final scopeKey = ValueKey(
      '${selected.title}-$_selectedGymId-$_selectedBranchId-$_scopeRevision',
    );

    return AppGradientScaffold(
      bottomNavigationBar:
          _contextReady &&
              _contextError == null &&
              (!user.isGymSideAdmin || _selectedGymId != null) &&
              destinations.isNotEmpty
          ? _AdminWorkspaceNavigation(
              destinations: destinations,
              selected: selected,
              onSelected: _openDashboardSection,
            )
          : null,
      child: Column(
        children: [
          _AdminFitPageHeader(
            title: selected.title,
            subtitle: _dashboardTitleCase(user.activeRole),
            icon: selected.icon,
            onRefresh: _refreshActiveWorkspace,
            onPreferences: _openNotificationPreferences,
            onPrivacyConsents: _openPrivacyConsents,
            onPrivacyRequests: _openPrivacyRequests,
            onRoles: session.hasMultipleRoles
                ? () => context.go('/roles')
                : null,
            onLogout: () => context.read<SessionController>().logout(),
            gyms: user.isGymSideAdmin ? _contextGyms : const [],
            branches: user.isGymSideAdmin ? _contextBranches : const [],
            selectedGymId: _selectedGymId,
            selectedBranchId: _selectedBranchId,
            canSelectAllBranches:
                user.activeRole == 'gym_owner' || _contextBranches.length > 1,
            onGymChanged: _selectGymScope,
            onBranchChanged: _selectBranchScope,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: KeyedSubtree(
                key: scopeKey,
                child: _contextError != null
                    ? ErrorState(
                        message: _contextError!,
                        onRetry: _refreshActiveWorkspace,
                      )
                    : !_contextReady
                    ? const _AdminDashboardSkeleton()
                    : user.isGymSideAdmin && _selectedGymId == null
                    ? const EmptyState(
                        title: 'No gym access',
                        message:
                            'Ask your gym owner or the platform team to confirm your access, then refresh.',
                        icon: Icons.lock_outline_rounded,
                      )
                    : destinations.isEmpty
                    ? const EmptyState(
                        title: 'No admin workspace available',
                        message:
                            'This account does not have access to any admin sections for the current role.',
                        icon: Icons.lock_outline_rounded,
                      )
                    : selected.title == 'Payments' || selected.title == 'Dues'
                    ? _PaymentsAndDuesSection(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                        initialTab: selected.title == 'Dues'
                            ? _BillingWorkspaceTab.pendingDues
                            : _BillingWorkspaceTab.allPayments,
                        canCollectPayment: _canCollectInScope(user),
                        onOpenForm: (type, {prefill}) =>
                            _showFormSheet(type, prefill: prefill),
                        onOpenMemberDetail: _openMemberDetail,
                      )
                    : selected.title == 'Salary & Commission'
                    ? CompensationWorkspace(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.title == 'Self-Enrollment QR'
                    ? SelfEnrollmentWorkspace(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.title == 'Attendance'
                    ? _AttendanceWorkspaceSection(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                        canManageAttendance: _canManageAttendanceInScope(user),
                        onOpenForm: (type, {prefill}) =>
                            _showFormSheet(type, prefill: prefill),
                        onOpenMemberDetail: _openMemberDetail,
                      )
                    : selected.title == 'Rewards'
                    ? GymRewardsWorkspace(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : const {
                        'Events',
                        'Biometric Devices',
                        'Smart Attendance',
                      }.contains(selected.title)
                    ? GymOperationsWorkspace(
                        key: scopeKey,
                        title: selected.title,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.title == 'Trial Requests'
                    ? _TrialRequestsWorkspaceSection(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                        onOpenMemberDetail: _openMemberDetail,
                      )
                    : selected.title == 'Announcements'
                    ? _AnnouncementsWorkspaceSection(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.title == 'Communications'
                    ? CommunicationsWorkspace(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.title == 'Diet Plans'
                    ? DietPlansWorkspace(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.title == 'Notifications'
                    ? _NotificationsWorkspaceSection(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.title == 'Reports'
                    ? _GymReportsWorkspaceSection(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.title == 'Settings'
                    ? _GymSettingsWorkspaceSection(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                        visibleDestinationTitles: destinations
                            .map((d) => d.title)
                            .toSet(),
                        onOpenNotificationPreferences:
                            _openNotificationPreferences,
                        onOpenPrivacyConsents: _openPrivacyConsents,
                        onOpenPrivacyRequests: _openPrivacyRequests,
                        onOpenSection: _openDashboardSection,
                      )
                    : selected.title == 'Audit Logs'
                    ? _GymAuditLogsWorkspaceSection(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : selected.endpoint == null
                    ? _buildDashboardOrForm(
                        selected,
                        user.activeRole,
                        destinations.map((d) => d.title).toSet(),
                      )
                    : _CollectionSection(
                        key: scopeKey,
                        appUser: user,
                        destination: selected,
                        repository: _repository,
                        onOpenForm: (type, {prefill}) => _showFormSheet(
                          type ?? selected.formType,
                          prefill: prefill,
                        ),
                        onOpenMemberDetail: _openMemberDetail,
                        onContextChanged: _refreshGymContext,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardOrForm(
    _AdminDestination destination,
    String role,
    Set<String> visibleDestinationTitles,
  ) {
    if (destination.title == 'Dashboard') {
      if (_isPermissionError(_error)) {
        return const EmptyState(
          title: 'Permission denied',
          message:
              'You do not have access to this dashboard workspace for the current admin role.',
          icon: Icons.lock_outline_rounded,
        );
      }
      return AsyncStateView(
        isLoading: _loading,
        error: _error,
        onRetry: _loadDashboard,
        loadingChild: const _AdminDashboardSkeleton(),
        child: _DashboardWorkspace(
          appUser: context.read<SessionController>().user!,
          role: role,
          dashboard: _dashboard,
          visibleDestinationTitles: visibleDestinationTitles,
          onRefresh: _loadDashboard,
          onOpenOnboardingStep: _openOnboardingStep,
          onOpenSection: _openDashboardSection,
          onOpenForm: _showFormSheet,
        ),
      );
    }

    return _buildFormWorkspace(destination.formType);
  }

  Widget _buildFormWorkspace(_AdminFormType? type) {
    final user = context.read<SessionController>().user!;
    switch (type) {
      case _AdminFormType.gymProfile:
        return _GymProfileWorkspace(
          appUser: user,
          repository: _repository,
          onEdit: (profile) => _showFormSheet(type, prefill: profile),
        );
      case _AdminFormType.attendance:
        return Column(
          children: [
            _SingleActionCard(
              title: 'Manual Attendance',
              description: 'Record manual front-desk member check-ins.',
              actionLabel: 'Record Manual Check-in',
              onTap: () => _showFormSheet(_AdminFormType.manualAttendance),
            ),
          ],
        );
      case _AdminFormType.publicListing:
        return _GymPublicListingWorkspace(
          repository: _repository,
          onEdit: (settings) => _showFormSheet(type, prefill: settings),
        );
      case _AdminFormType.platformFacility:
        return _SingleActionCard(
          title: 'Facilities Catalog',
          description:
              'Create and refine platform-wide facility metadata used across gyms and branches.',
          actionLabel: 'Create Facility',
          onTap: () => _showFormSheet(type),
        );
      case _AdminFormType.platformReports:
        return _PlatformReportsWorkspace(repository: _repository);
      default:
        return const SizedBox.shrink();
    }
  }

  void _openOnboardingStep(String stepKey) {
    _openDashboardSection(_onboardingStepTargetTitle(stepKey));
  }

  void _openDashboardSection(String title) {
    final user = context.read<SessionController>().user;
    if (user == null) {
      return;
    }
    final destinations = _visibleDestinations(user);
    final index = destinations.indexWhere(
      (destination) => destination.title == title,
    );
    if (index < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This workspace is unavailable for your role.'),
        ),
      );
      return;
    }
    setState(() => _selectedTitle = title);
  }

  Future<void> _openMemberDetail(Map<String, dynamic> item) async {
    final memberId =
        (item['id'] as num?)?.toInt() ?? (item['member_id'] as num?)?.toInt();
    if (memberId == null) {
      return;
    }
    Map<String, dynamic> detail;
    try {
      detail = await _repository.fetchMemberDetail(memberId);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => SizedBox(
          height: 280,
          child: _isPermissionError(exception)
              ? const EmptyState(
                  title: 'Permission denied',
                  message:
                      'You do not have access to this member detail for the current role.',
                  icon: Icons.lock_outline_rounded,
                )
              : ErrorState(
                  message: userFacingError(exception),
                  onRetry: () {
                    Navigator.of(context).pop();
                    _openMemberDetail(item);
                  },
                ),
        ),
      );
      return;
    }
    if (!mounted) {
      return;
    }
    var sheetMutated = false;
    final poppedMutated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        builder: (context, controller) => _MemberDetailSheet(
          appUser: context.read<SessionController>().user!,
          detail: detail,
          repository: _repository,
          scrollController: controller,
          onMutated: () => sheetMutated = true,
          onOpenForm: (type, {prefill}) async {
            sheetMutated = true;
            await _showFormSheet(type, prefill: prefill);
          },
          onNavigateSection: _openDashboardSection,
        ),
      ),
    );
    if ((sheetMutated || poppedMutated == true) && mounted) {
      setState(() => _scopeRevision++);
      _loadDashboard();
    }
  }

  Future<void> _showFormSheet(
    _AdminFormType? type, {
    Map<String, dynamic>? prefill,
  }) async {
    final user = context.read<SessionController>().user;
    if (type == null || user == null) {
      return;
    }
    if ((type == _AdminFormType.payment && !_canCollectInScope(user)) ||
        (type == _AdminFormType.manualAttendance &&
            !_canManageAttendanceInScope(user))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'You do not have access to this action in the selected branch.',
          ),
        ),
      );
      return;
    }
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _AdminFormSheet(
        type: type,
        repository: _repository,
        appUser: user,
        userRole: user.activeRole,
        prefill: prefill ?? const {},
        parentContext: this.context,
      ),
    );
    if (saved == true && mounted) {
      if (type == _AdminFormType.branch) {
        await _refreshGymContext();
      }
      if (mounted) {
        setState(() => _scopeRevision++);
        _loadDashboard();
      }
    }
  }
}

String _onboardingStepTargetTitle(String stepKey) {
  const titleMapping = <String, String>{
    'gym_profile': 'Gym Profile',
    'branches': 'Branches',
    'first_branch': 'Branches',
    'membership_plans': 'Membership Plans',
    'trainers': 'Trainers',
    'members': 'Members',
    'first_member': 'Members',
    'public_listing': 'Public Listing',
    'dashboard_ready': 'Dashboard',
  };
  return titleMapping[stepKey] ?? 'Dashboard';
}

class _AdminFitPageHeader extends StatelessWidget {
  const _AdminFitPageHeader({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onRefresh,
    required this.onPreferences,
    required this.onLogout,
    this.onPrivacyConsents,
    this.onPrivacyRequests,
    this.onRoles,
    this.gyms = const [],
    this.branches = const [],
    this.selectedGymId,
    this.selectedBranchId,
    required this.canSelectAllBranches,
    this.onGymChanged,
    this.onBranchChanged,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onRefresh;
  final VoidCallback onPreferences;
  final VoidCallback onLogout;
  final VoidCallback? onPrivacyConsents;
  final VoidCallback? onPrivacyRequests;
  final VoidCallback? onRoles;
  final List<Map<String, dynamic>> gyms;
  final List<Map<String, dynamic>> branches;
  final int? selectedGymId;
  final int? selectedBranchId;
  final bool canSelectAllBranches;
  final ValueChanged<int?>? onGymChanged;
  final ValueChanged<int?>? onBranchChanged;

  String _selectedGymLabel() {
    for (final gym in gyms) {
      if ((gym['id'] as num?)?.toInt() == selectedGymId) {
        return gym['name']?.toString() ?? 'Gym';
      }
    }
    return gyms.isNotEmpty
        ? (gyms.first['name']?.toString() ?? 'Gym')
        : 'All gyms';
  }

  String _selectedBranchLabel() {
    if (selectedBranchId == null) {
      return 'All branches';
    }
    for (final branch in branches) {
      if ((branch['id'] as num?)?.toInt() == selectedBranchId) {
        return branch['name']?.toString() ?? 'Branch';
      }
    }
    return 'All branches';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: AppColors.primary, size: 23),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: theme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Admin actions',
                icon: const Icon(
                  Icons.more_vert_rounded,
                  color: AppColors.textPrimary,
                ),
                onSelected: (action) {
                  switch (action) {
                    case 'preferences':
                      onPreferences();
                      break;
                    case 'privacy_consents':
                      onPrivacyConsents?.call();
                      break;
                    case 'privacy_requests':
                      onPrivacyRequests?.call();
                      break;
                    case 'refresh':
                      onRefresh();
                      break;
                    case 'roles':
                      onRoles?.call();
                      break;
                    case 'logout':
                      onLogout();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'preferences',
                    child: Text('Alert preferences'),
                  ),
                  if (onPrivacyConsents != null)
                    const PopupMenuItem(
                      value: 'privacy_consents',
                      child: Text('Privacy & consent'),
                    ),
                  if (onPrivacyRequests != null)
                    const PopupMenuItem(
                      value: 'privacy_requests',
                      child: Text('Data & account deletion'),
                    ),
                  const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
                  if (onRoles != null)
                    const PopupMenuItem(
                      value: 'roles',
                      child: Text('Switch role'),
                    ),
                  const PopupMenuItem(value: 'logout', child: Text('Log out')),
                ],
              ),
            ],
          ),
          if (gyms.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _AdminScopeSelector(
                    label: _selectedGymLabel(),
                    tooltip: 'Switch gym',
                    icon: Icons.storefront_rounded,
                    items: gyms,
                    selectedId: selectedGymId,
                    onChanged: gyms.length > 1 ? onGymChanged : null,
                  ),
                ),
                if (branches.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _AdminScopeSelector(
                      label: _selectedBranchLabel(),
                      tooltip: 'Switch branch',
                      icon: Icons.account_tree_rounded,
                      items: branches,
                      selectedId: selectedBranchId,
                      includeAll: canSelectAllBranches,
                      onChanged: canSelectAllBranches ? onBranchChanged : null,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AdminScopeSelector extends StatelessWidget {
  const _AdminScopeSelector({
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.items,
    required this.selectedId,
    required this.onChanged,
    this.includeAll = false,
  });

  final String label;
  final String tooltip;
  final IconData icon;
  final List<Map<String, dynamic>> items;
  final int? selectedId;
  final ValueChanged<int?>? onChanged;
  final bool includeAll;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.stroke),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: AppColors.primary),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          if (onChanged != null)
            const Icon(Icons.expand_more_rounded, size: 18),
        ],
      ),
    );
    if (onChanged == null) return content;
    return PopupMenuButton<int>(
      tooltip: tooltip,
      initialValue: selectedId ?? (includeAll ? -1 : null),
      onSelected: (id) => onChanged?.call(id < 0 ? null : id),
      itemBuilder: (_) => [
        if (includeAll)
          const PopupMenuItem(value: -1, child: Text('All branches')),
        for (final item in items)
          if (item['id'] is num)
            PopupMenuItem(
              value: (item['id'] as num).toInt(),
              child: Text(item['name']?.toString() ?? label),
            ),
      ],
      child: content,
    );
  }
}

class _AdminWorkspaceNavigation extends StatelessWidget {
  const _AdminWorkspaceNavigation({
    required this.destinations,
    required this.selected,
    required this.onSelected,
  });

  final List<_AdminDestination> destinations;
  final _AdminDestination selected;
  final ValueChanged<String> onSelected;

  static const _groups = {
    'People': [
      'Members',
      'Trainers',
      'Staff',
      'Trial Requests',
      'Self-Enrollment QR',
    ],
    'Membership and billing': [
      'Membership Plans',
      'Memberships',
      'Custom Fees',
      'Payments',
      'Dues',
      'Salary & Commission',
    ],
    'Gym operations': [
      'Attendance',
      'Events',
      'Diet Plans',
      'Rewards',
      'Biometric Devices',
      'Smart Attendance',
      'Branches',
    ],
    'Communication': [
      'Announcements',
      'Communications',
      'Notifications',
      'Scheduled Reminders',
    ],
    'Administration': [
      'Gym Profile',
      'Public Listing',
      'Reports',
      'Settings',
      'Audit Logs',
    ],
  };

  Future<void> _openMenu(BuildContext context) async {
    final selectedTitle = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (context) => FractionallySizedBox(
        heightFactor: .82,
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Text(
                  'Workspaces',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              for (final group in _groups.entries)
                if (destinations.any(
                  (destination) => group.value.contains(destination.title),
                )) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      group.key,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  for (final destination in destinations)
                    if (group.value.contains(destination.title))
                      ListTile(
                        leading: Icon(destination.icon),
                        title: Text(destination.title),
                        selected: destination.title == selected.title,
                        trailing: destination.title == selected.title
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () => Navigator.pop(context, destination.title),
                      ),
                ],
            ],
          ),
        ),
      ),
    );
    if (selectedTitle != null && context.mounted) onSelected(selectedTitle);
  }

  @override
  Widget build(BuildContext context) {
    final pinned = [
      for (final title in ['Dashboard', 'Members', 'Attendance'])
        ...destinations.where((destination) => destination.title == title),
    ];
    final index = pinned.indexWhere(
      (destination) => destination.title == selected.title,
    );
    return NavigationBarTheme(
      data: NavigationBarThemeData(
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppColors.primaryBright
                : AppColors.textSecondary,
          ),
        ),
      ),
      child: NavigationBar(
        height: 68,
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.primary.withValues(alpha: .13),
        selectedIndex: index < 0 ? pinned.length : index,
        onDestinationSelected: (index) {
          if (index == pinned.length) {
            _openMenu(context);
          } else {
            onSelected(pinned[index].title);
          }
        },
        destinations: [
          for (final destination in pinned)
            NavigationDestination(
              icon: Icon(destination.icon),
              label: destination.title == 'Dashboard'
                  ? 'Overview'
                  : destination.title,
            ),
          const NavigationDestination(
            icon: Icon(Icons.grid_view_rounded),
            label: 'More',
          ),
        ],
      ),
    );
  }
}

class _CollectionSection extends StatefulWidget {
  const _CollectionSection({
    super.key,
    required this.appUser,
    required this.destination,
    required this.repository,
    required this.onOpenForm,
    required this.onOpenMemberDetail,
    this.onContextChanged,
  });

  final AppUser appUser;
  final _AdminDestination destination;
  final AdminRepository repository;
  final Future<void> Function(
    _AdminFormType? type, {
    Map<String, dynamic>? prefill,
  })
  onOpenForm;
  final Future<void> Function(Map<String, dynamic>) onOpenMemberDetail;
  final Future<void> Function()? onContextChanged;

  @override
  State<_CollectionSection> createState() => __CollectionSectionState();
}

class __CollectionSectionState extends State<_CollectionSection> {
  late _CollectionState _state;
  final TextEditingController _searchController = TextEditingController();
  String? _quickFilter;
  bool _memberFilterLoading = false;
  List<Map<String, dynamic>> _memberBranches = const [];
  List<Map<String, dynamic>> _memberPlans = const [];
  List<Map<String, dynamic>> _memberTrainers = const [];
  int? _selectedMemberBranchId;
  int? _selectedMemberPlanId;
  int? _selectedMemberTrainerId;
  bool _exportMembersBusy = false;

  bool get _canManageBranches =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.activeRole == 'platform_admin';

  bool get _canManagePlans =>
      _hasAnyAdminPermission(widget.appUser, const ['membership_plan.manage']);

  bool get _canManageMembers => _hasAnyAdminPermission(
    widget.appUser,
    const ['member.manage', 'manage_members'],
  );

  bool get _canManageTrainers => _hasAnyAdminPermission(
    widget.appUser,
    const ['trainer.manage', 'manage_trainers'],
  );

  bool get _canManageStaff => _hasAnyAdminPermission(
    widget.appUser,
    const ['staff.manage', 'manage_staff'],
  );

  bool _canCreateForDestination() {
    switch (widget.destination.title) {
      case 'Branches':
        return _canManageBranches;
      case 'Membership Plans':
        return _canManagePlans;
      case 'Trainers':
        return _canManageTrainers;
      case 'Members':
        return _canManageMembers;
      case 'Memberships':
        return _hasAnyAdminPermission(
          widget.appUser,
          const ['membership.manage', 'manage_members'],
        );
      case 'Staff':
        return _canManageStaff;
      case 'Payments':
      case 'Dues':
        return _hasAnyAdminPermission(
          widget.appUser,
          const ['payment.manage', 'collect_payment'],
        );
      default:
        return true;
    }
  }

  Future<void> _importMembersCsv() async {
    final imported = await showMemberCsvImportSheet(
      context: context,
      repository: widget.repository,
    );
    if (imported && mounted) {
      await _load(reset: true);
    }
  }

  Future<void> _exportMembersCsv() async {
    setState(() => _exportMembersBusy = true);
    try {
      final bytes = await widget.repository.exportGymMembersCsv(
        filters: _queryParameters(),
      );
      final stamp = DateFormat('yyyy-MM-dd').format(DateTime.now());
      await shareAdminExport(
        bytes: bytes,
        fileName: 'gym-members-$stamp.csv',
        mimeType: 'text/csv',
      );
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      }
    } finally {
      if (mounted) {
        setState(() => _exportMembersBusy = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _state = _CollectionState();
    if (widget.destination.title == 'Members') {
      _loadMemberFilterOptions();
    }
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMemberFilterOptions() async {
    setState(() => _memberFilterLoading = true);
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection(
          '/gym/membership-plans',
          perPage: 100,
        ),
        widget.repository.fetchCollection('/gym/trainers', perPage: 100),
      ]);
      if (!mounted) {
        return;
      }
      setState(() {
        _memberBranches = results[0].items;
        _memberPlans = results[1].items;
        _memberTrainers = results[2].items;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
    } finally {
      if (mounted) {
        setState(() => _memberFilterLoading = false);
      }
    }
  }

  Future<void> _load({bool reset = false}) async {
    setState(() {
      _state.loading = true;
      _state.error = null;
      if (reset) {
        _state.page = 1;
        _state.items = [];
      }
    });

    try {
      final response = await widget.repository.fetchCollection(
        widget.destination.endpoint!,
        page: _state.page,
        queryParameters: _queryParameters(),
      );
      setState(() {
        if (_state.page == 1) {
          _state.items = response.items;
        } else {
          _state.items.addAll(response.items);
        }
        _state.page = response.currentPage;
        _state.lastPage = response.lastPage;
      });
    } catch (exception) {
      setState(() => _state.error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _state.loading = false);
      }
    }
  }

  Future<void> _runDueReminders() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => const ConfirmationDialog(
        title: 'Run due reminders',
        message: 'Process reminders that are due for this gym now?',
        confirmLabel: 'Run reminders',
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final count = await widget.repository.runReminderEngine(const {});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Processed $count due reminders.')),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _showAssignTrainerSheet(Map<String, dynamic> item) async {
    final memberId = (item['id'] as num?)?.toInt();
    if (memberId == null) {
      return;
    }

    final memberProfile = _recordMap(item['member_profile']);
    final branchId = (memberProfile['branch_id'] as num?)?.toInt();
    final currentTrainerId = (memberProfile['assigned_trainer_user_id'] as num?)
        ?.toInt();
    List<Map<String, dynamic>> trainers = const [];
    String? loadError;
    int? selectedTrainerId = currentTrainerId;
    var busy = false;

    try {
      final response = await widget.repository.fetchCollection(
        '/gym/trainers',
        perPage: 100,
        queryParameters: {
          if (branchId != null) 'branch_id': branchId,
          'status': 'active',
        },
      );
      trainers = response.items;
    } catch (exception) {
      loadError = userFacingError(exception);
    }

    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Assign trainer',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              if (loadError != null)
                ErrorState(
                  message: loadError,
                  onRetry: () {
                    Navigator.of(context).pop();
                    _showAssignTrainerSheet(item);
                  },
                )
              else if (trainers.isEmpty)
                const EmptyState(
                  title: 'No trainers available',
                  message:
                      'No active trainers are available in this member scope.',
                  icon: Icons.fitness_center_outlined,
                )
              else
                DropdownButtonFormField<int?>(
                  initialValue: trainers.any(
                        (trainer) =>
                            (trainer['id'] as num?)?.toInt() ==
                            selectedTrainerId,
                      )
                      ? selectedTrainerId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Assigned trainer',
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Unassigned'),
                    ),
                    ...trainers.map(
                      (trainer) => DropdownMenuItem<int?>(
                        value: (trainer['id'] as num?)?.toInt(),
                        child: Text(trainer['name']?.toString() ?? 'Trainer'),
                      ),
                    ),
                  ],
                  onChanged: (value) =>
                      setModalState(() => selectedTrainerId = value),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Assign trainer',
                      loading: busy,
                      onPressed: () async {
                        final navigator = Navigator.of(context);
                        final messenger = ScaffoldMessenger.of(context);
                        setModalState(() => busy = true);
                        try {
                          await widget.repository.assignMemberTrainer(
                            memberId,
                            assignedTrainerUserId: selectedTrainerId,
                          );
                          if (!mounted) {
                            return;
                          }
                          navigator.pop();
                          await _load(reset: true);
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Trainer assignment updated.'),
                            ),
                          );
                        } catch (exception) {
                          if (mounted) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(userFacingError(exception)),
                              ),
                            );
                            setModalState(() => busy = false);
                          }
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMemberFilters(BuildContext context) {
    final disabled = _memberFilterLoading;
    final resolvedBranchId = _memberBranches.any(
      (b) => (b['id'] as num?)?.toInt() == _selectedMemberBranchId,
    )
        ? _selectedMemberBranchId
        : null;
    final resolvedTrainerId = _memberTrainers.any(
      (t) => (t['id'] as num?)?.toInt() == _selectedMemberTrainerId,
    )
        ? _selectedMemberTrainerId
        : null;
    final resolvedPlanId = _memberPlans.any(
      (p) => (p['id'] as num?)?.toInt() == _selectedMemberPlanId,
    )
        ? _selectedMemberPlanId
        : null;

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<int?>(
            initialValue: resolvedBranchId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Branch'),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('All branches'),
              ),
              ..._memberBranches.map(
                (branch) => DropdownMenuItem<int?>(
                  value: (branch['id'] as num?)?.toInt(),
                  child: Text(
                    branch['name']?.toString() ?? 'Branch',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: disabled
                ? null
                : (value) {
                    setState(() => _selectedMemberBranchId = value);
                    _load(reset: true);
                  },
          ),
        ),
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<int?>(
            initialValue: resolvedTrainerId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Trainer'),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('All trainers'),
              ),
              ..._memberTrainers.map(
                (trainer) => DropdownMenuItem<int?>(
                  value: (trainer['id'] as num?)?.toInt(),
                  child: Text(
                    trainer['name']?.toString() ?? 'Trainer',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: disabled
                ? null
                : (value) {
                    setState(() => _selectedMemberTrainerId = value);
                    _load(reset: true);
                  },
          ),
        ),
        SizedBox(
          width: 220,
          child: DropdownButtonFormField<int?>(
            initialValue: resolvedPlanId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Plan'),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('All plans'),
              ),
              ..._memberPlans.map(
                (plan) => DropdownMenuItem<int?>(
                  value: (plan['id'] as num?)?.toInt(),
                  child: Text(
                    plan['name']?.toString() ?? 'Plan',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: disabled
                ? null
                : (value) {
                    setState(() => _selectedMemberPlanId = value);
                    _load(reset: true);
                  },
          ),
        ),
      ],
    );
  }

  Future<void> _showAssignMemberToTrainerSheet(
    Map<String, dynamic> item,
  ) async {
    final trainerId = (item['id'] as num?)?.toInt();
    if (trainerId == null) {
      return;
    }

    List<Map<String, dynamic>> members = const [];
    final selectedMemberIds = <int>{};
    var busy = false;
    String? loadError;

    try {
      final trainer = await widget.repository.fetchTrainerDetail(trainerId);
      final assignedMembers =
          (trainer['assignedMembers'] as List<dynamic>? ??
                  trainer['assigned_members'] as List<dynamic>? ??
                  const [])
              .map((entry) => _recordMap(entry))
              .toList();
      selectedMemberIds.addAll(
        assignedMembers
            .map((member) => (member['id'] as num?)?.toInt())
            .whereType<int>(),
      );
      final response = await widget.repository.fetchCollection(
        '/gym/members',
        perPage: 100,
      );
      members = response.items;
    } catch (exception) {
      loadError = userFacingError(exception);
    }

    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Assign members',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              if (loadError != null)
                ErrorState(
                  message: loadError,
                  onRetry: () {
                    Navigator.of(context).pop();
                    _showAssignMemberToTrainerSheet(item);
                  },
                )
              else if (members.isEmpty)
                const EmptyState(
                  title: 'No members available',
                  message:
                      'There are no visible members in the current scope to assign.',
                  icon: Icons.groups_outlined,
                )
              else
                SizedBox(
                  height: 280,
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: members.map((member) {
                        final memberId = (member['id'] as num?)?.toInt();
                        if (memberId == null) {
                          return const SizedBox.shrink();
                        }
                        final selected = selectedMemberIds.contains(memberId);
                        final memberProfile = _recordMap(
                          member['member_profile'],
                        );
                        return FilterChip(
                          selected: selected,
                          label: Text(
                            '${member['name'] ?? 'Member'}'
                            '${memberProfile['fitness_goal'] != null ? ' • ${memberProfile['fitness_goal']}' : ''}',
                          ),
                          onSelected: (_) {
                            setModalState(() {
                              selected
                                  ? selectedMemberIds.remove(memberId)
                                  : selectedMemberIds.add(memberId);
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Assign members',
                      loading: busy,
                      onPressed: () async {
                        final navigator = Navigator.of(context);
                        final messenger = ScaffoldMessenger.of(context);
                        if (selectedMemberIds.isEmpty) {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Select at least one member.'),
                            ),
                          );
                          return;
                        }

                        setModalState(() => busy = true);
                        try {
                          await widget.repository.assignTrainerMembers(
                            trainerId,
                            selectedMemberIds.toList(),
                          );
                          if (!mounted) {
                            return;
                          }
                          navigator.pop();
                          await _load(reset: true);
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Members assigned to trainer.'),
                            ),
                          );
                        } catch (exception) {
                          if (mounted) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(userFacingError(exception)),
                              ),
                            );
                            setModalState(() => busy = false);
                          }
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showTrainerPerformanceSheet(Map<String, dynamic> item) async {
    final trainerId = (item['id'] as num?)?.toInt();
    if (trainerId == null) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchTrainerDetailWithMeta(trainerId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 360,
              child: LoadingState(label: 'Loading trainer detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 360,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showTrainerPerformanceSheet(item);
                },
              ),
            );
          }

          return _GymTrainerDetailSheet(
            trainer: snapshot.data ?? item,
            onEdit: _canManageTrainers
                ? () async {
                    Navigator.of(context).pop();
                    await widget.onOpenForm(
                      _AdminFormType.trainer,
                      prefill: snapshot.data ?? item,
                    );
                  }
                : null,
            onAssignMembers: _canManageTrainers
                ? () {
                    Navigator.of(context).pop();
                    _showAssignMemberToTrainerSheet(item);
                  }
                : null,
            onActivateOrDeactivate: _canManageTrainers
                ? () {
                    Navigator.of(context).pop();
                    _deactivateTrainer(snapshot.data ?? item);
                  }
                : null,
            onDelete: _canManageTrainers
                ? () {
                    Navigator.of(context).pop();
                    _deleteTrainer(snapshot.data ?? item);
                  }
                : null,
          );
        },
      ),
    );
  }

  Future<void> _deleteTrainer(Map<String, dynamic> item) async {
    final trainerId = (item['id'] as num?)?.toInt();
    if (trainerId == null) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Delete Trainer',
        message:
            'Remove ${item['name'] ?? 'this trainer'} from the gym coaching roster? Active assignments will be cleared.',
        confirmLabel: 'Delete',
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await widget.repository.deleteTrainer(trainerId);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Trainer'} removed successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _deactivateTrainer(Map<String, dynamic> item) async {
    final trainerId = (item['id'] as num?)?.toInt();
    if (trainerId == null) {
      return;
    }

    final profile = _recordMap(
      item['trainer_profile'] ?? item['managed_trainer_profile'],
    );
    final isActive = item['is_active'] == true || profile['is_active'] == true;
    final actionLabel = isActive ? 'Release' : 'Activate';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: '$actionLabel Trainer',
        message: isActive
            ? 'Release ${item['name'] ?? 'this trainer'} from this gym? This clears their active member assignments and moves their account to independent access.'
            : 'Activate ${item['name'] ?? 'this trainer'}?',
        confirmLabel: actionLabel,
      ),
    );

    if (confirmed != true) {
      return;
    }

    if (!mounted) {
      return;
    }

    try {
      final messenger = ScaffoldMessenger.of(context);
      if (isActive) {
        await widget.repository.deactivateTrainer(trainerId);
      } else {
        await widget.repository.activateTrainer(trainerId);
      }
      if (!mounted) {
        return;
      }
      await _load(reset: true);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${item['name'] ?? 'Trainer'} ${isActive ? 'released' : 'activated'} successfully.',
          ),
        ),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _toggleMembershipPlanStatus(Map<String, dynamic> item) async {
    final planId = (item['id'] as num?)?.toInt();
    if (planId == null) {
      return;
    }
    final isActive = item['status']?.toString() == 'active';
    final actionLabel = isActive ? 'Deactivate' : 'Activate';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: '$actionLabel Plan',
        message: '$actionLabel ${item['name'] ?? 'this membership plan'}?',
        confirmLabel: actionLabel,
      ),
    );
    if (confirmed != true) {
      return;
    }
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (isActive) {
        await widget.repository.deactivateMembershipPlan(planId);
      } else {
        await widget.repository.activateMembershipPlan(planId);
      }
      if (!mounted) {
        return;
      }
      await _load(reset: true);
      messenger.showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Plan'} updated successfully.'),
        ),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    }
  }

  Future<void> _showMembershipPlanDetail(Map<String, dynamic> item) async {
    final branch = _recordMap(item['branch']);
    final billingType = item['billing_type']?.toString() ?? 'paid';
    final billingPeriod = item['billing_period']?.toString() ?? 'month';
    final intervalCount = item['billing_interval_count'] ?? 1;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                item['name']?.toString() ?? 'Membership plan',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InfoRow(
                      label: 'Branch',
                      value:
                          branch['name']?.toString() ?? 'Gym-wide plan',
                    ),
                    _InfoRow(
                      label: 'Billing',
                      value: billingType == 'free'
                          ? 'Free'
                          : '$intervalCount × ${_dashboardTitleCase(billingPeriod)}',
                    ),
                    _InfoRow(
                      label: 'Duration',
                      value: '${item['duration_days'] ?? '--'} days',
                    ),
                    _InfoRow(
                      label: 'Plan price',
                      value: _formatCurrency(item['plan_price']),
                    ),
                    _InfoRow(
                      label: 'Joining fee',
                      value: _formatCurrency(item['joining_fee']),
                    ),
                    _InfoRow(
                      label: 'PT included',
                      value: item['pt_included'] == true ? 'Yes' : 'No',
                    ),
                    _InfoRow(
                      label: 'Status',
                      value: item['status']?.toString() ?? '--',
                    ),
                    _InfoRow(
                      label: 'Members on plan',
                      value: '${item['member_memberships_count'] ?? 0}',
                    ),
                    _InfoRow(
                      label: 'Description',
                      value: item['description']?.toString().isNotEmpty == true
                          ? item['description'].toString()
                          : '--',
                    ),
                  ],
                ),
              ),
              if (_canManagePlans) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    QuickActionButton(
                      label: 'Edit',
                      icon: Icons.edit_rounded,
                      onPressed: () async {
                        Navigator.of(context).pop();
                        await widget.onOpenForm(
                          _AdminFormType.plan,
                          prefill: item,
                        );
                      },
                    ),
                    QuickActionButton(
                      label: item['status']?.toString() == 'active'
                          ? 'Deactivate'
                          : 'Activate',
                      icon: Icons.power_settings_new_rounded,
                      onPressed: () {
                        Navigator.of(context).pop();
                        _toggleMembershipPlanStatus(item);
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showMembershipDetail(Map<String, dynamic> item) async {
    final membershipId = (item['id'] as num?)?.toInt();
    if (membershipId == null) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchMembershipDetail(membershipId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 360,
              child: LoadingState(label: 'Loading membership detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 360,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showMembershipDetail(item);
                },
              ),
            );
          }
          final payload = Map<String, dynamic>.from(
            (snapshot.data?['member_membership'] as Map?) ??
                snapshot.data ??
                item,
          );
          final canManageMembership = _hasAnyAdminPermission(
            widget.appUser,
            const ['membership.manage', 'manage_members'],
          );
          return _GymMembershipDetailSheet(
            membership: payload,
            onEditCommissions: canManageMembership
                ? () async {
                    Navigator.of(context).pop();
                    final updated = await showEditMembershipCommissionsSheet(
                      context: this.context,
                      repository: widget.repository,
                      membership: payload,
                    );
                    if (updated && mounted) {
                      await _load(reset: true);
                    }
                  }
                : null,
            onRenew: canManageMembership
                ? () {
                    Navigator.of(context).pop();
                    _showRenewMembershipSheet(payload);
                  }
                : null,
            onFreeze: canManageMembership
                ? () {
                    Navigator.of(context).pop();
                    _runMembershipSimpleAction(payload, 'freeze');
                  }
                : null,
            onReactivate: canManageMembership
                ? () {
                    Navigator.of(context).pop();
                    _runMembershipSimpleAction(payload, 'reactivate');
                  }
                : null,
            onExtend: canManageMembership
                ? () {
                    Navigator.of(context).pop();
                    _showExtendMembershipSheet(payload);
                  }
                : null,
            onCancel: canManageMembership
                ? () {
                    Navigator.of(context).pop();
                    _runMembershipSimpleAction(payload, 'cancel');
                  }
                : null,
          );
        },
      ),
    );
  }

  Future<void> _runMembershipSimpleAction(
    Map<String, dynamic> membership,
    String action,
  ) async {
    final membershipId = (membership['id'] as num?)?.toInt();
    if (membershipId == null) {
      return;
    }
    final notesController = TextEditingController();
    final submittedNotes = await showDialog<String?>(
      context: context,
      builder: (dialogContext) => DisposableControllerScope(
        controllers: [notesController],
        child: AlertDialog(
          title: Text('${_dashboardTitleCase(action)} Membership'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${_dashboardTitleCase(action)} this membership now?'),
              const SizedBox(height: 12),
              TextField(
                controller: notesController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(notesController.text.trim()),
              child: Text(_dashboardTitleCase(action)),
            ),
          ],
        ),
      ),
    );
    if (submittedNotes == null) {
      return;
    }
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final optionalNotes = submittedNotes.isEmpty ? null : submittedNotes;
    try {
      switch (action) {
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
      if (!mounted) {
        return;
      }
      await _load(reset: true);
      final pastTense = switch (action) {
        'freeze' => 'frozen',
        'reactivate' => 'reactivated',
        'cancel' => 'cancelled',
        _ => '${action}d',
      };
      messenger.showSnackBar(
        SnackBar(content: Text('Membership $pastTense successfully.')),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    }
  }

  Future<void> _pickDateField(
    BuildContext context,
    TextEditingController controller, {
    VoidCallback? onChanged,
  }) async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(controller.text.trim()) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1940),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null) {
      controller.text = DateFormat('yyyy-MM-dd').format(picked);
      onChanged?.call();
    }
  }

  Future<void> _showRenewMembershipSheet(
    Map<String, dynamic> membership,
  ) async {
    final membershipId = (membership['id'] as num?)?.toInt();
    if (membershipId == null) {
      return;
    }
    final startDate = TextEditingController(
      text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );
    final dueDate = TextEditingController(text: '');
    final amountPaid = TextEditingController(text: '0');
    final notes = TextEditingController();
    var initialPaymentMode = 'cash';
    var busy = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DisposableControllerScope(
        controllers: [startDate, dueDate, amountPaid, notes],
        child: StatefulBuilder(
          builder: (context, setModalState) {
          final hasPayment =
              (double.tryParse(amountPaid.text.trim()) ?? 0) > 0;
          return Padding(
            padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 24,
              bottom: MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Renew membership',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: startDate,
                    readOnly: true,
                    onTap: () => _pickDateField(
                      context,
                      startDate,
                      onChanged: () => setModalState(() {}),
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Start date',
                      suffixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: dueDate,
                    readOnly: true,
                    onTap: () => _pickDateField(
                      context,
                      dueDate,
                      onChanged: () => setModalState(() {}),
                    ),
                    decoration: InputDecoration(
                      labelText: 'Due date (optional)',
                      suffixIcon: dueDate.text.trim().isEmpty
                          ? const Icon(Icons.calendar_today_rounded, size: 18)
                          : IconButton(
                              onPressed: () =>
                                  setModalState(() => dueDate.clear()),
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amountPaid,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(labelText: 'Amount paid'),
                  ),
                  if (hasPayment) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: initialPaymentMode,
                      decoration: const InputDecoration(
                        labelText: 'Initial payment mode',
                      ),
                      items: const ['cash', 'upi', 'card', 'bank']
                          .map(
                            (mode) => DropdownMenuItem<String>(
                              value: mode,
                              child: Text(mode.toUpperCase()),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setModalState(() => initialPaymentMode = value);
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: notes,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  const SizedBox(height: 16),
                  GradientButton(
                    label: 'Renew',
                    loading: busy,
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      final messenger = ScaffoldMessenger.of(context);
                      setModalState(() => busy = true);
                      final paid =
                          double.tryParse(amountPaid.text.trim()) ?? 0;
                      try {
                        await widget.repository.renewMembership(membershipId, {
                          'start_date': startDate.text.trim(),
                          'due_date': dueDate.text.trim().isEmpty
                              ? null
                              : dueDate.text.trim(),
                          'amount_paid': paid,
                          if (paid > 0)
                            'initial_payment_mode': initialPaymentMode,
                          'notes': notes.text.trim(),
                        });
                        if (!mounted) {
                          return;
                        }
                        navigator.pop();
                        await _load(reset: true);
                      } catch (exception) {
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(content: Text(userFacingError(exception))),
                          );
                          setModalState(() => busy = false);
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
      ),
    );
  }

  Future<void> _showExtendMembershipSheet(
    Map<String, dynamic> membership,
  ) async {
    final membershipId = (membership['id'] as num?)?.toInt();
    if (membershipId == null) {
      return;
    }
    final extraDays = TextEditingController(text: '7');
    final dueDate = TextEditingController(
      text: membership['due_date']?.toString() ?? '',
    );
    final notes = TextEditingController();
    var busy = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DisposableControllerScope(
        controllers: [extraDays, dueDate, notes],
        child: StatefulBuilder(
          builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Extend membership',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: extraDays,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Extra days'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: dueDate,
                readOnly: true,
                onTap: () => _pickDateField(
                  context,
                  dueDate,
                  onChanged: () => setModalState(() {}),
                ),
                decoration: InputDecoration(
                  labelText: 'Due date',
                  suffixIcon: dueDate.text.trim().isEmpty
                      ? const Icon(Icons.calendar_today_rounded, size: 18)
                      : IconButton(
                          onPressed: () =>
                              setModalState(() => dueDate.clear()),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: notes,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: 16),
              GradientButton(
                label: 'Extend',
                loading: busy,
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final messenger = ScaffoldMessenger.of(context);
                  setModalState(() => busy = true);
                  try {
                    await widget.repository.extendMembership(membershipId, {
                      'extra_days': int.tryParse(extraDays.text.trim()) ?? 7,
                      'due_date': dueDate.text.trim().isEmpty
                          ? null
                          : dueDate.text.trim(),
                      'notes': notes.text.trim(),
                    });
                    if (!mounted) {
                      return;
                    }
                    navigator.pop();
                    await _load(reset: true);
                  } catch (exception) {
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(content: Text(userFacingError(exception))),
                      );
                      setModalState(() => busy = false);
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Future<void> _showPlatformGymDetail(Map<String, dynamic> item) async {
    final gymId = (item['id'] as num?)?.toInt();
    if (gymId == null) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchPlatformGymDetail(gymId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 360,
              child: LoadingState(label: 'Loading gym detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 360,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showPlatformGymDetail(item);
                },
              ),
            );
          }

          final gym = snapshot.data ?? const <String, dynamic>{};
          return _PlatformGymDetailSheet(
            gym: gym,
            onApprove: () {
              Navigator.of(context).pop();
              _updatePlatformGym(gym, 'approve');
            },
            onReject: () {
              Navigator.of(context).pop();
              _updatePlatformGym(gym, 'reject');
            },
            onActivateOrDeactivate: () {
              Navigator.of(context).pop();
              _updatePlatformGym(
                gym,
                gym['is_active'] == true ? 'deactivate' : 'activate',
              );
            },
            onVerify: () {
              Navigator.of(context).pop();
              _updatePlatformGym(gym, 'verify');
            },
            onFeature: () {
              Navigator.of(context).pop();
              _updatePlatformGym(gym, 'feature');
            },
            onPromote: () {
              Navigator.of(context).pop();
              _updatePlatformGym(gym, 'promote');
            },
            onEdit: () async {
              Navigator.of(context).pop();
              await widget.onOpenForm(_AdminFormType.platformGym, prefill: gym);
            },
          );
        },
      ),
    );
  }

  Future<void> _updatePlatformGym(
    Map<String, dynamic> item,
    String action,
  ) async {
    final gymId = (item['id'] as num?)?.toInt();
    if (gymId == null) {
      return;
    }

    final descriptor = switch (action) {
      'approve' => (
        title: 'Approve Gym',
        message: 'Approve ${item['name'] ?? 'this gym'} for the platform?',
        confirmLabel: 'Approve',
      ),
      'reject' => (
        title: 'Reject Gym',
        message:
            'Reject ${item['name'] ?? 'this gym'} from the platform approvals queue?',
        confirmLabel: 'Reject',
      ),
      'activate' => (
        title: 'Activate Gym',
        message: 'Activate ${item['name'] ?? 'this gym'}?',
        confirmLabel: 'Activate',
      ),
      'deactivate' => (
        title: 'Deactivate Gym',
        message: 'Deactivate ${item['name'] ?? 'this gym'}?',
        confirmLabel: 'Deactivate',
      ),
      'verify' => (
        title: item['is_verified'] == true
            ? 'Remove Verification'
            : 'Verify Gym',
        message: item['is_verified'] == true
            ? 'Remove the verified status from ${item['name'] ?? 'this gym'}?'
            : 'Verify ${item['name'] ?? 'this gym'}?',
        confirmLabel: item['is_verified'] == true ? 'Remove' : 'Verify',
      ),
      'feature' => (
        title: item['is_featured'] == true ? 'Unfeature Gym' : 'Feature Gym',
        message: item['is_featured'] == true
            ? 'Remove featured visibility from ${item['name'] ?? 'this gym'}?'
            : 'Feature ${item['name'] ?? 'this gym'} on the platform?',
        confirmLabel: item['is_featured'] == true ? 'Unfeature' : 'Feature',
      ),
      'promote' => (
        title: item['is_promoted'] == true ? 'Unpromote Gym' : 'Promote Gym',
        message: item['is_promoted'] == true
            ? 'Remove promoted visibility from ${item['name'] ?? 'this gym'}?'
            : 'Promote ${item['name'] ?? 'this gym'} on the platform?',
        confirmLabel: item['is_promoted'] == true ? 'Unpromote' : 'Promote',
      ),
      _ => (
        title: 'Update Gym',
        message: 'Apply this update to ${item['name'] ?? 'this gym'}?',
        confirmLabel: 'Confirm',
      ),
    };

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: descriptor.title,
        message: descriptor.message,
        confirmLabel: descriptor.confirmLabel,
      ),
    );

    if (confirmed != true) {
      return;
    }

    try {
      switch (action) {
        case 'approve':
          await widget.repository.approvePlatformGym(gymId);
          break;
        case 'reject':
          await widget.repository.rejectPlatformGym(gymId);
          break;
        case 'activate':
          await widget.repository.activatePlatformGym(gymId);
          break;
        case 'deactivate':
          await widget.repository.deactivatePlatformGym(gymId);
          break;
        case 'verify':
          await widget.repository.verifyPlatformGym(gymId);
          break;
        case 'feature':
          await widget.repository.featurePlatformGym(gymId);
          break;
        case 'promote':
          await widget.repository.promotePlatformGym(gymId);
          break;
      }

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Gym'} updated successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _showPlatformUserDetail(Map<String, dynamic> item) async {
    final userId = (item['id'] as num?)?.toInt();
    if (userId == null) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchPlatformUserDetail(userId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 360,
              child: LoadingState(label: 'Loading user detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 360,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showPlatformUserDetail(item);
                },
              ),
            );
          }

          return _PlatformUserDetailSheet(
            user: snapshot.data ?? item,
            onActivateOrDeactivate: () {
              Navigator.of(context).pop();
              _updatePlatformUser(item);
            },
          );
        },
      ),
    );
  }

  Future<void> _showPlatformGymOwnerDetail(Map<String, dynamic> item) async {
    final userId = (item['id'] as num?)?.toInt();
    if (userId == null) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchPlatformGymOwnerDetail(userId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 360,
              child: LoadingState(label: 'Loading gym owner detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 360,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showPlatformGymOwnerDetail(item);
                },
              ),
            );
          }

          return _PlatformGymOwnerDetailSheet(
            owner: snapshot.data ?? item,
            onActivateOrDeactivate: () {
              Navigator.of(context).pop();
              _updatePlatformGymOwner(item);
            },
          );
        },
      ),
    );
  }

  Future<void> _updatePlatformUser(Map<String, dynamic> item) async {
    final userId = (item['id'] as num?)?.toInt();
    if (userId == null) {
      return;
    }

    final activate = item['is_active'] != true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: activate ? 'Activate User' : 'Deactivate User',
        message:
            '${activate ? 'Activate' : 'Deactivate'} ${item['name'] ?? 'this user'}?',
        confirmLabel: activate ? 'Activate' : 'Deactivate',
      ),
    );

    if (confirmed != true) {
      return;
    }

    try {
      if (activate) {
        await widget.repository.activatePlatformUser(userId);
      } else {
        await widget.repository.deactivatePlatformUser(userId);
      }
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'User'} updated successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _updatePlatformGymOwner(Map<String, dynamic> item) async {
    final userId = (item['id'] as num?)?.toInt();
    if (userId == null) {
      return;
    }

    final activate = item['is_active'] != true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: activate ? 'Activate Gym Owner' : 'Deactivate Gym Owner',
        message:
            '${activate ? 'Activate' : 'Deactivate'} ${item['name'] ?? 'this gym owner'}?',
        confirmLabel: activate ? 'Activate' : 'Deactivate',
      ),
    );

    if (confirmed != true) {
      return;
    }

    try {
      if (activate) {
        await widget.repository.activatePlatformGymOwner(userId);
      } else {
        await widget.repository.deactivatePlatformGymOwner(userId);
      }
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Gym owner'} updated successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _showPlatformFacilityDetail(Map<String, dynamic> item) async {
    final facilityId = (item['id'] as num?)?.toInt();
    if (facilityId == null) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchPlatformFacilityDetail(facilityId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 320,
              child: LoadingState(label: 'Loading facility detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 320,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showPlatformFacilityDetail(item);
                },
              ),
            );
          }

          return _PlatformFacilityDetailSheet(
            facility: snapshot.data ?? item,
            onEdit: () async {
              Navigator.of(context).pop();
              await widget.onOpenForm(
                _AdminFormType.platformFacility,
                prefill: snapshot.data ?? item,
              );
            },
            onToggleStatus: () {
              Navigator.of(context).pop();
              _togglePlatformFacilityStatus(item);
            },
            onDelete: () {
              Navigator.of(context).pop();
              _deletePlatformFacility(item);
            },
          );
        },
      ),
    );
  }

  Future<void> _togglePlatformFacilityStatus(Map<String, dynamic> item) async {
    final facilityId = (item['id'] as num?)?.toInt();
    if (facilityId == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: item['is_active'] == true
            ? 'Deactivate Facility'
            : 'Activate Facility',
        message:
            '${item['is_active'] == true ? 'Deactivate' : 'Activate'} ${item['name'] ?? 'this facility'}?',
        confirmLabel: item['is_active'] == true ? 'Deactivate' : 'Activate',
      ),
    );
    if (confirmed != true) {
      return;
    }

    try {
      await widget.repository.togglePlatformFacilityStatus(facilityId);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Facility'} updated successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _deletePlatformFacility(Map<String, dynamic> item) async {
    final facilityId = (item['id'] as num?)?.toInt();
    if (facilityId == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Delete Facility',
        message:
            'Delete ${item['name'] ?? 'this facility'}? This is allowed only when the backend confirms it is unused.',
        confirmLabel: 'Delete',
      ),
    );
    if (confirmed != true) {
      return;
    }

    try {
      await widget.repository.deletePlatformFacility(facilityId);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Facility'} deleted successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _showBranchDetail(Map<String, dynamic> item) async {
    final branchId = (item['id'] as num?)?.toInt();
    if (branchId == null) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchBranchDetail(branchId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 320,
              child: LoadingState(label: 'Loading branch detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 320,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showBranchDetail(item);
                },
              ),
            );
          }

          final branch = snapshot.data ?? item;
          return _GymBranchDetailSheet(
            branch: branch,
            repository: widget.repository,
            canEdit: _canManageBranches,
            onBranchUpdated: (updated) async {
              await widget.onContextChanged?.call();
              if (mounted) {
                await _load(reset: true);
              }
            },
            onEdit: _canManageBranches
                ? () async {
                    Navigator.of(context).pop();
                    await widget.onOpenForm(
                      _AdminFormType.branch,
                      prefill: branch,
                    );
                  }
                : null,
            onToggleStatus: _canManageBranches
                ? () {
                    Navigator.of(context).pop();
                    _toggleBranchStatus(branch);
                  }
                : null,
            onDelete: _canManageBranches
                ? () {
                    Navigator.of(context).pop();
                    _deleteBranch(branch);
                  }
                : null,
          );
        },
      ),
    );
  }

  Future<void> _toggleBranchStatus(Map<String, dynamic> item) async {
    final branchId = (item['id'] as num?)?.toInt();
    if (branchId == null) {
      return;
    }

    final isActive =
        item['is_active'] == true || item['status']?.toString() == 'active';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: isActive ? 'Deactivate Branch' : 'Activate Branch',
        message:
            '${isActive ? 'Deactivate' : 'Activate'} ${item['name'] ?? 'this branch'}?',
        confirmLabel: isActive ? 'Deactivate' : 'Activate',
      ),
    );
    if (confirmed != true) {
      return;
    }

    try {
      await widget.repository.toggleBranchStatus(branchId);
      await widget.onContextChanged?.call();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Branch'} updated successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _deleteBranch(Map<String, dynamic> item) async {
    final branchId = (item['id'] as num?)?.toInt();
    if (branchId == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Delete Branch',
        message:
            'Delete ${item['name'] ?? 'this branch'}? This only succeeds when the backend confirms the branch is safe to remove.',
        confirmLabel: 'Delete',
      ),
    );
    if (confirmed != true) {
      return;
    }

    try {
      await widget.repository.deleteBranch(branchId);
      await widget.onContextChanged?.call();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Branch'} deleted successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _showStaffDetail(Map<String, dynamic> item) async {
    final staffId = (item['id'] as num?)?.toInt();
    if (staffId == null) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchStaffDetail(staffId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 360,
              child: LoadingState(label: 'Loading staff detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 360,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showStaffDetail(item);
                },
              ),
            );
          }

          final staff = snapshot.data ?? item;
          return _GymStaffDetailSheet(
            user: staff,
            activeGymId: widget.repository.activeGymId,
            onEdit: _canManageStaff
                ? () async {
                    Navigator.of(context).pop();
                    await widget.onOpenForm(
                      _AdminFormType.staff,
                      prefill: staff,
                    );
                  }
                : null,
            onActivateOrDeactivate: _canManageStaff
                ? () {
                    Navigator.of(context).pop();
                    _toggleStaffStatus(staff);
                  }
                : null,
            onDelete: _canManageStaff
                ? () {
                    Navigator.of(context).pop();
                    _deleteStaff(staff);
                  }
                : null,
          );
        },
      ),
    );
  }

  Future<void> _toggleStaffStatus(Map<String, dynamic> item) async {
    final staffId = (item['id'] as num?)?.toInt();
    if (staffId == null) {
      return;
    }
    final activate = item['is_active'] != true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: activate ? 'Activate Staff' : 'Deactivate Staff',
        message:
            '${activate ? 'Activate' : 'Deactivate'} ${item['name'] ?? 'this staff member'}?',
        confirmLabel: activate ? 'Activate' : 'Deactivate',
      ),
    );
    if (confirmed != true) {
      return;
    }

    try {
      if (activate) {
        await widget.repository.activateStaff(staffId);
      } else {
        await widget.repository.deactivateStaff(staffId);
      }
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Staff'} updated successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  Future<void> _deleteStaff(Map<String, dynamic> item) async {
    final staffId = (item['id'] as num?)?.toInt();
    if (staffId == null) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Delete Staff',
        message:
            'Remove ${item['name'] ?? 'this staff member'} from the gym staff roster?',
        confirmLabel: 'Delete',
      ),
    );
    if (confirmed != true) {
      return;
    }

    try {
      await widget.repository.deleteStaff(staffId);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item['name'] ?? 'Staff'} removed successfully.'),
        ),
      );
      await _load(reset: true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        PremiumCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppColors.primaryBright, AppColors.primary],
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(widget.destination.icon, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.destination.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Search, filter, and act on ${widget.destination.title.toLowerCase()} records.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 640,
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: _searchHint(),
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchController.text.trim().isEmpty
                            ? null
                            : IconButton(
                                onPressed: () {
                                  _searchController.clear();
                                  _load(reset: true);
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _load(reset: true),
                    ),
                  ),
                  if (widget.destination.formType != null &&
                      _canCreateForDestination())
                    SizedBox(
                      width: 140,
                      child: AppPrimaryButton(
                        onPressed: () =>
                            widget.onOpenForm(widget.destination.formType),
                        icon: Icons.add_rounded,
                        label: 'New',
                      ),
                    ),
                  if (widget.destination.title == 'Members') ...[
                    if (_canManageMembers)
                      OutlinedButton.icon(
                        onPressed: _state.loading ? null : _importMembersCsv,
                        icon: const Icon(Icons.upload_file_rounded),
                        label: const Text('Import CSV'),
                      ),
                    OutlinedButton.icon(
                      onPressed: _exportMembersBusy ? null : _exportMembersCsv,
                      icon: _exportMembersBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_rounded),
                      label: const Text('Export CSV'),
                    ),
                  ],
                  if (widget.destination.title == 'Scheduled Reminders')
                    SizedBox(
                      width: 190,
                      child: OutlinedButton.icon(
                        onPressed: _state.loading ? null : _runDueReminders,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Run due reminders'),
                      ),
                    ),
                ],
              ),
              if (_filterOptions().isNotEmpty) ...[
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _filterOptions().map((option) {
                      final selected = _quickFilter == option.key;

                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: FilterChip(
                          selected: selected,
                          label: Text(option.label),
                          onSelected: (_) {
                            setState(
                              () => _quickFilter = selected ? null : option.key,
                            );
                            _load(reset: true);
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              if (widget.destination.title == 'Members') ...[
                const SizedBox(height: 12),
                _buildMemberFilters(context),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _isPermissionError(_state.error)
              ? const EmptyState(
                  title: 'Permission denied',
                  message:
                      'You do not have access to this admin section for the current role.',
                  icon: Icons.lock_outline_rounded,
                )
              : AsyncStateView(
                  isLoading: _state.loading && _state.items.isEmpty,
                  error: _state.error,
                  onRetry: _load,
                  loadingChild: _CollectionLoadingSkeleton(
                    destinationTitle: widget.destination.title,
                  ),
                  isEmpty: _state.items.isEmpty && !_state.loading,
                  emptyTitle: _emptyStateTitle(),
                  emptyMessage: _emptyStateMessage(),
                  emptyIcon: _emptyStateIcon(),
                  emptyAction: _emptyStateAction(context),
                  child: RefreshIndicator(
                    onRefresh: () => _load(reset: true),
                    child: ListView.separated(
                      itemCount: _state.items.length + (_state.hasMore ? 1 : 0),
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index >= _state.items.length) {
                          return Center(
                            child: OutlinedButton(
                              onPressed: () {
                                setState(() => _state.page += 1);
                                _load();
                              },
                              child: const Text('Load more'),
                            ),
                          );
                        }

                        final item = _state.items[index];
                        final title =
                            item['name']?.toString() ??
                            item['title']?.toString() ??
                            item['id']?.toString() ??
                            'Untitled';
                        final subtitle =
                            item['email']?.toString() ??
                            item['status']?.toString() ??
                            item['description']?.toString() ??
                            item['approval_status']?.toString() ??
                            '';

                        final isMembershipItem =
                            widget.destination.title == 'Memberships' ||
                            widget.destination.title == 'Dues' ||
                            widget.destination.title == 'Custom Fees';

                        return RevealOnBuild(
                          delay: Duration(milliseconds: 40 * (index % 8)),
                          child: _CollectionRecordCard(
                            appUser: widget.appUser,
                            activeGymId: widget.repository.activeGymId,
                            destinationTitle: widget.destination.title,
                            item: item,
                            title: title,
                            subtitle: subtitle,
                            onOpenMemberDetail: () =>
                                widget.onOpenMemberDetail(item),
                            onCollectPayment: () => widget.onOpenForm(
                              _AdminFormType.payment,
                              prefill: isMembershipItem
                                  ? {
                                      'member_id':
                                          (item['member_id'] as num?)
                                              ?.toInt() ??
                                          (_recordMap(item['member'])['id']
                                                  as num?)
                                              ?.toInt(),
                                      'member_membership_id':
                                          (item['id'] as num?)?.toInt(),
                                    }
                                  : {
                                      'member_id':
                                          (item['id'] as num?)?.toInt(),
                                      'member_membership_id':
                                          (item['current_membership_id']
                                                  as num?)
                                              ?.toInt() ??
                                          (_recordMap(
                                                    item['member_profile'],
                                                  )['current_membership_id']
                                                  as num?)
                                              ?.toInt(),
                                    },
                            ),
                            onSetCustomFee: () => widget.onOpenForm(
                              _AdminFormType.customFee,
                              prefill: isMembershipItem
                                  ? {
                                      'member_id':
                                          (item['member_id'] as num?)
                                              ?.toInt() ??
                                          (_recordMap(item['member'])['id']
                                                  as num?)
                                              ?.toInt(),
                                      'member_membership_id':
                                          (item['id'] as num?)?.toInt(),
                                    }
                                  : {
                                      'member_id':
                                          (item['id'] as num?)?.toInt(),
                                      'member_membership_id':
                                          (item['current_membership_id']
                                                  as num?)
                                              ?.toInt() ??
                                          (_recordMap(
                                                    item['member_profile'],
                                                  )['current_membership_id']
                                                  as num?)
                                              ?.toInt(),
                                    },
                            ),
                            onMarkAttendance: () {
                              final memberProfile = _recordMap(
                                item['member_profile'],
                              );
                              widget.onOpenForm(
                                _AdminFormType.manualAttendance,
                                prefill: {
                                  'gym_id':
                                      (memberProfile['gym_id'] as num?)
                                          ?.toInt() ??
                                      (item['gym_id'] as num?)?.toInt() ??
                                      widget.repository.activeGymId,
                                  'branch_id':
                                      (memberProfile['branch_id'] as num?)
                                          ?.toInt() ??
                                      (item['branch_id'] as num?)?.toInt() ??
                                      widget.repository.activeBranchId ??
                                      _selectedMemberBranchId,
                                  'member_id': (item['id'] as num?)?.toInt(),
                                  'checked_in_at': DateTime.now()
                                      .toIso8601String(),
                                  'notes': 'Front-desk manual check-in',
                                },
                              );
                            },
                            onAssignTrainer: () =>
                                _showAssignTrainerSheet(item),
                            onRenewMembership: () => widget.onOpenForm(
                              _AdminFormType.membershipAssign,
                              prefill: {
                                'member_id': (item['id'] as num?)?.toInt(),
                              },
                            ),
                            onSendReminder: () {
                              final memberProfile = _recordMap(
                                item['member_profile'],
                              );
                              widget.onOpenForm(
                                _AdminFormType.announcement,
                                prefill: {
                                  'audience_type': 'selected_members',
                                  'gym_id':
                                      (memberProfile['gym_id'] as num?)
                                          ?.toInt() ??
                                      (item['gym_id'] as num?)?.toInt() ??
                                      widget.repository.activeGymId,
                                  'branch_id':
                                      (memberProfile['branch_id'] as num?)
                                          ?.toInt() ??
                                      (item['branch_id'] as num?)?.toInt() ??
                                      widget.repository.activeBranchId,
                                  'member_ids':
                                      ((item['id'] as num?)?.toInt() ?? 0)
                                          .toString(),
                                  'title': 'Friendly reminder',
                                },
                              );
                            },
                            onAssignMembers: () =>
                                _showAssignMemberToTrainerSheet(item),
                            onViewTrainerPerformance: () =>
                                _showTrainerPerformanceSheet(item),
                            onDeactivateTrainer: () => _deactivateTrainer(item),
                            onDeleteTrainer: () => _deleteTrainer(item),
                            onPlatformApprove: () =>
                                _updatePlatformGym(item, 'approve'),
                            onPlatformReject: () =>
                                _updatePlatformGym(item, 'reject'),
                            onPlatformVerify: () =>
                                _updatePlatformGym(item, 'verify'),
                            onPlatformFeature: () =>
                                _updatePlatformGym(item, 'feature'),
                            onPlatformPromote: () =>
                                _updatePlatformGym(item, 'promote'),
                            onPlatformDeactivate: () => _updatePlatformGym(
                              item,
                              item['is_active'] == true
                                  ? 'deactivate'
                                  : 'activate',
                            ),
                            onPlatformViewDetails: () =>
                                _showPlatformGymDetail(item),
                            onPlatformUserViewDetails: () =>
                                _showPlatformUserDetail(item),
                            onPlatformUserToggle: () =>
                                _updatePlatformUser(item),
                            onPlatformGymOwnerViewDetails: () =>
                                _showPlatformGymOwnerDetail(item),
                            onPlatformGymOwnerToggle: () =>
                                _updatePlatformGymOwner(item),
                            onPlatformFacilityViewDetails: () =>
                                _showPlatformFacilityDetail(item),
                            onPlatformFacilityToggle: () =>
                                _togglePlatformFacilityStatus(item),
                            onPlatformFacilityDelete: () =>
                                _deletePlatformFacility(item),
                            onPlatformFacilityEdit: () => widget.onOpenForm(
                              _AdminFormType.platformFacility,
                              prefill: item,
                            ),
                            onStaffViewDetails: () => _showStaffDetail(item),
                            onStaffToggle: _canManageStaff
                                ? () => _toggleStaffStatus(item)
                                : null,
                            onStaffDelete: _canManageStaff
                                ? () => _deleteStaff(item)
                                : null,
                            onStaffEdit: _canManageStaff
                                ? () => widget.onOpenForm(
                                    _AdminFormType.staff,
                                    prefill: item,
                                  )
                                : null,
                            onBranchViewDetails: () => _showBranchDetail(item),
                            onBranchToggle: _canManageBranches
                                ? () => _toggleBranchStatus(item)
                                : null,
                            onBranchDelete: _canManageBranches
                                ? () => _deleteBranch(item)
                                : null,
                            onBranchEdit: _canManageBranches
                                ? () => widget.onOpenForm(
                                    _AdminFormType.branch,
                                    prefill: item,
                                  )
                                : null,
                            onMembershipPlanViewDetails: () =>
                                _showMembershipPlanDetail(item),
                            onMembershipPlanToggle: _canManagePlans
                                ? () => _toggleMembershipPlanStatus(item)
                                : null,
                            onMembershipViewDetails: () =>
                                _showMembershipDetail(item),
                            onTap: widget.destination.title == 'Members'
                                ? () => widget.onOpenMemberDetail(item)
                                : widget.destination.title == 'Custom Fees'
                                ? () => widget.onOpenForm(
                                    _AdminFormType.customFee,
                                    prefill: {
                                      'member_id': (item['member_id'] as num?)
                                          ?.toInt(),
                                      'member_membership_id':
                                          (item['id'] as num?)?.toInt(),
                                    },
                                  )
                                : widget.destination.title == 'Membership Plans'
                                ? () => _showMembershipPlanDetail(item)
                                : widget.destination.title == 'Memberships'
                                ? () => _showMembershipDetail(item)
                                : widget.destination.title == 'Gyms'
                                ? () => _showPlatformGymDetail(item)
                                : widget.destination.title == 'Users'
                                ? () => _showPlatformUserDetail(item)
                                : widget.destination.title == 'Gym Owners'
                                ? () => _showPlatformGymOwnerDetail(item)
                                : widget.destination.title == 'Facilities'
                                ? () => _showPlatformFacilityDetail(item)
                                : widget.destination.title == 'Staff'
                                ? () => _showStaffDetail(item)
                                : widget.destination.title == 'Branches'
                                ? () => _showBranchDetail(item)
                                : null,
                          ),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Map<String, dynamic>? _queryParameters() {
    final params = <String, dynamic>{};
    final search = _searchController.text.trim();
    if (search.isNotEmpty) {
      params['search'] = search;
      params['member_search'] = search;
    }

    if (widget.destination.title == 'Members') {
      if (_selectedMemberBranchId != null) {
        params['branch_id'] = _selectedMemberBranchId;
      }
      if (_selectedMemberTrainerId != null) {
        params['trainer_id'] = _selectedMemberTrainerId;
      }
      if (_selectedMemberPlanId != null) {
        params['plan_id'] = _selectedMemberPlanId;
      }
    }

    switch (_quickFilter) {
      case 'members_active':
        params['status'] = 'active';
        break;
      case 'members_expired':
        params['status'] = 'expired';
        break;
      case 'members_expiring_soon':
        params['status'] = 'expiring_soon';
        break;
      case 'members_due':
        params['status'] = 'due_payment';
        break;
      case 'members_overdue':
        params['status'] = 'overdue';
        break;
      case 'members_no_trainer':
        params['no_trainer_assigned'] = true;
        break;
      case 'members_inactive_7':
        params['inactive_7_days'] = true;
        break;
      case 'payments_paid':
        params['payment_status'] = 'paid';
        break;
      case 'payments_partial':
        params['payment_status'] = 'partial';
        break;
      case 'payments_overdue':
        params['payment_status'] = 'overdue';
        break;
      case 'memberships_active':
        params['status'] = 'active';
        break;
      case 'memberships_expired':
        params['status'] = 'expired';
        break;
      case 'memberships_expiring':
        params['status'] = 'expiring-soon';
        break;
      case 'catalog_active':
        params['status'] = 'active';
        break;
      case 'catalog_inactive':
        params['status'] = 'inactive';
        break;
      case 'reminders_pending':
        params['status'] = 'pending';
        break;
      case 'reminders_sent':
        params['status'] = 'sent';
        break;
      case 'exercises_approved':
        params['review_status'] = 'approved';
        break;
      case 'exercises_imported':
        params['review_status'] = 'imported';
        break;
      case 'exercises_in_review':
        params['review_status'] = 'in_review';
        break;
      case 'exercises_inactive':
        params['is_active'] = false;
        break;
      case 'exercises_media_ready':
        params['media'] = 'ready';
        break;
      case 'exercises_media_missing':
        params['media'] = 'missing';
        break;
      case 'trainers_active':
        params['status'] = 'active';
        break;
      case 'trainers_inactive':
        params['status'] = 'inactive';
        break;
      case 'gyms_pending':
        params['approval_status'] = 'pending';
        break;
      case 'gyms_active':
        params['status'] = 'active';
        break;
      case 'gyms_inactive':
        params['status'] = 'inactive';
        break;
      case 'gyms_verified':
        params['verified'] = true;
        break;
      case 'gyms_featured':
        params['featured'] = true;
        break;
      case 'gyms_promoted':
        params['promoted'] = true;
        break;
      case 'users_active':
        params['status'] = 'active';
        break;
      case 'users_inactive':
        params['status'] = 'inactive';
        break;
      case 'users_gym_owner':
        params['role'] = 'gym_owner';
        break;
      case 'users_member':
        params['role'] = 'member';
        break;
      case 'users_trainer':
        params['role'] = 'trainer';
        break;
      case 'facilities_active':
        params['status'] = 'active';
        break;
      case 'facilities_inactive':
        params['status'] = 'inactive';
        break;
      case 'owners_active':
        params['status'] = 'active';
        break;
      case 'owners_inactive':
        params['status'] = 'inactive';
        break;
      case 'branches_active':
        params['status'] = 'active';
        break;
      case 'branches_inactive':
        params['status'] = 'inactive';
        break;
    }

    return params.isEmpty ? null : params;
  }

  List<_QuickFilterOption> _filterOptions() {
    switch (widget.destination.title) {
      case 'Members':
        return const [
          _QuickFilterOption('members_active', 'Active'),
          _QuickFilterOption('members_expired', 'Expired'),
          _QuickFilterOption('members_expiring_soon', 'Expiring Soon'),
          _QuickFilterOption('members_due', 'Due'),
          _QuickFilterOption('members_overdue', 'Overdue'),
          _QuickFilterOption('members_no_trainer', 'No Trainer'),
          _QuickFilterOption('members_inactive_7', 'Inactive 7 Days'),
        ];
      case 'Payments':
      case 'Dues':
        return const [
          _QuickFilterOption('payments_paid', 'Paid'),
          _QuickFilterOption('payments_partial', 'Partial'),
          _QuickFilterOption('payments_overdue', 'Overdue'),
        ];
      case 'Memberships':
        return const [
          _QuickFilterOption('memberships_active', 'Active'),
          _QuickFilterOption('memberships_expired', 'Expired'),
          _QuickFilterOption('memberships_expiring', 'Expiring Soon'),
        ];
      case 'Cities':
      case 'Fitness Goals':
      case 'Trainer Specializations':
      case 'Banners':
        return const [
          _QuickFilterOption('catalog_active', 'Active'),
          _QuickFilterOption('catalog_inactive', 'Inactive'),
        ];
      case 'Scheduled Reminders':
        return const [
          _QuickFilterOption('reminders_pending', 'Pending'),
          _QuickFilterOption('reminders_sent', 'Sent'),
        ];
      case 'Exercises':
        return const [
          _QuickFilterOption('exercises_imported', 'Imported'),
          _QuickFilterOption('exercises_in_review', 'In Review'),
          _QuickFilterOption('exercises_approved', 'Approved'),
          _QuickFilterOption('exercises_inactive', 'Inactive'),
          _QuickFilterOption('exercises_media_ready', 'Preview Ready'),
          _QuickFilterOption('exercises_media_missing', 'Preview Missing'),
        ];
      case 'Trainers':
        return const [
          _QuickFilterOption('trainers_active', 'Active'),
          _QuickFilterOption('trainers_inactive', 'Inactive'),
        ];
      case 'Gyms':
        return const [
          _QuickFilterOption('gyms_pending', 'Pending'),
          _QuickFilterOption('gyms_active', 'Active'),
          _QuickFilterOption('gyms_inactive', 'Inactive'),
          _QuickFilterOption('gyms_verified', 'Verified'),
          _QuickFilterOption('gyms_featured', 'Featured'),
          _QuickFilterOption('gyms_promoted', 'Promoted'),
        ];
      case 'Users':
        return const [
          _QuickFilterOption('users_active', 'Active'),
          _QuickFilterOption('users_inactive', 'Inactive'),
          _QuickFilterOption('users_gym_owner', 'Gym Owners'),
          _QuickFilterOption('users_member', 'Members'),
          _QuickFilterOption('users_trainer', 'Trainers'),
        ];
      case 'Gym Owners':
        return const [
          _QuickFilterOption('owners_active', 'Active'),
          _QuickFilterOption('owners_inactive', 'Inactive'),
        ];
      case 'Facilities':
        return const [
          _QuickFilterOption('facilities_active', 'Active'),
          _QuickFilterOption('facilities_inactive', 'Inactive'),
        ];
      case 'Branches':
        return const [
          _QuickFilterOption('branches_active', 'Active'),
          _QuickFilterOption('branches_inactive', 'Inactive'),
        ];
      default:
        return const [];
    }
  }

  String _emptyStateTitle() {
    switch (widget.destination.title) {
      case 'Members':
        return 'No members yet';
      case 'Payments':
        return 'No payments recorded';
      case 'Dues':
        return 'No dues found';
      case 'Membership Plans':
        return 'No membership plans yet';
      case 'Trainers':
        return 'No trainers yet';
      case 'Gyms':
        return 'No gyms found';
      case 'Users':
        return 'No users found';
      case 'Gym Owners':
        return 'No gym owners found';
      case 'Facilities':
        return 'No facilities found';
      case 'Cities':
        return 'No cities found';
      case 'Fitness Goals':
        return 'No fitness goals found';
      case 'Trainer Specializations':
        return 'No trainer specializations found';
      case 'Banners':
        return 'No banners found';
      case 'Exercises':
        return 'No exercises found';
      case 'Branches':
        return 'No branches found';
      case 'Staff':
        return 'No staff yet';
      case 'Announcements':
        return 'No announcements yet';
      default:
        return 'Nothing here yet';
    }
  }

  String _emptyStateMessage() {
    switch (widget.destination.title) {
      case 'Members':
        return 'Start by adding your first member or importing your list.';
      case 'Payments':
        return 'Collect the first payment for this member and it will appear here.';
      case 'Dues':
        return 'No due memberships match the selected filters.';
      case 'Membership Plans':
        return 'Create the first plan to start assigning memberships.';
      case 'Trainers':
        return 'Add your first trainer to start coaching and assignment flows.';
      case 'Gyms':
        return 'No platform gyms match the current filters yet.';
      case 'Users':
        return 'No platform users match the current search or role filters.';
      case 'Gym Owners':
        return 'No gym owners match the current filters yet.';
      case 'Facilities':
        return 'No facilities match the current search or status filters.';
      case 'Cities':
        return 'No platform cities match the current filters.';
      case 'Fitness Goals':
        return 'No onboarding fitness goals match the current filters.';
      case 'Trainer Specializations':
        return 'No trainer specialization records match the current filters.';
      case 'Banners':
        return 'No app or discovery banners match the current filters.';
      case 'Exercises':
        return 'No global exercises match the current filters.';
      case 'Branches':
        return 'No branches match the current filters yet.';
      case 'Staff':
        return 'Build the operations team by adding staff and branch managers.';
      case 'Announcements':
        return 'Send your first announcement to keep members informed.';
      default:
        return 'No records match the current view yet.';
    }
  }

  IconData _emptyStateIcon() {
    switch (widget.destination.title) {
      case 'Members':
        return Icons.groups_rounded;
      case 'Payments':
        return Icons.payments_rounded;
      case 'Dues':
        return Icons.warning_amber_rounded;
      case 'Membership Plans':
        return Icons.workspace_premium_rounded;
      case 'Trainers':
        return Icons.fitness_center_rounded;
      case 'Gyms':
        return Icons.store_mall_directory_rounded;
      case 'Users':
        return Icons.groups_rounded;
      case 'Gym Owners':
        return Icons.badge_rounded;
      case 'Facilities':
        return Icons.spa_rounded;
      case 'Cities':
        return Icons.location_city_rounded;
      case 'Fitness Goals':
        return Icons.flag_circle_rounded;
      case 'Trainer Specializations':
        return Icons.military_tech_rounded;
      case 'Banners':
        return Icons.view_day_rounded;
      case 'Exercises':
        return Icons.fitness_center_rounded;
      case 'Branches':
        return Icons.location_city_rounded;
      case 'Staff':
        return Icons.badge_rounded;
      case 'Announcements':
        return Icons.campaign_rounded;
      default:
        return Icons.inbox_rounded;
    }
  }

  Widget? _emptyStateAction(BuildContext context) {
    if (widget.destination.formType == null || !_canCreateForDestination()) {
      return null;
    }

    final label = switch (widget.destination.title) {
      'Gyms' => 'Add Gym',
      'Gym Owners' => 'Add Gym Owner',
      'Facilities' => 'Create Facility',
      'Branches' => 'Create Branch',
      'Members' => 'Add Member',
      'Payments' => 'Collect Payment',
      'Membership Plans' => 'Create Plan',
      'Trainers' => 'Add Trainer',
      'Staff' => 'Add Staff',
      'Announcements' => 'Create Announcement',
      _ => 'Get Started',
    };

    return SizedBox(
      width: 220,
      child: GradientButton(
        label: label,
        icon: Icons.arrow_forward_rounded,
        expanded: true,
        onPressed: () => widget.onOpenForm(widget.destination.formType),
      ),
    );
  }

  String _searchHint() {
    return switch (widget.destination.title) {
      'Users' => 'Search users by name, email, or phone',
      'Gym Owners' => 'Search gym owners by name, email, or phone',
      'Gyms' => 'Search gyms by name, owner, city, or status',
      'Facilities' => 'Search facilities by name or status',
      'Cities' => 'Search cities by name, state, or country',
      'Fitness Goals' => 'Search goals by name or description',
      'Trainer Specializations' =>
        'Search specializations by name or description',
      'Banners' => 'Search banners by title or link',
      'Exercises' => 'Search exercises by name, muscle group, or equipment',
      'Audit Logs' => 'Search audit events, actors, or subjects',
      'Scheduled Reminders' => 'Search reminder jobs or notification type',
      'Branches' => 'Search branches by name, city, or pincode',
      _ => 'Search records in this section',
    };
  }
}

class _AdminFormSheet extends StatefulWidget {
  const _AdminFormSheet({
    required this.type,
    required this.repository,
    required this.appUser,
    required this.userRole,
    required this.prefill,
    required this.parentContext,
  });

  final _AdminFormType type;
  final AdminRepository repository;
  final AppUser appUser;
  final String userRole;
  final Map<String, dynamic> prefill;
  final BuildContext parentContext;

  @override
  State<_AdminFormSheet> createState() => _AdminFormSheetState();
}

class _AdminFormSheetState extends State<_AdminFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  bool _busy = false;
  bool _customFeeEnabled = false;
  bool _joiningFeeWaived = false;
  String _discountType = 'none';
  Uint8List? _pickedProfilePhotoBytes;
  String _publicListingApprovalStatus = 'approved';
  Map<String, dynamic> _membershipDetail = const {};
  List<Map<String, dynamic>> _paymentHistory = const [];
  List<Map<String, dynamic>> _customFeeAudits = const [];
  List<Map<String, dynamic>> _membershipActivityTimeline = const [];
  List<Map<String, dynamic>> _memberCustomFeeMemberships = const [];
  String? _customFeeMemberName;
  bool _canEditCustomFee = true;
  bool _detailLoading = false;
  String? _submitError;
  bool _optionsLoading = false;
  List<Map<String, dynamic>> _platformOwners = const [];
  List<Map<String, dynamic>> _platformFacilities = const [];
  String _ownerMode = 'existing';
  int? _selectedOwnerId;
  final Set<int> _selectedFacilityIds = <int>{};
  final Set<String> _selectedWeeklyOff = <String>{};
  final Set<String> _selectedBranchWeeklyOff = <String>{};
  bool _createDefaultBranch = true;
  bool _branchSameAsGym = true;
  bool _publicListingEnabled = false;
  bool _showPricing = true;
  bool _trialAvailable = false;
  bool _contactVisible = true;
  bool _womenFriendly = false;
  bool _womenOnly = false;
  List<Map<String, dynamic>> _gymBranches = const [];
  List<Map<String, dynamic>> _gymTrainers = const [];
  List<Map<String, dynamic>> _gymMembers = const [];
  List<Map<String, dynamic>> _gymMemberMemberships = const [];
  List<Map<String, dynamic>> _gymMembershipPlans = const [];
  List<Map<String, dynamic>> _commissionRecipients = const [];
  List<Map<String, dynamic>> _commissionAllocations = const [];
  String _staffUserMode = 'new';
  String _trainerUserMode = 'new';
  String _memberUserMode = 'new';
  bool _eligibleLookupBusy = false;
  String? _eligibleLookupError;
  List<Map<String, dynamic>> _eligibleUsers = const [];
  Map<String, dynamic>? _selectedEligibleUser;
  final Set<int> _selectedBranchIds = <int>{};
  final Set<String> _selectedStaffPermissions = <String>{};

  static const List<String> _staffPermissionOptions = <String>[
    'view_billing',
    'collect_payment',
    'edit_custom_fee',
    'manage_attendance',
    'manage_members',
    'manage_trainers',
    'send_announcements',
    'view_reports',
    'manage_staff',
  ];

  static const Map<String, String> _staffPermissionLabels = <String, String>{
    'view_billing': 'View Billing & Pending Dues',
    'collect_payment': 'Collect Payments & Payouts',
    'edit_custom_fee': 'Edit Custom Fees & Discounts',
    'manage_attendance': 'Manage Attendance & Devices',
    'manage_members': 'Manage Members & Self-Enrollment',
    'manage_trainers': 'Manage Trainers & Assignments',
    'send_announcements': 'Send Announcements & Campaigns',
    'view_reports': 'View Reports & Audit Logs',
    'manage_staff': 'Manage Staff & Gym Settings',
  };

  static const Map<String, List<String>> _staffPermissionGrantEquivalents =
      <String, List<String>>{
        'view_billing': ['view_billing', 'payment.view', 'payment.manage'],
        'collect_payment': ['collect_payment', 'payment.manage'],
        'edit_custom_fee': ['edit_custom_fee', 'payment.manage'],
        'manage_attendance': ['manage_attendance', 'attendance.manage'],
        'manage_members': [
          'manage_members',
          'member.manage',
          'membership.manage',
        ],
        'manage_trainers': ['manage_trainers', 'trainer.manage'],
        'send_announcements': [
          'send_announcements',
          'announcement.manage',
          'notification.manage',
        ],
        'view_reports': ['view_reports', 'report.view', 'audit.view'],
        'manage_staff': ['manage_staff', 'staff.manage', 'gym.settings.manage'],
      };

  static String _normalizeTimeText(Object? raw) {
    final text = raw?.toString().trim() ?? '';
    if (RegExp(r'^\d{2}:\d{2}:\d{2}$').hasMatch(text)) {
      return text.substring(0, 5);
    }
    return text;
  }

  TextEditingController controllerFor(String key, [String initialValue = '']) {
    return _controllers.putIfAbsent(key, () {
      final controller = TextEditingController(
        text: widget.prefill[key]?.toString() ?? initialValue,
      );

      if (key == 'member_membership_id') {
        controller.addListener(_handleMembershipSelectionChanged);
      }

      if (key == 'membership_plan_id' ||
          key == 'start_date' ||
          key == 'pt_custom_fee' ||
          key == 'discount_amount' ||
          key == 'custom_fee_amount' ||
          key == 'custom_joining_fee' ||
          key == 'partial_month_fee' ||
          key == 'amount_paid' ||
          key == 'amount') {
        controller.addListener(() {
          if (mounted) {
            setState(() {});
          }
        });
      }

      return controller;
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.type == _AdminFormType.platformGym) {
      _seedPlatformGymState();
      _loadPlatformGymOptions();
    }
    if (widget.type == _AdminFormType.gymProfile ||
        widget.type == _AdminFormType.publicListing ||
        widget.type == _AdminFormType.branch) {
      _seedGymScopedState();
      _loadGymScopedOptions();
    }
    if (widget.type == _AdminFormType.staff) {
      _seedStaffState();
      _loadStaffOptions();
    }
    if (widget.type == _AdminFormType.trainer) {
      _seedTrainerState();
      _loadTrainerOptions();
    }
    if (widget.type == _AdminFormType.member) {
      _seedMemberState();
      _loadMemberOptions();
    }
    if (widget.type == _AdminFormType.customFee) {
      _loadCustomFeeMemberScope();
    }
    if (widget.type == _AdminFormType.plan) {
      _seedPlanState();
      _loadPlanOptions();
    }
    if (widget.type == _AdminFormType.membershipAssign) {
      _seedMembershipAssignState();
      _loadMembershipAssignOptions();
    }
    if (widget.type == _AdminFormType.payment) {
      _seedPaymentState();
      _loadPaymentOptions();
    }
    if (widget.type == _AdminFormType.manualAttendance) {
      _loadManualAttendanceOptions();
    }
    if (widget.type == _AdminFormType.announcement) {
      _seedAnnouncementState();
      _loadAnnouncementOptions();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final membershipId = int.tryParse(
        widget.prefill['member_membership_id']?.toString() ??
            controllerFor('member_membership_id').text,
      );
      if (membershipId != null && membershipId > 0) {
        _loadMembershipSupportData(membershipId);
      }
    });
  }

  void _seedAnnouncementState() {
    final defaultAudience = widget.userRole == 'platform_admin'
        ? 'platform_wide'
        : (widget.userRole == 'branch_manager'
              ? 'branch_specific'
              : 'gym_wide');
    controllerFor(
      'audience_type',
      widget.prefill['audience_type']?.toString() ?? defaultAudience,
    );
    final gymId =
        (widget.prefill['gym_id'] as num?)?.toInt() ??
        widget.repository.activeGymId;
    if (gymId != null) {
      controllerFor('gym_id').text = gymId.toString();
    }
    final branchId =
        (widget.prefill['branch_id'] as num?)?.toInt() ??
        widget.repository.activeBranchId;
    if (branchId != null) {
      controllerFor('branch_id').text = branchId.toString();
    }
    controllerFor('member_ids', widget.prefill['member_ids']?.toString() ?? '');
  }

  Future<void> _loadAnnouncementOptions() async {
    if (widget.userRole == 'platform_admin') {
      return;
    }
    setState(() => _optionsLoading = true);
    try {
      final branches = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      if (!mounted) {
        return;
      }
      if (controllerFor('gym_id').text.trim().isEmpty) {
        final resolvedGymId =
            widget.repository.activeGymId ??
            (branches.items.isNotEmpty
                ? (branches.items.first['gym_id'] as num?)?.toInt()
                : null);
        if (resolvedGymId != null) {
          controllerFor('gym_id').text = resolvedGymId.toString();
        }
      }
      if (widget.userRole == 'branch_manager' &&
          controllerFor('branch_id').text.trim().isEmpty &&
          branches.items.isNotEmpty) {
        final firstBranchId = (branches.items.first['id'] as num?)?.toInt();
        if (firstBranchId != null) {
          controllerFor('branch_id').text = firstBranchId.toString();
        }
      }
      setState(() => _gymBranches = branches.items);
    } catch (_) {
      // Optional branch dropdown fallback
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  void _seedPlatformGymState() {
    _ownerMode =
        (widget.prefill['owner_user_id'] != null &&
            widget.prefill['owner_user_id'].toString().isNotEmpty)
        ? 'existing'
        : 'new';
    _selectedOwnerId =
        (widget.prefill['owner_user_id'] as num?)?.toInt() ??
        (_recordMap(widget.prefill['owner'])['id'] as num?)?.toInt();
    _selectedFacilityIds
      ..clear()
      ..addAll(
        (widget.prefill['facility_ids'] as List<dynamic>? ?? const []).map(
          (entry) => (entry as num).toInt(),
        ),
      )
      ..addAll(
        (widget.prefill['facilities'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry)['id'])
            .whereType<num>()
            .map((entry) => entry.toInt()),
      );
    _selectedWeeklyOff
      ..clear()
      ..addAll(
        (widget.prefill['weekly_off'] as List<dynamic>? ?? const []).map(
          (entry) => entry.toString(),
        ),
      );
    _selectedBranchWeeklyOff
      ..clear()
      ..addAll(
        (widget.prefill['branch_weekly_off'] as List<dynamic>? ?? const []).map(
          (entry) => entry.toString(),
        ),
      );
    _createDefaultBranch = widget.prefill['create_default_branch'] != false;
    _branchSameAsGym = widget.prefill['branch_same_as_gym'] != false;
    _publicListingEnabled = widget.prefill['public_listing_enabled'] == true;
    _showPricing = widget.prefill['show_pricing'] != false;
    _trialAvailable = widget.prefill['trial_available'] == true;
    _contactVisible = widget.prefill['contact_visible'] != false;
    if (widget.prefill['opening_time'] != null) {
      controllerFor('opening_time').text = _normalizeTimeText(
        widget.prefill['opening_time'],
      );
    }
    if (widget.prefill['closing_time'] != null) {
      controllerFor('closing_time').text = _normalizeTimeText(
        widget.prefill['closing_time'],
      );
    }
  }

  Future<void> _loadPlatformGymOptions() async {
    setState(() => _optionsLoading = true);
    try {
      final results = await Future.wait([
        widget.repository.fetchPlatformGymOwners(),
        widget.repository.fetchPlatformFacilities(),
      ]);
      if (!mounted) {
        return;
      }
      setState(() {
        _platformOwners = results[0];
        _platformFacilities = results[1];
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  Future<void> _loadManualAttendanceOptions() async {
    setState(() => _optionsLoading = true);
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/members', perPage: 100),
      ]);
      if (!mounted) {
        return;
      }
      final branches = results[0].items;
      final members = results[1].items;
      if (controllerFor('gym_id').text.trim().isEmpty) {
        final gymId =
            widget.repository.activeGymId ??
            (branches.isNotEmpty
                ? (branches.first['gym_id'] as num?)?.toInt()
                : null);
        if (gymId != null) {
          controllerFor('gym_id').text = gymId.toString();
        }
      }
      if (controllerFor('branch_id').text.trim().isEmpty) {
        final branchId =
            widget.repository.activeBranchId ??
            (branches.isNotEmpty
                ? (branches.first['id'] as num?)?.toInt()
                : null);
        if (branchId != null) {
          controllerFor('branch_id').text = branchId.toString();
        }
      }
      setState(() {
        _gymBranches = branches;
        _gymMembers = members;
      });
    } catch (_) {
      // Keep manual numeric fallback fields functional if options fail
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  Future<void> _searchEligibleUsers(String targetType) async {
    final query = controllerFor('eligible_lookup_query').text.trim();
    if (query.length < 2) {
      setState(
        () => _eligibleLookupError = targetType == 'staff'
            ? 'Enter at least 2 characters (email, name or phone) to search.'
            : 'Enter the exact email address (at least 2 characters).',
      );
      return;
    }
    setState(() {
      _eligibleLookupBusy = true;
      _eligibleLookupError = null;
    });
    try {
      final users = await widget.repository.searchEligibleUsers(
        targetType: targetType,
        query: query,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _eligibleUsers = users;
        if (users.isEmpty) {
          _eligibleLookupError =
              'No eligible Gym Atlas users matched "$query".';
        } else if (users.length == 1) {
          _selectedEligibleUser = users.first;
          controllerFor('existing_user_id').text =
              users.first['id']?.toString() ?? '';
        }
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _eligibleLookupError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _eligibleLookupBusy = false);
      }
    }
  }

  Widget _buildEligibleUserLookupSection(
    BuildContext context, {
    required String targetType,
  }) {
    final searchLabel = targetType == 'staff'
        ? 'Search email, name or phone'
        : 'Enter exact email';
    final selectedIdText = controllerFor('existing_user_id').text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: controllerFor('eligible_lookup_query'),
                decoration: InputDecoration(
                  labelText: searchLabel,
                  hintText: searchLabel,
                  prefixIcon: const Icon(Icons.person_search_rounded),
                ),
                onFieldSubmitted: (_) => _searchEligibleUsers(targetType),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 54,
              child: OutlinedButton.icon(
                onPressed: _eligibleLookupBusy
                    ? null
                    : () => _searchEligibleUsers(targetType),
                icon: _eligibleLookupBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search_rounded),
                label: const Text('Lookup'),
              ),
            ),
          ],
        ),
        if (_eligibleLookupError != null) ...[
          const SizedBox(height: 8),
          Text(
            _eligibleLookupError!,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.warning),
          ),
        ],
        if (_eligibleUsers.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _eligibleUsers.map((candidate) {
              final id = candidate['id']?.toString() ?? '';
              final isSelected = selectedIdText == id && id.isNotEmpty;
              final name = candidate['name']?.toString() ?? 'User #$id';
              final contact =
                  candidate['email']?.toString().isNotEmpty == true
                  ? candidate['email'].toString()
                  : (candidate['phone']?.toString() ?? '#$id');
              return ChoiceChip(
                selected: isSelected,
                label: Text('$name • $contact'),
                onSelected: (_) {
                  setState(() {
                    _selectedEligibleUser = candidate;
                    controllerFor('existing_user_id').text = id;
                  });
                },
              );
            }).toList(),
          ),
        ],
        FormField<String>(
          key: ValueKey<String>('selected_user_$selectedIdText'),
          initialValue: selectedIdText,
          validator: (_) {
            if (controllerFor('existing_user_id').text.trim().isEmpty) {
              return 'Lookup and select an eligible user above';
            }
            return null;
          },
          builder: (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selectedIdText.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.success.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_user_rounded,
                        color: AppColors.success,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _selectedEligibleUser != null &&
                                  _selectedEligibleUser!['id']?.toString() ==
                                      selectedIdText
                              ? 'Selected: ${_selectedEligibleUser!['name'] ?? 'User'} '
                                    '(${_selectedEligibleUser!['email'] ?? _selectedEligibleUser!['phone'] ?? 'ID #$selectedIdText'})'
                              : 'Selected user ID #$selectedIdText',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Clear selection',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setState(() {
                            _selectedEligibleUser = null;
                            controllerFor('existing_user_id').clear();
                          });
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
              ],
              if (state.hasError) ...[
                const SizedBox(height: 8),
                Text(
                  state.errorText!,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: AppColors.error),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInvitationNoticeBanner(
    BuildContext context, {
    required String roleLabel,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.mark_email_unread_rounded,
            color: AppColors.primary,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Gym Atlas automatically sends an approval invitation email and in-app invite so this $roleLabel can confirm and activate access.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  String _extractGalleryPhotoUrlsText(Map<String, dynamic> source) {
    final directPhotos = source['photo_urls'];
    if (directPhotos is List) {
      final urls = directPhotos
          .map((item) => item?.toString().trim() ?? '')
          .where((item) => item.isNotEmpty)
          .toList();
      if (urls.isNotEmpty) {
        return urls.join('\n');
      }
    }
    final gallery = source['gallery_photos'];
    if (gallery is List) {
      final urls = gallery
          .whereType<Map>()
          .map((item) => item['image_url']?.toString().trim() ?? '')
          .where((item) => item.isNotEmpty)
          .toList();
      if (urls.isNotEmpty) {
        return urls.join('\n');
      }
    }
    return '';
  }

  void _seedGymScopedState() {
    _selectedFacilityIds
      ..clear()
      ..addAll(
        (widget.prefill['facility_ids'] as List<dynamic>? ?? const []).map(
          (entry) => (entry as num).toInt(),
        ),
      )
      ..addAll(
        (widget.prefill['facilities'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry)['id'])
            .whereType<num>()
            .map((entry) => entry.toInt()),
      );
    _selectedWeeklyOff
      ..clear()
      ..addAll(
        (widget.prefill['weekly_off'] as List<dynamic>? ?? const []).map(
          (entry) => entry.toString(),
        ),
      );
    _publicListingEnabled = widget.prefill['public_listing_enabled'] == true;
    _showPricing =
        widget.prefill['show_pricing'] == true ||
        widget.prefill['pricing_visible'] == true;
    _trialAvailable = widget.prefill['trial_available'] == true;
    _contactVisible = widget.prefill['contact_visible'] == true;
    _publicListingApprovalStatus =
        (widget.prefill['public_listing_approval_status'] ??
                widget.prefill['approval_status'] ??
                'approved')
            .toString();
    _womenOnly = widget.prefill['women_only'] == true;
    _womenFriendly = _womenOnly || widget.prefill['women_friendly'] == true;
    if (widget.prefill['address_line'] == null &&
        widget.prefill['address'] != null) {
      controllerFor('address_line').text = widget.prefill['address'].toString();
    }
    if (widget.prefill['opening_time'] != null) {
      controllerFor('opening_time').text = _normalizeTimeText(
        widget.prefill['opening_time'],
      );
    }
    if (widget.prefill['closing_time'] != null) {
      controllerFor('closing_time').text = _normalizeTimeText(
        widget.prefill['closing_time'],
      );
    }
    final seededPhotos = _extractGalleryPhotoUrlsText(widget.prefill);
    if (seededPhotos.isNotEmpty) {
      controllerFor('photo_urls_text').text = seededPhotos;
    }
  }

  Future<void> _loadGymScopedOptions() async {
    setState(() => _optionsLoading = true);
    try {
      List<Map<String, dynamic>> catalogFacilities = const [];
      try {
        catalogFacilities = await widget.repository.fetchGymFacilities();
      } catch (_) {
        // Fall back to gym['facilities'] below on error
      }
      final gym = await widget.repository.fetchGymProfile();
      if (!mounted) {
        return;
      }
      _platformFacilities = catalogFacilities.isNotEmpty
          ? catalogFacilities
          : (gym['facilities'] as List<dynamic>? ?? const [])
                .map((entry) => _recordMap(entry))
                .toList();
      if (widget.type == _AdminFormType.gymProfile && widget.prefill.isEmpty) {
        controllerFor('name').text = gym['name']?.toString() ?? '';
        controllerFor('description').text =
            gym['description']?.toString() ?? '';
        controllerFor('contact_number').text =
            gym['contact_number']?.toString() ?? '';
        controllerFor('instagram_profile').text =
            gym['instagram_profile']?.toString() ?? '';
        controllerFor('logo_url').text = gym['logo_url']?.toString() ?? '';
        controllerFor('cover_image_url').text =
            gym['cover_image_url']?.toString() ?? '';
        final gymPhotosText = _extractGalleryPhotoUrlsText(gym);
        if (gymPhotosText.isNotEmpty) {
          controllerFor('photo_urls_text').text = gymPhotosText;
        }
        controllerFor('address_line').text =
            gym['address_line']?.toString() ?? gym['address']?.toString() ?? '';
        controllerFor('city').text = gym['city']?.toString() ?? '';
        controllerFor('state').text = gym['state']?.toString() ?? '';
        controllerFor('country', 'India').text =
            gym['country']?.toString() ?? 'India';
        controllerFor('pincode').text = gym['pincode']?.toString() ?? '';
        controllerFor('latitude').text = gym['latitude']?.toString() ?? '';
        controllerFor('longitude').text = gym['longitude']?.toString() ?? '';
        controllerFor('timezone', 'Asia/Kolkata').text =
            gym['timezone']?.toString() ?? 'Asia/Kolkata';
        controllerFor('opening_time').text = _normalizeTimeText(
          gym['opening_time'],
        );
        controllerFor('closing_time').text = _normalizeTimeText(
          gym['closing_time'],
        );
      } else if (widget.type == _AdminFormType.gymProfile &&
          controllerFor('photo_urls_text').text.trim().isEmpty) {
        final gymPhotosText = _extractGalleryPhotoUrlsText(gym);
        if (gymPhotosText.isNotEmpty) {
          controllerFor('photo_urls_text').text = gymPhotosText;
        }
      } else if (widget.type == _AdminFormType.branch &&
          widget.prefill.isEmpty) {
        controllerFor('country', 'India').text =
            gym['country']?.toString() ?? 'India';
        controllerFor('timezone', 'Asia/Kolkata').text =
            gym['timezone']?.toString() ?? 'Asia/Kolkata';
      }
      if (widget.type == _AdminFormType.gymProfile ||
          widget.type == _AdminFormType.publicListing) {
        if (widget.prefill.isEmpty) {
          _selectedFacilityIds
            ..clear()
            ..addAll(
              (gym['facilities'] as List<dynamic>? ?? const [])
                  .map((entry) => _recordMap(entry)['id'])
                  .whereType<num>()
                  .map((entry) => entry.toInt()),
            );
          _selectedWeeklyOff
            ..clear()
            ..addAll(
              (gym['weekly_off'] as List<dynamic>? ?? const []).map(
                (entry) => entry.toString(),
              ),
            );
          _womenOnly = gym['women_only'] == true;
          _womenFriendly = _womenOnly || gym['women_friendly'] == true;
          _publicListingEnabled = gym['public_listing_enabled'] == true;
          _showPricing =
              gym['show_pricing'] == true || gym['pricing_visible'] == true;
          _trialAvailable = gym['trial_available'] == true;
          _contactVisible = gym['contact_visible'] == true;
        }
        _publicListingApprovalStatus =
            (widget.prefill['public_listing_approval_status'] ??
                    widget.prefill['approval_status'] ??
                    gym['public_listing_approval_status'] ??
                    gym['approval_status'] ??
                    'approved')
                .toString();
      }
      if (mounted) {
        setState(() {});
      }
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  void _seedStaffState() {
    final isEditing = (widget.prefill['id'] as num?) != null;
    final activeGymId = widget.repository.activeGymId;
    final scopedAssignments =
        (widget.prefill['staff_assignments'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry))
            .where(
              (assignment) =>
                  activeGymId == null ||
                  (assignment['gym_id'] as num?)?.toInt() == activeGymId,
            )
            .toList();
    _staffUserMode = isEditing
        ? 'new'
        : (widget.prefill['existing_user_id'] != null ? 'existing' : 'new');
    controllerFor(
      'role',
      (widget.prefill['roles'] as List<dynamic>? ?? const []).contains(
            'branch_manager',
          )
          ? 'branch_manager'
          : (widget.prefill['role']?.toString() ?? 'gym_staff'),
    );
    controllerFor('existing_user_id', widget.prefill['id']?.toString() ?? '');
    controllerFor('name', widget.prefill['name']?.toString() ?? '');
    controllerFor('email', widget.prefill['email']?.toString() ?? '');
    controllerFor('phone', widget.prefill['phone']?.toString() ?? '');
    final branchIds = <int>{
      ...((widget.prefill['branch_ids'] as List<dynamic>? ?? const [])
          .whereType<num>()
          .map((entry) => entry.toInt())),
      ...((widget.prefill['branches'] as List<dynamic>? ?? const [])
          .map((entry) => _recordMap(entry))
          .where(
            (branch) =>
                activeGymId == null ||
                branch['gym_id'] == null ||
                (branch['gym_id'] as num?)?.toInt() == activeGymId,
          )
          .map((branch) => branch['id'])
          .whereType<num>()
          .map((entry) => entry.toInt())),
      ...(scopedAssignments
          .map((entry) => entry['branch_id'])
          .whereType<num>()
          .map((entry) => entry.toInt())),
    };
    _selectedBranchIds
      ..clear()
      ..addAll(branchIds);
    final customPermissions = <String>{
      ...((widget.prefill['custom_permissions'] as List<dynamic>? ?? const [])
          .map((entry) => entry.toString())),
      ...(scopedAssignments.expand(
        (entry) =>
            (entry['custom_permissions'] as List<dynamic>? ?? const []).map(
              (permission) => permission.toString(),
            ),
      )),
    };
    _selectedStaffPermissions
      ..clear()
      ..addAll(customPermissions);
  }

  Future<void> _loadStaffOptions() async {
    setState(() => _optionsLoading = true);
    try {
      final branches = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _gymBranches = branches.items;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  void _seedTrainerState() {
    final isEditing = (widget.prefill['id'] as num?) != null;
    final profile = _recordMap(
      widget.prefill['trainer_profile'] ??
          widget.prefill['managed_trainer_profile'],
    );
    final assignedBranch = _recordMap(
      profile['assigned_branch'] ?? profile['branch'],
    );
    _trainerUserMode = isEditing
        ? 'new'
        : (widget.prefill['existing_user_id'] != null ? 'existing' : 'new');
    controllerFor('existing_user_id', widget.prefill['id']?.toString() ?? '');
    controllerFor('name', widget.prefill['name']?.toString() ?? '');
    controllerFor('email', widget.prefill['email']?.toString() ?? '');
    controllerFor('phone', widget.prefill['phone']?.toString() ?? '');
    controllerFor(
      'branch_id',
      (profile['branch_id'] ??
                  assignedBranch['id'] ??
                  widget.prefill['branch_id'])
              ?.toString() ??
          '',
    );
    controllerFor(
      'profile_photo_url',
      (profile['profile_photo_url'] ??
                  widget.prefill['avatar'] ??
                  widget.prefill['profile_photo_url'])
              ?.toString() ??
          '',
    );
    controllerFor('bio', profile['bio']?.toString() ?? '');
    final specializations =
        (profile['specializations'] as List<dynamic>? ?? const [])
            .map((entry) => entry.toString())
            .where((entry) => entry.isNotEmpty)
            .toList();
    controllerFor(
      'specialization',
      profile['specialization']?.toString() ??
          profile['primary_specialization']?.toString() ??
          '',
    );
    controllerFor('specializations', specializations.join(', '));
    controllerFor(
      'experience_years',
      (profile['experience_years'] ?? 0).toString(),
    );
    final certifications =
        (profile['certifications'] as List<dynamic>? ?? const [])
            .map((entry) => entry.toString())
            .where((entry) => entry.isNotEmpty)
            .toList();
    controllerFor('certifications', certifications.join(', '));
    controllerFor(
      'status',
      profile['status']?.toString() ??
          (profile['is_active'] == false ? 'inactive' : 'active'),
    );
  }

  Future<void> _loadTrainerOptions() async {
    setState(() => _optionsLoading = true);
    try {
      final branches = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _gymBranches = branches.items;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  void _seedMemberState() {
    final isEditing = (widget.prefill['id'] as num?) != null;
    final profile = _recordMap(widget.prefill['member_profile']);
    _memberUserMode = isEditing
        ? 'new'
        : (widget.prefill['existing_user_id'] != null ? 'existing' : 'new');
    controllerFor('existing_user_id', widget.prefill['id']?.toString() ?? '');
    controllerFor('name', widget.prefill['name']?.toString() ?? '');
    controllerFor('email', widget.prefill['email']?.toString() ?? '');
    controllerFor('phone', widget.prefill['phone']?.toString() ?? '');
    controllerFor('avatar', widget.prefill['avatar']?.toString() ?? '');
    final rawDob =
        (widget.prefill['date_of_birth'] ?? profile['date_of_birth'])
            ?.toString() ??
        '';
    final parsedDob = DateTime.tryParse(rawDob);
    controllerFor(
      'date_of_birth',
      parsedDob != null ? DateFormat('yyyy-MM-dd').format(parsedDob) : rawDob,
    );
    controllerFor(
      'branch_id',
      (profile['branch_id'] ?? widget.prefill['branch_id'])?.toString() ?? '',
    );
    controllerFor(
      'assigned_trainer_user_id',
      (profile['assigned_trainer_user_id'] ??
                  widget.prefill['assigned_trainer_user_id'])
              ?.toString() ??
          '',
    );
    controllerFor(
      'fitness_goal',
      profile['fitness_goal']?.toString() ??
          widget.prefill['fitness_goal']?.toString() ??
          '',
    );
    controllerFor(
      'gender',
      (profile['gender'] ?? widget.prefill['gender'])?.toString() ?? '',
    );
    controllerFor(
      'height_cm',
      (profile['height_cm'] ?? widget.prefill['height_cm'])?.toString() ?? '',
    );
    controllerFor(
      'weight_kg',
      (profile['weight_kg'] ?? widget.prefill['weight_kg'])?.toString() ?? '',
    );
    controllerFor(
      'experience_level',
      profile['experience_level']?.toString() ?? 'beginner',
    );
    controllerFor('medical_notes', profile['medical_notes']?.toString() ?? '');
    controllerFor('injury_notes', profile['injury_notes']?.toString() ?? '');
    controllerFor(
      'emergency_contact_name',
      profile['emergency_contact_name']?.toString() ?? '',
    );
    controllerFor(
      'emergency_contact_phone',
      profile['emergency_contact_phone']?.toString() ?? '',
    );
    controllerFor(
      'status',
      profile['membership_status']?.toString() ??
          (profile['is_active'] == false ? 'inactive' : 'active'),
    );
  }

  Future<void> _loadMemberOptions() async {
    setState(() => _optionsLoading = true);
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/trainers', perPage: 100),
      ]);
      if (!mounted) {
        return;
      }
      setState(() {
        _gymBranches = results[0].items;
        _gymTrainers = results[1].items;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  bool get _canCreateGymWidePlan =>
      widget.userRole == 'gym_owner' || widget.userRole == 'platform_admin';

  void _syncPlanDurationFromBilling() {
    final period = controllerFor('billing_period', 'month').text.trim();
    final count =
        (int.tryParse(controllerFor('billing_interval_count', '1').text) ?? 1)
            .clamp(1, 24);
    final computed = switch (period) {
      'month' => 30 * count,
      'quarter' => 90 * count,
      'year' => 365 * count,
      'week' => 7 * count,
      'day' => count,
      _ => null,
    };
    if (computed != null) {
      controllerFor('duration_days').text = computed.toString();
    }
  }

  void _seedPlanState() {
    final defaultBranchId = _canCreateGymWidePlan
        ? ''
        : (widget.repository.activeBranchId?.toString() ?? '');
    controllerFor(
      'branch_id',
      widget.prefill['branch_id']?.toString() ?? defaultBranchId,
    );
    controllerFor('name', widget.prefill['name']?.toString() ?? '');
    controllerFor(
      'billing_type',
      widget.prefill['billing_type']?.toString() ?? 'paid',
    );
    controllerFor(
      'billing_period',
      widget.prefill['billing_period']?.toString() ?? 'month',
    );
    controllerFor(
      'billing_interval_count',
      (widget.prefill['billing_interval_count'] ?? 1).toString(),
    );
    controllerFor(
      'duration_days',
      (widget.prefill['duration_days'] ?? 30).toString(),
    );
    controllerFor('plan_price', (widget.prefill['plan_price'] ?? 0).toString());
    controllerFor(
      'joining_fee',
      (widget.prefill['joining_fee'] ?? 0).toString(),
    );
    controllerFor(
      'pt_included',
      widget.prefill['pt_included'] == true ? 'true' : 'false',
    );
    controllerFor(
      'description',
      widget.prefill['description']?.toString() ?? '',
    );
    controllerFor('status', widget.prefill['status']?.toString() ?? 'active');
  }

  Future<void> _loadPlanOptions() async {
    setState(() => _optionsLoading = true);
    try {
      final results = await Future.wait([
        widget.repository.fetchGymProfile(),
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
      ]);
      if (!mounted) {
        return;
      }
      final gym = results[0] as Map<String, dynamic>;
      final branches = results[1] as PaginatedResponse<Map<String, dynamic>>;
      controllerFor('gym_id').text = gym['id']?.toString() ?? '';
      if (!_canCreateGymWidePlan &&
          controllerFor('branch_id').text.trim().isEmpty &&
          branches.items.isNotEmpty) {
        controllerFor('branch_id').text =
            branches.items.first['id']?.toString() ?? '';
      }
      setState(() {
        _gymBranches = branches.items;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  void _seedMembershipAssignState() {
    controllerFor('member_id', widget.prefill['member_id']?.toString() ?? '');
    controllerFor(
      'membership_plan_id',
      widget.prefill['membership_plan_id']?.toString() ?? '',
    );
    controllerFor(
      'start_date',
      widget.prefill['start_date']?.toString() ??
          DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );
    controllerFor('due_date', widget.prefill['due_date']?.toString() ?? '');
    controllerFor(
      'amount_paid',
      (widget.prefill['amount_paid'] ?? 0).toString(),
    );
    controllerFor('status', widget.prefill['status']?.toString() ?? 'active');
  }

  void _seedPaymentState() {
    controllerFor('member_id', widget.prefill['member_id']?.toString() ?? '');
    controllerFor(
      'member_membership_id',
      widget.prefill['member_membership_id']?.toString() ?? '',
    );
    controllerFor('amount', widget.prefill['amount']?.toString() ?? '');
    controllerFor(
      'payment_mode',
      widget.prefill['payment_mode']?.toString() ?? 'cash',
    );
    controllerFor(
      'payment_date',
      widget.prefill['payment_date']?.toString() ??
          DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );
    controllerFor('notes', widget.prefill['notes']?.toString() ?? '');
  }

  Future<void> _loadCommissionRecipients({int? branchId}) async {
    try {
      final recipients = await widget.repository.fetchCommissionRecipients(
        branchId: branchId,
      );
      if (!mounted) {
        return;
      }
      setState(() => _commissionRecipients = recipients);
    } catch (_) {
      // Keep membership assignment working if compensation recipients cannot be fetched.
    }
  }

  Future<void> _loadMembershipAssignOptions() async {
    setState(() => _optionsLoading = true);
    try {
      final initialBranchId =
          int.tryParse(controllerFor('branch_id').text.trim()) ??
          widget.repository.activeBranchId;
      final results = await Future.wait([
        widget.repository.fetchGymProfile(),
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/members', perPage: 100),
        widget.repository.fetchCollection(
          '/gym/membership-plans',
          perPage: 100,
        ),
      ]);
      if (!mounted) {
        return;
      }
      final gym = results[0] as Map<String, dynamic>;
      final branches = results[1] as PaginatedResponse<Map<String, dynamic>>;
      final members = results[2] as PaginatedResponse<Map<String, dynamic>>;
      final plans = results[3] as PaginatedResponse<Map<String, dynamic>>;
      controllerFor('gym_id').text = gym['id']?.toString() ?? '';
      setState(() {
        _gymBranches = branches.items;
        _gymMembers = members.items;
        _gymMembershipPlans = plans.items;
      });
      await _loadCommissionRecipients(branchId: initialBranchId);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  Future<void> _loadPaymentOptions() async {
    setState(() => _optionsLoading = true);
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/members', perPage: 100),
        widget.repository.fetchGymDues(page: 1, perPage: 100),
      ]);
      if (!mounted) {
        return;
      }
      final members = results[0].items;
      final memberships = List<Map<String, dynamic>>.from(results[1].items);
      final prefilledMembershipId = int.tryParse(
        controllerFor('member_membership_id').text.trim(),
      );
      if (prefilledMembershipId != null &&
          prefilledMembershipId > 0 &&
          !memberships.any(
            (m) => (m['id'] as num?)?.toInt() == prefilledMembershipId,
          )) {
        try {
          final detail = await widget.repository.fetchMembershipDetail(
            prefilledMembershipId,
          );
          final membership = Map<String, dynamic>.from(
            detail['member_membership'] as Map? ?? detail,
          );
          if (membership['id'] != null) {
            memberships.insert(0, membership);
          }
        } catch (_) {
          // Ignore if prefilled membership cannot be fetched
        }
      }
      if (!mounted) {
        return;
      }
      final prefilledMembership = memberships
          .where((item) => item['id'] == prefilledMembershipId)
          .firstOrNull;
      final selectedMember =
          int.tryParse(controllerFor('member_id').text.trim()) ??
          (prefilledMembership == null
              ? null
              : _paymentMembershipMemberId(prefilledMembership));
      setState(() {
        _gymMembers = members;
        _gymMemberMemberships = memberships;
        controllerFor('member_id').text = selectedMember?.toString() ?? '';
        if (prefilledMembership == null ||
            _paymentMembershipMemberId(prefilledMembership) != selectedMember) {
          controllerFor('member_membership_id').text = '';
        }
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _optionsLoading = false);
      }
    }
  }

  Future<void> _loadCustomFeeMemberScope() async {
    final memberId = (widget.prefill['member_id'] as num?)?.toInt();
    if (memberId == null) {
      return;
    }
    setState(() => _detailLoading = true);
    try {
      final payload = await widget.repository.fetchMemberCustomFee(
        memberId,
        membershipId: int.tryParse(
          controllerFor('member_membership_id').text.trim(),
        ),
      );
      if (!mounted) {
        return;
      }
      final memberships = (payload['memberships'] as List<dynamic>? ?? const [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      final selectedMembershipId =
          (payload['selected_membership_id'] as num?)?.toInt() ??
          (memberships.isNotEmpty
              ? (memberships.first['id'] as num?)?.toInt()
              : null);
      setState(() {
        _memberCustomFeeMemberships = memberships;
        _customFeeMemberName = _recordMap(
          payload['member'],
        )['name']?.toString();
        _canEditCustomFee = payload['can_edit_custom_fee'] == true;
      });
      if (selectedMembershipId != null) {
        controllerFor('member_membership_id').text = selectedMembershipId
            .toString();
        await _loadMembershipSupportData(selectedMembershipId);
      }
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _detailLoading = false);
      }
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (widget.type == _AdminFormType.staff &&
        controllerFor('role', 'gym_staff').text == 'branch_manager' &&
        _selectedBranchIds.isEmpty) {
      setState(
        () => _submitError = 'Select at least one branch for a branch manager.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select at least one branch for a branch manager.'),
        ),
      );
      return;
    }

    setState(() {
      _busy = true;
      _submitError = null;
    });
    try {
      Map<String, dynamic>? savedPlatformGym;
      String? postPopSnackMessage;
      switch (widget.type) {
        case _AdminFormType.platformGym:
          final gymId = (widget.prefill['id'] as num?)?.toInt();
          final payload = _platformGymPayload();
          savedPlatformGym = gymId == null
              ? await widget.repository.createPlatformGym(payload)
              : await widget.repository.updatePlatformGym(gymId, payload);
          break;
        case _AdminFormType.platformGymOwner:
          await widget.repository.createPlatformGymOwner({
            'name': controllerFor('name').text.trim(),
            'email': controllerFor('email').text.trim(),
            if (controllerFor('phone').text.trim().isNotEmpty)
              'phone': controllerFor('phone').text.trim(),
          });
          break;
        case _AdminFormType.platformFacility:
          final facilityId = (widget.prefill['id'] as num?)?.toInt();
          final payload = {
            'name': controllerFor('name').text.trim(),
            'icon': controllerFor('icon').text.trim(),
            'status': controllerFor(
              'status',
              widget.prefill['status']?.toString() ?? 'active',
            ).text,
          };
          if (facilityId == null) {
            await widget.repository.createPlatformFacility(payload);
          } else {
            await widget.repository.updatePlatformFacility(facilityId, payload);
          }
          break;
        case _AdminFormType.platformReports:
          break;
        case _AdminFormType.gymProfile:
          final photoUrls = controllerFor('photo_urls_text').text
              .split(RegExp(r'[\r\n]+'))
              .map((url) => url.trim())
              .where((url) => url.isNotEmpty)
              .toList();
          final openingTime = _normalizeTimeText(
            controllerFor('opening_time').text,
          );
          final closingTime = _normalizeTimeText(
            controllerFor('closing_time').text,
          );
          await widget.repository.updateGymProfile({
            'name': controllerFor('name').text.trim(),
            'description': controllerFor('description').text.trim(),
            'contact_number': controllerFor('contact_number').text.trim(),
            'instagram_profile': controllerFor('instagram_profile').text.trim(),
            'women_friendly': _womenFriendly || _womenOnly,
            'women_only': _womenOnly,
            'logo_url': controllerFor('logo_url').text.trim(),
            'cover_image_url': controllerFor('cover_image_url').text.trim(),
            'photo_urls': photoUrls,
            'address_line': controllerFor('address_line').text.trim(),
            'city': controllerFor('city').text.trim(),
            'state': controllerFor('state').text.trim(),
            'country': controllerFor('country', 'India').text.trim(),
            'pincode': controllerFor('pincode').text.trim(),
            'latitude': double.tryParse(controllerFor('latitude').text.trim()),
            'longitude': double.tryParse(
              controllerFor('longitude').text.trim(),
            ),
            'timezone': controllerFor('timezone', 'Asia/Kolkata').text.trim(),
            'opening_time': openingTime.isEmpty ? null : openingTime,
            'closing_time': closingTime.isEmpty ? null : closingTime,
            'weekly_off': _selectedWeeklyOff.toList(),
            'facility_ids': _selectedFacilityIds.toList(),
          });
          break;
        case _AdminFormType.branch:
          final branchId = (widget.prefill['id'] as num?)?.toInt();
          final branchOpening = _normalizeTimeText(
            controllerFor('opening_time').text,
          );
          final branchClosing = _normalizeTimeText(
            controllerFor('closing_time').text,
          );
          final branchPayload = {
            'name': controllerFor('name').text.trim(),
            'slug': controllerFor('slug').text.trim(),
            'address_line': controllerFor('address_line').text.trim(),
            'city': controllerFor('city').text.trim(),
            'state': controllerFor('state').text.trim(),
            'country': controllerFor('country', 'India').text.trim(),
            'pincode': controllerFor('pincode').text.trim(),
            'latitude': double.tryParse(controllerFor('latitude').text.trim()),
            'longitude': double.tryParse(
              controllerFor('longitude').text.trim(),
            ),
            'timezone': controllerFor('timezone', 'Asia/Kolkata').text.trim(),
            'opening_time': branchOpening.isEmpty ? null : branchOpening,
            'closing_time': branchClosing.isEmpty ? null : branchClosing,
            'weekly_off': _selectedWeeklyOff.toList(),
            'facility_ids': _selectedFacilityIds.toList(),
            'is_active':
                controllerFor(
                  'status',
                  widget.prefill['status']?.toString() ?? 'active',
                ).text ==
                'active',
          };
          if (branchId == null) {
            await widget.repository.createBranch(branchPayload);
          } else {
            await widget.repository.updateBranch(branchId, branchPayload);
          }
          break;
        case _AdminFormType.staff:
          final staffId = (widget.prefill['id'] as num?)?.toInt();
          final payload = <String, dynamic>{
            'role': controllerFor('role', 'gym_staff').text,
            'branch_ids': _selectedBranchIds.toList(),
            'custom_permissions': _selectedStaffPermissions.toList(),
          };
          if (_staffUserMode == 'existing') {
            final existingUserId = int.tryParse(
              controllerFor('existing_user_id').text.trim(),
            );
            if (existingUserId != null) {
              payload['existing_user_id'] = existingUserId;
            }
          } else {
            payload['name'] = controllerFor('name').text.trim();
            payload['email'] = controllerFor('email').text.trim();
            if (controllerFor('phone').text.trim().isNotEmpty) {
              payload['phone'] = controllerFor('phone').text.trim();
            }
            if (controllerFor('password').text.trim().isNotEmpty) {
              payload['password'] = controllerFor('password').text.trim();
              payload['password_confirmation'] = controllerFor(
                'password_confirmation',
              ).text.trim();
            }
          }
          if (staffId == null) {
            await widget.repository.createStaff(
              payload,
              profilePhotoBytes: _pickedProfilePhotoBytes,
            );
          } else {
            await widget.repository.updateStaff(
              staffId,
              payload,
              profilePhotoBytes: _pickedProfilePhotoBytes,
            );
          }
          break;
        case _AdminFormType.trainer:
          final trainerId = (widget.prefill['id'] as num?)?.toInt();
          final specializations = controllerFor('specializations').text
              .split(',')
              .map((item) => item.trim())
              .where((item) => item.isNotEmpty)
              .toList();
          final payload = <String, dynamic>{
            'branch_id': int.tryParse(controllerFor('branch_id').text.trim()),
            'profile_photo_url': controllerFor('profile_photo_url').text.trim(),
            'bio': controllerFor('bio').text.trim(),
            'specialization': controllerFor('specialization').text.trim(),
            'specializations': specializations,
            'experience_years':
                int.tryParse(
                  controllerFor('experience_years', '0').text.trim(),
                ) ??
                0,
            'certifications': controllerFor('certifications').text
                .split(',')
                .map((item) => item.trim())
                .where((item) => item.isNotEmpty)
                .toList(),
            'status': controllerFor('status', 'active').text,
          };
          if (_trainerUserMode == 'existing') {
            final existingUserId = int.tryParse(
              controllerFor('existing_user_id').text.trim(),
            );
            if (existingUserId != null) {
              payload['existing_user_id'] = existingUserId;
            }
          } else {
            payload['name'] = controllerFor('name').text.trim();
            payload['email'] = controllerFor('email').text.trim();
            if (controllerFor('phone').text.trim().isNotEmpty) {
              payload['phone'] = controllerFor('phone').text.trim();
            }
          }
          if (trainerId == null) {
            await widget.repository.createTrainer(
              payload,
              profilePhotoBytes: _pickedProfilePhotoBytes,
            );
            postPopSnackMessage = 'Trainer invitation sent';
          } else {
            await widget.repository.updateTrainer(
              trainerId,
              payload,
              profilePhotoBytes: _pickedProfilePhotoBytes,
            );
          }
          break;
        case _AdminFormType.member:
          final memberId = (widget.prefill['id'] as num?)?.toInt();
          final dobText = controllerFor('date_of_birth').text.trim();
          final genderText = controllerFor('gender').text.trim();
          final payload = <String, dynamic>{
            'avatar': controllerFor('avatar').text.trim(),
            'branch_id': int.tryParse(controllerFor('branch_id').text.trim()),
            'assigned_trainer_user_id': int.tryParse(
              controllerFor('assigned_trainer_user_id').text.trim(),
            ),
            'fitness_goal': controllerFor('fitness_goal').text.trim(),
            'gender': genderText.isEmpty ? null : genderText,
            if (dobText.isNotEmpty) 'date_of_birth': dobText,
            'height_cm': double.tryParse(
              controllerFor('height_cm').text.trim(),
            ),
            'weight_kg': double.tryParse(
              controllerFor('weight_kg').text.trim(),
            ),
            'experience_level': controllerFor(
              'experience_level',
              'beginner',
            ).text.trim(),
            'medical_notes': controllerFor('medical_notes').text.trim(),
            'injury_notes': controllerFor('injury_notes').text.trim(),
            'emergency_contact_name': controllerFor(
              'emergency_contact_name',
            ).text.trim(),
            'emergency_contact_phone': controllerFor(
              'emergency_contact_phone',
            ).text.trim(),
            'status': controllerFor('status', 'active').text.trim(),
          };
          if (_memberUserMode == 'existing' && memberId == null) {
            payload['existing_user_id'] = int.tryParse(
              controllerFor('existing_user_id').text.trim(),
            );
          } else {
            payload['name'] = controllerFor('name').text.trim();
            payload['email'] = controllerFor('email').text.trim();
            if (controllerFor('phone').text.trim().isNotEmpty) {
              payload['phone'] = controllerFor('phone').text.trim();
            }
          }
          if (memberId == null) {
            await widget.repository.createMember(
              payload,
              profilePhotoBytes: _pickedProfilePhotoBytes,
            );
            postPopSnackMessage = 'Enrollment invitation sent';
          } else {
            await widget.repository.updateMember(
              memberId,
              payload,
              profilePhotoBytes: _pickedProfilePhotoBytes,
            );
          }
          break;
        case _AdminFormType.plan:
          final planId = (widget.prefill['id'] as num?)?.toInt();
          final billingType = controllerFor('billing_type', 'paid').text.trim();
          final billingPeriod = controllerFor(
            'billing_period',
            'month',
          ).text.trim();
          final billingIntervalCount =
              (int.tryParse(
                        controllerFor(
                          'billing_interval_count',
                          '1',
                        ).text.trim(),
                      ) ??
                      1)
                  .clamp(1, 24);
          final payload = {
            'gym_id': int.tryParse(controllerFor('gym_id').text),
            'branch_id': int.tryParse(controllerFor('branch_id').text),
            'name': controllerFor('name').text.trim(),
            'billing_type': billingType,
            'billing_period': billingPeriod,
            'billing_interval_count': billingIntervalCount,
            'duration_days':
                int.tryParse(controllerFor('duration_days').text.trim()) ?? 30,
            'plan_price': billingType == 'free'
                ? 0
                : (double.tryParse(controllerFor('plan_price').text.trim()) ??
                      0),
            'joining_fee': billingType == 'free'
                ? 0
                : (double.tryParse(controllerFor('joining_fee').text.trim()) ??
                      0),
            'pt_included': controllerFor('pt_included', 'false').text == 'true',
            'description': controllerFor('description').text.trim(),
            'status': controllerFor('status', 'active').text,
          };
          if (planId == null) {
            await widget.repository.createMembershipPlan(payload);
          } else {
            await widget.repository.updateMembershipPlan(planId, payload);
          }
          break;
        case _AdminFormType.membershipAssign:
          final selectedMemberId = int.tryParse(
            controllerFor('member_id').text,
          );
          final computedExpiry = _computedMembershipExpiryDate();
          final dueDateText = controllerFor('due_date').text.trim();
          final payload = {
            'gym_id': int.tryParse(controllerFor('gym_id').text),
            'branch_id': int.tryParse(controllerFor('branch_id').text),
            'member_id': selectedMemberId,
            'membership_plan_id': int.tryParse(
              controllerFor('membership_plan_id').text,
            ),
            'start_date': controllerFor(
              'start_date',
              DateFormat('yyyy-MM-dd').format(DateTime.now()),
            ).text,
            'expiry_date': computedExpiry == '--' ? null : computedExpiry,
            'due_date': dueDateText.isEmpty ? null : dueDateText,
            'amount_paid':
                double.tryParse(
                  controllerFor('amount_paid', '0').text.trim(),
                ) ??
                0,
            'status': controllerFor('status', 'active').text.trim(),
            'custom_fee_enabled': _customFeeEnabled,
            'custom_fee_amount':
                double.tryParse(controllerFor('custom_fee_amount', '0').text) ??
                0,
            'discount_type': _discountType,
            'discount_amount':
                double.tryParse(controllerFor('discount_amount', '0').text) ??
                0,
            'custom_joining_fee':
                double.tryParse(
                  controllerFor('custom_joining_fee', '0').text,
                ) ??
                0,
            'joining_fee_waived': _joiningFeeWaived,
            'partial_month_fee':
                double.tryParse(controllerFor('partial_month_fee', '0').text) ??
                0,
            'pt_custom_fee':
                double.tryParse(controllerFor('pt_custom_fee', '0').text) ?? 0,
            'custom_fee_reason': controllerFor('custom_fee_reason').text,
            if ((double.tryParse(controllerFor('pt_custom_fee', '0').text) ??
                        0) >
                    0 &&
                _commissionAllocations.isNotEmpty)
              'commissions': _commissionAllocations,
          };
          if (selectedMemberId != null) {
            await widget.repository.assignMembershipForMember(
              selectedMemberId,
              payload,
            );
          } else {
            await widget.repository.assignMembership(payload);
          }
          break;
        case _AdminFormType.customFee:
          final memberId = (widget.prefill['member_id'] as num?)?.toInt();
          final dueDateText = controllerFor('due_date').text.trim();
          final customFeePayload = {
            'member_membership_id': int.tryParse(
              controllerFor('member_membership_id').text,
            ),
            'custom_fee_enabled': _customFeeEnabled,
            'custom_fee_amount':
                double.tryParse(controllerFor('custom_fee_amount', '0').text) ??
                0,
            'discount_type': _discountType,
            'discount_amount':
                double.tryParse(controllerFor('discount_amount', '0').text) ??
                0,
            'custom_joining_fee':
                double.tryParse(
                  controllerFor('custom_joining_fee', '0').text,
                ) ??
                0,
            'joining_fee_waived': _joiningFeeWaived,
            'partial_month_fee':
                double.tryParse(controllerFor('partial_month_fee', '0').text) ??
                0,
            'pt_custom_fee':
                double.tryParse(controllerFor('pt_custom_fee', '0').text) ?? 0,
            'amount_paid':
                double.tryParse(controllerFor('amount_paid', '0').text) ?? 0,
            'due_date': dueDateText.isEmpty ? null : dueDateText,
            'custom_fee_reason': controllerFor('custom_fee_reason').text,
          };
          if (memberId != null) {
            await widget.repository.updateMemberCustomFee(
              memberId,
              customFeePayload,
            );
          } else {
            await widget.repository.updateCustomFee(
              int.tryParse(controllerFor('member_membership_id').text) ?? 0,
              customFeePayload,
            );
          }
          break;
        case _AdminFormType.payment:
          final membershipId = int.tryParse(
            controllerFor('member_membership_id').text,
          );
          final paymentAmount =
              double.tryParse(controllerFor('amount').text.trim()) ?? 0;
          if (membershipId == null ||
              !_availablePaymentMemberships().any((item) => item['id'] == membershipId)) {
            throw Exception('Select an unpaid membership for this member.');
          }
          if (paymentAmount <= 0) {
            throw Exception('Enter a payment amount greater than zero.');
          }
          await widget.repository.collectGymPayment({
            'member_membership_id': membershipId,
            'member_id': int.tryParse(controllerFor('member_id').text.trim()),
            'amount': paymentAmount,
            'payment_mode': controllerFor('payment_mode', 'cash').text,
            'notes': controllerFor('notes').text.trim(),
            'payment_date': controllerFor(
              'payment_date',
              DateFormat('yyyy-MM-dd').format(DateTime.now()),
            ).text,
          });
          break;
        case _AdminFormType.manualAttendance:
          final checkedInText = controllerFor('checked_in_at').text.trim();
          await widget.repository.manualAttendance({
            'gym_id':
                int.tryParse(controllerFor('gym_id').text) ??
                widget.repository.activeGymId,
            'branch_id': int.tryParse(controllerFor('branch_id').text),
            'member_id': int.tryParse(controllerFor('member_id').text),
            if (checkedInText.isNotEmpty) 'checked_in_at': checkedInText,
            'notes': controllerFor('notes').text,
            'source_device': 'flutter_admin_app',
          });
          break;
        case _AdminFormType.announcement:
          final audienceType = controllerFor(
            'audience_type',
            widget.userRole == 'platform_admin'
                ? 'platform_wide'
                : (widget.userRole == 'branch_manager'
                      ? 'branch_specific'
                      : 'gym_wide'),
          ).text.trim();
          final resolvedGymId =
              int.tryParse(controllerFor('gym_id').text.trim()) ??
              widget.repository.activeGymId;
          final resolvedBranchId =
              int.tryParse(controllerFor('branch_id').text.trim()) ??
              widget.repository.activeBranchId;
          final memberIds = controllerFor('member_ids').text
              .split(',')
              .map((item) => int.tryParse(item.trim()))
              .whereType<int>()
              .toList();
          await widget.repository.publishAnnouncement(widget.userRole, {
            'title': controllerFor('title').text.trim(),
            'message': controllerFor('message').text.trim(),
            'audience_type': audienceType,
            if (resolvedGymId != null) 'gym_id': resolvedGymId,
            if (audienceType != 'gym_wide' &&
                audienceType != 'platform_wide' &&
                resolvedBranchId != null)
              'branch_id': resolvedBranchId,
            if (memberIds.isNotEmpty) 'member_ids': memberIds,
          });
          break;
        case _AdminFormType.attendance:
          break;
        case _AdminFormType.publicListing:
          final response = await widget.repository
              .updateGymPublicListingSettings({
                'public_listing_enabled': _publicListingEnabled,
                'show_pricing': _showPricing,
                'pricing_visible': _showPricing,
                'trial_available': _trialAvailable,
                'contact_visible': _contactVisible,
              });
          postPopSnackMessage = response['message']?.toString();
          break;
      }

      if (!mounted) {
        return;
      }
      await _showSuccessCelebration();
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(true);
      if (postPopSnackMessage != null &&
          postPopSnackMessage.trim().isNotEmpty &&
          widget.parentContext.mounted) {
        ScaffoldMessenger.of(widget.parentContext).showSnackBar(
          SnackBar(content: Text(postPopSnackMessage)),
        );
      }
      if (savedPlatformGym != null && savedPlatformGym['id'] != null) {
        if (!widget.parentContext.mounted) {
          return;
        }
        await showModalBottomSheet<void>(
          context: widget.parentContext,
          isScrollControlled: true,
          builder: (context) => FutureBuilder<Map<String, dynamic>>(
            future: widget.repository.fetchPlatformGymDetail(
              (savedPlatformGym!['id'] as num).toInt(),
            ),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const SafeArea(
                  child: SizedBox(
                    height: 360,
                    child: LoadingState(label: 'Loading gym detail...'),
                  ),
                );
              }
              if (snapshot.hasError) {
                return SafeArea(
                  child: SizedBox(
                    height: 360,
                    child: ErrorState(
                      message: userFacingError(snapshot.error!),
                      onRetry: () => Navigator.of(context).pop(),
                    ),
                  ),
                );
              }
              return _PlatformGymDetailSheet(
                gym: snapshot.data ?? savedPlatformGym!,
              );
            },
          ),
        );
      }
    } catch (exception) {
      if (mounted) {
        setState(() => _submitError = userFacingError(exception));
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Map<String, dynamic> _platformGymPayload() {
    final payload = <String, dynamic>{
      'name': controllerFor('name').text.trim(),
      'description': controllerFor('description').text.trim(),
      'address': controllerFor('address').text.trim(),
      'city': controllerFor('city').text.trim(),
      'state': controllerFor('state').text.trim(),
      'pincode': controllerFor('pincode').text.trim(),
      'latitude': double.tryParse(controllerFor('latitude').text.trim()),
      'longitude': double.tryParse(controllerFor('longitude').text.trim()),
      'opening_time': controllerFor('opening_time').text.trim(),
      'closing_time': controllerFor('closing_time').text.trim(),
      'weekly_off': _selectedWeeklyOff.toList(),
      'facility_ids': _selectedFacilityIds.toList(),
      'public_listing_enabled': _publicListingEnabled,
      'show_pricing': _showPricing,
      'trial_available': _trialAvailable,
      'contact_visible': _contactVisible,
      'status': controllerFor(
        'status',
        widget.prefill['status']?.toString() ?? 'pending',
      ).text,
    };

    if (_ownerMode == 'existing') {
      payload['owner_user_id'] = _selectedOwnerId;
    } else {
      payload['owner_name'] = controllerFor('owner_name').text.trim();
      payload['owner_email'] = controllerFor('owner_email').text.trim();
    }

    if ((widget.prefill['id'] as num?) == null) {
      payload['create_default_branch'] = _createDefaultBranch;
      payload['branch_same_as_gym'] = _branchSameAsGym;
      payload['branch_name'] = controllerFor('branch_name').text.trim();
      payload['branch_address'] = controllerFor('branch_address').text.trim();
      payload['branch_city'] = controllerFor('branch_city').text.trim();
      payload['branch_state'] = controllerFor('branch_state').text.trim();
      payload['branch_pincode'] = controllerFor('branch_pincode').text.trim();
      payload['branch_latitude'] = double.tryParse(
        controllerFor('branch_latitude').text.trim(),
      );
      payload['branch_longitude'] = double.tryParse(
        controllerFor('branch_longitude').text.trim(),
      );
      payload['branch_opening_time'] = controllerFor(
        'branch_opening_time',
      ).text.trim();
      payload['branch_closing_time'] = controllerFor(
        'branch_closing_time',
      ).text.trim();
      payload['branch_weekly_off'] = _selectedBranchWeeklyOff.toList();
    } else if (_selectedOwnerId != null) {
      payload['owner_user_id'] = _selectedOwnerId;
    }

    payload.removeWhere((key, value) => value == null);
    return payload;
  }

  Future<void> _showSuccessCelebration() {
    String title = 'Saved successfully';
    IconData icon = Icons.check_circle_rounded;

    if (widget.type == _AdminFormType.payment) {
      title = 'Payment collected';
      icon = Icons.payments_rounded;
    } else if (widget.type == _AdminFormType.platformGym) {
      title = (widget.prefill['id'] as num?) == null
          ? 'Gym created'
          : 'Gym updated';
      icon = Icons.add_business_rounded;
    } else if (widget.type == _AdminFormType.platformGymOwner) {
      title = 'Gym owner created';
      icon = Icons.badge_rounded;
    } else if (widget.type == _AdminFormType.platformFacility) {
      title = (widget.prefill['id'] as num?) == null
          ? 'Facility created'
          : 'Facility updated';
      icon = Icons.spa_rounded;
    } else if (widget.type == _AdminFormType.membershipAssign) {
      title = 'Membership assigned';
      icon = Icons.workspace_premium_rounded;
    } else if (widget.type == _AdminFormType.member &&
        controllerFor('assigned_trainer_user_id').text.trim().isNotEmpty) {
      title = 'Trainer assigned';
      icon = Icons.person_add_alt_1_rounded;
    } else if (widget.type == _AdminFormType.customFee) {
      title = 'Pricing updated';
      icon = Icons.tune_rounded;
    } else if (widget.type == _AdminFormType.attendance ||
        widget.type == _AdminFormType.manualAttendance) {
      title = 'Attendance marked';
      icon = Icons.qr_code_scanner_rounded;
    }

    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    });

    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: title,
      pageBuilder: (context, _, __) => const SizedBox.shrink(),
      transitionDuration: const Duration(milliseconds: 240),
      transitionBuilder: (context, animation, _, __) {
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutBack,
            ),
            child: Center(
              child: PremiumCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PulseGlow(
                      pulseScale: 1.07,
                      glowColor: Theme.of(context).colorScheme.secondary,
                      child: Icon(
                        icon,
                        size: 56,
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = Map<String, dynamic>.from(
      _membershipDetail['membership_plan'] as Map? ?? const {},
    );

    return FitModalSurface(
      title: _titleFor(widget.type),
      subtitle: 'Complete the required fields and save the admin change.',
      icon: Icons.tune_rounded,
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_submitError != null) ...[
                ErrorState(
                  message: _submitError!,
                  onRetry: widget.type == _AdminFormType.platformGym
                      ? () {
                          _loadPlatformGymOptions();
                        }
                      : () => setState(() => _submitError = null),
                ),
                const SizedBox(height: 16),
              ],
              if (widget.type == _AdminFormType.customFee &&
                  !_canEditCustomFee) ...[
                PremiumCard(
                  child: Row(
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'You can review member custom pricing, but editing is disabled for the current role.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (widget.type == _AdminFormType.customFee ||
                  widget.type == _AdminFormType.membershipAssign ||
                  widget.type == _AdminFormType.payment) ...[
                _buildAnimatedSummaryCard(context),
                const SizedBox(height: 16),
                if (_membershipDetail.isNotEmpty) ...[
                  _MembershipOverviewCard(
                    membershipDetail: _membershipDetail,
                    planName: plan['name']?.toString() ?? 'Membership Plan',
                    loading: _detailLoading,
                  ),
                  const SizedBox(height: 16),
                ],
              ],
              ...(widget.type == _AdminFormType.customFee
                  ? [
                      IgnorePointer(
                        ignoring: !_canEditCustomFee,
                        child: Opacity(
                          opacity: _canEditCustomFee ? 1 : 0.72,
                          child: Column(children: _fieldsFor(widget.type)),
                        ),
                      ),
                    ]
                  : (widget.type == _AdminFormType.platformGym
                        ? _platformGymFields(context)
                        : _fieldsFor(widget.type))),
              if (widget.type == _AdminFormType.customFee &&
                  _customFeeAudits.isNotEmpty) ...[
                const SizedBox(height: 20),
                _SectionHeader(
                  title: 'Custom Fee Audit Timeline',
                  subtitle:
                      'Every pricing change remains visible to operations.',
                ),
                const SizedBox(height: 12),
                _TimelineCard(
                  items: _customFeeAudits.map((item) {
                    final changedBy = Map<String, dynamic>.from(
                      item['changed_by_user'] as Map? ?? const {},
                    );
                    return _TimelineEntry(
                      title: changedBy['name']?.toString() ?? 'Pricing change',
                      subtitle:
                          item['reason']?.toString() ?? 'Reason not provided',
                      valueLabel: 'Changed',
                      value: _formatDateTime(item['changed_at']),
                    );
                  }).toList(),
                ),
              ],
              if ((widget.type == _AdminFormType.customFee ||
                      widget.type == _AdminFormType.payment ||
                      widget.type == _AdminFormType.membershipAssign) &&
                  _membershipActivityTimeline.isNotEmpty) ...[
                const SizedBox(height: 20),
                _SectionHeader(
                  title: 'Trust Timeline',
                  subtitle:
                      'See who changed billing, pricing, or payment state and when.',
                ),
                const SizedBox(height: 12),
                _TimelineCard(
                  items: _membershipActivityTimeline.map((item) {
                    return _TimelineEntry(
                      title: item['title']?.toString() ?? 'Audit event',
                      subtitle:
                          '${item['changed_by'] ?? 'System'} • ${item['reason'] ?? 'No reason provided'}',
                      valueLabel: 'When',
                      value: item['date']?.toString() ?? '--',
                    );
                  }).toList(),
                ),
              ],
              if (widget.type == _AdminFormType.payment &&
                  _paymentHistory.isNotEmpty) ...[
                const SizedBox(height: 20),
                _SectionHeader(
                  title: 'Payment History Timeline',
                  subtitle: 'Track every collection against this membership.',
                ),
                const SizedBox(height: 12),
                _TimelineCard(
                  items: _paymentHistory.map((item) {
                    return _TimelineEntry(
                      title:
                          '${item['payment_mode']?.toString().toUpperCase() ?? 'PAYMENT'} • ${item['status']?.toString().toUpperCase() ?? 'RECORDED'}',
                      subtitle:
                          item['notes']?.toString() ??
                          'No receipt notes added.',
                      valueLabel: 'Amount',
                      value: _formatCurrency(item['amount']),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 24),
              AppPrimaryButton(
                label: _busy ? 'Saving...' : 'Save',
                loading: _busy,
                onPressed:
                    _busy ||
                        (widget.type == _AdminFormType.customFee &&
                            !_canEditCustomFee)
                    ? null
                    : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _titleFor(_AdminFormType type) {
    switch (type) {
      case _AdminFormType.platformGym:
        return (widget.prefill['id'] as num?) == null
            ? 'Add Platform Gym'
            : 'Edit Platform Gym';
      case _AdminFormType.platformGymOwner:
        return 'Create Gym Owner';
      case _AdminFormType.platformFacility:
        return (widget.prefill['id'] as num?) == null
            ? 'Create Facility'
            : 'Edit Facility';
      case _AdminFormType.platformReports:
        return 'Platform Reports';
      case _AdminFormType.gymProfile:
        return 'Gym Profile Setup';
      case _AdminFormType.branch:
        return 'Branch Management';
      case _AdminFormType.staff:
        return 'Staff Management';
      case _AdminFormType.trainer:
        return 'Trainer Management';
      case _AdminFormType.member:
        return 'Member Registration';
      case _AdminFormType.plan:
        return 'Membership Plan Management';
      case _AdminFormType.membershipAssign:
        return 'Assign Membership';
      case _AdminFormType.customFee:
        return 'Custom Member Fee';
      case _AdminFormType.payment:
        return 'Payment Collection';
      case _AdminFormType.attendance:
        return 'Attendance QR Scanner';
      case _AdminFormType.manualAttendance:
        return 'Manual Attendance';
      case _AdminFormType.announcement:
        return 'Announcements';
      case _AdminFormType.publicListing:
        return 'Public Listing Settings';
    }
  }

  List<Widget> _fieldsFor(_AdminFormType type) {
    final commonSpacing = <Widget>[const SizedBox(height: 14)];

    List<Widget> textFields(List<Widget> fields) =>
        fields.expand((field) => <Widget>[field, ...commonSpacing]).toList();

    switch (type) {
      case _AdminFormType.platformGym:
        return const [];
      case _AdminFormType.platformGymOwner:
        return textFields([
          _field('Name', 'name'),
          _field('Email', 'email'),
          _field('Phone', 'phone', required: false),
        ]);
      case _AdminFormType.platformFacility:
        final currentFacilityStatus = controllerFor(
          'status',
          widget.prefill['status']?.toString() ?? 'active',
        ).text;
        return [
          ...textFields([
            _field('Facility name', 'name'),
            _field('Icon', 'icon', required: false),
          ]),
          DropdownButtonFormField<String>(
            initialValue: const ['active', 'inactive'].contains(
                  currentFacilityStatus,
                )
                ? currentFacilityStatus
                : 'active',
            decoration: const InputDecoration(labelText: 'Status'),
            items: const [
              DropdownMenuItem(value: 'active', child: Text('Active')),
              DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
            ],
            onChanged: (value) {
              if (value != null) {
                controllerFor('status').text = value;
              }
            },
          ),
          const SizedBox(height: 14),
          Text(
            'Delete stays available only when the backend confirms this facility is not used by any gyms or branches.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ];
      case _AdminFormType.platformReports:
        return const [];
      case _AdminFormType.customFee:
        final isEmbeddedInAssign =
            widget.type == _AdminFormType.membershipAssign;
        final selectedCustomFeeMembershipVal = controllerFor(
          'member_membership_id',
        ).text.trim();
        final customFeeMembershipMatches = _memberCustomFeeMemberships.any(
          (m) => m['id']?.toString() == selectedCustomFeeMembershipVal,
        );
        final resolvedDiscountType = const [
          'none',
          'fixed',
          'percentage',
        ].contains(_discountType)
            ? _discountType
            : 'none';
        return [
          if (!isEmbeddedInAssign && _customFeeMemberName != null)
            _formSection(
              context,
              title: 'Member Pricing Context',
              subtitle:
                  'Review the active membership snapshot before applying a custom fee override.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _customFeeMemberName!,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (_memberCustomFeeMemberships.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: customFeeMembershipMatches
                          ? selectedCustomFeeMembershipVal
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Selected membership',
                      ),
                      items: _memberCustomFeeMemberships
                          .map(
                            (membership) => DropdownMenuItem<String>(
                              value: membership['id']?.toString(),
                              child: Text(
                                '${_recordMap(membership['membership_plan'])['name'] ?? 'Plan'} • ${membership['status'] ?? '--'}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) async {
                        controllerFor('member_membership_id').text =
                            value ?? '';
                        final membershipId = int.tryParse(value ?? '');
                        if (membershipId != null) {
                          await _loadMembershipSupportData(membershipId);
                        }
                      },
                    )
                  else
                    const EmptyState(
                      title: 'No memberships available',
                      message:
                          'A member needs a membership before custom pricing can be reviewed.',
                      icon: Icons.workspace_premium_outlined,
                    ),
                ],
              ),
            ),
          if (!isEmbeddedInAssign && _customFeeMemberName != null)
            const SizedBox(height: 16),
          _formSection(
            context,
            title: 'Custom Fee & Discounts',
            subtitle:
                'Configure custom base pricing, discounts, joining fee overrides, and PT add-ons.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _switchTile(
                  'Enable custom fee',
                  _customFeeEnabled,
                  (value) => setState(() => _customFeeEnabled = value),
                ),
                _field('Custom amount', 'custom_fee_amount', required: false),
                const SizedBox(height: 14),
                _responsiveRow(
                  DropdownButtonFormField<String>(
                    initialValue: resolvedDiscountType,
                    isExpanded: true,
                    items: const [
                      DropdownMenuItem(
                        value: 'none',
                        child: Text('No discount'),
                      ),
                      DropdownMenuItem(
                        value: 'fixed',
                        child: Text('Fixed discount'),
                      ),
                      DropdownMenuItem(
                        value: 'percentage',
                        child: Text('Percentage discount'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _discountType = value ?? 'none'),
                    decoration: const InputDecoration(
                      labelText: 'Discount type',
                    ),
                  ),
                  _field('Discount amount', 'discount_amount', required: false),
                ),
                const SizedBox(height: 10),
                _switchTile(
                  'Joining fee waived',
                  _joiningFeeWaived,
                  (value) => setState(() => _joiningFeeWaived = value),
                ),
                _responsiveRow(
                  _field(
                    'Custom joining fee',
                    'custom_joining_fee',
                    required: false,
                  ),
                  _field(
                    'Partial month fee',
                    'partial_month_fee',
                    required: false,
                  ),
                ),
                const SizedBox(height: 14),
                _field(
                  'PT custom trainer fee',
                  'pt_custom_fee',
                  required: false,
                ),
                if (!isEmbeddedInAssign) ...[
                  const SizedBox(height: 14),
                  _responsiveRow(
                    _field('Paid amount', 'amount_paid', required: false),
                    _dateField(
                      'Due date (YYYY-MM-DD)',
                      'due_date',
                      required: false,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _field(
                  'Reason',
                  'custom_fee_reason',
                  required: _customFeeEnabled,
                ),
                if (!isEmbeddedInAssign &&
                    _customFeeMemberName == null &&
                    selectedCustomFeeMembershipVal.isEmpty) ...[
                  const SizedBox(height: 14),
                  _field('Membership ID', 'member_membership_id'),
                ],
              ],
            ),
          ),
        ];
      case _AdminFormType.payment:
        final availableMemberships = _availablePaymentMemberships();
        final canCollectPayment =
            widget.appUser.activeRole == 'gym_owner' ||
            widget.appUser.activeRole == 'branch_manager' ||
            widget.appUser.hasAnyPermission([
              'payment.manage',
              'collect_payment',
            ]);
        final selectedPaymentMemberVal = controllerFor('member_id').text.trim();
        final paymentMemberMatches = _gymMembers.any(
          (m) => m['id']?.toString() == selectedPaymentMemberVal,
        );
        final selectedPaymentMembershipVal = controllerFor(
          'member_membership_id',
        ).text.trim();
        final paymentMembershipMatches = availableMemberships.any(
          (m) => m['id']?.toString() == selectedPaymentMembershipVal,
        );
        final selectedPaymentMode = controllerFor('payment_mode', 'cash').text;
        return [
          _formSection(
            context,
            title: 'Collect Payment',
            subtitle:
                'Select the member and unpaid membership, then record the incoming amount against the current due.',
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: paymentMemberMatches
                      ? selectedPaymentMemberVal
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Member'),
                  items: _gymMembers
                      .map(
                        (member) => DropdownMenuItem<String>(
                          value: member['id']?.toString(),
                          child: Text(
                            member['name']?.toString() ?? 'Member',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: canCollectPayment
                      ? (value) async {
                          controllerFor('member_id').text = value ?? '';
                          controllerFor('member_membership_id').text = '';
                          setState(() {});
                          final selectedMemberId = int.tryParse(value ?? '');
                          if (selectedMemberId == null) {
                            return;
                          }
                          final eligible = _availablePaymentMemberships();
                          final membership = eligible.length == 1 ? eligible.single : null;
                          final membershipId = (membership?['id'] as num?)
                              ?.toInt();
                          if (membershipId != null) {
                            controllerFor('member_membership_id').text =
                                membershipId.toString();
                            await _loadMembershipSupportData(membershipId);
                            if (mounted) {
                              setState(() {});
                            }
                          }
                        }
                      : null,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: ValueKey((selectedPaymentMemberVal, selectedPaymentMembershipVal)),
                  initialValue: paymentMembershipMatches
                      ? selectedPaymentMembershipVal
                      : null,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Unpaid / due membership',
                    helperText: paymentMemberMatches && availableMemberships.isEmpty
                        ? 'This member has no unpaid memberships in this list.'
                        : null,
                    helperMaxLines: 2,
                  ),
                  items: availableMemberships
                      .map(
                        (membership) => DropdownMenuItem<String>(
                          value: membership['id']?.toString(),
                          child: Text(
                            '${_recordMap(membership['member'])['name'] ?? 'Member'} • ${_recordMap(membership['membership_plan'])['name'] ?? 'Plan'} • Due ${_formatCurrency(membership['due_amount'])}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: canCollectPayment
                      ? (value) async {
                          controllerFor('member_membership_id').text =
                              value ?? '';
                          final selectedMembershipId = int.tryParse(
                            value ?? '',
                          );
                          if (selectedMembershipId == null) {
                            return;
                          }
                          final selectedMembership = availableMemberships
                              .cast<Map<String, dynamic>?>()
                              .firstWhere(
                                (record) =>
                                    (record?['id'] as num?)?.toInt() ==
                                    selectedMembershipId,
                                orElse: () => null,
                              );
                          final memberId =
                              (selectedMembership?['member_id'] as num?)
                                  ?.toInt() ??
                              (_recordMap(selectedMembership?['member'])['id']
                                      as num?)
                                  ?.toInt();
                          if (memberId != null) {
                            controllerFor('member_id').text = memberId
                                .toString();
                          }
                          await _loadMembershipSupportData(
                            selectedMembershipId,
                          );
                          if (mounted) {
                            setState(() {});
                          }
                        }
                      : null,
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field('Amount', 'amount'),
                  DropdownButtonFormField<String>(
                    initialValue: const [
                      'cash',
                      'upi',
                      'card',
                      'bank',
                    ].contains(selectedPaymentMode)
                        ? selectedPaymentMode
                        : 'cash',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Payment mode',
                    ),
                    items: const ['cash', 'upi', 'card', 'bank']
                        .map(
                          (mode) => DropdownMenuItem<String>(
                            value: mode,
                            child: Text(mode.toUpperCase()),
                          ),
                        )
                        .toList(),
                    onChanged: canCollectPayment
                        ? (value) {
                            if (value != null) {
                              controllerFor('payment_mode').text = value;
                              setState(() {});
                            }
                          }
                        : null,
                  ),
                ),
                const SizedBox(height: 14),
                _dateField(
                  'Payment date (YYYY-MM-DD)',
                  'payment_date',
                  initialValue: DateFormat('yyyy-MM-dd').format(DateTime.now()),
                ),
                const SizedBox(height: 14),
                _field('Notes', 'notes', required: false),
                if (!canCollectPayment) ...[
                  const SizedBox(height: 14),
                  const EmptyState(
                    title: 'Collection disabled',
                    message:
                        'You can review billing, but the collect_payment permission is required to record a payment.',
                    icon: Icons.lock_outline_rounded,
                  ),
                ],
              ],
            ),
          ),
        ];
      case _AdminFormType.membershipAssign:
        final selectedPlan = _selectedMembershipPlanRecord();
        final computedExpiryDate = _computedMembershipExpiryDate();
        final selectedAssignBranchVal = controllerFor('branch_id').text.trim();
        final assignBranchMatches = _gymBranches.any(
          (b) => b['id']?.toString() == selectedAssignBranchVal,
        );
        final selectedAssignMemberVal = controllerFor('member_id').text.trim();
        final assignMemberMatches = _gymMembers.any(
          (m) => m['id']?.toString() == selectedAssignMemberVal,
        );
        final selectedAssignPlanVal = controllerFor(
          'membership_plan_id',
        ).text.trim();
        final assignPlanMatches = _gymMembershipPlans.any(
          (p) => p['id']?.toString() == selectedAssignPlanVal,
        );
        final selectedAssignStatus = controllerFor('status', 'active').text;
        return [
          _formSection(
            context,
            title: 'Membership Assignment',
            subtitle:
                'Select the member, plan, and dates before applying pricing or billing adjustments.',
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: assignBranchMatches
                      ? selectedAssignBranchVal
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Branch'),
                  items: _gymBranches
                      .map(
                        (branch) => DropdownMenuItem<String>(
                          value: branch['id']?.toString(),
                          child: Text(
                            branch['name']?.toString() ?? 'Branch',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    controllerFor('branch_id').text = value ?? '';
                    _loadCommissionRecipients(
                      branchId: int.tryParse(value ?? ''),
                    );
                    setState(() {});
                  },
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: assignMemberMatches
                      ? selectedAssignMemberVal
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Member'),
                  items: _gymMembers
                      .map(
                        (member) => DropdownMenuItem<String>(
                          value: member['id']?.toString(),
                          child: Text(
                            member['name']?.toString() ?? 'Member',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    controllerFor('member_id').text = value ?? '';
                    Map<String, dynamic>? selectedMember;
                    for (final member in _gymMembers) {
                      if (member['id']?.toString() == value) {
                        selectedMember = member;
                        break;
                      }
                    }
                    final memberProfile = _recordMap(
                      selectedMember?['member_profile'],
                    );
                    if (memberProfile['branch_id'] != null) {
                      controllerFor('branch_id').text =
                          memberProfile['branch_id'].toString();
                      _loadCommissionRecipients(
                        branchId: (memberProfile['branch_id'] as num?)?.toInt(),
                      );
                    }
                    setState(() {});
                  },
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: assignPlanMatches
                      ? selectedAssignPlanVal
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Membership Plan',
                  ),
                  items: _gymMembershipPlans
                      .map(
                        (plan) => DropdownMenuItem<String>(
                          value: plan['id']?.toString(),
                          child: Text(
                            plan['name']?.toString() ?? 'Plan',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    controllerFor('membership_plan_id').text = value ?? '';
                    setState(() {});
                  },
                ),
                if (selectedPlan != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.strokeStrong),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selectedPlan['name']?.toString() ?? 'Plan preview',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${selectedPlan['duration_days'] ?? '--'} days • ${_formatCurrency(selectedPlan['plan_price'])} + joining ${_formatCurrency(selectedPlan['joining_fee'])}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _responsiveRow(
                  _dateField(
                    'Start date (YYYY-MM-DD)',
                    'start_date',
                    initialValue: DateFormat(
                      'yyyy-MM-dd',
                    ).format(DateTime.now()),
                  ),
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'Expiry date'),
                    child: Text(computedExpiryDate),
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field(
                    'Paid amount',
                    'amount_paid',
                    required: false,
                    initialValue: '0',
                  ),
                  _dateField(
                    'Due date (YYYY-MM-DD)',
                    'due_date',
                    required: false,
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: const [
                    'active',
                    'expired',
                    'frozen',
                    'cancelled',
                  ].contains(selectedAssignStatus)
                      ? selectedAssignStatus
                      : 'active',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const ['active', 'expired', 'frozen', 'cancelled']
                      .map(
                        (status) => DropdownMenuItem<String>(
                          value: status,
                          child: Text(_dashboardTitleCase(status)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      controllerFor('status').text = value;
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ..._fieldsFor(_AdminFormType.customFee),
          if ((double.tryParse(
                    controllerFor('pt_custom_fee', '0').text.trim(),
                  ) ??
                  0) >
              0) ...[
            const SizedBox(height: 16),
            CommissionAllocationsEditor(
              recipients: _commissionRecipients,
              commissionableExtra:
                  double.tryParse(
                    controllerFor('pt_custom_fee', '0').text.trim(),
                  ) ??
                  0,
              allocations: _commissionAllocations,
              onChanged: (updated) =>
                  setState(() => _commissionAllocations = updated),
            ),
          ],
        ];
      case _AdminFormType.plan:
        final selectedPlanBranchVal = controllerFor('branch_id').text.trim();
        final planBranchOptions = <DropdownMenuItem<String>>[
          if (_canCreateGymWidePlan)
            const DropdownMenuItem<String>(
              value: '',
              child: Text('Gym-wide plan'),
            ),
          ..._gymBranches.map(
            (branch) => DropdownMenuItem<String>(
              value: branch['id']?.toString() ?? '',
              child: Text(
                branch['name']?.toString() ?? 'Branch',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ];
        final planBranchMatches = planBranchOptions.any(
          (item) => item.value == selectedPlanBranchVal,
        );
        final currentBillingType = const ['paid', 'free'].contains(
              controllerFor('billing_type', 'paid').text.trim(),
            )
            ? controllerFor('billing_type', 'paid').text.trim()
            : 'paid';
        final currentBillingPeriod = const [
              'month',
              'quarter',
              'year',
              'week',
              'day',
              'custom',
            ].contains(controllerFor('billing_period', 'month').text.trim())
            ? controllerFor('billing_period', 'month').text.trim()
            : 'month';
        final currentPlanStatus = const ['active', 'inactive'].contains(
              controllerFor('status', 'active').text,
            )
            ? controllerFor('status', 'active').text
            : 'active';
        return [
          _formSection(
            context,
            title: 'Plan Configuration',
            subtitle:
                'Define the membership billing cycle, duration, pricing, onboarding fee, and PT access.',
            child: Column(
              children: [
                _responsiveRow(
                  _field('Plan name', 'name'),
                  DropdownButtonFormField<String>(
                    initialValue: planBranchMatches
                        ? selectedPlanBranchVal
                        : (_canCreateGymWidePlan ? '' : null),
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Branch'),
                    items: planBranchOptions,
                    validator: (value) {
                      if (!_canCreateGymWidePlan &&
                          (value == null || value.trim().isEmpty)) {
                        return 'Select a branch';
                      }
                      return null;
                    },
                    onChanged: (value) => setState(
                      () => controllerFor('branch_id').text = value ?? '',
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  DropdownButtonFormField<String>(
                    initialValue: currentBillingType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Billing type',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'paid', child: Text('Paid')),
                      DropdownMenuItem(value: 'free', child: Text('Free')),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        controllerFor('billing_type').text = value;
                        if (value == 'free') {
                          controllerFor('plan_price').text = '0';
                          controllerFor('joining_fee').text = '0';
                        }
                      });
                    },
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: currentBillingPeriod,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Billing period',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'month', child: Text('Month')),
                      DropdownMenuItem(
                        value: 'quarter',
                        child: Text('Quarter'),
                      ),
                      DropdownMenuItem(value: 'year', child: Text('Year')),
                      DropdownMenuItem(value: 'week', child: Text('Week')),
                      DropdownMenuItem(value: 'day', child: Text('Day')),
                      DropdownMenuItem(
                        value: 'custom',
                        child: Text('Custom days'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        controllerFor('billing_period').text = value;
                        _syncPlanDurationFromBilling();
                      });
                    },
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  TextFormField(
                    controller: controllerFor('billing_interval_count', '1'),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Billing interval count (1-24)',
                    ),
                    validator: (value) {
                      final parsed = int.tryParse((value ?? '').trim());
                      if (parsed == null || parsed < 1 || parsed > 24) {
                        return 'Enter a number from 1 to 24';
                      }
                      return null;
                    },
                    onChanged: (_) =>
                        setState(_syncPlanDurationFromBilling),
                  ),
                  _field('Duration days', 'duration_days'),
                ),
                const SizedBox(height: 14),
                if (currentBillingType != 'free') ...[
                  _responsiveRow(
                    _field('Plan price', 'plan_price'),
                    _field('Joining fee', 'joining_fee'),
                  ),
                  const SizedBox(height: 14),
                ],
                DropdownButtonFormField<String>(
                  initialValue: currentPlanStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const ['active', 'inactive']
                      .map(
                        (status) => DropdownMenuItem<String>(
                          value: status,
                          child: Text(_dashboardTitleCase(status)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      controllerFor('status').text = value;
                    }
                  },
                ),
                const SizedBox(height: 14),
                _toggleSettingCard(
                  context,
                  title: 'PT included',
                  subtitle:
                      'Include personal training access in this membership plan.',
                  value: controllerFor('pt_included', 'false').text == 'true',
                  onChanged: (value) => setState(
                    () => controllerFor('pt_included').text = value
                        ? 'true'
                        : 'false',
                  ),
                  icon: Icons.fitness_center_rounded,
                ),
                const SizedBox(height: 14),
                _field('Description', 'description', required: false),
              ],
            ),
          ),
        ];
      case _AdminFormType.gymProfile:
        return [
          _formSection(
            context,
            title: 'Brand and Identity',
            subtitle:
                'Update the public brand surface used across the gym workspace and listing.',
            child: Column(
              children: [
                if (controllerFor('cover_image_url').text.trim().isNotEmpty)
                  _imagePreviewCard(
                    label: 'Cover preview',
                    imageUrl: controllerFor('cover_image_url').text.trim(),
                    icon: Icons.image_rounded,
                  ),
                if (controllerFor('cover_image_url').text.trim().isNotEmpty)
                  const SizedBox(height: 12),
                _responsiveRow(
                  _field('Gym name', 'name'),
                  _field(
                    'Timezone',
                    'timezone',
                    required: false,
                    initialValue: 'Asia/Kolkata',
                  ),
                ),
                const SizedBox(height: 14),
                _field('Description', 'description', required: false),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field(
                    'Contact number',
                    'contact_number',
                    required: false,
                  ),
                  _field(
                    'Instagram profile / handle',
                    'instagram_profile',
                    required: false,
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field('Logo URL', 'logo_url', required: false),
                  _field(
                    'Cover image URL',
                    'cover_image_url',
                    required: false,
                  ),
                ),
                if (controllerFor('logo_url').text.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _imagePreviewCard(
                    label: 'Logo preview',
                    imageUrl: controllerFor('logo_url').text.trim(),
                    icon: Icons.storefront_rounded,
                    compact: true,
                  ),
                ],
                const SizedBox(height: 14),
                TextFormField(
                  controller: controllerFor('photo_urls_text'),
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Gallery image URLs (one per line)',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 14),
                _toggleSettingCard(
                  context,
                  title: 'Women-friendly',
                  subtitle:
                      'Highlight women-friendly amenities and training environment on discovery.',
                  value: _womenFriendly || _womenOnly,
                  onChanged: _womenOnly
                      ? (_) {}
                      : (value) => setState(() => _womenFriendly = value),
                  icon: Icons.female_rounded,
                ),
                const SizedBox(height: 12),
                _toggleSettingCard(
                  context,
                  title: 'Women-only gym',
                  subtitle:
                      'Mark this gym as exclusively for women (automatically enables women-friendly).',
                  value: _womenOnly,
                  onChanged: (value) => setState(() {
                    _womenOnly = value;
                    if (value) {
                      _womenFriendly = true;
                    }
                  }),
                  icon: Icons.verified_user_rounded,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _formSection(
            context,
            title: 'Location and Timings',
            subtitle:
                'Address, city coverage, and operating hours for discovery and ops surfaces.',
            child: Column(
              children: [
                _field('Address line', 'address_line', required: false),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field('City', 'city'),
                  _field('State', 'state', required: false),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field(
                    'Country',
                    'country',
                    required: false,
                    initialValue: 'India',
                  ),
                  _field('Pincode', 'pincode', required: false),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _coordinateField(
                    'Latitude',
                    'latitude',
                    pairKey: 'longitude',
                    min: -90,
                    max: 90,
                  ),
                  _coordinateField(
                    'Longitude',
                    'longitude',
                    pairKey: 'latitude',
                    min: -180,
                    max: 180,
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _timeField('Opening time (HH:MM)', 'opening_time'),
                  _timeField('Closing time (HH:MM)', 'closing_time'),
                ),
                const SizedBox(height: 14),
                _multiChipSelector(
                  context,
                  title: 'Weekly off',
                  values: _selectedWeeklyOff,
                  options: _weekdayOptions,
                  onToggle: (day) {
                    setState(() {
                      _selectedWeeklyOff.contains(day)
                          ? _selectedWeeklyOff.remove(day)
                          : _selectedWeeklyOff.add(day);
                    });
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _formSection(
            context,
            title: 'Facilities',
            subtitle:
                'Choose the facility chips that should appear across gym and branch surfaces.',
            child: _optionsLoading && _platformFacilities.isEmpty
                ? const LoadingState(label: 'Loading facilities...')
                : _multiChipSelector(
                    context,
                    title: 'Available facilities',
                    values: _selectedFacilityIds
                        .map((entry) => entry.toString())
                        .toSet(),
                    options: _platformFacilities
                        .map(
                          (facility) =>
                              '${facility['id']}::${facility['name']}',
                        )
                        .toList(),
                    optionLabel: (raw) => raw.split('::').last,
                    onToggle: (raw) {
                      final id = int.tryParse(raw.split('::').first);
                      if (id == null) {
                        return;
                      }
                      setState(() {
                        _selectedFacilityIds.contains(id)
                            ? _selectedFacilityIds.remove(id)
                            : _selectedFacilityIds.add(id);
                      });
                    },
                  ),
          ),
        ];
      case _AdminFormType.branch:
        final currentBranchStatus = const ['active', 'inactive'].contains(
              controllerFor(
                'status',
                widget.prefill['status']?.toString() ?? 'active',
              ).text,
            )
            ? controllerFor(
                'status',
                widget.prefill['status']?.toString() ?? 'active',
              ).text
            : 'active';
        return [
          _formSection(
            context,
            title: 'Branch Basics',
            subtitle:
                'Configure the branch identity, address, and timing setup for this location.',
            child: Column(
              children: [
                _responsiveRow(
                  _field('Branch name', 'name'),
                  _field('Slug', 'slug', required: false),
                ),
                const SizedBox(height: 14),
                _field('Address line', 'address_line', required: false),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field('City', 'city', required: false),
                  _field('State', 'state', required: false),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field(
                    'Country',
                    'country',
                    required: false,
                    initialValue: 'India',
                  ),
                  _field('Pincode', 'pincode', required: false),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _coordinateField(
                    'Latitude',
                    'latitude',
                    pairKey: 'longitude',
                    min: -90,
                    max: 90,
                  ),
                  _coordinateField(
                    'Longitude',
                    'longitude',
                    pairKey: 'latitude',
                    min: -180,
                    max: 180,
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field(
                    'Timezone',
                    'timezone',
                    required: false,
                    initialValue: 'Asia/Kolkata',
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: currentBranchStatus,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const ['active', 'inactive']
                        .map(
                          (status) => DropdownMenuItem<String>(
                            value: status,
                            child: Text(_dashboardTitleCase(status)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        controllerFor('status').text = value;
                      }
                    },
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _timeField('Opening time (HH:MM)', 'opening_time'),
                  _timeField('Closing time (HH:MM)', 'closing_time'),
                ),
                const SizedBox(height: 14),
                _multiChipSelector(
                  context,
                  title: 'Weekly off',
                  values: _selectedWeeklyOff,
                  options: _weekdayOptions,
                  onToggle: (day) {
                    setState(() {
                      _selectedWeeklyOff.contains(day)
                          ? _selectedWeeklyOff.remove(day)
                          : _selectedWeeklyOff.add(day);
                    });
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _formSection(
            context,
            title: 'Facilities',
            subtitle:
                'Attach the branch-level facilities that members should see for this location.',
            child: _optionsLoading && _platformFacilities.isEmpty
                ? const LoadingState(label: 'Loading facilities...')
                : _multiChipSelector(
                    context,
                    title: 'Branch facilities',
                    values: _selectedFacilityIds
                        .map((entry) => entry.toString())
                        .toSet(),
                    options: _platformFacilities
                        .map(
                          (facility) =>
                              '${facility['id']}::${facility['name']}',
                        )
                        .toList(),
                    optionLabel: (raw) => raw.split('::').last,
                    onToggle: (raw) {
                      final id = int.tryParse(raw.split('::').first);
                      if (id == null) {
                        return;
                      }
                      setState(() {
                        _selectedFacilityIds.contains(id)
                            ? _selectedFacilityIds.remove(id)
                            : _selectedFacilityIds.add(id);
                      });
                    },
                  ),
          ),
        ];
      case _AdminFormType.staff:
        final isEditing = (widget.prefill['id'] as num?) != null;
        final availablePermissions =
            widget.userRole == 'gym_owner' ||
                (widget.userRole == 'branch_manager' &&
                    widget.appUser.permissions.isEmpty)
            ? _staffPermissionOptions
            : _staffPermissionOptions
                  .where(
                    (permission) => widget.appUser.hasAnyPermission(
                      _staffPermissionGrantEquivalents[permission] ??
                          [permission],
                    ),
                  )
                  .toList();
        final staffRoleOptions = widget.userRole == 'gym_owner'
            ? const ['branch_manager', 'gym_staff']
            : const ['gym_staff'];
        final currentStaffRole = staffRoleOptions.contains(
              controllerFor('role', 'gym_staff').text,
            )
            ? controllerFor('role', 'gym_staff').text
            : staffRoleOptions.first;
        return [
          _formSection(
            context,
            title: 'Identity',
            subtitle:
                'Look up an existing Gym Atlas user by email/phone or create a fresh branch manager or gym staff account.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdminProfilePhotoField(
                  label: 'staff photo',
                  selectedBytes: _pickedProfilePhotoBytes,
                  existingUrl: widget.prefill['avatar']?.toString(),
                  onPicked: (bytes) =>
                      setState(() => _pickedProfilePhotoBytes = bytes),
                ),
                const SizedBox(height: 16),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'new', label: Text('Create User')),
                    ButtonSegment(
                      value: 'existing',
                      label: Text('Existing User'),
                    ),
                  ],
                  selected: {_staffUserMode},
                  onSelectionChanged: isEditing
                      ? null
                      : (selection) => setState(() {
                          _staffUserMode = selection.first;
                          _eligibleUsers = const [];
                          _eligibleLookupError = null;
                        }),
                ),
                const SizedBox(height: 16),
                if (_staffUserMode == 'existing') ...[
                  _buildEligibleUserLookupSection(context, targetType: 'staff'),
                ] else ...[
                  _field('Name', 'name'),
                  const SizedBox(height: 14),
                  _field('Email', 'email'),
                  const SizedBox(height: 14),
                  _field('Phone', 'phone', required: false),
                  const SizedBox(height: 14),
                  _responsiveRow(
                    TextFormField(
                      controller: controllerFor('password'),
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Password (optional)',
                      ),
                      validator: (value) {
                        final text = (value ?? '').trim();
                        if (text.isNotEmpty && text.length < 8) {
                          return 'Password must be at least 8 characters';
                        }
                        return null;
                      },
                    ),
                    TextFormField(
                      controller: controllerFor('password_confirmation'),
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Confirm password',
                      ),
                      validator: (value) {
                        final pwd = controllerFor('password').text.trim();
                        final confirm = (value ?? '').trim();
                        if (pwd.isNotEmpty && confirm != pwd) {
                          return 'Passwords do not match';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: currentStaffRole,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: staffRoleOptions
                      .map(
                        (role) => DropdownMenuItem<String>(
                          value: role,
                          child: Text(_dashboardTitleCase(role)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => controllerFor('role').text = value);
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _formSection(
            context,
            title: 'Branch Scope',
            subtitle:
                'Select one or more branches this staff account should operate inside.',
            child: _optionsLoading && _gymBranches.isEmpty
                ? const LoadingState(label: 'Loading branches...')
                : _multiChipSelector(
                    context,
                    title: 'Accessible branches',
                    values: _selectedBranchIds
                        .map((entry) => entry.toString())
                        .toSet(),
                    options: _gymBranches
                        .map((branch) => '${branch['id']}::${branch['name']}')
                        .toList(),
                    optionLabel: (raw) => raw.split('::').last,
                    onToggle: (raw) {
                      final id = int.tryParse(raw.split('::').first);
                      if (id == null) {
                        return;
                      }
                      setState(() {
                        _selectedBranchIds.contains(id)
                            ? _selectedBranchIds.remove(id)
                            : _selectedBranchIds.add(id);
                      });
                    },
                  ),
          ),
          const SizedBox(height: 16),
          _formSection(
            context,
            title: 'Permissions',
            subtitle:
                'Only grant permissions you already hold. Unauthorized grants stay hidden in the UI and are blocked by the backend.',
            child: availablePermissions.isEmpty
                ? const EmptyState(
                    title: 'No grantable permissions',
                    message:
                        'This account cannot grant any custom staff permissions in the current scope.',
                    icon: Icons.lock_outline_rounded,
                  )
                : Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: availablePermissions.map((permission) {
                      final selected = _selectedStaffPermissions.contains(
                        permission,
                      );
                      return SizedBox(
                        width: 260,
                        child: _permissionToggleCard(
                          context,
                          label:
                              _staffPermissionLabels[permission] ??
                              _dashboardTitleCase(permission),
                          value: selected,
                          onChanged: (value) {
                            setState(() {
                              if (value) {
                                _selectedStaffPermissions.add(permission);
                              } else {
                                _selectedStaffPermissions.remove(permission);
                              }
                            });
                          },
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ];
      case _AdminFormType.trainer:
        final isEditing = (widget.prefill['id'] as num?) != null;
        final selectedTrainerBranchVal = controllerFor('branch_id').text.trim();
        final trainerBranchMatches = _gymBranches.any(
          (b) => b['id']?.toString() == selectedTrainerBranchVal,
        );
        final currentTrainerStatus = const ['active', 'inactive'].contains(
              controllerFor('status', 'active').text,
            )
            ? controllerFor('status', 'active').text
            : 'active';
        return [
          _formSection(
            context,
            title: 'Identity',
            subtitle:
                'Attach an existing user or create a new trainer account. The backend handles trainer role assignment.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'new', label: Text('Create User')),
                    ButtonSegment(
                      value: 'existing',
                      label: Text('Existing User'),
                    ),
                  ],
                  selected: {_trainerUserMode},
                  onSelectionChanged: isEditing
                      ? null
                      : (selection) => setState(() {
                          _trainerUserMode = selection.first;
                          _eligibleUsers = const [];
                          _eligibleLookupError = null;
                        }),
                ),
                if (!isEditing) ...[
                  const SizedBox(height: 12),
                  _buildInvitationNoticeBanner(context, roleLabel: 'trainer'),
                ],
                const SizedBox(height: 16),
                if (_trainerUserMode == 'existing') ...[
                  _buildEligibleUserLookupSection(
                    context,
                    targetType: 'trainer',
                  ),
                ] else ...[
                  _field('Name', 'name'),
                  const SizedBox(height: 14),
                  _field('Email', 'email'),
                  const SizedBox(height: 14),
                  _field('Phone', 'phone', required: false),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          _formSection(
            context,
            title: 'Trainer Profile',
            subtitle:
                'Core trainer profile information used in operations and public/internal profile surfaces.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdminProfilePhotoField(
                  label: 'trainer photo',
                  selectedBytes: _pickedProfilePhotoBytes,
                  existingUrl: controllerFor('profile_photo_url').text,
                  onPicked: (bytes) =>
                      setState(() => _pickedProfilePhotoBytes = bytes),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  DropdownButtonFormField<String?>(
                    initialValue: trainerBranchMatches
                        ? selectedTrainerBranchVal
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Branch'),
                    items: _gymBranches
                        .map(
                          (branch) => DropdownMenuItem<String?>(
                            value: branch['id']?.toString(),
                            child: Text(
                              branch['name']?.toString() ?? 'Branch',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        controllerFor('branch_id').text = value ?? '',
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: currentTrainerStatus,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const ['active', 'inactive']
                        .map(
                          (status) => DropdownMenuItem<String>(
                            value: status,
                            child: Text(_dashboardTitleCase(status)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        controllerFor('status').text = value;
                      }
                    },
                  ),
                ),
                const SizedBox(height: 14),
                _field('Photo URL', 'profile_photo_url', required: false),
                const SizedBox(height: 14),
                _field('Bio', 'bio', required: false),
                const SizedBox(height: 14),
                _field('Specialization', 'specialization', required: false),
                const SizedBox(height: 14),
                _field(
                  'Specializations (comma separated)',
                  'specializations',
                  required: false,
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field(
                    'Experience years',
                    'experience_years',
                    required: false,
                    initialValue: '0',
                  ),
                  _field(
                    'Certifications (comma separated)',
                    'certifications',
                    required: false,
                  ),
                ),
              ],
            ),
          ),
        ];
      case _AdminFormType.member:
        final selectedMemberBranchVal = controllerFor('branch_id').text.trim();
        final memberBranchMatches = _gymBranches.any(
          (b) => b['id']?.toString() == selectedMemberBranchVal,
        );
        final currentMemberStatus = const [
          'active',
          'inactive',
          'expired',
        ].contains(controllerFor('status', 'active').text)
            ? controllerFor('status', 'active').text
            : 'active';
        final selectedMemberTrainerVal = controllerFor(
          'assigned_trainer_user_id',
        ).text.trim();
        final memberTrainerMatches =
            selectedMemberTrainerVal.isEmpty ||
            _gymTrainers.any(
              (t) => t['id']?.toString() == selectedMemberTrainerVal,
            );
        final rawGender = controllerFor('gender').text.trim();
        final resolvedGender = const [
          'male',
          'female',
          'non_binary',
          'prefer_not_to_say',
        ].contains(rawGender)
            ? rawGender
            : null;
        final rawExperience = controllerFor(
          'experience_level',
          'beginner',
        ).text.trim();
        final resolvedExperience = const [
          'beginner',
          'intermediate',
          'advanced',
        ].contains(rawExperience)
            ? rawExperience
            : 'beginner';
        return [
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Identity', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment<String>(
                      value: 'new',
                      label: Text('Create User'),
                    ),
                    ButtonSegment<String>(
                      value: 'existing',
                      label: Text('Existing User'),
                    ),
                  ],
                  selected: {_memberUserMode},
                  onSelectionChanged: (widget.prefill['id'] as num?) != null
                      ? null
                      : (selection) {
                          setState(() {
                            _memberUserMode = selection.first;
                            _eligibleUsers = const [];
                            _eligibleLookupError = null;
                          });
                        },
                ),
                if ((widget.prefill['id'] as num?) == null) ...[
                  const SizedBox(height: 12),
                  _buildInvitationNoticeBanner(context, roleLabel: 'member'),
                ],
                const SizedBox(height: 16),
                if (_memberUserMode == 'existing' &&
                    (widget.prefill['id'] as num?) == null)
                  _buildEligibleUserLookupSection(
                    context,
                    targetType: 'member',
                  )
                else ...[
                  _field('Name', 'name'),
                  const SizedBox(height: 14),
                  _field('Email', 'email'),
                  const SizedBox(height: 14),
                  _field('Phone', 'phone', required: false),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Member Profile',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                AdminProfilePhotoField(
                  label: 'member photo',
                  selectedBytes: _pickedProfilePhotoBytes,
                  existingUrl: controllerFor('avatar').text,
                  onPicked: (bytes) =>
                      setState(() => _pickedProfilePhotoBytes = bytes),
                ),
                const SizedBox(height: 14),
                _field('Photo URL', 'avatar', required: false),
                const SizedBox(height: 14),
                _responsiveRow(
                  DropdownButtonFormField<String>(
                    initialValue: memberBranchMatches
                        ? selectedMemberBranchVal
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Branch'),
                    items: _gymBranches
                        .map(
                          (branch) => DropdownMenuItem<String>(
                            value: branch['id']?.toString(),
                            child: Text(
                              branch['name']?.toString() ?? 'Branch',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        controllerFor('branch_id').text = value ?? '',
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: currentMemberStatus,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const ['active', 'inactive', 'expired']
                        .map(
                          (status) => DropdownMenuItem<String>(
                            value: status,
                            child: Text(_dashboardTitleCase(status)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        controllerFor('status').text = value;
                      }
                    },
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: memberTrainerMatches
                      ? selectedMemberTrainerVal
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Assigned Trainer',
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('No trainer assigned'),
                    ),
                    ..._gymTrainers.map(
                      (trainer) => DropdownMenuItem<String>(
                        value: trainer['id']?.toString() ?? '',
                        child: Text(
                          trainer['name']?.toString() ?? 'Trainer',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) =>
                      controllerFor('assigned_trainer_user_id').text =
                          value ?? '',
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _dateField(
                    'Date of birth (YYYY-MM-DD)',
                    'date_of_birth',
                    required: false,
                    firstDate: DateTime(1920),
                    lastDate: DateTime.now(),
                  ),
                  DropdownButtonFormField<String?>(
                    initialValue: resolvedGender,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Gender'),
                    items: const [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Not specified'),
                      ),
                      DropdownMenuItem(value: 'male', child: Text('Male')),
                      DropdownMenuItem(value: 'female', child: Text('Female')),
                      DropdownMenuItem(
                        value: 'non_binary',
                        child: Text('Non-binary'),
                      ),
                      DropdownMenuItem(
                        value: 'prefer_not_to_say',
                        child: Text('Prefer not to say'),
                      ),
                    ],
                    onChanged: (value) =>
                        controllerFor('gender').text = value ?? '',
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field('Fitness Goal', 'fitness_goal', required: false),
                  DropdownButtonFormField<String>(
                    initialValue: resolvedExperience,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Experience Level',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'beginner',
                        child: Text('Beginner'),
                      ),
                      DropdownMenuItem(
                        value: 'intermediate',
                        child: Text('Intermediate'),
                      ),
                      DropdownMenuItem(
                        value: 'advanced',
                        child: Text('Advanced'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        controllerFor('experience_level').text = value;
                      }
                    },
                  ),
                ),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field('Height (cm)', 'height_cm', required: false),
                  _field('Weight (kg)', 'weight_kg', required: false),
                ),
                const SizedBox(height: 14),
                _field('Medical Notes', 'medical_notes', required: false),
                const SizedBox(height: 14),
                _field('Injury Notes', 'injury_notes', required: false),
                const SizedBox(height: 14),
                _responsiveRow(
                  _field(
                    'Emergency Contact Name',
                    'emergency_contact_name',
                    required: false,
                  ),
                  _field(
                    'Emergency Contact Phone',
                    'emergency_contact_phone',
                    required: false,
                  ),
                ),
              ],
            ),
          ),
        ];
      case _AdminFormType.manualAttendance:
        final selectedBranchVal = controllerFor('branch_id').text.trim();
        final selectedMemberVal = controllerFor('member_id').text.trim();
        final branchMatches = _gymBranches.any(
          (b) => b['id']?.toString() == selectedBranchVal,
        );
        final memberMatches = _gymMembers.any(
          (m) => m['id']?.toString() == selectedMemberVal,
        );
        return [
          _formSection(
            context,
            title: 'Manual Check-in',
            subtitle:
                'Record a front-desk check-in for a member at the selected branch.',
            child: Column(
              children: [
                if (_gymBranches.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: branchMatches ? selectedBranchVal : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Branch'),
                    items: _gymBranches
                        .map(
                          (branch) => DropdownMenuItem<String>(
                            value: branch['id']?.toString() ?? '',
                            child: Text(
                              branch['name']?.toString() ?? 'Branch',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      setState(() {
                        controllerFor('branch_id').text = value ?? '';
                        final matched = _gymBranches.firstWhere(
                          (b) => b['id']?.toString() == value,
                          orElse: () => const {},
                        );
                        if (matched['gym_id'] != null) {
                          controllerFor('gym_id').text =
                              matched['gym_id'].toString();
                        }
                      });
                    },
                  )
                else
                  _field('Branch id', 'branch_id'),
                const SizedBox(height: 14),
                if (_gymMembers.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: memberMatches ? selectedMemberVal : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Member'),
                    items: _gymMembers
                        .map(
                          (member) => DropdownMenuItem<String>(
                            value: member['id']?.toString() ?? '',
                            child: Text(
                              '${member['name'] ?? 'Member'} (${member['email'] ?? '#${member['id']}'})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(
                      () => controllerFor('member_id').text = value ?? '',
                    ),
                  )
                else
                  _field('Member id', 'member_id'),
                const SizedBox(height: 14),
                _dateTimeField(
                  'Check-in time (optional)',
                  'checked_in_at',
                  required: false,
                ),
                const SizedBox(height: 14),
                _field('Notes', 'notes', required: false),
              ],
            ),
          ),
        ];
      case _AdminFormType.announcement:
        final audienceOptions = widget.userRole == 'platform_admin'
            ? const ['platform_wide', 'gym_wide', 'selected_members']
            : (widget.userRole == 'branch_manager'
                  ? const ['branch_specific', 'selected_members']
                  : const ['gym_wide', 'branch_specific', 'selected_members']);
        final currentAudience = audienceOptions.contains(
              controllerFor('audience_type').text.trim(),
            )
            ? controllerFor('audience_type').text.trim()
            : audienceOptions.first;
        final selectedAnnouncementBranch = controllerFor(
          'branch_id',
        ).text.trim();
        final announcementBranchMatches = _gymBranches.any(
          (b) => b['id']?.toString() == selectedAnnouncementBranch,
        );
        return [
          _formSection(
            context,
            title: 'Send Announcement / Reminder',
            subtitle:
                'Deliver an in-app and push notification to the selected audience.',
            child: Column(
              children: [
                _field('Title', 'title'),
                const SizedBox(height: 14),
                TextFormField(
                  controller: controllerFor('message'),
                  minLines: 3,
                  maxLines: 5,
                  validator: (value) {
                    if ((value ?? '').trim().isEmpty) {
                      return 'Message is required';
                    }
                    return null;
                  },
                  decoration: const InputDecoration(
                    labelText: 'Message',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: currentAudience,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Audience'),
                  items: audienceOptions
                      .map(
                        (opt) => DropdownMenuItem<String>(
                          value: opt,
                          child: Text(_dashboardTitleCase(opt)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(
                        () => controllerFor('audience_type').text = value,
                      );
                    }
                  },
                ),
                if (currentAudience == 'branch_specific' &&
                    _gymBranches.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: announcementBranchMatches
                        ? selectedAnnouncementBranch
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Branch'),
                    items: _gymBranches
                        .map(
                          (branch) => DropdownMenuItem<String>(
                            value: branch['id']?.toString() ?? '',
                            child: Text(
                              branch['name']?.toString() ?? 'Branch',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(
                      () => controllerFor('branch_id').text = value ?? '',
                    ),
                  ),
                ],
                if (currentAudience == 'selected_members') ...[
                  const SizedBox(height: 14),
                  _field(
                    'Recipient member IDs (comma separated)',
                    'member_ids',
                    required: false,
                  ),
                ],
              ],
            ),
          ),
        ];
      case _AdminFormType.publicListing:
        return [
          if (_publicListingApprovalStatus != 'approved') ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Listing approval status is currently "$_publicListingApprovalStatus". Changes are saved immediately and go live on public discovery once platform approval is granted.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          _formSection(
            context,
            title: 'Discovery and Visibility',
            subtitle:
                'Control whether the gym appears publicly and how much pricing/contact information is exposed.',
            child: Column(
              children: [
                _toggleSettingCard(
                  context,
                  title: 'Public listing enabled',
                  subtitle:
                      'Allow the gym to appear in the public discovery experience.',
                  value: _publicListingEnabled,
                  onChanged: (value) =>
                      setState(() => _publicListingEnabled = value),
                  icon: Icons.public_rounded,
                ),
                const SizedBox(height: 12),
                _toggleSettingCard(
                  context,
                  title: 'Show pricing',
                  subtitle:
                      'Display visible membership pricing on public pages and cards.',
                  value: _showPricing,
                  onChanged: (value) => setState(() => _showPricing = value),
                  icon: Icons.sell_rounded,
                ),
                const SizedBox(height: 12),
                _toggleSettingCard(
                  context,
                  title: 'Trial available',
                  subtitle:
                      'Expose trial-request CTA flows to visitors and members.',
                  value: _trialAvailable,
                  onChanged: (value) => setState(() => _trialAvailable = value),
                  icon: Icons.flag_rounded,
                ),
                const SizedBox(height: 12),
                _toggleSettingCard(
                  context,
                  title: 'Contact visible',
                  subtitle:
                      'Allow public visitors to see direct contact visibility cues for the gym.',
                  value: _contactVisible,
                  onChanged: (value) => setState(() => _contactVisible = value),
                  icon: Icons.call_rounded,
                ),
              ],
            ),
          ),
        ];
      case _AdminFormType.attendance:
        return [
          Text(
            'Use Manual Check-in or Smart Hub / Biometric sync from the Attendance workspace.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ];
    }
  }

  static const List<String> _weekdayOptions = <String>[
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  List<Widget> _platformGymFields(BuildContext context) {
    final isEditing = (widget.prefill['id'] as num?) != null;
    final ownerMatches = _platformOwners.any(
      (o) => (o['id'] as num?)?.toInt() == _selectedOwnerId,
    );
    final platformStatusOptions = isEditing
        ? const ['pending', 'active', 'rejected', 'inactive', 'suspended']
        : const ['pending', 'active'];
    final currentPlatformStatus = platformStatusOptions.contains(
          controllerFor(
            'status',
            widget.prefill['status']?.toString() ?? 'pending',
          ).text,
        )
        ? controllerFor(
            'status',
            widget.prefill['status']?.toString() ?? 'pending',
          ).text
        : platformStatusOptions.first;

    return [
      _formSection(
        context,
        title: 'Owner',
        subtitle:
            'Link an existing gym owner or create a new owner identity. Backend will assign the gym owner role.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'existing', label: Text('Existing Owner')),
                ButtonSegment(value: 'new', label: Text('Create New Owner')),
              ],
              selected: {_ownerMode},
              onSelectionChanged: (selection) {
                if (isEditing && selection.first == 'new') {
                  return;
                }
                setState(() => _ownerMode = selection.first);
              },
            ),
            const SizedBox(height: 16),
            if (_optionsLoading && _platformOwners.isEmpty)
              const LoadingState(label: 'Loading gym owners...')
            else if (_ownerMode == 'existing')
              DropdownButtonFormField<int>(
                initialValue: ownerMatches ? _selectedOwnerId : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Existing owner'),
                items: _platformOwners
                    .map(
                      (owner) => DropdownMenuItem<int>(
                        value: (owner['id'] as num?)?.toInt(),
                        child: Text(
                          '${owner['name'] ?? 'Owner'} • ${owner['email'] ?? '--'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _selectedOwnerId = value),
                validator: (value) {
                  if (_ownerMode == 'existing' && value == null) {
                    return 'Existing owner is required';
                  }
                  return null;
                },
              )
            else ...[
              _field('Owner name', 'owner_name'),
              const SizedBox(height: 14),
              _field('Owner email', 'owner_email'),
              const SizedBox(height: 10),
              Text(
                'Owner phone is not supported by the current API contract.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      _formSection(
        context,
        title: 'Gym',
        subtitle:
            'Core gym identity, location, timings, and discovery settings for the platform workspace.',
        child: Column(
          children: [
            _field('Gym name', 'name'),
            const SizedBox(height: 14),
            _field('Description', 'description', required: false),
            const SizedBox(height: 14),
            _field('Address', 'address', required: false),
            const SizedBox(height: 14),
            _responsiveRow(
              _field('City', 'city'),
              _field('State', 'state', required: false),
            ),
            const SizedBox(height: 14),
            _field('Pincode', 'pincode', required: false),
            const SizedBox(height: 14),
            _responsiveRow(
              _coordinateField(
                'Latitude',
                'latitude',
                pairKey: 'longitude',
                min: -90,
                max: 90,
              ),
              _coordinateField(
                'Longitude',
                'longitude',
                pairKey: 'latitude',
                min: -180,
                max: 180,
              ),
            ),
            const SizedBox(height: 14),
            _responsiveRow(
              _timeField('Opening time (HH:MM)', 'opening_time'),
              _timeField('Closing time (HH:MM)', 'closing_time'),
            ),
            const SizedBox(height: 14),
            _multiChipSelector(
              context,
              title: 'Weekly off',
              values: _selectedWeeklyOff,
              options: _weekdayOptions,
              onToggle: (day) {
                setState(() {
                  _selectedWeeklyOff.contains(day)
                      ? _selectedWeeklyOff.remove(day)
                      : _selectedWeeklyOff.add(day);
                });
              },
            ),
            const SizedBox(height: 14),
            _multiChipSelector(
              context,
              title: 'Facilities',
              values: _selectedFacilityIds
                  .map((entry) => entry.toString())
                  .toSet(),
              options: _platformFacilities
                  .map((facility) => '${facility['id']}::${facility['name']}')
                  .toList(),
              optionLabel: (raw) => raw.split('::').last,
              onToggle: (raw) {
                final id = int.tryParse(raw.split('::').first);
                if (id == null) {
                  return;
                }
                setState(() {
                  _selectedFacilityIds.contains(id)
                      ? _selectedFacilityIds.remove(id)
                      : _selectedFacilityIds.add(id);
                });
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: currentPlatformStatus,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Status'),
              items: platformStatusOptions
                  .map(
                    (status) => DropdownMenuItem<String>(
                      value: status,
                      child: Text(_dashboardTitleCase(status)),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  controllerFor('status').text = value;
                }
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _formSection(
        context,
        title: 'Visibility',
        subtitle:
            'Public listing, pricing visibility, trial availability, and contact controls.',
        child: Column(
          children: [
            _switchTile(
              'Public listing enabled',
              _publicListingEnabled,
              (value) => setState(() => _publicListingEnabled = value),
            ),
            _switchTile(
              'Show pricing',
              _showPricing,
              (value) => setState(() => _showPricing = value),
            ),
            _switchTile(
              'Trial available',
              _trialAvailable,
              (value) => setState(() => _trialAvailable = value),
            ),
            _switchTile(
              'Contact visible',
              _contactVisible,
              (value) => setState(() => _contactVisible = value),
            ),
            const SizedBox(height: 8),
            Text(
              'Logo and cover uploads are supported by the backend, but this mobile admin flow currently submits structured gym data only.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      if (!isEditing) ...[
        const SizedBox(height: 16),
        _formSection(
          context,
          title: 'Default Branch',
          subtitle:
              'The backend can create the first branch automatically during gym onboarding.',
          child: Column(
            children: [
              _switchTile(
                'Create default branch',
                _createDefaultBranch,
                (value) => setState(() => _createDefaultBranch = value),
              ),
              if (_createDefaultBranch) ...[
                _switchTile(
                  'Use same address as gym',
                  _branchSameAsGym,
                  (value) => setState(() => _branchSameAsGym = value),
                ),
                const SizedBox(height: 14),
                _field('Branch name', 'branch_name', required: false),
                const SizedBox(height: 14),
                if (!_branchSameAsGym) ...[
                  _field('Branch address', 'branch_address', required: false),
                  const SizedBox(height: 14),
                  _responsiveRow(
                    _field('Branch city', 'branch_city', required: false),
                    _field('Branch state', 'branch_state', required: false),
                  ),
                  const SizedBox(height: 14),
                  _field('Branch pincode', 'branch_pincode', required: false),
                  const SizedBox(height: 14),
                  _responsiveRow(
                    _coordinateField(
                      'Branch latitude',
                      'branch_latitude',
                      pairKey: 'branch_longitude',
                      min: -90,
                      max: 90,
                    ),
                    _coordinateField(
                      'Branch longitude',
                      'branch_longitude',
                      pairKey: 'branch_latitude',
                      min: -180,
                      max: 180,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                _responsiveRow(
                  _timeField('Branch opening time', 'branch_opening_time'),
                  _timeField('Branch closing time', 'branch_closing_time'),
                ),
                const SizedBox(height: 14),
                _multiChipSelector(
                  context,
                  title: 'Branch weekly off',
                  values: _selectedBranchWeeklyOff,
                  options: _weekdayOptions,
                  onToggle: (day) {
                    setState(() {
                      _selectedBranchWeeklyOff.contains(day)
                          ? _selectedBranchWeeklyOff.remove(day)
                          : _selectedBranchWeeklyOff.add(day);
                    });
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    ];
  }

  Widget _responsiveRow(Widget first, Widget second) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 14), second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  Widget _formSection(
    BuildContext context, {
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  Widget _multiChipSelector(
    BuildContext context, {
    required String title,
    required Set<String> values,
    required List<String> options,
    required ValueChanged<String> onToggle,
    String Function(String raw)? optionLabel,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((raw) {
            final normalizedValue = raw.contains('::')
                ? raw.split('::').first
                : raw;
            final selected =
                values.contains(normalizedValue) || values.contains(raw);
            return FilterChip(
              selected: selected,
              label: Text(optionLabel?.call(raw) ?? _dashboardTitleCase(raw)),
              onSelected: (_) => onToggle(raw),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _field(
    String label,
    String key, {
    bool required = true,
    String initialValue = '',
    bool obscureText = false,
  }) {
    return TextFormField(
      controller: controllerFor(key, initialValue),
      obscureText: obscureText,
      validator: required
          ? (value) {
              if ((value ?? '').trim().isEmpty) {
                return '$label is required';
              }
              return null;
            }
          : null,
      decoration: InputDecoration(labelText: label),
    );
  }

  Widget _coordinateField(
    String label,
    String key, {
    required String pairKey,
    required double min,
    required double max,
  }) {
    return TextFormField(
      controller: controllerFor(key),
      keyboardType: const TextInputType.numberWithOptions(
        signed: true,
        decimal: true,
      ),
      validator: (value) {
        final selfText = (value ?? '').trim();
        final pairText = controllerFor(pairKey).text.trim();
        if (selfText.isEmpty && pairText.isEmpty) {
          return null;
        }
        if (selfText.isEmpty && pairText.isNotEmpty) {
          return 'Enter both latitude and longitude';
        }
        final parsed = double.tryParse(selfText);
        if (parsed == null || parsed < min || parsed > max) {
          return 'Enter a valid number ($min to $max)';
        }
        return null;
      },
      decoration: InputDecoration(labelText: label),
    );
  }

  Widget _dateField(
    String label,
    String key, {
    bool required = true,
    String initialValue = '',
    DateTime? firstDate,
    DateTime? lastDate,
  }) {
    final controller = controllerFor(key, initialValue);
    return TextFormField(
      controller: controller,
      readOnly: true,
      onTap: () async {
        final now = DateTime.now();
        final minDate = firstDate ?? DateTime(1920);
        final maxDate = lastDate ?? DateTime(now.year + 10);
        var initial = DateTime.tryParse(controller.text.trim()) ?? now;
        if (initial.isBefore(minDate)) initial = minDate;
        if (initial.isAfter(maxDate)) initial = maxDate;
        final picked = await showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: minDate,
          lastDate: maxDate,
        );
        if (picked != null && mounted) {
          setState(
            () => controller.text = DateFormat('yyyy-MM-dd').format(picked),
          );
        }
      },
      validator: required
          ? (value) {
              if ((value ?? '').trim().isEmpty) {
                return '$label is required';
              }
              return null;
            }
          : null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: !required && controller.text.trim().isNotEmpty
            ? IconButton(
                tooltip: 'Clear date',
                onPressed: () => setState(() => controller.clear()),
                icon: const Icon(Icons.close_rounded, size: 18),
              )
            : const Icon(Icons.calendar_today_rounded, size: 18),
      ),
    );
  }

  Widget _timeField(String label, String key, {bool required = false}) {
    final controller = controllerFor(key);
    return TextFormField(
      controller: controller,
      readOnly: true,
      onTap: () async {
        final normalized = _normalizeTimeText(controller.text);
        final parts = normalized.split(':');
        final initialTime = parts.length >= 2
            ? TimeOfDay(
                hour: (int.tryParse(parts[0]) ?? 6).clamp(0, 23),
                minute: (int.tryParse(parts[1]) ?? 0).clamp(0, 59),
              )
            : const TimeOfDay(hour: 6, minute: 0);
        final picked = await showTimePicker(
          context: context,
          initialTime: initialTime,
        );
        if (picked != null && mounted) {
          setState(() {
            controller.text =
                '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
          });
        }
      },
      validator: required
          ? (value) {
              if ((value ?? '').trim().isEmpty) {
                return '$label is required';
              }
              return null;
            }
          : null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: !required && controller.text.trim().isNotEmpty
            ? IconButton(
                tooltip: 'Clear time',
                onPressed: () => setState(() => controller.clear()),
                icon: const Icon(Icons.close_rounded, size: 18),
              )
            : const Icon(Icons.schedule_rounded, size: 18),
      ),
    );
  }

  Widget _dateTimeField(
    String label,
    String key, {
    bool required = false,
    String initialValue = '',
  }) {
    final controller = controllerFor(key, initialValue);
    return TextFormField(
      controller: controller,
      readOnly: true,
      onTap: () async {
        final now = DateTime.now();
        final current = DateTime.tryParse(controller.text.trim()) ?? now;
        final date = await showDatePicker(
          context: context,
          initialDate: current,
          firstDate: DateTime(now.year - 2),
          lastDate: DateTime(now.year + 2),
        );
        if (date == null || !mounted) return;
        final time = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(current),
        );
        if (time == null || !mounted) return;
        final combined = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        );
        setState(() => controller.text = combined.toIso8601String());
      },
      validator: required
          ? (value) {
              if ((value ?? '').trim().isEmpty) {
                return '$label is required';
              }
              return null;
            }
          : null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: !required && controller.text.trim().isNotEmpty
            ? IconButton(
                tooltip: 'Clear',
                onPressed: () => setState(() => controller.clear()),
                icon: const Icon(Icons.close_rounded, size: 18),
              )
            : const Icon(Icons.event_available_rounded, size: 18),
      ),
    );
  }

  Widget _switchTile(String title, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _toggleSettingCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.strokeStrong),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AppColors.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          Switch.adaptive(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _permissionToggleCard(
    BuildContext context, {
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: value ? AppColors.primaryBright : AppColors.strokeStrong,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.titleMedium),
          ),
          Switch.adaptive(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _imagePreviewCard({
    required String label,
    required String imageUrl,
    required IconData icon,
    bool compact = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.strokeStrong),
      ),
      child: Row(
        children: [
          Container(
            width: compact ? 56 : 88,
            height: compact ? 56 : 88,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(compact ? 18 : 22),
              color: AppColors.surfaceSoft,
              image: DecorationImage(
                image: NetworkImage(imageUrl),
                fit: BoxFit.cover,
                onError: (_, __) {},
              ),
            ),
            child: compact
                ? null
                : Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Icon(
                        icon,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  imageUrl,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnimatedSummaryCard(BuildContext context) {
    final selectedPlan = widget.type == _AdminFormType.membershipAssign
        ? _selectedMembershipPlanRecord()
        : null;
    final planPrice = selectedPlan != null
        ? _toDouble(selectedPlan['plan_price'])
        : (double.tryParse(controllerFor('default_plan_price', '0').text) ??
              _toDouble(_membershipDetail['default_plan_price']));
    final joiningFee = selectedPlan != null
        ? _toDouble(selectedPlan['joining_fee'])
        : (double.tryParse(controllerFor('default_joining_fee', '0').text) ??
              _toDouble(_membershipDetail['default_joining_fee']));
    final customAmount =
        double.tryParse(controllerFor('custom_fee_amount', '0').text) ?? 0;
    final discountAmount =
        double.tryParse(controllerFor('discount_amount', '0').text) ?? 0;
    final customJoiningFee =
        double.tryParse(controllerFor('custom_joining_fee', '0').text) ?? 0;
    final partialMonthFee =
        double.tryParse(controllerFor('partial_month_fee', '0').text) ?? 0;
    final ptFee =
        double.tryParse(controllerFor('pt_custom_fee', '0').text) ?? 0;
    final paid = double.tryParse(controllerFor('amount_paid', '0').text) ?? 0;
    final paymentAmount =
        double.tryParse(controllerFor('amount', '0').text) ?? 0;

    final basePrice = _customFeeEnabled && customAmount > 0
        ? customAmount
        : planPrice;
    final percentageDiscount = _discountType == 'percentage'
        ? (basePrice * (discountAmount / 100))
        : 0;
    final fixedDiscount = _discountType == 'fixed' ? discountAmount : 0;
    final effectiveJoiningFee = _joiningFeeWaived
        ? 0
        : (customJoiningFee > 0 ? customJoiningFee : joiningFee);
    final finalPayable =
        ((basePrice - percentageDiscount - fixedDiscount) +
                effectiveJoiningFee +
                partialMonthFee +
                ptFee)
            .clamp(0.0, double.infinity);
    final dueAmount = widget.type == _AdminFormType.payment
        ? (finalPayable - (paid + paymentAmount)).clamp(-9999999, 9999999)
        : (finalPayable - paid).clamp(-9999999, 9999999);

    final warning = dueAmount > 0 && widget.type == _AdminFormType.payment;

    final auditCount = _customFeeAudits.length;
    final paymentCount = _paymentHistory.length;

    return RevealOnBuild(
      child: PulseGlow(
        enabled: warning,
        glowColor: Theme.of(context).colorScheme.secondary,
        child: Card(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                colors: <Color>[
                  (warning
                          ? Theme.of(context).colorScheme.secondary
                          : Theme.of(context).colorScheme.primary)
                      .withValues(alpha: 0.12),
                  Theme.of(context).cardColor,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  warning ? 'Due warning preview' : 'Live calculation preview',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Column(
                    key: ValueKey<String>(
                      '$finalPayable-$dueAmount-$paymentAmount-$_customFeeEnabled-$_discountType',
                    ),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Plan/base: ${basePrice.toStringAsFixed(2)}'),
                      Text(
                        'Joining fee: ${effectiveJoiningFee.toStringAsFixed(2)}',
                      ),
                      Text(
                        'Partial/PT add-ons: ${(partialMonthFee + ptFee).toStringAsFixed(2)}',
                      ),
                      Text('Final payable: ${finalPayable.toStringAsFixed(2)}'),
                      Text('Paid: ${paid.toStringAsFixed(2)}'),
                      if (widget.type == _AdminFormType.payment)
                        Text(
                          'Incoming payment: ${paymentAmount.toStringAsFixed(2)}',
                        ),
                      const SizedBox(height: 8),
                      Text(
                        'Due: ${dueAmount.toStringAsFixed(2)}',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: warning
                                  ? Theme.of(context).colorScheme.secondary
                                  : AppColors.textPrimary,
                            ),
                      ),
                      if (widget.type == _AdminFormType.customFee ||
                          widget.type == _AdminFormType.membershipAssign) ...[
                        const SizedBox(height: 8),
                        Text('Audit entries: $auditCount'),
                      ],
                      if (widget.type == _AdminFormType.payment) ...[
                        const SizedBox(height: 8),
                        Text('Payments logged: $paymentCount'),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _handleMembershipSelectionChanged() {
    final membershipId = int.tryParse(
      _controllers['member_membership_id']?.text.trim() ?? '',
    );

    if (membershipId == null || membershipId <= 0) {
      return;
    }

    _loadMembershipSupportData(membershipId);
  }

  Future<void> _loadMembershipSupportData(int membershipId) async {
    if (_detailLoading) {
      return;
    }

    setState(() => _detailLoading = true);
    try {
      final detail = await widget.repository.fetchMembershipDetail(
        membershipId,
      );
      final payments = await widget.repository.fetchPaymentHistory(
        membershipId,
      );
      final audits = await widget.repository.fetchCustomFeeAudits(membershipId);

      if (!mounted) {
        return;
      }

      final membership = Map<String, dynamic>.from(
        detail['member_membership'] as Map? ?? detail,
      );
      controllerFor('default_plan_price').text =
          membership['default_plan_price']?.toString() ?? '0';
      controllerFor('default_joining_fee').text =
          membership['default_joining_fee']?.toString() ?? '0';
      controllerFor('final_payable_amount').text =
          membership['final_payable_amount']?.toString() ?? '0';
      controllerFor('due_amount').text =
          membership['due_amount']?.toString() ?? '0';
      controllerFor('amount_paid').text =
          membership['amount_paid']?.toString() ?? '0';
      controllerFor('due_date').text =
          membership['due_date']?.toString() ?? '';
      controllerFor('custom_fee_amount').text =
          (membership['custom_fee_amount'] ?? 0).toString();
      controllerFor('discount_amount').text =
          (membership['discount_amount'] ?? 0).toString();
      controllerFor('custom_joining_fee').text =
          (membership['custom_joining_fee'] ?? 0).toString();
      controllerFor('partial_month_fee').text =
          (membership['partial_month_fee'] ?? 0).toString();
      controllerFor('pt_custom_fee').text =
          (membership['pt_custom_fee'] ?? 0).toString();
      controllerFor('custom_fee_reason').text =
          membership['custom_fee_reason']?.toString() ?? '';

      setState(() {
        _membershipDetail = membership;
        _paymentHistory = payments;
        _customFeeAudits = audits;
        _membershipActivityTimeline =
            (detail['activity_timeline'] as List<dynamic>? ?? const [])
                .map((item) => Map<String, dynamic>.from(item as Map))
                .toList();
        _customFeeEnabled = membership['custom_fee_enabled'] == true;
        _joiningFeeWaived = membership['joining_fee_waived'] == true;
        _discountType = membership['discount_type']?.toString() ?? 'none';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
    } finally {
      if (mounted) {
        setState(() => _detailLoading = false);
      }
    }
  }

  Map<String, dynamic>? _selectedMembershipPlanRecord() {
    final planId = int.tryParse(
      controllerFor('membership_plan_id').text.trim(),
    );
    if (planId == null) {
      return null;
    }
    for (final plan in _gymMembershipPlans) {
      if ((plan['id'] as num?)?.toInt() == planId) {
        return plan;
      }
    }
    return null;
  }

  String _computedMembershipExpiryDate() {
    final plan = _selectedMembershipPlanRecord();
    final durationDays = (plan?['duration_days'] as num?)?.toInt();
    final start = DateTime.tryParse(controllerFor('start_date').text.trim());
    if (durationDays == null || start == null) {
      return '--';
    }
    return DateFormat(
      'yyyy-MM-dd',
    ).format(start.add(Duration(days: durationDays)));
  }

  List<Map<String, dynamic>> _availablePaymentMemberships() {
    final memberId = int.tryParse(controllerFor('member_id').text.trim());
    if (memberId == null) return const [];
    return _gymMemberMemberships
        .where((membership) => _paymentMembershipMemberId(membership) == memberId)
        .toList();
  }
}

class _DashboardWorkspace extends StatelessWidget {
  const _DashboardWorkspace({
    required this.appUser,
    required this.role,
    required this.dashboard,
    required this.visibleDestinationTitles,
    required this.onRefresh,
    required this.onOpenOnboardingStep,
    required this.onOpenSection,
    required this.onOpenForm,
  });

  final AppUser appUser;
  final String role;
  final Map<String, dynamic> dashboard;
  final Set<String> visibleDestinationTitles;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onOpenOnboardingStep;
  final ValueChanged<String> onOpenSection;
  final ValueChanged<_AdminFormType> onOpenForm;

  List<MetricChartPoint> _chartPoints(Object? rawSeries) {
    final entries = (rawSeries as List<dynamic>? ?? const []).whereType<Map>();
    return entries.map((entry) {
      final rawDate =
          entry['date']?.toString() ?? entry['label']?.toString() ?? '';
      final parsedDate = DateTime.tryParse(rawDate);
      final label = parsedDate != null
          ? DateFormat('dd MMM').format(parsedDate)
          : rawDate;
      final value =
          (entry['value'] as num?)?.toDouble() ??
          double.tryParse('${entry['value']}') ??
          0.0;
      return MetricChartPoint(
        label: label,
        value: value,
        timestamp: parsedDate,
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final onboarding = Map<String, dynamic>.from(
      dashboard['onboarding'] as Map? ?? const {},
    );
    final stats = _map(dashboard['stats']);
    final visibility = _map(dashboard['visibility']);
    final charts = _map(dashboard['charts']);
    final onboardingCompleted = (onboarding['completed'] as bool?) ?? false;
    final metrics = role == 'platform_admin'
        ? _platformMetrics(stats)
        : _gymMetrics(visibility);
    final gymQuickActions = _gymQuickActions();
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < 980;
    final trendWidgets = <Widget>[
      if (role != 'platform_admin' && _canSeeBilling(visibility))
        MetricTrendChart(
          title: 'Collections Trend',
          subtitle: 'Daily recorded collections over the last 30 days',
          points: _chartPoints(charts['collections']),
          accentColor: AppColors.success,
          unit: 'Rs',
          emptyMessage:
              'Collections trend will appear once payments are recorded.',
        ),
      if (role != 'platform_admin' && _canSeeAttendance(visibility))
        MetricTrendChart(
          title: 'Attendance Trend',
          subtitle: 'Daily member check-ins over the last 30 days',
          points: _chartPoints(charts['attendance']),
          accentColor: AppColors.primaryBright,
          unit: 'visits',
          emptyMessage:
              'Attendance trend will appear once check-ins are logged.',
        ),
    ];
    final branchSnapshots = _list(dashboard['branch_snapshots']);
    final panels = _sectionPanels(context);

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          RevealOnBuild(
            child: PremiumCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          role == 'platform_admin'
                              ? 'Platform operations at a glance'
                              : 'Gym overview',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: role == 'platform_admin'
                              ? [
                                  _MiniHighlight(
                                    label: 'Approvals',
                                    value:
                                        '${stats['pending_gym_approvals'] ?? 0}',
                                  ),
                                  _MiniHighlight(
                                    label: 'Active gyms',
                                    value: '${stats['active_gyms'] ?? 0}',
                                  ),
                                  _MiniHighlight(
                                    label: 'Trials',
                                    value:
                                        '${stats['total_trial_requests'] ?? 0}',
                                  ),
                                ]
                              : [
                                  if (_canSeeBilling(visibility))
                                    _MiniHighlight(
                                      label: 'Monthly collection',
                                      value: _formatCurrency(
                                        dashboard['monthly_collection'] ??
                                            dashboard['revenue'] ??
                                            0,
                                      ),
                                    ),
                                  if (_canSeeBilling(visibility))
                                    _MiniHighlight(
                                      label: 'Overdue',
                                      value: _formatCurrency(
                                        dashboard['overdue_dues'] ?? 0,
                                      ),
                                    ),
                                  if (_canSeeAttendance(visibility))
                                    _MiniHighlight(
                                      label: 'Attendance',
                                      value:
                                          '${dashboard['today_check_ins'] ?? dashboard['today_checkins'] ?? 0} today',
                                    ),
                                  if (_canSeeAttendance(visibility) &&
                                      dashboard['members_in_gym_count'] != null)
                                    _MiniHighlight(
                                      label: 'In Gym Now',
                                      value:
                                          '${dashboard['members_in_gym_count']}',
                                    ),
                                ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          if (gymQuickActions.isNotEmpty) ...[
            Text('Quick actions', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 300 &&
                    MediaQuery.textScalerOf(context).scale(14) < 19 ? 2 : 1;
                final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final action in gymQuickActions)
                      SizedBox(
                        width: width,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            alignment: AlignmentDirectional.centerStart,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: action.onPressed,
                          child: Row(
                            children: [
                              Icon(action.icon, size: 18),
                              const SizedBox(width: 7),
                              Expanded(child: Text(action.label)),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
          ],
          if (role != 'platform_admin' && !onboardingCompleted) ...[
            _GymOnboardingCard(
              onboarding: onboarding,
              visibleDestinationTitles: visibleDestinationTitles,
              onOpenStep: onOpenOnboardingStep,
            ),
            const SizedBox(height: 18),
          ],
          LayoutBuilder(
            builder: (context, constraints) => GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: constraints.maxWidth > 1200 ? 4 : 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                mainAxisExtent: 204,
              ),
              itemCount: metrics.length,
              itemBuilder: (context, index) => RevealOnBuild(
                delay: Duration(milliseconds: 70 * index),
                child: DashboardStatCard(
                  label: metrics[index].label,
                  value: metrics[index].value,
                  icon: metrics[index].icon,
                ),
              ),
            ),
          ),
          if (trendWidgets.isNotEmpty) ...[
            const SizedBox(height: 18),
            if (compact || trendWidgets.length == 1)
              Column(
                children: [
                  for (var i = 0; i < trendWidgets.length; i++) ...[
                    if (i > 0) const SizedBox(height: 16),
                    trendWidgets[i],
                  ],
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: trendWidgets[0]),
                  const SizedBox(width: 18),
                  Expanded(child: trendWidgets[1]),
                ],
              ),
          ],
          if (role != 'platform_admin' && branchSnapshots.length > 1) ...[
            const SizedBox(height: 18),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Branch Snapshots',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      if (visibleDestinationTitles.contains('Branches'))
                        TextButton(
                          onPressed: () => onOpenSection('Branches'),
                          child: const Text('View Branches'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: branchSnapshots.map((snapshot) {
                      final active = snapshot['is_active'] != false;
                      final fullWidth = screenWidth < 600;
                      return SizedBox(
                        width: fullWidth ? double.infinity : 280,
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSoft,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.strokeStrong),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      snapshot['name']?.toString() ?? 'Branch',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                  ),
                                  StatusBadge(
                                    label: active ? 'Active' : 'Inactive',
                                    color: active
                                        ? AppColors.success
                                        : AppColors.warning,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  if (_canSeeMemberData(visibility))
                                    _InlineBadge(
                                      label:
                                          '${snapshot['members_count'] ?? 0} members',
                                    ),
                                  if (_canSeeAttendance(visibility))
                                    _InlineBadge(
                                      label:
                                          '${snapshot['today_check_ins'] ?? 0} today',
                                    ),
                                  if (_canSeeBilling(visibility))
                                    _InlineBadge(
                                      label:
                                          'Dues ${_formatCurrency(snapshot['pending_dues'] ?? 0)}',
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          Wrap(spacing: 18, runSpacing: 18, children: _actionCards(context)),
          const SizedBox(height: 18),
          if (compact)
            Column(
              children: [
                for (var i = 0; i < panels.length; i++) ...[
                  if (i > 0) const SizedBox(height: 16),
                  panels[i],
                ],
              ],
            )
          else
            Wrap(
              spacing: 18,
              runSpacing: 18,
              children: panels,
            ),
        ],
      ),
    );
  }

  List<_MetricConfig> _gymMetrics(Map<String, dynamic> visibility) {
    final metrics = <_MetricConfig>[];
    final canSeeMembers = _canSeeMemberData(visibility);
    final canSeeBilling = _canSeeBilling(visibility);
    final canSeeAttendance = _canSeeAttendance(visibility);
    final canSeeTrainers = _canSeeTrainers(visibility);
    final canSeeTrials = _canSeeTrials(visibility);

    if (canSeeMembers) {
      metrics.addAll([
        _MetricConfig(
          'Total Members',
          '${dashboard['total_members'] ?? 0}',
          Icons.groups_rounded,
        ),
        _MetricConfig(
          'Active Members',
          '${dashboard['active_members'] ?? 0}',
          Icons.verified_user_rounded,
        ),
        _MetricConfig(
          'Expired Members',
          '${dashboard['expired_members'] ?? 0}',
          Icons.person_off_rounded,
        ),
        _MetricConfig(
          'Expiring Soon',
          '${dashboard['expiring_soon'] ?? dashboard['expiring_memberships'] ?? 0}',
          Icons.hourglass_top_rounded,
        ),
      ]);
    }

    if (canSeeAttendance) {
      metrics.add(
        _MetricConfig(
          'Today Check-ins',
          '${dashboard['today_check_ins'] ?? dashboard['today_checkins'] ?? 0}',
          Icons.qr_code_scanner_rounded,
        ),
      );
      if (dashboard['members_in_gym_count'] != null) {
        metrics.add(
          _MetricConfig(
            'In Gym Now',
            '${dashboard['members_in_gym_count']}',
            Icons.sensor_occupied_rounded,
          ),
        );
      }
      if (dashboard['pending_corrections_count'] != null) {
        metrics.add(
          _MetricConfig(
            'Pending Corrections',
            '${dashboard['pending_corrections_count']}',
            Icons.rule_rounded,
          ),
        );
      }
    }

    if (canSeeBilling) {
      metrics.addAll([
        _MetricConfig(
          'Pending Dues',
          _formatCurrency(dashboard['pending_dues'] ?? 0),
          Icons.warning_amber_rounded,
        ),
        _MetricConfig(
          'Overdue Dues',
          _formatCurrency(dashboard['overdue_dues'] ?? 0),
          Icons.error_outline_rounded,
        ),
        _MetricConfig(
          'Monthly Collection',
          _formatCurrency(
            dashboard['monthly_collection'] ?? dashboard['revenue'] ?? 0,
          ),
          Icons.currency_rupee_rounded,
        ),
        _MetricConfig(
          'Custom Fee Members',
          '${dashboard['custom_fee_members_count'] ?? 0}',
          Icons.tune_rounded,
        ),
      ]);
    }

    if (canSeeTrainers) {
      metrics.addAll([
        _MetricConfig(
          'Total Trainers',
          '${dashboard['total_trainers'] ?? 0}',
          Icons.fitness_center_rounded,
        ),
        _MetricConfig(
          'Trainer Ratio',
          dashboard['trainer_member_ratio']?.toString() ?? '--',
          Icons.balance_rounded,
        ),
      ]);
    }

    if (canSeeTrials) {
      metrics.add(
        _MetricConfig(
          'Pending Trials',
          '${dashboard['pending_trial_requests'] ?? dashboard['trial_requests_waiting'] ?? 0}',
          Icons.flag_rounded,
        ),
      );
    }

    return metrics;
  }

  List<_MetricConfig> _platformMetrics(Map<String, dynamic> stats) {
    return <_MetricConfig>[
      _MetricConfig(
        'Total Gyms',
        '${stats['total_gyms'] ?? 0}',
        Icons.store_mall_directory_rounded,
      ),
      _MetricConfig(
        'Active Gyms',
        '${stats['active_gyms'] ?? 0}',
        Icons.verified_rounded,
      ),
      _MetricConfig(
        'Pending Approvals',
        '${stats['pending_gym_approvals'] ?? 0}',
        Icons.approval_rounded,
      ),
      _MetricConfig(
        'Total Members',
        '${stats['total_members'] ?? 0}',
        Icons.groups_rounded,
      ),
      _MetricConfig(
        'Total Trainers',
        '${stats['total_trainers'] ?? 0}',
        Icons.fitness_center_rounded,
      ),
      _MetricConfig(
        'Total Branches',
        '${stats['total_branches'] ?? 0}',
        Icons.location_city_rounded,
      ),
      _MetricConfig(
        'Trial Requests',
        '${stats['total_trial_requests'] ?? 0}',
        Icons.flag_rounded,
      ),
      _MetricConfig(
        'Featured Gyms',
        '${stats['featured_gyms'] ?? 0}',
        Icons.workspace_premium_rounded,
      ),
      _MetricConfig(
        'Promoted Gyms',
        '${stats['promoted_gyms'] ?? 0}',
        Icons.trending_up_rounded,
      ),
    ];
  }

  List<Widget> _actionCards(BuildContext context) {
    if (role == 'platform_admin') {
      return [
        _ActionCenterCard(
          title: 'Add Gym',
          value: '${_map(dashboard['stats'])['total_gyms'] ?? 0}',
          description:
              'Jump into the platform gym workspace and onboard the next gym profile.',
          cta: 'Open Gyms',
          onTap: () => onOpenSection('Gyms'),
        ),
        _ActionCenterCard(
          title: 'Manage Facilities',
          value:
              '${_list(_map(dashboard['platform_activity'])['latest_facility_changes']).length}',
          description:
              'Review facility catalog changes and keep public gym metadata clean.',
          cta: 'Open Facilities',
          onTap: () => onOpenSection('Facilities'),
        ),
        _ActionCenterCard(
          title: 'Reports',
          value: '${_map(dashboard['stats'])['total_members'] ?? 0}',
          description:
              'Open platform-level reports for gyms, users, payments, attendance, and custom fees.',
          cta: 'Open Reports',
          onTap: () => onOpenSection('Reports'),
        ),
        _ActionCenterCard(
          title: 'Listings',
          value:
              '${(_map(dashboard['stats'])['featured_gyms'] ?? 0) + (_map(dashboard['stats'])['promoted_gyms'] ?? 0)}',
          description:
              'Control featured and promoted visibility from the listings workspace.',
          cta: 'Open Listings',
          onTap: () => onOpenSection('Listings'),
        ),
      ];
    }

    return [
      if (_canSeeMemberData(_map(dashboard['visibility'])))
        _ActionCenterCard(
          title: 'Memberships expiring this week',
          value:
              '${dashboard['expiring_soon'] ?? dashboard['expiring_memberships'] ?? 0}',
          description: 'Members needing renewal and outreach right away.',
          cta: 'View Members',
          onTap: () => onOpenSection('Members'),
        ),
      if (_canSeeBilling(_map(dashboard['visibility'])))
        _ActionCenterCard(
          title: 'Pending dues',
          value: _formatCurrency(dashboard['pending_dues'] ?? 0),
          description:
              'Collections to close across unpaid and partial memberships.',
          cta: 'Collect Payment',
          onTap: () => onOpenSection('Payments'),
        ),
      if (_canSeeTrials(_map(dashboard['visibility'])))
        _ActionCenterCard(
          title: 'Pending trial requests',
          value:
              '${dashboard['pending_trial_requests'] ?? dashboard['trial_requests_waiting'] ?? 0}',
          description:
              'Leads waiting for follow-up, assignment, and conversion.',
          cta: 'Review Trials',
          onTap: () => onOpenSection('Trial Requests'),
        ),
      if (_canSeeAttendance(_map(dashboard['visibility'])))
        _ActionCenterCard(
          title: 'Today check-ins',
          value:
              '${dashboard['today_check_ins'] ?? dashboard['today_checkins'] ?? 0}',
          description:
              'Track attendance momentum and spot missing member visits fast.',
          cta: 'Open Attendance',
          onTap: () => onOpenSection('Attendance'),
        ),
      if (_canSeeAttendance(_map(dashboard['visibility'])) &&
          dashboard['pending_corrections_count'] != null)
        _ActionCenterCard(
          title: 'Pending Corrections',
          value: '${dashboard['pending_corrections_count']}',
          description:
              'Attendance correction requests waiting for review and approval.',
          cta: 'Open Attendance',
          onTap: () => onOpenSection('Attendance'),
        ),
      if (_canSeeTrainers(_map(dashboard['visibility'])))
        _ActionCenterCard(
          title: 'Trainer capacity',
          value: '${dashboard['overloaded_trainers_count'] ?? 0}',
          description:
              'Review trainer load and rebalance active member assignments.',
          cta: 'Open Trainers',
          onTap: () => onOpenSection('Trainers'),
        ),
    ];
  }

  List<Widget> _sectionPanels(BuildContext context) {
    if (role == 'platform_admin') {
      final activity = _map(dashboard['platform_activity']);
      return [
        _DashboardSectionPanel(
          title: 'Pending gym approvals',
          items: _list(dashboard['pending_gym_approvals']).map((item) {
            return _DashboardLineItem(
              title: item['name']?.toString() ?? 'Gym',
              subtitle:
                  '${item['owner_name'] ?? 'Unassigned'} • ${item['city'] ?? 'N/A'} • ${prettyDateTime(item['submitted_at'])}',
              trailing: _dashboardTitleCase(
                item['status']?.toString() ?? 'pending',
              ),
            );
          }).toList(),
          emptyTitle: 'No gyms waiting approval',
          emptyMessage:
              'New gym submissions will appear here when approval is needed.',
        ),
        _DashboardSectionPanel(
          title: 'Recently added gyms',
          items: _list(dashboard['recently_added_gyms']).map((item) {
            final badges = <String>[
              if (item['is_verified'] == true) 'Verified',
              if (item['is_featured'] == true) 'Featured',
              if (item['is_promoted'] == true) 'Promoted',
            ];
            return _DashboardLineItem(
              title: item['name']?.toString() ?? 'Gym',
              subtitle:
                  '${item['city'] ?? 'N/A'} • ${item['owner_name'] ?? 'Unassigned'}${badges.isEmpty ? '' : ' • ${badges.join(' • ')}'}',
              trailing: _dashboardTitleCase(
                item['status']?.toString() ?? 'active',
              ),
            );
          }).toList(),
          emptyTitle: 'No recent gyms',
          emptyMessage: 'Newly onboarded gyms will appear here.',
        ),
        _DashboardSectionPanel(
          title: 'Platform activity',
          items: [
            ..._list(activity['latest_gym_approvals']).map((item) {
              return _DashboardLineItem(
                title: item['title']?.toString() ?? 'Gym approval updated',
                subtitle:
                    '${item['description'] ?? 'Activity recorded'} • ${item['actor_name'] ?? 'System'}',
                trailing: prettyDateTime(item['occurred_at']),
              );
            }),
            ..._list(activity['latest_gym_creations']).map((item) {
              return _DashboardLineItem(
                title: item['title']?.toString() ?? 'Gym created',
                subtitle:
                    '${item['description'] ?? 'Activity recorded'} • ${item['actor_name'] ?? 'System'}',
                trailing: prettyDateTime(item['occurred_at']),
              );
            }),
            ..._list(activity['latest_feature_promote_changes']).map((item) {
              return _DashboardLineItem(
                title: item['title']?.toString() ?? 'Listing updated',
                subtitle:
                    '${item['description'] ?? 'Activity recorded'} • ${item['actor_name'] ?? 'System'}',
                trailing: prettyDateTime(item['occurred_at']),
              );
            }),
            ..._list(activity['latest_facility_changes']).map((item) {
              return _DashboardLineItem(
                title: item['title']?.toString() ?? 'Facility updated',
                subtitle:
                    '${item['description'] ?? 'Activity recorded'} • ${item['actor_name'] ?? 'System'}',
                trailing: prettyDateTime(item['occurred_at']),
              );
            }),
          ],
          emptyTitle: 'No recent activity',
          emptyMessage:
              'Platform audit activity will appear here as gyms and listings change.',
        ),
      ];
    }

    return [
      if (_canSeeMemberData(_map(dashboard['visibility'])))
        _DashboardSectionPanel(
          title: 'Member pulse',
          lines: [
            'Total members: ${dashboard['total_members'] ?? 0}',
            'Active members: ${dashboard['active_members'] ?? 0}',
            'Expired members: ${dashboard['expired_members'] ?? 0}',
            'Expiring soon: ${dashboard['expiring_soon'] ?? dashboard['expiring_memberships'] ?? 0}',
          ],
        ),
      if (_canSeeMemberData(_map(dashboard['visibility'])))
        _DashboardSectionPanel(
          title: 'Expiring memberships',
          items: _list(dashboard['expiring_memberships_list']).map((item) {
            return _DashboardLineItem(
              title: item['member_name']?.toString() ?? 'Member',
              subtitle:
                  '${item['plan_name'] ?? 'Membership'} • expires ${item['expiry_date'] ?? 'soon'}',
              trailing: _formatCurrency(item['due_amount'] ?? 0),
            );
          }).toList(),
          emptyTitle: 'No renewals due',
          emptyMessage: 'No memberships expire within the next seven days.',
        ),
      if (_canSeeBilling(_map(dashboard['visibility'])))
        _DashboardSectionPanel(
          title: 'Pending dues',
          items: _list(dashboard['pending_dues_list']).map((item) {
            return _DashboardLineItem(
              title: item['member_name']?.toString() ?? 'Member',
              subtitle: 'Due date ${item['due_date'] ?? 'pending'}',
              trailing: _formatCurrency(item['due_amount'] ?? 0),
            );
          }).toList(),
          emptyTitle: 'No pending dues',
          emptyMessage: 'Collections are clear for the current scope.',
        ),
      if (_canSeeTrials(_map(dashboard['visibility'])))
        _DashboardSectionPanel(
          title: 'Pending trial requests',
          items: _list(dashboard['trial_requests_waiting_list']).map((item) {
            return _DashboardLineItem(
              title: item['name']?.toString() ?? 'Trial request',
              subtitle:
                  'Preferred ${item['preferred_date'] ?? 'any day'}${item['preferred_time'] != null ? ' • ${item['preferred_time']}' : ''}',
              trailing: _dashboardTitleCase(
                item['status']?.toString() ?? 'pending',
              ),
            );
          }).toList(),
          emptyTitle: 'No trials waiting',
          emptyMessage:
              'New trial leads will appear here when members request a visit.',
        ),
      if (_canSeeAttendance(_map(dashboard['visibility'])) ||
          _canSeeMemberData(_map(dashboard['visibility'])))
        _DashboardSectionPanel(
          title: 'Retention watch',
          lines: [
            'Today check-ins: ${dashboard['today_check_ins'] ?? dashboard['today_checkins'] ?? 0}',
            'Inactive members: ${dashboard['inactive_members_count'] ?? 0}',
            'Members without trainer: ${dashboard['members_without_trainer_count'] ?? 0}',
            'High risk members: ${dashboard['high_risk_engagement_count'] ?? 0}',
          ],
        ),
      if (_canSeeTrainers(_map(dashboard['visibility'])))
        _DashboardSectionPanel(
          title: 'Trainer load alerts',
          items: _list(dashboard['overloaded_trainers_list']).map((item) {
            return _DashboardLineItem(
              title: item['name']?.toString() ?? 'Trainer',
              subtitle:
                  '${item['assigned_members_count'] ?? 0} assigned members',
            );
          }).toList(),
          emptyTitle: 'No load alerts',
          emptyMessage:
              'Trainer capacity is balanced across the current scope.',
        ),
      if (_canSeeBilling(_map(dashboard['visibility'])))
        _DashboardSectionPanel(
          title: 'Custom fee reviews',
          items: _list(dashboard['pending_custom_fee_review_list']).map((item) {
            return _DashboardLineItem(
              title: item['member_name']?.toString() ?? 'Member',
              subtitle:
                  item['custom_fee_reason']?.toString() ?? 'Reason pending',
              trailing: _formatCurrency(item['custom_fee_amount'] ?? 0),
            );
          }).toList(),
          emptyTitle: 'No custom fee reviews',
          emptyMessage: 'There are no pending custom fee reviews right now.',
        ),
    ];
  }

  bool _isGymRole() => role != 'platform_admin';

  bool _canSeeBilling(Map<String, dynamic> visibility) =>
      !_isGymRole() ||
      visibility['billing'] == true ||
      appUser.activeRole == 'gym_owner';

  bool _canSeeAttendance(Map<String, dynamic> visibility) =>
      !_isGymRole() ||
      visibility['attendance'] == true ||
      appUser.activeRole == 'gym_owner';

  bool _canSeeMemberData(Map<String, dynamic> visibility) =>
      !_isGymRole() ||
      visibility['members_view'] == true ||
      visibility['manage_members_action'] == true ||
      appUser.activeRole == 'gym_owner';

  bool _canSeeTrainers(Map<String, dynamic> visibility) =>
      !_isGymRole() ||
      visibility['trainers'] == true ||
      appUser.activeRole == 'gym_owner';

  bool _canSeeTrials(Map<String, dynamic> visibility) =>
      !_isGymRole() ||
      visibility['trials'] == true ||
      appUser.activeRole == 'gym_owner';

  List<_QuickDashboardAction> _gymQuickActions() {
    final visibility = _map(dashboard['visibility']);
    final actions = <_QuickDashboardAction>[];

    if (visibility['manage_members_action'] == true ||
        appUser.activeRole == 'gym_owner') {
      actions.add(
        _QuickDashboardAction(
          label: 'Add Member',
          icon: Icons.person_add_alt_1_rounded,
          onPressed: () => onOpenForm(_AdminFormType.member),
        ),
      );
    }

    if (_canSeeBilling(visibility) &&
        (visibility['collect_payment_action'] == true ||
            appUser.activeRole == 'gym_owner')) {
      actions.add(
        _QuickDashboardAction(
          label: 'Collect Payment',
          icon: Icons.payments_rounded,
          onPressed: () => onOpenForm(_AdminFormType.payment),
        ),
      );
    }

    if (_canSeeAttendance(visibility) &&
        (visibility['manage_attendance_action'] == true ||
            appUser.activeRole == 'gym_owner')) {
      actions.add(
        _QuickDashboardAction(
          label: 'Mark Attendance',
          icon: Icons.qr_code_scanner_rounded,
          onPressed: () => onOpenForm(_AdminFormType.manualAttendance),
        ),
      );
    }

    if ((visibility['send_announcements_action'] == true ||
        appUser.activeRole == 'gym_owner')) {
      actions.add(
        _QuickDashboardAction(
          label: 'Send Announcement',
          icon: Icons.campaign_rounded,
          onPressed: () => onOpenForm(_AdminFormType.announcement),
        ),
      );
    }

    if (_canSeeTrainers(visibility) &&
        (visibility['manage_trainers_action'] == true ||
            appUser.activeRole == 'gym_owner')) {
      actions.add(
        _QuickDashboardAction(
          label: 'Add Trainer',
          icon: Icons.fitness_center_rounded,
          onPressed: () => onOpenForm(_AdminFormType.trainer),
        ),
      );
    }

    if (visibility['manage_plans_action'] == true ||
        appUser.activeRole == 'gym_owner') {
      actions.add(
        _QuickDashboardAction(
          label: 'Create Plan',
          icon: Icons.workspace_premium_rounded,
          onPressed: () => onOpenForm(_AdminFormType.plan),
        ),
      );
    }

    return actions;
  }

  List<Map<String, dynamic>> _list(Object? value) {
    return (value as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Map<String, dynamic> _map(Object? value) {
    return Map<String, dynamic>.from(value as Map? ?? const {});
  }
}

class _QuickDashboardAction {
  const _QuickDashboardAction({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
}

class _ActionCenterCard extends StatelessWidget {
  const _ActionCenterCard({
    required this.title,
    required this.value,
    required this.description,
    required this.cta,
    required this.onTap,
  });

  final String title;
  final String value;
  final String description;
  final String cta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fullWidth = MediaQuery.sizeOf(context).width < 600;
    return SizedBox(
      width: fullWidth ? double.infinity : 290,
      child: PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Text(value, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 10),
            Text(description, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            AppPrimaryButton(label: cta, onPressed: onTap),
          ],
        ),
      ),
    );
  }
}

class _DashboardSectionPanel extends StatelessWidget {
  const _DashboardSectionPanel({
    required this.title,
    this.lines = const [],
    this.items = const [],
    this.emptyTitle,
    this.emptyMessage,
  });

  final String title;
  final List<String> lines;
  final List<_DashboardLineItem> items;
  final String? emptyTitle;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context) {
    final fullWidth = MediaQuery.sizeOf(context).width < 600;
    return SizedBox(
      width: fullWidth ? double.infinity : 360,
      child: PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            if (lines.isNotEmpty)
              ...lines.map(
                (line) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    line,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ),
            if (items.isNotEmpty)
              ...items.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: item,
                ),
              ),
            if (lines.isEmpty && items.isEmpty)
              EmptyState(
                title: emptyTitle ?? 'Nothing here yet',
                message: emptyMessage ?? 'No data available yet.',
              ),
          ],
        ),
      ),
    );
  }
}

class _DashboardLineItem extends StatelessWidget {
  const _DashboardLineItem({
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.strokeStrong),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          if (trailing != null)
            Text(trailing!, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }
}

class _GymOnboardingCard extends StatelessWidget {
  const _GymOnboardingCard({
    required this.onboarding,
    required this.visibleDestinationTitles,
    required this.onOpenStep,
  });

  final Map<String, dynamic> onboarding;
  final Set<String> visibleDestinationTitles;
  final ValueChanged<String> onOpenStep;

  bool _canAccessStep(Map<String, dynamic> step) {
    final targetTitle = _onboardingStepTargetTitle(
      step['key']?.toString() ?? '',
    );
    return visibleDestinationTitles.contains(targetTitle);
  }

  @override
  Widget build(BuildContext context) {
    final steps = (onboarding['steps'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final progress =
        ((onboarding['progress_percent'] as num?)?.toDouble() ?? 0) / 100;
    final nextStep = steps.cast<Map<String, dynamic>?>().firstWhere(
      (step) =>
          step != null &&
          (step['completed'] as bool?) != true &&
          _canAccessStep(step),
      orElse: () => null,
    );

    return RevealOnBuild(
      delay: const Duration(milliseconds: 70),
      child: PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Gym Setup Onboarding',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                StatusBadge(
                  label:
                      '${onboarding['completed_count'] ?? 0}/${onboarding['total_steps'] ?? steps.length} done',
                  color: AppColors.accent,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Complete the core setup checklist before handing the workspace to the full team.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 10,
                value: progress.clamp(0.0, 1.0),
                backgroundColor: AppColors.surfaceSoft,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AppColors.primaryBright,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            ...steps.map(
              (step) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: PremiumCard(
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color:
                              ((step['completed'] as bool? ?? false)
                                      ? AppColors.success
                                      : AppColors.warning)
                                  .withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          (step['completed'] as bool? ?? false)
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: (step['completed'] as bool? ?? false)
                              ? AppColors.success
                              : AppColors.warning,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          step['label']?.toString() ?? 'Setup step',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (!(step['completed'] as bool? ?? false) &&
                          _canAccessStep(step))
                        TextButton(
                          onPressed: () =>
                              onOpenStep(step['key']?.toString() ?? ''),
                          child: const Text('Open'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (nextStep != null) ...[
              const SizedBox(height: AppSpacing.sm),
              GradientButton(
                label:
                    'Continue: ${nextStep['label']?.toString() ?? 'Next setup step'}',
                onPressed: () => onOpenStep(nextStep['key']?.toString() ?? ''),
                expanded: true,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AdminDashboardSkeleton extends StatelessWidget {
  const _AdminDashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        children: const [
          SkeletonDashboardGrid(),
          SizedBox(height: 20),
          SkeletonReportsTable(rows: 4, columns: 5),
          SizedBox(height: 20),
          SkeletonNotificationsList(items: 4),
        ],
      ),
    );
  }
}

Future<void> _pickIsoDateInto(
  BuildContext context,
  TextEditingController controller, {
  DateTime? firstDate,
  DateTime? lastDate,
  VoidCallback? onChanged,
}) async {
  final now = DateTime.now();
  final parsed = DateTime.tryParse(controller.text.trim());
  final minDate = firstDate ?? DateTime(2000);
  final maxDate = lastDate ?? DateTime(now.year + 10, 12, 31);
  var initial = parsed ?? now;
  if (initial.isBefore(minDate)) initial = minDate;
  if (initial.isAfter(maxDate)) initial = maxDate;
  final picked = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: minDate,
    lastDate: maxDate,
  );
  if (picked == null) return;
  controller.text = DateFormat('yyyy-MM-dd').format(picked);
  onChanged?.call();
}

Future<void> _pickDateTimeInto(
  BuildContext context,
  TextEditingController controller, {
  String pattern = 'yyyy-MM-dd HH:mm:ss',
  VoidCallback? onChanged,
}) async {
  final now = DateTime.now();
  final raw = controller.text.trim();
  final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T')) ?? now;
  final date = await showDatePicker(
    context: context,
    initialDate: parsed,
    firstDate: DateTime(2000),
    lastDate: DateTime(now.year + 5, 12, 31),
  );
  if (date == null || !context.mounted) return;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(parsed),
  );
  if (time == null) return;
  final combined = DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  );
  controller.text = DateFormat(pattern).format(combined);
  onChanged?.call();
}

enum _BillingWorkspaceTab {
  allPayments,
  collectPayment,
  pendingDues,
  overdue,
  partialPayments,
  paid,
  financeLedger,
}

class _PaymentsAndDuesSection extends StatefulWidget {
  const _PaymentsAndDuesSection({
    super.key,
    required this.appUser,
    required this.repository,
    required this.onOpenForm,
    required this.onOpenMemberDetail,
    required this.canCollectPayment,
    this.initialTab = _BillingWorkspaceTab.allPayments,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final _BillingWorkspaceTab initialTab;
  final bool canCollectPayment;
  final Future<void> Function(
    _AdminFormType? type, {
    Map<String, dynamic>? prefill,
  })
  onOpenForm;
  final Future<void> Function(Map<String, dynamic>) onOpenMemberDetail;

  @override
  State<_PaymentsAndDuesSection> createState() =>
      _PaymentsAndDuesSectionState();
}

class _PaymentsAndDuesSectionState extends State<_PaymentsAndDuesSection> {
  final TextEditingController _searchController = TextEditingController();
  late _BillingWorkspaceTab _selectedTab = widget.initialTab;
  final List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;
  int _page = 1;
  int _lastPage = 1;
  String _paymentMode = '';
  bool _paymentActionBusy = false;
  String _ledgerDirection = '';
  String _ledgerEntryType = '';
  Map<String, dynamic> _ledgerSummary = const {};
  bool _ledgerExportBusy = false;
  _BillingDueSummary _cachedDueSummary = const _BillingDueSummary(
    pending: 0,
    overdue: 0,
    memberCount: 0,
  );

  bool get _hasMore => _page < _lastPage;

  bool get _canCollectPayment => widget.canCollectPayment;

  @override
  void initState() {
    super.initState();
    _loadDueSummary();
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadDueSummary() async {
    try {
      final results = await Future.wait([
        widget.repository.fetchGymPaymentReports(),
        widget.repository.fetchGymDues(page: 1, perPage: 1),
      ]);
      if (!mounted) {
        return;
      }
      final reports = results[0] as Map<String, dynamic>;
      final duesResponse =
          results[1] as PaginatedResponse<Map<String, dynamic>>;
      setState(() {
        _cachedDueSummary = _BillingDueSummary(
          pending: _toDouble(reports['pending_dues']),
          overdue: _toDouble(reports['overdue_dues']),
          memberCount: duesResponse.total,
        );
      });
    } catch (_) {
      // Fall back to existing cached summary on error
    }
  }

  Map<String, dynamic>? _ledgerQueryParameters() {
    final params = <String, dynamic>{};
    final search = _searchController.text.trim();
    if (search.isNotEmpty) {
      params['search'] = search;
      params['ledger_search'] = search;
    }
    if (_ledgerDirection.isNotEmpty) {
      params['direction'] = _ledgerDirection;
      params['ledger_direction'] = _ledgerDirection;
    }
    if (_ledgerEntryType.isNotEmpty) {
      params['entry_type'] = _ledgerEntryType;
      params['ledger_entry_type'] = _ledgerEntryType;
    }
    return params.isEmpty ? null : params;
  }

  Future<void> _exportLedgerCsv() async {
    setState(() => _ledgerExportBusy = true);
    try {
      final bytes = await widget.repository.exportGymLedgerEntries(
        filters: _ledgerQueryParameters(),
      );
      final stamp = DateFormat('yyyy-MM-dd').format(DateTime.now());
      await shareAdminExport(
        bytes: bytes,
        fileName: 'gym-finance-ledger-$stamp.csv',
        mimeType: 'text/csv',
      );
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      }
    } finally {
      if (mounted) {
        setState(() => _ledgerExportBusy = false);
      }
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _loadDueSummary();
    }
    if (_selectedTab == _BillingWorkspaceTab.collectPayment) {
      setState(() {
        _loading = false;
        _error = null;
        if (reset) {
          _items.clear();
          _page = 1;
          _lastPage = 1;
        }
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 1;
        _lastPage = 1;
        _items.clear();
      }
    });

    try {
      PaginatedResponse<Map<String, dynamic>> response;
      if (_selectedTab == _BillingWorkspaceTab.financeLedger) {
        final ledgerResult = await widget.repository
            .fetchGymLedgerEntriesWithMeta(
              page: _page,
              perPage: 20,
              queryParameters: _ledgerQueryParameters(),
            );
        response =
            ledgerResult['page'] as PaginatedResponse<Map<String, dynamic>>;
        _ledgerSummary = _recordMap(ledgerResult['summary']);
      } else if (_usesPaymentEndpoint()) {
        response = await widget.repository.fetchGymPayments(
          page: _page,
          perPage: 15,
          queryParameters: _queryParameters(),
        );
      } else {
        response = await widget.repository.fetchGymDues(
          page: _page,
          perPage: 15,
          queryParameters: _queryParameters(),
        );
      }

      if (!mounted) {
        return;
      }
      setState(() {
        if (_page == 1) {
          _items
            ..clear()
            ..addAll(response.items);
        } else {
          _items.addAll(response.items);
        }
        _page = response.currentPage;
        _lastPage = response.lastPage;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  bool _usesPaymentEndpoint() {
    return _selectedTab == _BillingWorkspaceTab.allPayments ||
        _selectedTab == _BillingWorkspaceTab.paid;
  }

  Map<String, dynamic>? _queryParameters() {
    final params = <String, dynamic>{};
    final search = _searchController.text.trim();
    if (search.isNotEmpty) {
      params['member_search'] = search;
      params['search'] = search;
    }

    if (_usesPaymentEndpoint() && _paymentMode.isNotEmpty) {
      params['payment_mode'] = _paymentMode;
    }

    switch (_selectedTab) {
      case _BillingWorkspaceTab.paid:
        params['payment_status'] = 'paid';
        break;
      case _BillingWorkspaceTab.overdue:
        params['overdue_only'] = true;
        params['payment_status'] = 'overdue';
        break;
      case _BillingWorkspaceTab.partialPayments:
        params['payment_status'] = 'partial';
        break;
      case _BillingWorkspaceTab.pendingDues:
        params['exclude_overdue'] = 1;
        break;
      case _BillingWorkspaceTab.allPayments:
      case _BillingWorkspaceTab.collectPayment:
      case _BillingWorkspaceTab.financeLedger:
        break;
    }

    return params.isEmpty ? null : params;
  }

  Future<void> _openCollectPaymentForRecord(Map<String, dynamic> item) async {
    final member = _recordMap(item['member']);
    final membership = _recordMap(item['membership']);
    await widget.onOpenForm(
      _AdminFormType.payment,
      prefill: {
        'member_id':
            (item['member_id'] as num?)?.toInt() ??
            (member['id'] as num?)?.toInt(),
        'member_membership_id':
            (item['member_membership_id'] as num?)?.toInt() ??
            (membership['id'] as num?)?.toInt() ??
            (item['id'] as num?)?.toInt(),
      },
    );
    await _load(reset: true);
  }

  Future<void> _openMemberHistory(Map<String, dynamic> item) async {
    final member = _recordMap(item['member']);
    final memberId =
        (item['member_id'] as num?)?.toInt() ?? (member['id'] as num?)?.toInt();
    if (memberId == null) {
      return;
    }
    await widget.onOpenMemberDetail({
      'id': memberId,
      'name': member['name'] ?? item['member_name'] ?? 'Member',
      'email': member['email'] ?? '',
      'member_profile': {
        'current_membership_id':
            (item['member_membership_id'] as num?)?.toInt() ??
            (item['id'] as num?)?.toInt(),
      },
    });
  }

  Future<void> _reversePayment(Map<String, dynamic> payment) async {
    final paymentId = (payment['id'] as num?)?.toInt();
    if (paymentId == null) return;
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => DisposableControllerScope(
        controllers: [reasonController],
        child: AlertDialog(
          title: const Text('Reverse payment'),
          content: TextField(
            controller: reasonController,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Reason for reversal'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, reasonController.text.trim()),
              child: const Text('Reverse payment'),
            ),
          ],
        ),
      ),
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    setState(() => _paymentActionBusy = true);
    try {
      await widget.repository.reversePayment(paymentId, reason: reason);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Payment reversed.')));
      await _load(reset: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    } finally {
      if (mounted) setState(() => _paymentActionBusy = false);
    }
  }

  Future<void> _shareInvoice(Map<String, dynamic> payment) async {
    final paymentId = (payment['id'] as num?)?.toInt();
    if (paymentId == null) return;
    setState(() => _paymentActionBusy = true);
    try {
      final bytes = await widget.repository.fetchPaymentInvoice(paymentId);
      if (!mounted) return;
      final receipt =
          payment['receipt_number']?.toString() ?? 'payment-$paymentId';
      await shareAdminExport(
        bytes: bytes,
        fileName: 'gym-invoice-$receipt.pdf',
        mimeType: 'application/pdf',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    } finally {
      if (mounted) setState(() => _paymentActionBusy = false);
    }
  }

  Future<void> _showLedgerEntryForm() async {
    final category = TextEditingController();
    final title = TextEditingController();
    final amount = TextEditingController();
    final reference = TextEditingController();
    final occurredAt = TextEditingController(
      text: DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
    );
    final description = TextEditingController();
    var entryType = 'expense';
    var paymentMode = 'cash';
    var adjustmentDirection = 'outflow';
    int? branchId = widget.repository.activeBranchId;
    List<Map<String, dynamic>> branches = const [];
    try {
      branches = (await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      )).items;
    } catch (_) {
      // The current API scope still accepts an unassigned gym-wide entry.
    }
    if (!branches.any((b) => (b['id'] as num?)?.toInt() == branchId)) {
      branchId = null;
    }
    if (!mounted) return;
    final formKey = GlobalKey<FormState>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [
          category,
          title,
          amount,
          reference,
          occurredAt,
          description,
        ],
        child: StatefulBuilder(
          builder: (context, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              22,
              22,
              MediaQuery.of(context).viewInsets.bottom + 22,
            ),
            child: Form(
              key: formKey,
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text(
                    'New ledger entry',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: entryType,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Entry type'),
                    items: const [
                      DropdownMenuItem(
                        value: 'expense',
                        child: Text('Expense'),
                      ),
                      DropdownMenuItem(
                        value: 'other_income',
                        child: Text('Other income'),
                      ),
                      DropdownMenuItem(value: 'refund', child: Text('Refund')),
                      DropdownMenuItem(
                        value: 'adjustment',
                        child: Text('Adjustment'),
                      ),
                    ],
                    onChanged: (value) =>
                        setSheetState(() => entryType = value ?? 'expense'),
                  ),
                  if (entryType == 'adjustment') ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: adjustmentDirection,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Direction'),
                      items: const [
                        DropdownMenuItem(
                          value: 'inflow',
                          child: Text('Money in'),
                        ),
                        DropdownMenuItem(
                          value: 'outflow',
                          child: Text('Money out'),
                        ),
                      ],
                      onChanged: (value) => setSheetState(
                        () => adjustmentDirection = value ?? 'outflow',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: category,
                    decoration: const InputDecoration(labelText: 'Category *'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a category'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Title *'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a title'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Amount *'),
                    validator: (value) =>
                        (double.tryParse(value ?? '') ?? 0) <= 0
                        ? 'Enter an amount greater than zero'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: reference,
                    decoration: const InputDecoration(
                      labelText: 'Reference / receipt # (optional)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: occurredAt,
                    readOnly: true,
                    onTap: () => _pickDateTimeInto(
                      context,
                      occurredAt,
                      onChanged: () => setSheetState(() {}),
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Date and time *',
                      suffixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: paymentMode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Payment mode',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'upi', child: Text('UPI')),
                      DropdownMenuItem(value: 'card', child: Text('Card')),
                      DropdownMenuItem(value: 'bank', child: Text('Bank')),
                    ],
                    onChanged: (value) =>
                        setSheetState(() => paymentMode = value ?? 'cash'),
                  ),
                  if (branches.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      initialValue: branchId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Branch'),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('Gym wide'),
                        ),
                        ...branches.map(
                          (branch) => DropdownMenuItem(
                            value: (branch['id'] as num).toInt(),
                            child: Text(branch['name']?.toString() ?? 'Branch'),
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          setSheetState(() => branchId = value),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: description,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      final navigator = Navigator.of(sheetContext);
                      try {
                        await widget.repository.createGymLedgerEntry({
                          'entry_type': entryType,
                          if (entryType == 'adjustment')
                            'adjustment_direction': adjustmentDirection,
                          'category': category.text.trim(),
                          'title': title.text.trim(),
                          'amount': double.parse(amount.text.trim()),
                          'payment_mode': paymentMode,
                          'occurred_at': occurredAt.text.trim(),
                          if (reference.text.trim().isNotEmpty)
                            'reference': reference.text.trim(),
                          'description': description.text.trim(),
                          if (branchId != null) 'branch_id': branchId,
                        });
                        if (sheetContext.mounted) navigator.pop();
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            const SnackBar(
                              content: Text('Ledger entry recorded.'),
                            ),
                          );
                          await _load(reset: true);
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(content: Text(userFacingError(e))),
                          );
                        }
                      }
                    },
                    child: const Text('Record entry'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _reverseLedgerEntry(Map<String, dynamic> entry) async {
    final id = (entry['id'] as num?)?.toInt();
    if (id == null) return;
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => DisposableControllerScope(
        controllers: [reasonController],
        child: AlertDialog(
          title: const Text('Reverse ledger entry'),
          content: TextField(
            controller: reasonController,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Reason *'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, reasonController.text.trim()),
              child: const Text('Reverse'),
            ),
          ],
        ),
      ),
    );
    if (reason == null || reason.isEmpty || !mounted) return;
    try {
      await widget.repository.reverseGymLedgerEntry(id, reason: reason);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Ledger entry reversed.')));
        await _load(reset: true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dueSummary = _dueSummary();
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView(
        key: const PageStorageKey('billing-workspace'),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _MiniHighlight(
                      label: 'Due members',
                      value: '${dueSummary.memberCount}',
                    ),
                    _MiniHighlight(
                      label: 'Pending dues',
                      value: _formatCurrency(dueSummary.pending),
                    ),
                    _MiniHighlight(
                      label: 'Overdue dues',
                      value: _formatCurrency(dueSummary.overdue),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<_BillingWorkspaceTab>(
                  initialValue: _selectedTab,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Billing view'),
                  items: [
                    for (final tab in _BillingWorkspaceTab.values)
                      if (tab != _BillingWorkspaceTab.collectPayment ||
                          _canCollectPayment)
                        DropdownMenuItem(
                          value: tab,
                          child: Text(_billingTabLabel(tab)),
                        ),
                  ],
                  onChanged: (tab) {
                    if (tab == null || tab == _selectedTab) return;
                    setState(() => _selectedTab = tab);
                    _load(reset: true);
                  },
                ),
                if (_selectedTab == _BillingWorkspaceTab.financeLedger) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _MiniHighlight(
                            label: 'Inflow',
                            value: _formatCurrency(
                              _ledgerSummary['inflow'] ?? 0,
                            ),
                          ),
                          _MiniHighlight(
                            label: 'Outflow',
                            value: _formatCurrency(
                              _ledgerSummary['outflow'] ?? 0,
                            ),
                          ),
                          _MiniHighlight(
                            label: 'Net',
                            value: _formatCurrency(_ledgerSummary['net'] ?? 0),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _ledgerExportBusy
                                ? null
                                : _exportLedgerCsv,
                            icon: _ledgerExportBusy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.download_rounded),
                            label: const Text('Export Ledger CSV'),
                          ),
                          if (_canCollectPayment)
                            AppPrimaryButton(
                              onPressed: _paymentActionBusy
                                  ? null
                                  : _showLedgerEntryForm,
                              icon: Icons.add_rounded,
                              label: 'New ledger entry',
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_selectedTab == _BillingWorkspaceTab.collectPayment)
            _BillingCollectPaymentTab(
              appUser: widget.appUser,
              repository: widget.repository,
              canCollectPayment: _canCollectPayment,
              onPaymentRecorded: () => _load(reset: true),
            )
          else ...[
            if (_selectedTab == _BillingWorkspaceTab.financeLedger)
              LayoutBuilder(
                builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 520;
                  const entryTypeValues = <String>[
                    '',
                    'membership_collection',
                    'payroll',
                    'expense',
                    'other_income',
                    'refund',
                    'adjustment',
                  ];
                  final searchField = TextField(
                    controller: _searchController,
                    onSubmitted: (_) => _load(reset: true),
                    decoration: const InputDecoration(
                      hintText: 'Search ledger title, category, or notes',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  );
                  final directionField = DropdownButtonFormField<String>(
                    initialValue:
                        const [
                          '',
                          'inflow',
                          'outflow',
                        ].contains(_ledgerDirection)
                        ? _ledgerDirection
                        : '',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Direction'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('All')),
                      DropdownMenuItem(value: 'inflow', child: Text('Inflow')),
                      DropdownMenuItem(
                        value: 'outflow',
                        child: Text('Outflow'),
                      ),
                    ],
                    onChanged: (value) {
                      setState(() => _ledgerDirection = value ?? '');
                      _load(reset: true);
                    },
                  );
                  final entryTypeField = DropdownButtonFormField<String>(
                    initialValue: entryTypeValues.contains(_ledgerEntryType)
                        ? _ledgerEntryType
                        : '',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Entry type'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('All')),
                      DropdownMenuItem(
                        value: 'membership_collection',
                        child: Text('Membership collection'),
                      ),
                      DropdownMenuItem(
                        value: 'payroll',
                        child: Text('Payroll'),
                      ),
                      DropdownMenuItem(
                        value: 'expense',
                        child: Text('Expense'),
                      ),
                      DropdownMenuItem(
                        value: 'other_income',
                        child: Text('Other income'),
                      ),
                      DropdownMenuItem(value: 'refund', child: Text('Refund')),
                      DropdownMenuItem(
                        value: 'adjustment',
                        child: Text('Adjustment'),
                      ),
                    ],
                    onChanged: (value) {
                      setState(() => _ledgerEntryType = value ?? '');
                      _load(reset: true);
                    },
                  );
                  if (narrow) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        searchField,
                        const SizedBox(height: 12),
                        directionField,
                        const SizedBox(height: 12),
                        entryTypeField,
                      ],
                    );
                  }
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(width: 320, child: searchField),
                      SizedBox(width: 180, child: directionField),
                      SizedBox(width: 220, child: entryTypeField),
                    ],
                  );
                },
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 520;
                  final searchField = TextField(
                    controller: _searchController,
                    onSubmitted: (_) => _load(reset: true),
                    decoration: const InputDecoration(
                      hintText: 'Search member by name, email, or phone',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  );
                  if (!_usesPaymentEndpoint()) {
                    return searchField;
                  }
                  final modeField = DropdownButtonFormField<String>(
                    initialValue:
                        const [
                          '',
                          'cash',
                          'upi',
                          'card',
                          'bank',
                        ].contains(_paymentMode)
                        ? (_paymentMode.isEmpty ? null : _paymentMode)
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Payment mode',
                    ),
                    items: const [
                      DropdownMenuItem<String>(
                        value: '',
                        child: Text('All modes'),
                      ),
                      DropdownMenuItem<String>(
                        value: 'cash',
                        child: Text('Cash'),
                      ),
                      DropdownMenuItem<String>(
                        value: 'upi',
                        child: Text('UPI'),
                      ),
                      DropdownMenuItem<String>(
                        value: 'card',
                        child: Text('Card'),
                      ),
                      DropdownMenuItem<String>(
                        value: 'bank',
                        child: Text('Bank'),
                      ),
                    ],
                    onChanged: (value) {
                      setState(() => _paymentMode = value ?? '');
                      _load(reset: true);
                    },
                  );
                  if (narrow) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        searchField,
                        const SizedBox(height: 12),
                        modeField,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: searchField),
                      const SizedBox(width: 12),
                      SizedBox(width: 180, child: modeField),
                    ],
                  );
                },
              ),
            const SizedBox(height: 16),
            _isPermissionError(_error)
                ? const EmptyState(
                    title: 'Permission denied',
                    message:
                        'The current role needs view_billing access to review payments and dues.',
                    icon: Icons.lock_outline_rounded,
                  )
                : AsyncStateView(
                    isLoading: _loading && _items.isEmpty,
                    error: _error,
                    onRetry: () => _load(reset: true),
                    loadingChild: const SkeletonHistoryList(items: 4),
                    isEmpty: _items.isEmpty && !_loading,
                    emptyTitle: _selectedTab == _BillingWorkspaceTab.paid
                        ? 'No paid payments yet'
                        : _selectedTab == _BillingWorkspaceTab.financeLedger
                        ? 'No finance ledger entries'
                        : _selectedTab == _BillingWorkspaceTab.overdue
                        ? 'No overdue dues'
                        : _selectedTab == _BillingWorkspaceTab.partialPayments
                        ? 'No partial payments'
                        : _selectedTab == _BillingWorkspaceTab.pendingDues
                        ? 'No pending dues'
                        : 'No payments recorded',
                    emptyMessage:
                        _selectedTab == _BillingWorkspaceTab.pendingDues
                        ? 'Outstanding dues will appear here when memberships still have a remaining balance.'
                        : 'This billing view does not have any records for the current filters yet.',
                    emptyIcon: Icons.payments_outlined,
                    child: ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _items.length + (_hasMore ? 1 : 0),
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index >= _items.length) {
                          return Center(
                            child: OutlinedButton(
                              onPressed: () {
                                setState(() => _page += 1);
                                _load();
                              },
                              child: const Text('Load more'),
                            ),
                          );
                        }

                        final item = _items[index];
                        return RevealOnBuild(
                          delay: Duration(milliseconds: 40 * (index % 8)),
                          child:
                              _selectedTab == _BillingWorkspaceTab.financeLedger
                              ? _GymLedgerEntryCard(
                                  entry: item,
                                  onReverse:
                                      _canCollectPayment &&
                                          item['status'] == 'posted' &&
                                          item['source_type'] == 'manual'
                                      ? () => _reverseLedgerEntry(item)
                                      : null,
                                )
                              : _usesPaymentEndpoint()
                              ? _GymPaymentRecordCard(
                                  item: item,
                                  onOpenMemberHistory: () =>
                                      _openMemberHistory(item),
                                  onInvoice: () => _shareInvoice(item),
                                  onReverse:
                                      _canCollectPayment &&
                                          item['status'] == 'recorded'
                                      ? () => _reversePayment(item)
                                      : null,
                                  busy: _paymentActionBusy,
                                )
                              : _GymDueRecordCard(
                                  item: item,
                                  canCollectPayment: _canCollectPayment,
                                  onCollectPayment: () =>
                                      _openCollectPaymentForRecord(item),
                                  onOpenMemberHistory: () =>
                                      _openMemberHistory(item),
                                ),
                        );
                      },
                    ),
                  ),
          ],
        ],
      ),
    );
  }

  _BillingDueSummary _dueSummary() => _cachedDueSummary;

  String _billingTabLabel(_BillingWorkspaceTab tab) {
    switch (tab) {
      case _BillingWorkspaceTab.allPayments:
        return 'All Payments';
      case _BillingWorkspaceTab.collectPayment:
        return 'Collect Payment';
      case _BillingWorkspaceTab.pendingDues:
        return 'Pending Dues';
      case _BillingWorkspaceTab.overdue:
        return 'Overdue';
      case _BillingWorkspaceTab.partialPayments:
        return 'Partial Payments';
      case _BillingWorkspaceTab.paid:
        return 'Paid';
      case _BillingWorkspaceTab.financeLedger:
        return 'Finance Ledger';
    }
  }
}

class _BillingCollectPaymentTab extends StatefulWidget {
  const _BillingCollectPaymentTab({
    required this.appUser,
    required this.repository,
    required this.canCollectPayment,
    required this.onPaymentRecorded,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final bool canCollectPayment;
  final Future<void> Function() onPaymentRecorded;

  @override
  State<_BillingCollectPaymentTab> createState() =>
      _BillingCollectPaymentTabState();
}

class _BillingCollectPaymentTabState extends State<_BillingCollectPaymentTab> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _dateController = TextEditingController(
    text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
  );
  final TextEditingController _notesController = TextEditingController();
  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _memberships = const [];
  List<Map<String, dynamic>> _history = const [];
  Map<String, dynamic> _membershipDetail = const {};
  bool _loading = true;
  bool _busy = false;
  bool _showSuccess = false;
  String? _error;
  int? _selectedMemberId;
  int? _selectedMembershipId;
  String _paymentMode = 'cash';

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _dateController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/members', perPage: 100),
        widget.repository.fetchGymDues(page: 1, perPage: 100),
      ]);
      if (!mounted) {
        return;
      }
      final loadedMembers = List<Map<String, dynamic>>.from(results[0].items);
      final seenMemberIds = loadedMembers
          .map((m) => (m['id'] as num?)?.toInt())
          .whereType<int>()
          .toSet();
      final dueMemberships = results[1].items;
      for (final due in dueMemberships) {
        final memberMap = _recordMap(due['member']);
        final memberId =
            (due['member_id'] as num?)?.toInt() ??
            (memberMap['id'] as num?)?.toInt();
        if (memberId != null && seenMemberIds.add(memberId)) {
          loadedMembers.add({
            'id': memberId,
            'name': memberMap['name'] ?? due['member_name'] ?? 'Member',
          });
        }
      }
      setState(() {
        _members = loadedMembers;
        _memberships = dueMemberships;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  List<Map<String, dynamic>> _availableMemberships() {
    final memberId = _selectedMemberId;
    if (memberId == null) return const [];
    return _memberships
        .where(
          (membership) => _paymentMembershipMemberId(membership) == memberId,
        )
        .toList();
  }

  Future<void> _loadMembershipContext(int membershipId) async {
    try {
      final detail = await widget.repository.fetchMembershipDetail(
        membershipId,
      );
      final history = await widget.repository.fetchPaymentHistory(membershipId);
      if (!mounted || _selectedMembershipId != membershipId) {
        return;
      }
      setState(() {
        _membershipDetail = Map<String, dynamic>.from(
          (detail['member_membership'] as Map?) ?? detail,
        );
        _history = history;
      });
    } catch (exception) {
      if (!mounted || _selectedMembershipId != membershipId) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final amount = double.tryParse(_amountController.text.trim()) ?? 0;
    if (!widget.canCollectPayment) {
      setState(
        () => _error =
            'The collect_payment permission is required to record a payment.',
      );
      return;
    }
    if (_selectedMembershipId == null ||
        !_availableMemberships().any(
          (item) => item['id'] == _selectedMembershipId,
        )) {
      setState(() => _error = 'Select an unpaid membership for this member.');
      return;
    }
    if (amount <= 0) {
      setState(() => _error = 'Enter a payment amount greater than zero.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _showSuccess = false;
    });
    try {
      await widget.repository.collectGymPayment({
        'member_id': _selectedMemberId,
        'member_membership_id': _selectedMembershipId,
        'amount': amount,
        'payment_mode': _paymentMode,
        'payment_date': _dateController.text.trim(),
        'notes': _notesController.text.trim(),
      });
      if (!mounted) {
        return;
      }
      _amountController.clear();
      _notesController.clear();
      setState(() => _showSuccess = true);
      if (_selectedMembershipId != null) {
        await _loadMembershipContext(_selectedMembershipId!);
      }
      await widget.onPaymentRecorded();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment recorded successfully.')),
        );
      }
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isPermissionError(_error)) {
      return const EmptyState(
        title: 'Permission denied',
        message:
            'The current role cannot access payment collection in this scope.',
        icon: Icons.lock_outline_rounded,
      );
    }

    if (_loading) {
      return const PremiumCard(
        child: LoadingState(label: 'Loading billing options...'),
      );
    }

    if (_error != null && _members.isEmpty && _memberships.isEmpty) {
      return PremiumCard(
        child: ErrorState(message: _error!, onRetry: _loadOptions),
      );
    }

    if (_memberships.isEmpty) {
      return const PremiumCard(
        child: EmptyState(
          title: 'No unpaid memberships',
          message:
              'All memberships are currently settled, or assign a membership before collecting a payment here.',
          icon: Icons.workspace_premium_outlined,
        ),
      );
    }

    final membership = _membershipDetail;
    final member = _recordMap(membership['member']);
    final plan = _recordMap(membership['membership_plan']);
    final availableMemberships = _availableMemberships();
    final safeMemberId =
        _members.any(
          (item) => (item['id'] as num?)?.toInt() == _selectedMemberId,
        )
        ? _selectedMemberId
        : null;
    final safeMembershipId =
        availableMemberships.any(
          (item) => (item['id'] as num?)?.toInt() == _selectedMembershipId,
        )
        ? _selectedMembershipId
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Collect Payment',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: _showSuccess
                        ? const StatusBadge(
                            key: ValueKey('payment-success'),
                            label: 'Payment saved',
                            color: AppColors.success,
                            icon: Icons.check_circle_rounded,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: safeMemberId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Member'),
                items: _members
                    .where((m) => (m['id'] as num?)?.toInt() != null)
                    .map(
                      (member) => DropdownMenuItem<int>(
                        value: (member['id'] as num).toInt(),
                        child: Text(member['name']?.toString() ?? 'Member'),
                      ),
                    )
                    .toList(),
                onChanged: widget.canCollectPayment && !_busy
                    ? (value) async {
                        setState(() {
                          _selectedMemberId = value;
                          _selectedMembershipId = null;
                          _membershipDetail = const {};
                          _history = const [];
                          _error = null;
                          _showSuccess = false;
                          _amountController.clear();
                        });
                        final eligible = _availableMemberships();
                        final membershipId = eligible.length == 1
                            ? (eligible.single['id'] as num?)?.toInt()
                            : null;
                        if (membershipId != null) {
                          setState(() => _selectedMembershipId = membershipId);
                          await _loadMembershipContext(membershipId);
                        }
                      }
                    : null,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                key: ValueKey((_selectedMemberId, safeMembershipId)),
                initialValue: safeMembershipId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Unpaid membership',
                  helperText:
                      _selectedMemberId != null && availableMemberships.isEmpty
                      ? 'This member has no unpaid memberships in this list.'
                      : null,
                  helperMaxLines: 2,
                ),
                items: availableMemberships
                    .where((m) => (m['id'] as num?)?.toInt() != null)
                    .map(
                      (membership) => DropdownMenuItem<int>(
                        value: (membership['id'] as num).toInt(),
                        child: Text(
                          '${_recordMap(membership['member'])['name'] ?? 'Member'} • ${_recordMap(membership['membership_plan'])['name'] ?? 'Plan'} (${_formatCurrency(membership['due_amount'])} due)',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: widget.canCollectPayment && !_busy
                    ? (value) async {
                        setState(() {
                          _selectedMembershipId = value;
                          _membershipDetail = const {};
                          _history = const [];
                          _error = null;
                          _amountController.clear();
                          _showSuccess = false;
                        });
                        if (value != null) {
                          await _loadMembershipContext(value);
                        }
                      }
                    : null,
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final amountField = TextFormField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Amount'),
                  );
                  final modeField = DropdownButtonFormField<String>(
                    initialValue:
                        const [
                          'cash',
                          'upi',
                          'card',
                          'bank',
                        ].contains(_paymentMode)
                        ? _paymentMode
                        : 'cash',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Payment mode',
                    ),
                    items: const ['cash', 'upi', 'card', 'bank']
                        .map(
                          (mode) => DropdownMenuItem<String>(
                            value: mode,
                            child: Text(mode.toUpperCase()),
                          ),
                        )
                        .toList(),
                    onChanged: widget.canCollectPayment
                        ? (value) =>
                              setState(() => _paymentMode = value ?? 'cash')
                        : null,
                  );
                  if (constraints.maxWidth < 520) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        amountField,
                        const SizedBox(height: 14),
                        modeField,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: amountField),
                      const SizedBox(width: 12),
                      Expanded(child: modeField),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _dateController,
                readOnly: true,
                onTap: widget.canCollectPayment
                    ? () => _pickIsoDateInto(
                        context,
                        _dateController,
                        onChanged: () => setState(() {}),
                      )
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Payment date (YYYY-MM-DD)',
                  suffixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _notesController,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              if (_error != null && !_isPermissionError(_error)) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: AppColors.error),
                ),
              ],
              const SizedBox(height: 16),
              if (member.isNotEmpty || plan.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.strokeStrong),
                  ),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      _MiniMetric(
                        label: 'Member',
                        value: member['name']?.toString() ?? '--',
                        icon: Icons.person_rounded,
                      ),
                      _MiniMetric(
                        label: 'Plan',
                        value: plan['name']?.toString() ?? '--',
                        icon: Icons.workspace_premium_rounded,
                      ),
                      _MiniMetric(
                        label: 'Final payable',
                        value: _formatCurrency(
                          membership['final_payable_amount'],
                        ),
                        icon: Icons.receipt_long_rounded,
                      ),
                      _MiniMetric(
                        label: 'Due amount',
                        value: _formatCurrency(membership['due_amount']),
                        icon: Icons.payments_outlined,
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              GradientButton(
                label: 'Collect Payment',
                icon: Icons.currency_rupee_rounded,
                loading: _busy,
                expanded: true,
                onPressed:
                    widget.canCollectPayment &&
                        safeMembershipId != null &&
                        !_busy
                    ? _submit
                    : null,
              ),
              if (!widget.canCollectPayment) ...[
                const SizedBox(height: 12),
                const EmptyState(
                  title: 'Collection disabled',
                  message:
                      'This role can review billing but needs collect_payment permission to record a new payment.',
                  icon: Icons.lock_outline_rounded,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Payment History Timeline',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (_history.isEmpty)
                const EmptyState(
                  title: 'No payments logged yet',
                  message:
                      'The payment timeline for this membership will appear here after the first collection.',
                  icon: Icons.history_rounded,
                )
              else
                _TimelineCard(
                  items: _history.take(8).map((payment) {
                    return _TimelineEntry(
                      title:
                          '${payment['payment_mode']?.toString().toUpperCase() ?? 'PAYMENT'} • ${payment['status']?.toString().toUpperCase() ?? 'RECORDED'}',
                      subtitle: payment['notes']?.toString().isNotEmpty == true
                          ? payment['notes'].toString()
                          : 'Recorded against the selected membership.',
                      valueLabel: 'Amount',
                      value: _formatCurrency(payment['amount']),
                      meta: _formatDateTime(
                        payment['payment_date'] ?? payment['paid_at'],
                      ),
                      iconName: 'payments',
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GymPaymentRecordCard extends StatelessWidget {
  const _GymPaymentRecordCard({
    required this.item,
    required this.onOpenMemberHistory,
    required this.onInvoice,
    required this.onReverse,
    required this.busy,
  });

  final Map<String, dynamic> item;
  final VoidCallback onOpenMemberHistory;
  final VoidCallback onInvoice;
  final VoidCallback? onReverse;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final member = _recordMap(item['member']);
    final membership = _recordMap(item['membership']);
    final plan = _recordMap(membership['membership_plan']);
    final branch = _recordMap(item['branch']);
    final collector = _recordMap(item['collector']);
    final isReversed =
        item['status']?.toString().toLowerCase() == 'reversed';
    final paymentStatus = isReversed
        ? 'reversed'
        : (item['payment_status']?.toString() ?? 'paid');

    return PremiumCard(
      onTap: onOpenMemberHistory,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member['name']?.toString() ?? 'Payment',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      plan['name']?.toString() ?? 'Membership payment',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _PaymentStatusBadge(status: paymentStatus),
                  PopupMenuButton<String>(
                    enabled: !busy,
                    onSelected: (action) {
                      if (action == 'invoice') onInvoice();
                      if (action == 'reverse') onReverse?.call();
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'invoice',
                        child: Text('Share invoice'),
                      ),
                      if (onReverse != null)
                        const PopupMenuItem(
                          value: 'reverse',
                          child: Text('Reverse payment'),
                        ),
                    ],
                    icon: const Icon(Icons.more_vert_rounded),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _MiniMetric(
                label: 'Amount',
                value: _formatCurrency(item['amount']),
                icon: Icons.currency_rupee_rounded,
              ),
              _MiniMetric(
                label: 'Mode',
                value: item['payment_mode']?.toString().toUpperCase() ?? '--',
                icon: Icons.account_balance_wallet_outlined,
              ),
              _MiniMetric(
                label: 'Branch',
                value: branch['name']?.toString() ?? '--',
                icon: Icons.location_on_outlined,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InlineBadge(
                label:
                    'Date ${prettyDateTime(item['payment_date'] ?? item['paid_at'])}',
              ),
              if (isReversed) const _InlineBadge(label: 'Reversed'),
              if (membership['custom_fee_enabled'] == true)
                const _InlineBadge(label: 'Custom fee applied'),
              if (collector['name']?.toString().isNotEmpty == true)
                _InlineBadge(label: 'Collected by ${collector['name']}'),
            ],
          ),
          if (item['notes']?.toString().isNotEmpty == true) ...[
            const SizedBox(height: 12),
            Text(
              item['notes'].toString(),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _GymLedgerEntryCard extends StatelessWidget {
  const _GymLedgerEntryCard({required this.entry, required this.onReverse});

  final Map<String, dynamic> entry;
  final VoidCallback? onReverse;

  @override
  Widget build(BuildContext context) {
    final branch = _recordMap(entry['branch']);
    final direction = entry['direction']?.toString() ?? 'outflow';
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry['title']?.toString() ?? 'Ledger entry',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(_formatCurrency(entry['amount'])),
              if (onReverse != null)
                PopupMenuButton<String>(
                  onSelected: (_) => onReverse?.call(),
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'reverse',
                      child: Text('Reverse entry'),
                    ),
                  ],
                  icon: const Icon(Icons.more_vert_rounded),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${_dashboardTitleCase(entry['entry_type']?.toString() ?? 'entry')} · ${entry['category'] ?? 'Uncategorized'} · ${branch['name'] ?? 'Gym wide'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InlineBadge(
                label: direction == 'inflow' ? 'Money in' : 'Money out',
              ),
              _InlineBadge(label: entry['status']?.toString() ?? 'posted'),
              if (entry['running_balance'] != null)
                _InlineBadge(
                  label:
                      'Balance ${_formatCurrency(entry['running_balance'])}',
                ),
              if (entry['reference']?.toString().trim().isNotEmpty == true)
                _InlineBadge(label: 'Ref ${entry['reference']}'),
              _InlineBadge(label: prettyDateTime(entry['occurred_at'])),
            ],
          ),
          if (entry['description']?.toString().isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                entry['description'].toString(),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _GymDueRecordCard extends StatelessWidget {
  const _GymDueRecordCard({
    required this.item,
    required this.canCollectPayment,
    required this.onCollectPayment,
    required this.onOpenMemberHistory,
  });

  final Map<String, dynamic> item;
  final bool canCollectPayment;
  final VoidCallback onCollectPayment;
  final VoidCallback onOpenMemberHistory;

  @override
  Widget build(BuildContext context) {
    final member = _recordMap(item['member']);
    final plan = _recordMap(item['membership_plan']);
    final branchName = _recordMap(item['branch'])['name']?.toString() ?? '--';
    final dueAmount = _toDouble(item['due_amount']);
    final overdue =
        item['payment_status']?.toString().toLowerCase() == 'overdue';

    return PremiumCard(
      onTap: onOpenMemberHistory,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member['name']?.toString() ?? 'Member due',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      plan['name']?.toString() ?? 'Membership plan',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              _PaymentStatusBadge(
                status: item['payment_status']?.toString() ?? 'pending',
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final metrics = [
                _MiniMetric(
                  label: 'Final payable',
                  value: _formatCurrency(item['final_payable_amount']),
                  icon: Icons.receipt_long_rounded,
                ),
                _MiniMetric(
                  label: 'Paid',
                  value: _formatCurrency(item['amount_paid']),
                  icon: Icons.check_circle_outline_rounded,
                ),
                _MiniMetric(
                  label: 'Due',
                  value: _formatCurrency(dueAmount),
                  icon: Icons.payments_outlined,
                ),
              ];
              if (constraints.maxWidth < 480) {
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: metrics,
                );
              }
              return Row(
                children: [
                  Expanded(child: metrics[0]),
                  const SizedBox(width: 10),
                  Expanded(child: metrics[1]),
                  const SizedBox(width: 10),
                  Expanded(child: metrics[2]),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InlineBadge(
                label: 'Due date ${_formatDate(item['due_date'])}',
              ),
              _InlineBadge(label: branchName),
              if (item['custom_fee_enabled'] == true)
                const _InlineBadge(label: 'Custom fee'),
              if (overdue) const _InlineBadge(label: 'Attention'),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final historyButton = OutlinedButton.icon(
                onPressed: onOpenMemberHistory,
                icon: const Icon(Icons.history_rounded),
                label: const Text('History'),
              );
              final collectButton = GradientButton(
                label: 'Collect Payment',
                icon: Icons.currency_rupee_rounded,
                expanded: true,
                onPressed: canCollectPayment ? onCollectPayment : null,
              );
              if (constraints.maxWidth < 380) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    historyButton,
                    const SizedBox(height: 10),
                    collectButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: historyButton),
                  const SizedBox(width: 12),
                  Expanded(child: collectButton),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PaymentStatusBadge extends StatelessWidget {
  const _PaymentStatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    Color color;
    IconData icon;
    switch (normalized) {
      case 'paid':
        color = AppColors.success;
        icon = Icons.check_circle_rounded;
        break;
      case 'partial':
        color = AppColors.warning;
        icon = Icons.timelapse_rounded;
        break;
      case 'overdue':
        color = AppColors.error;
        icon = Icons.warning_amber_rounded;
        break;
      case 'reversed':
        color = AppColors.error;
        icon = Icons.undo_rounded;
        break;
      default:
        color = AppColors.info;
        icon = Icons.schedule_rounded;
    }

    return StatusBadge(
      label: _dashboardTitleCase(status.replaceAll('_', ' ')),
      color: color,
      icon: icon,
    );
  }
}

class _BillingDueSummary {
  const _BillingDueSummary({
    required this.pending,
    required this.overdue,
    required this.memberCount,
  });

  final double pending;
  final double overdue;
  final int memberCount;
}

enum _AttendanceWorkspaceTab {
  today,
  manual,
  biometric,
  history,
  corrections,
}

class _AttendanceWorkspaceSection extends StatefulWidget {
  const _AttendanceWorkspaceSection({
    super.key,
    required this.appUser,
    required this.repository,
    required this.onOpenForm,
    required this.onOpenMemberDetail,
    required this.canManageAttendance,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final bool canManageAttendance;
  final Future<void> Function(
    _AdminFormType? type, {
    Map<String, dynamic>? prefill,
  })
  onOpenForm;
  final Future<void> Function(Map<String, dynamic>) onOpenMemberDetail;

  @override
  State<_AttendanceWorkspaceSection> createState() =>
      _AttendanceWorkspaceSectionState();
}

class _AttendanceWorkspaceSectionState
    extends State<_AttendanceWorkspaceSection> {
  _AttendanceWorkspaceTab _selectedTab = _AttendanceWorkspaceTab.today;
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _todayItems = const [];
  List<Map<String, dynamic>> _historyItems = const [];
  bool _loadingOptions = true;
  bool _loadingToday = true;
  bool _loadingMoreToday = false;
  bool _loadingHistory = false;
  int _historyPage = 1;
  int _historyLastPage = 1;
  int _todayPage = 1;
  int _todayLastPage = 1;
  int _todayTotal = 0;
  List<Map<String, dynamic>> _currentPresence = const [];
  int _pendingCorrectionsCount = 0;
  bool _busy = false;
  String? _error;
  String? _successMessage;
  final TextEditingController _historySearchController =
      TextEditingController();
  final TextEditingController _manualNotesController = TextEditingController();
  final TextEditingController _manualCheckedInAtController =
      TextEditingController();
  final TextEditingController _biometricNotesController =
      TextEditingController();
  final TextEditingController _biometricIdentifierController =
      TextEditingController();
  final TextEditingController _startDateController = TextEditingController();
  final TextEditingController _endDateController = TextEditingController();
  int? _selectedBranchId;
  int? _selectedMemberId;
  String _selectedMethod = '';
  int? _manualBranchId;
  int? _manualMemberId;
  int? _biometricBranchId;

  bool get _canManageAttendance => widget.canManageAttendance;

  @override
  void initState() {
    super.initState();
    _selectedBranchId = widget.repository.activeBranchId;
    _loadOptions();
  }

  @override
  void dispose() {
    _historySearchController.dispose();
    _manualNotesController.dispose();
    _manualCheckedInAtController.dispose();
    _biometricNotesController.dispose();
    _biometricIdentifierController.dispose();
    _startDateController.dispose();
    _endDateController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/members', perPage: 100),
      ]);
      if (!mounted) {
        return;
      }
      final branches = results[0].items;
      final members = results[1].items;
      setState(() {
        _branches = branches;
        _members = members;
        if (_selectedBranchId != null &&
            !branches.any(
              (b) => (b['id'] as num?)?.toInt() == _selectedBranchId,
            )) {
          _selectedBranchId = null;
        }
        final defaultActionBranchId =
            _selectedBranchId ?? (branches.firstOrNull?['id'] as num?)?.toInt();
        _manualBranchId ??= defaultActionBranchId;
        _biometricBranchId ??= defaultActionBranchId;
      });
      await _loadToday();
      await _loadHistory();
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loadingOptions = false);
      }
    }
  }

  bool get _todayHasMore => _todayPage < _todayLastPage;

  List<Map<String, dynamic>> _mergeTodayItems(
    List<Map<String, dynamic>> current,
    List<Map<String, dynamic>> incoming,
  ) {
    final merged = <Map<String, dynamic>>[...current];
    final seenIds = current
        .map((item) => item['id'])
        .where((id) => id != null)
        .toSet();
    for (final item in incoming) {
      final id = item['id'];
      if (id == null || seenIds.add(id)) merged.add(item);
    }
    return merged;
  }

  Future<void> _loadToday({bool reset = true}) async {
    setState(() {
      if (reset) {
        _loadingToday = true;
        _todayPage = 1;
        _todayLastPage = 1;
      } else {
        _loadingMoreToday = true;
      }
      _error = null;
    });
    try {
      final overview = await widget.repository.fetchGymAttendanceTodayOverview(
        page: _todayPage,
        queryParameters: {
          'branch_id': _selectedBranchId,
          if (_selectedMemberId != null) 'member_id': _selectedMemberId,
          if (_selectedMethod.isNotEmpty) 'check_in_method': _selectedMethod,
          if (_historySearchController.text.trim().isNotEmpty)
            'member_search': _historySearchController.text.trim(),
        },
      );
      final response =
          overview['page'] as PaginatedResponse<Map<String, dynamic>>;
      if (!mounted) {
        return;
      }
      setState(() {
        _currentPresence =
            (overview['current_presence'] as List<Map<String, dynamic>>?) ??
            const [];
        _pendingCorrectionsCount =
            (overview['pending_corrections_count'] as int?) ?? 0;
        _todayItems = reset
            ? response.items
            : _mergeTodayItems(_todayItems, response.items);
        _todayPage = response.currentPage;
        _todayLastPage = response.lastPage;
        _todayTotal = response.total;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() {
          _loadingToday = false;
          _loadingMoreToday = false;
        });
      }
    }
  }

  bool get _historyHasMore => _historyPage < _historyLastPage;

  Future<void> _loadHistory({bool reset = true}) async {
    setState(() {
      _loadingHistory = true;
      _error = null;
      if (reset) {
        _historyPage = 1;
        _historyLastPage = 1;
      }
    });
    try {
      final response = await widget.repository.fetchGymAttendance(
        page: _historyPage,
        perPage: 20,
        queryParameters: {
          'branch_id': _selectedBranchId,
          if (_selectedMemberId != null) 'member_id': _selectedMemberId,
          if (_selectedMethod.isNotEmpty) 'check_in_method': _selectedMethod,
          if (_historySearchController.text.trim().isNotEmpty)
            'member_search': _historySearchController.text.trim(),
          if (_startDateController.text.trim().isNotEmpty)
            'start_date': _startDateController.text.trim(),
          if (_endDateController.text.trim().isNotEmpty)
            'end_date': _endDateController.text.trim(),
        },
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _historyItems = reset
            ? response.items
            : [..._historyItems, ...response.items];
        _historyPage = response.currentPage;
        _historyLastPage = response.lastPage;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loadingHistory = false);
      }
    }
  }

  Future<void> _refreshActiveTab() async {
    if (_selectedTab == _AttendanceWorkspaceTab.today) {
      await _loadToday();
    } else if (_selectedTab == _AttendanceWorkspaceTab.history) {
      await _loadHistory();
    }
  }

  bool _isOpenVisit(Map<String, dynamic> item) {
    if (item['checked_out_at'] != null) return false;
    final id = item['id'];
    if (id == null) return false;
    if (_currentPresence.isEmpty) return true;
    return _currentPresence.any(
      (presence) =>
          presence['id']?.toString() == id.toString() ||
          presence['attendance_log_id']?.toString() == id.toString(),
    );
  }

  Future<void> _checkoutVisit(Map<String, dynamic> item) async {
    final id = (item['id'] as num?)?.toInt();
    if (id == null || !_canManageAttendance) return;
    final member = _recordMap(item['member']);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Check out member?'),
        content: Text(
          'Close the open visit for ${member['name'] ?? 'this member'} now.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Check out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.repository.checkoutAttendanceVisit(id);
      if (!mounted) return;
      setState(() => _successMessage = 'Visit checked out.');
      await _loadToday();
    } catch (exception) {
      if (mounted) setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitManualAttendance() async {
    if (!_canManageAttendance) {
      setState(
        () => _error =
            'The manage_attendance permission is required to mark attendance.',
      );
      return;
    }
    if (_manualBranchId == null || _manualMemberId == null) {
      setState(
        () => _error =
            'Select both branch and member before recording attendance.',
      );
      return;
    }
    final gymId = _gymIdForBranch(_manualBranchId);
    if (gymId == null) {
      setState(
        () => _error =
            'The selected branch has no gym scope. Refresh and try again.',
      );
      return;
    }
    final rawCheckedIn = _manualCheckedInAtController.text.trim();
    final resolvedCheckedIn = rawCheckedIn.isNotEmpty
        ? (DateTime.tryParse(
                rawCheckedIn.replaceFirst(' ', 'T'),
              )?.toIso8601String() ??
              rawCheckedIn)
        : DateTime.now().toIso8601String();
    setState(() {
      _busy = true;
      _error = null;
      _successMessage = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.manualAttendance({
        'gym_id': gymId,
        'branch_id': _manualBranchId,
        'member_id': _manualMemberId,
        'checked_in_at': resolvedCheckedIn,
        'notes': _manualNotesController.text.trim(),
        'source_device': 'flutter_admin_app',
      });
      if (!mounted) {
        return;
      }
      _manualNotesController.clear();
      _manualCheckedInAtController.clear();
      setState(() => _successMessage = 'Manual attendance recorded.');
      await _loadToday();
      await _loadHistory();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Manual attendance recorded successfully.'),
        ),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _submitBiometricAttendance() async {
    if (!_canManageAttendance) {
      setState(
        () => _error =
            'The manage_attendance permission is required to scan attendance.',
      );
      return;
    }
    if (_biometricBranchId == null) {
      setState(() => _error = 'Select a branch before scanning attendance.');
      return;
    }
    final gymId = _gymIdForBranch(_biometricBranchId);
    if (gymId == null) {
      setState(
        () => _error =
            'The selected branch has no gym scope. Refresh and try again.',
      );
      return;
    }
    if (_biometricIdentifierController.text.trim().isEmpty) {
      setState(
        () => _error =
            'Capture or enter the scanner identifier before submitting.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _successMessage = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.biometricAttendance({
        'gym_id': gymId,
        'branch_id': _biometricBranchId,
        'biometric_identifier': _biometricIdentifierController.text.trim(),
        'notes': _biometricNotesController.text.trim(),
        'source_device': 'flutter_admin_app_biometric_desk',
      });
      if (!mounted) {
        return;
      }
      _biometricNotesController.clear();
      _biometricIdentifierController.clear();
      setState(() => _successMessage = 'Biometric attendance recorded.');
      await _loadToday();
      await _loadHistory();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Biometric attendance recorded successfully.'),
        ),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  int? _gymIdForBranch(int? branchId) {
    if (branchId != null) {
      for (final branch in _branches) {
        if ((branch['id'] as num?)?.toInt() == branchId) {
          final gymId = (branch['gym_id'] as num?)?.toInt();
          if (gymId != null) {
            return gymId;
          }
        }
      }
    }

    if (widget.repository.activeGymId != null) {
      return widget.repository.activeGymId;
    }

    if (widget.appUser.gyms.length == 1) {
      return (widget.appUser.gyms.first['id'] as num?)?.toInt();
    }

    return null;
  }

  List<Map<String, dynamic>> _branchScopedMembers() {
    if (_manualBranchId == null &&
        _biometricBranchId == null &&
        _selectedBranchId == null) {
      return _members;
    }
    final activeBranchId = _selectedTab == _AttendanceWorkspaceTab.manual
        ? _manualBranchId
        : _selectedTab == _AttendanceWorkspaceTab.biometric
        ? _biometricBranchId
        : _selectedBranchId;
    if (activeBranchId == null) {
      return _members;
    }
    final filtered = _members.where((member) {
      final profile = _recordMap(member['member_profile']);
      return (profile['branch_id'] as num?)?.toInt() == activeBranchId ||
          (member['branch_id'] as num?)?.toInt() == activeBranchId;
    }).toList();
    return filtered.isEmpty ? _members : filtered;
  }

  Future<void> _openMemberDetail(Map<String, dynamic> item) async {
    final member = _recordMap(item['member']);
    final memberId =
        (item['member_id'] as num?)?.toInt() ?? (member['id'] as num?)?.toInt();
    if (memberId == null) {
      return;
    }
    await widget.onOpenMemberDetail({
      'id': memberId,
      'name': member['name'] ?? 'Member',
      'email': member['email'] ?? '',
      'member_profile': {'branch_id': item['branch_id']},
    });
  }

  @override
  Widget build(BuildContext context) {
    final summaryCount = _selectedTab == _AttendanceWorkspaceTab.history
        ? _historyItems.length
        : _todayTotal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Attendance Control Room',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: _successMessage != null
                        ? StatusBadge(
                            key: ValueKey(_successMessage),
                            label: _successMessage!,
                            color: AppColors.success,
                            icon: Icons.check_circle_rounded,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Track today’s check-ins and handle manual, biometric, and Smart Hub entry from one branch-scoped attendance workspace.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _MiniHighlight(
                    label: 'Visible branches',
                    value: '${_branches.length}',
                  ),
                  _MiniHighlight(label: 'Members', value: '${_members.length}'),
                  _MiniHighlight(label: 'Entries', value: '$summaryCount'),
                  _MiniHighlight(
                    label: 'In gym now',
                    value: '${_currentPresence.length}',
                  ),
                  _MiniHighlight(
                    label: 'Pending corrections',
                    value: '$_pendingCorrectionsCount',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _AttendanceWorkspaceTab.values.map((tab) {
                  final label = tab == _AttendanceWorkspaceTab.corrections &&
                          _pendingCorrectionsCount > 0
                      ? '${_tabLabel(tab)} ($_pendingCorrectionsCount)'
                      : _tabLabel(tab);
                  return ChoiceChip(
                    label: Text(label),
                    selected: _selectedTab == tab,
                    onSelected: (_) {
                      setState(() => _selectedTab = tab);
                      _refreshActiveTab();
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_isPermissionError(_error))
          const Expanded(
            child: EmptyState(
              title: 'Permission denied',
              message:
                  'The current role needs manage_attendance access to use this attendance workspace.',
              icon: Icons.lock_outline_rounded,
            ),
          )
        else if (_loadingOptions)
          const Expanded(
            child: PremiumCard(
              child: LoadingState(label: 'Loading attendance workspace...'),
            ),
          )
        else
          Expanded(child: _buildTabContent(context)),
      ],
    );
  }

  Widget _buildTabContent(BuildContext context) {
    switch (_selectedTab) {
      case _AttendanceWorkspaceTab.today:
        return Column(
          children: [
            _buildSharedFilters(showDateFilters: false),
            const SizedBox(height: 16),
            Expanded(
              child: AsyncStateView(
                isLoading: _loadingToday,
                error: _error,
                onRetry: _loadToday,
                loadingChild: const _CollectionLoadingSkeleton(
                  destinationTitle: 'Payments',
                ),
                isEmpty: _todayItems.isEmpty && !_loadingToday,
                emptyTitle: 'No check-ins today',
                emptyMessage:
                    'Today’s attendance activity will appear here once members start checking in.',
                emptyIcon: Icons.how_to_reg_rounded,
                child: RefreshIndicator(
                  onRefresh: _loadToday,
                  child: ListView.separated(
                    itemCount: _todayItems.length + (_todayHasMore ? 1 : 0),
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      if (index == _todayItems.length) {
                        return Center(
                          child: OutlinedButton.icon(
                            onPressed: _loadingMoreToday
                                ? null
                                : () {
                                    setState(() => _todayPage += 1);
                                    _loadToday(reset: false);
                                  },
                            icon: _loadingMoreToday
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.expand_more_rounded),
                            label: Text(
                              _loadingMoreToday
                                  ? 'Loading...'
                                  : 'Load more check-ins',
                            ),
                          ),
                        );
                      }
                      return RevealOnBuild(
                        delay: Duration(milliseconds: 40 * (index % 8)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _AttendanceLogCard(
                              item: _todayItems[index],
                              onTap: () =>
                                  _openMemberDetail(_todayItems[index]),
                            ),
                            if (_canManageAttendance &&
                                _isOpenVisit(_todayItems[index]))
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: TextButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () =>
                                            _checkoutVisit(_todayItems[index]),
                                  icon: const Icon(Icons.logout_rounded),
                                  label: const Text('Check out'),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      case _AttendanceWorkspaceTab.manual:
        final manualMembers = _branchScopedMembers();
        final safeManualBranchId = _branches.any(
          (b) => (b['id'] as num?)?.toInt() == _manualBranchId,
        )
            ? _manualBranchId
            : null;
        final safeManualMemberId = manualMembers.any(
          (m) => (m['id'] as num?)?.toInt() == _manualMemberId,
        )
            ? _manualMemberId
            : null;
        return ListView(
          children: [
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Manual Attendance',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: safeManualBranchId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Branch'),
                    items: _branches
                        .where((b) => (b['id'] as num?)?.toInt() != null)
                        .map(
                          (branch) => DropdownMenuItem<int>(
                            value: (branch['id'] as num).toInt(),
                            child: Text(branch['name']?.toString() ?? 'Branch'),
                          ),
                        )
                        .toList(),
                    onChanged: _canManageAttendance
                        ? (value) => setState(() {
                            _manualBranchId = value;
                            _manualMemberId = null;
                          })
                        : null,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<int>(
                    initialValue: safeManualMemberId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Member'),
                    items: manualMembers
                        .where((m) => (m['id'] as num?)?.toInt() != null)
                        .map(
                          (member) => DropdownMenuItem<int>(
                            value: (member['id'] as num).toInt(),
                            child: Text(member['name']?.toString() ?? 'Member'),
                          ),
                        )
                        .toList(),
                    onChanged: _canManageAttendance
                        ? (value) => setState(() => _manualMemberId = value)
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _manualCheckedInAtController,
                    readOnly: true,
                    onTap: _canManageAttendance
                        ? () => _pickDateTimeInto(
                              context,
                              _manualCheckedInAtController,
                              onChanged: () => setState(() {}),
                            )
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Check-in time (optional, defaults to now)',
                      suffixIcon: _manualCheckedInAtController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () => setState(
                                () => _manualCheckedInAtController.clear(),
                              ),
                            )
                          : const Icon(Icons.schedule_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _manualNotesController,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  if (_error != null && !_isPermissionError(_error)) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: AppColors.error),
                    ),
                  ],
                  const SizedBox(height: 16),
                  GradientButton(
                    label: 'Record Manual Check-in',
                    icon: Icons.how_to_reg_rounded,
                    loading: _busy,
                    expanded: true,
                    onPressed: _canManageAttendance
                        ? _submitManualAttendance
                        : null,
                  ),
                ],
              ),
            ),
          ],
        );
      case _AttendanceWorkspaceTab.biometric:
        final safeBioBranchId = _branches.any(
          (b) => (b['id'] as num?)?.toInt() == _biometricBranchId,
        )
            ? _biometricBranchId
            : null;
        return ListView(
          children: [
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Biometric Desk',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Use the identifier returned by your enrolled fingerprint, face, or access-control scanner. The member must have an active membership and biometric attendance enabled in their gym profile.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<int>(
                    initialValue: safeBioBranchId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Branch'),
                    items: _branches
                        .where((b) => (b['id'] as num?)?.toInt() != null)
                        .map(
                          (branch) => DropdownMenuItem<int>(
                            value: (branch['id'] as num).toInt(),
                            child: Text(branch['name']?.toString() ?? 'Branch'),
                          ),
                        )
                        .toList(),
                    onChanged: _canManageAttendance
                        ? (value) => setState(() => _biometricBranchId = value)
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _biometricIdentifierController,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) {
                      if (_canManageAttendance && !_busy) {
                        _submitBiometricAttendance();
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Scanner identifier',
                      hintText: 'Scan or enter the enrolled identifier',
                      prefixIcon: Icon(Icons.fingerprint_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _biometricNotesController,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                    ),
                  ),
                  if (_error != null && !_isPermissionError(_error)) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: AppColors.error),
                    ),
                  ],
                  const SizedBox(height: 16),
                  GradientButton(
                    label: 'Record Biometric Check-in',
                    icon: Icons.fingerprint_rounded,
                    loading: _busy,
                    expanded: true,
                    onPressed: _canManageAttendance
                        ? _submitBiometricAttendance
                        : null,
                  ),
                ],
              ),
            ),
          ],
        );
      case _AttendanceWorkspaceTab.history:
        return Column(
          children: [
            _buildSharedFilters(showDateFilters: true),
            const SizedBox(height: 16),
            Expanded(
              child: AsyncStateView(
                isLoading: _loadingHistory,
                error: _error,
                onRetry: _loadHistory,
                loadingChild: const _CollectionLoadingSkeleton(
                  destinationTitle: 'Payments',
                ),
                isEmpty: _historyItems.isEmpty && !_loadingHistory,
                emptyTitle: 'No attendance history',
                emptyMessage:
                    'Attendance history will appear here once the selected scope has recorded check-ins.',
                emptyIcon: Icons.history_rounded,
                child: RefreshIndicator(
                  onRefresh: _loadHistory,
                  child: ListView.separated(
                    itemCount: _historyItems.length + (_historyHasMore ? 1 : 0),
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      if (index == _historyItems.length) {
                        return Center(
                          child: OutlinedButton.icon(
                            onPressed: _loadingHistory
                                ? null
                                : () {
                                    setState(() => _historyPage += 1);
                                    _loadHistory(reset: false);
                                  },
                            icon: const Icon(Icons.expand_more_rounded),
                            label: const Text('Load more'),
                          ),
                        );
                      }
                      return RevealOnBuild(
                        delay: Duration(milliseconds: 40 * (index % 8)),
                        child: _AttendanceLogCard(
                          item: _historyItems[index],
                          onTap: () => _openMemberDetail(_historyItems[index]),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      case _AttendanceWorkspaceTab.corrections:
        return AttendanceCorrectionsView(
          appUser: widget.appUser,
          repository: widget.repository,
          members: _members,
          selectedBranchId: _selectedBranchId,
          onChanged: () {
            _loadToday();
            _loadHistory();
          },
        );
    }
  }

  Widget _buildSharedFilters({required bool showDateFilters}) {
    final safeBranchId = _branches.any(
      (b) => (b['id'] as num?)?.toInt() == _selectedBranchId,
    )
        ? _selectedBranchId
        : null;
    final safeMemberId = _members.any(
      (m) => (m['id'] as num?)?.toInt() == _selectedMemberId,
    )
        ? _selectedMemberId
        : null;
    const allowedMethods = <String>[
      '',
      'manual',
      'biometric',
      'smart_attendance',
    ];
    final safeMethod = allowedMethods.contains(_selectedMethod)
        ? (_selectedMethod.isEmpty ? null : _selectedMethod)
        : null;

    return PremiumCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 520;
          final searchField = TextField(
            controller: _historySearchController,
            onSubmitted: (_) {
              _loadToday();
              _loadHistory();
            },
            decoration: const InputDecoration(
              hintText: 'Search member name or email',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          );
          final branchField = DropdownButtonFormField<int?>(
            initialValue: safeBranchId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Branch'),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('All branches'),
              ),
              ..._branches
                  .where((b) => (b['id'] as num?)?.toInt() != null)
                  .map(
                    (branch) => DropdownMenuItem<int?>(
                      value: (branch['id'] as num).toInt(),
                      child: Text(branch['name']?.toString() ?? 'Branch'),
                    ),
                  ),
            ],
            onChanged: (value) {
              setState(() => _selectedBranchId = value);
              _loadToday();
              _loadHistory();
            },
          );
          final memberField = DropdownButtonFormField<int?>(
            initialValue: safeMemberId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Member'),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('All members'),
              ),
              ..._members
                  .where((m) => (m['id'] as num?)?.toInt() != null)
                  .map(
                    (member) => DropdownMenuItem<int?>(
                      value: (member['id'] as num).toInt(),
                      child: Text(member['name']?.toString() ?? 'Member'),
                    ),
                  ),
            ],
            onChanged: (value) {
              setState(() => _selectedMemberId = value);
              _loadToday();
              _loadHistory();
            },
          );
          final methodField = DropdownButtonFormField<String>(
            initialValue: safeMethod,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Method'),
            items: const [
              DropdownMenuItem<String>(
                value: '',
                child: Text('All methods'),
              ),
              DropdownMenuItem<String>(
                value: 'manual',
                child: Text('Manual'),
              ),
              DropdownMenuItem<String>(
                value: 'biometric',
                child: Text('Biometric'),
              ),
              DropdownMenuItem<String>(
                value: 'smart_attendance',
                child: Text('Smart Hub / BLE'),
              ),
            ],
            onChanged: (value) {
              setState(() => _selectedMethod = value ?? '');
              _loadToday();
              _loadHistory();
            },
          );
          final startField = TextFormField(
            controller: _startDateController,
            readOnly: true,
            onTap: () => _pickIsoDateInto(
              context,
              _startDateController,
              onChanged: () => setState(() {}),
            ),
            decoration: InputDecoration(
              labelText: 'Start date',
              suffixIcon: _startDateController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        setState(() => _startDateController.clear());
                        _loadHistory();
                      },
                    )
                  : const Icon(Icons.calendar_today_rounded, size: 18),
            ),
          );
          final endField = TextFormField(
            controller: _endDateController,
            readOnly: true,
            onTap: () => _pickIsoDateInto(
              context,
              _endDateController,
              onChanged: () => setState(() {}),
            ),
            decoration: InputDecoration(
              labelText: 'End date',
              suffixIcon: _endDateController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        setState(() => _endDateController.clear());
                        _loadHistory();
                      },
                    )
                  : const Icon(Icons.calendar_today_rounded, size: 18),
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (narrow) ...[
                searchField,
                const SizedBox(height: 12),
                branchField,
              ] else
                Row(
                  children: [
                    Expanded(child: searchField),
                    const SizedBox(width: 12),
                    SizedBox(width: 190, child: branchField),
                  ],
                ),
              const SizedBox(height: 14),
              if (narrow) ...[
                memberField,
                const SizedBox(height: 12),
                methodField,
              ] else
                Row(
                  children: [
                    Expanded(child: memberField),
                    const SizedBox(width: 12),
                    Expanded(child: methodField),
                  ],
                ),
              if (showDateFilters) ...[
                const SizedBox(height: 14),
                if (narrow) ...[
                  startField,
                  const SizedBox(height: 12),
                  endField,
                ] else
                  Row(
                    children: [
                      Expanded(child: startField),
                      const SizedBox(width: 12),
                      Expanded(child: endField),
                    ],
                  ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: _loadHistory,
                    icon: const Icon(Icons.filter_alt_rounded),
                    label: const Text('Apply filters'),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  String _tabLabel(_AttendanceWorkspaceTab tab) {
    switch (tab) {
      case _AttendanceWorkspaceTab.today:
        return 'Today Check-ins';
      case _AttendanceWorkspaceTab.manual:
        return 'Manual Attendance';
      case _AttendanceWorkspaceTab.biometric:
        return 'Biometric Desk';
      case _AttendanceWorkspaceTab.history:
        return 'Attendance History';
      case _AttendanceWorkspaceTab.corrections:
        return 'Corrections';
    }
  }
}

class _AttendanceLogCard extends StatelessWidget {
  const _AttendanceLogCard({required this.item, required this.onTap});

  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final member = _recordMap(item['member']);
    final branch = _recordMap(item['branch']);
    final checkedInBy = _recordMap(item['checked_in_by_user']);
    final method =
        (item['check_in_method']?.toString() ?? 'manual').toLowerCase();
    final checkedOutAt = item['checked_out_at'];

    final (methodLabel, methodColor, methodIcon) = switch (method) {
      'smart_attendance' => (
        'Smart Hub / BLE',
        AppColors.info,
        Icons.bluetooth_connected_rounded,
      ),
      'biometric' => (
        'Biometric',
        AppColors.primaryBright,
        Icons.fingerprint_rounded,
      ),
      'manual' => ('Manual', AppColors.success, Icons.how_to_reg_rounded),
      _ => (
        _dashboardTitleCase(method),
        AppColors.info,
        Icons.how_to_reg_rounded,
      ),
    };

    return PremiumCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member['name']?.toString() ?? 'Attendance',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      branch['name']?.toString() ?? 'Branch not available',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: methodLabel,
                color: methodColor,
                icon: methodIcon,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _MiniMetric(
                label: 'Check-in',
                value: _formatDateTime(item['checked_in_at']),
                icon: Icons.login_rounded,
              ),
              _MiniMetric(
                label: 'Check-out',
                value: checkedOutAt != null
                    ? _formatDateTime(checkedOutAt)
                    : 'Open visit',
                icon: checkedOutAt != null
                    ? Icons.logout_rounded
                    : Icons.timelapse_rounded,
              ),
              _MiniMetric(
                label: 'Checked by',
                value: checkedInBy['name']?.toString() ?? 'System',
                icon: Icons.badge_rounded,
              ),
            ],
          ),
          if (item['notes']?.toString().isNotEmpty == true) ...[
            const SizedBox(height: 12),
            Text(
              item['notes'].toString(),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

enum _TrialStatusFilter {
  all,
  pending,
  accepted,
  completed,
  converted,
  rejected,
}

class _TrialRequestsWorkspaceSection extends StatefulWidget {
  const _TrialRequestsWorkspaceSection({
    super.key,
    required this.appUser,
    required this.repository,
    required this.onOpenMemberDetail,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Future<void> Function(Map<String, dynamic>) onOpenMemberDetail;

  @override
  State<_TrialRequestsWorkspaceSection> createState() =>
      _TrialRequestsWorkspaceSectionState();
}

class _TrialRequestsWorkspaceSectionState
    extends State<_TrialRequestsWorkspaceSection> {
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _trials = const [];
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _trainers = const [];
  bool _loading = true;
  String? _error;
  _TrialStatusFilter _status = _TrialStatusFilter.pending;
  int? _branchId;
  int? _trainerId;
  int _page = 1;
  int _lastPage = 1;

  bool get _hasMore => _page < _lastPage;

  @override
  void initState() {
    super.initState();
    _branchId = widget.repository.activeBranchId;
    _loadOptionsAndTrials();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadOptionsAndTrials() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/trainers', perPage: 100),
        _fetchTrials(reset: true),
      ]);
      if (!mounted) {
        return;
      }
      final branches =
          (results[0] as PaginatedResponse<Map<String, dynamic>>).items;
      final trainers =
          (results[1] as PaginatedResponse<Map<String, dynamic>>).items;
      setState(() {
        _branches = branches;
        _trainers = trainers;
        if (_branchId != null &&
            !branches.any((b) => (b['id'] as num?)?.toInt() == _branchId)) {
          _branchId = null;
        }
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _fetchTrials({required bool reset}) async {
    if (reset) {
      _page = 1;
      _lastPage = 1;
    }
    final response = await widget.repository.fetchGymTrialRequests(
      page: _page,
      perPage: 20,
      queryParameters: {
        if (_status != _TrialStatusFilter.all) 'status': _status.name,
        'branch_id': _branchId,
        if (_trainerId != null) 'assigned_trainer_id': _trainerId,
        if (_searchController.text.trim().isNotEmpty)
          'search': _searchController.text.trim(),
      },
    );
    _trials = reset ? response.items : [..._trials, ...response.items];
    _page = response.currentPage;
    _lastPage = response.lastPage;
  }

  Future<void> _reloadTrials() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _fetchTrials(reset: true);
      if (!mounted) {
        return;
      }
      setState(() {});
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _runStatusAction(
    Map<String, dynamic> trial,
    String action, {
    String? notes,
  }) async {
    final trialId = (trial['id'] as num?)?.toInt();
    if (trialId == null) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      switch (action) {
        case 'accept':
          await widget.repository.acceptGymTrialRequest(trialId, notes: notes);
          break;
        case 'reject':
          await widget.repository.rejectGymTrialRequest(trialId, notes: notes);
          break;
        case 'complete':
          await widget.repository.completeGymTrialRequest(
            trialId,
            notes: notes,
          );
          break;
      }
      if (!mounted) {
        return;
      }
      await _reloadTrials();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Trial request ${_dashboardTitleCase(action)}ed successfully.',
          ),
        ),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    }
  }

  Future<void> _confirmAndRun(Map<String, dynamic> trial, String action) async {
    final actionLabel = _dashboardTitleCase(action);
    final notesController = TextEditingController();
    final notes = await showDialog<String>(
      context: context,
      builder: (dialogContext) => DisposableControllerScope(
        controllers: [notesController],
        child: AlertDialog(
          title: Text('$actionLabel Trial Request'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$actionLabel this trial request now?'),
              const SizedBox(height: 12),
              TextField(
                controller: notesController,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(notesController.text.trim()),
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
    if (notes == null || !mounted) {
      return;
    }
    await _runStatusAction(
      trial,
      action,
      notes: notes.isEmpty ? null : notes,
    );
  }

  Future<void> _openLinkedMember(Map<String, dynamic> trial) async {
    final member = _recordMap(trial['member']);
    final memberId =
        (trial['member_id'] as num?)?.toInt() ??
        (member['id'] as num?)?.toInt();
    if (memberId == null) return;
    await widget.onOpenMemberDetail({
      'id': memberId,
      'name': member['name'] ?? trial['name'] ?? 'Member',
      'email': member['email'] ?? trial['email'] ?? '',
      'phone': member['phone'] ?? trial['phone'] ?? '',
    });
  }

  Future<void> _showAssignTrainerSheet(Map<String, dynamic> trial) async {
    final trialId = (trial['id'] as num?)?.toInt();
    if (trialId == null) {
      return;
    }
    int? selectedTrainerId =
        (_recordMap(trial['assigned_trainer'])['id'] as num?)?.toInt() ??
        (trial['assigned_trainer_id'] as num?)?.toInt();
    if (!_trainers.any((t) => (t['id'] as num?)?.toInt() == selectedTrainerId)) {
      selectedTrainerId = null;
    }
    final notesController = TextEditingController();
    var busy = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DisposableControllerScope(
        controllers: [notesController],
        child: StatefulBuilder(
          builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Assign Trainer',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                initialValue: selectedTrainerId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Assigned trainer',
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Unassigned'),
                  ),
                  ..._trainers
                      .where((t) => (t['id'] as num?)?.toInt() != null)
                      .map(
                        (trainer) => DropdownMenuItem<int?>(
                          value: (trainer['id'] as num).toInt(),
                          child: Text(
                            trainer['name']?.toString() ?? 'Trainer',
                          ),
                        ),
                      ),
                ],
                onChanged: (value) =>
                    setModalState(() => selectedTrainerId = value),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: notesController,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: 16),
              GradientButton(
                label: 'Save Assignment',
                loading: busy,
                expanded: true,
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final messenger = ScaffoldMessenger.of(context);
                  setModalState(() => busy = true);
                  try {
                    await widget.repository.assignGymTrialTrainer(
                      trialId,
                      assignedTrainerId: selectedTrainerId,
                      notes: notesController.text.trim(),
                    );
                    if (!mounted) {
                      return;
                    }
                    navigator.pop();
                    await _reloadTrials();
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Trainer assignment updated successfully.',
                        ),
                      ),
                    );
                  } catch (exception) {
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(content: Text(userFacingError(exception))),
                      );
                      setModalState(() => busy = false);
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Future<void> _showConvertSheet(Map<String, dynamic> trial) async {
    final trialId = (trial['id'] as num?)?.toInt();
    if (trialId == null) {
      return;
    }
    final branch = _recordMap(trial['branch']);
    final assignedTrainer = _recordMap(trial['assigned_trainer']);
    final nameController = TextEditingController(
      text: trial['name']?.toString() ?? '',
    );
    final emailController = TextEditingController(
      text: trial['email']?.toString() ?? '',
    );
    final phoneController = TextEditingController(
      text: trial['phone']?.toString() ?? '',
    );
    final lookupEmailController = TextEditingController(
      text: trial['email']?.toString() ?? '',
    );
    final notesController = TextEditingController();
    Map<String, dynamic>? linkedExistingUser;
    List<Map<String, dynamic>> lookupMatches = const [];
    var lookupBusy = false;
    String? lookupError;
    int? selectedBranchId =
        (trial['branch_id'] as num?)?.toInt() ??
        (branch['id'] as num?)?.toInt();
    if (!_branches.any((b) => (b['id'] as num?)?.toInt() == selectedBranchId)) {
      selectedBranchId = (_branches.firstOrNull?['id'] as num?)?.toInt();
    }
    int? selectedTrainerId =
        (trial['assigned_trainer_id'] as num?)?.toInt() ??
        (assignedTrainer['id'] as num?)?.toInt();
    if (!_trainers.any((t) => (t['id'] as num?)?.toInt() == selectedTrainerId)) {
      selectedTrainerId = null;
    }
    var busy = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DisposableControllerScope(
        controllers: [
          nameController,
          emailController,
          phoneController,
          lookupEmailController,
          notesController,
        ],
        child: StatefulBuilder(
          builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                'Convert to Member',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              if (linkedExistingUser != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.primaryBright.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_user_rounded,
                        size: 18,
                        color: AppColors.primaryBright,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Linked existing account: ${linkedExistingUser!['name'] ?? linkedExistingUser!['email'] ?? 'User'} (${linkedExistingUser!['email'] ?? ''})',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Clear linked user',
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            setModalState(() => linkedExistingUser = null),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                )
              else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: lookupEmailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Link existing account by email (optional)',
                          hintText: 'Enter exact email',
                          helperText:
                              'Leave unlinked to create or invite a new member account.',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: OutlinedButton(
                        onPressed: lookupBusy
                            ? null
                            : () async {
                                final q = lookupEmailController.text.trim();
                                if (q.length < 2) {
                                  setModalState(
                                    () => lookupError =
                                        'Enter an email address to search.',
                                  );
                                  return;
                                }
                                setModalState(() {
                                  lookupBusy = true;
                                  lookupError = null;
                                });
                                try {
                                  final found = await widget.repository
                                      .searchEligibleUsers(
                                        targetType: 'member',
                                        query: q,
                                      );
                                  setModalState(() {
                                    lookupMatches = found;
                                    if (found.isEmpty) {
                                      lookupError =
                                          'No matching account found. A new member invitation will be sent on convert.';
                                    }
                                  });
                                } catch (e) {
                                  setModalState(
                                    () => lookupError = userFacingError(e),
                                  );
                                } finally {
                                  setModalState(() => lookupBusy = false);
                                }
                              },
                        child: Text(lookupBusy ? '...' : 'Lookup'),
                      ),
                    ),
                  ],
                ),
                if (lookupError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    lookupError!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (lookupMatches.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: lookupMatches.map((candidate) {
                      return ActionChip(
                        avatar: const Icon(Icons.person_search_rounded, size: 16),
                        label: Text(
                          '${candidate['name'] ?? 'User'} (${candidate['email'] ?? ''})',
                        ),
                        onPressed: () => setModalState(() {
                          linkedExistingUser = candidate;
                          lookupMatches = const [];
                          if (nameController.text.trim().isEmpty &&
                              candidate['name'] != null) {
                            nameController.text = candidate['name'].toString();
                          }
                          if (emailController.text.trim().isEmpty &&
                              candidate['email'] != null) {
                            emailController.text = candidate['email'].toString();
                          }
                          if (phoneController.text.trim().isEmpty &&
                              candidate['phone'] != null) {
                            phoneController.text = candidate['phone'].toString();
                          }
                        }),
                      );
                    }).toList(),
                  ),
                ],
              ],
              const SizedBox(height: 14),
              TextFormField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: phoneController,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int?>(
                initialValue: selectedBranchId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Branch'),
                items: _branches
                    .where((b) => (b['id'] as num?)?.toInt() != null)
                    .map(
                      (branchItem) => DropdownMenuItem<int?>(
                        value: (branchItem['id'] as num).toInt(),
                        child: Text(branchItem['name']?.toString() ?? 'Branch'),
                      ),
                    )
                    .toList(),
                onChanged: (value) =>
                    setModalState(() => selectedBranchId = value),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int?>(
                initialValue: selectedTrainerId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Assigned trainer',
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('No trainer'),
                  ),
                  ..._trainers
                      .where((t) => (t['id'] as num?)?.toInt() != null)
                      .map(
                        (trainer) => DropdownMenuItem<int?>(
                          value: (trainer['id'] as num).toInt(),
                          child: Text(
                            trainer['name']?.toString() ?? 'Trainer',
                          ),
                        ),
                      ),
                ],
                onChanged: (value) =>
                    setModalState(() => selectedTrainerId = value),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: notesController,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: 16),
              GradientButton(
                label: 'Convert to Member',
                icon: Icons.person_add_alt_1_rounded,
                loading: busy,
                expanded: true,
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final messenger = ScaffoldMessenger.of(context);
                  setModalState(() => busy = true);
                  try {
                    final response = await widget.repository
                        .convertGymTrialRequest(trialId, {
                          if (linkedExistingUser?['id'] != null)
                            'existing_user_id':
                                (linkedExistingUser!['id'] as num).toInt(),
                          'name': nameController.text.trim(),
                          'email': emailController.text.trim(),
                          'phone': phoneController.text.trim(),
                          'branch_id': selectedBranchId,
                          'assigned_trainer_user_id': selectedTrainerId,
                          'notes': notesController.text.trim(),
                        });
                    if (!mounted) {
                      return;
                    }
                    navigator.pop();
                    await _reloadTrials();
                    final member = _recordMap(response['member']);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          'Trial converted successfully${member['name'] != null ? ' for ${member['name']}' : ''}.',
                        ),
                      ),
                    );
                  } catch (exception) {
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(content: Text(userFacingError(exception))),
                      );
                      setModalState(() => busy = false);
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Future<void> _showTrialDetail(Map<String, dynamic> trial) async {
    final trialId = (trial['id'] as num?)?.toInt();
    if (trialId == null) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.repository.fetchGymTrialRequestDetail(trialId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 360,
              child: LoadingState(label: 'Loading trial detail...'),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: 360,
              child: ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  Navigator.of(context).pop();
                  _showTrialDetail(trial);
                },
              ),
            );
          }
          final detail = snapshot.data ?? trial;
          return _TrialRequestDetailSheet(
            trial: detail,
            onAccept: () {
              Navigator.of(context).pop();
              _confirmAndRun(detail, 'accept');
            },
            onReject: () {
              Navigator.of(context).pop();
              _confirmAndRun(detail, 'reject');
            },
            onComplete: () {
              Navigator.of(context).pop();
              _confirmAndRun(detail, 'complete');
            },
            onAssignTrainer: () {
              Navigator.of(context).pop();
              _showAssignTrainerSheet(detail);
            },
            onConvert: () {
              Navigator.of(context).pop();
              _showConvertSheet(detail);
            },
            onViewMember: detail['member_id'] != null
                ? () {
                    Navigator.of(context).pop();
                    _openLinkedMember(detail);
                  }
                : null,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeBranchId = _branches.any(
      (b) => (b['id'] as num?)?.toInt() == _branchId,
    )
        ? _branchId
        : null;
    final safeTrainerId = _trainers.any(
      (t) => (t['id'] as num?)?.toInt() == _trainerId,
    )
        ? _trainerId
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Trial Requests',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Review gym leads, accept or reject trials, assign trainers, complete visits, and convert strong leads into members from one pipeline view.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _TrialStatusFilter.values.map((filter) {
                  return ChoiceChip(
                    label: Text(_dashboardTitleCase(filter.name)),
                    selected: _status == filter,
                    onSelected: (_) {
                      setState(() => _status = filter);
                      _reloadTrials();
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        PremiumCard(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final searchField = TextField(
                controller: _searchController,
                onSubmitted: (_) => _reloadTrials(),
                decoration: const InputDecoration(
                  hintText: 'Search lead name, email, or phone',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              );
              final branchField = DropdownButtonFormField<int?>(
                initialValue: safeBranchId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Branch'),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('All branches'),
                  ),
                  ..._branches
                      .where((b) => (b['id'] as num?)?.toInt() != null)
                      .map(
                        (branch) => DropdownMenuItem<int?>(
                          value: (branch['id'] as num).toInt(),
                          child: Text(branch['name']?.toString() ?? 'Branch'),
                        ),
                      ),
                ],
                onChanged: (value) {
                  setState(() => _branchId = value);
                  _reloadTrials();
                },
              );
              final trainerField = DropdownButtonFormField<int?>(
                initialValue: safeTrainerId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Trainer'),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('All trainers'),
                  ),
                  ..._trainers
                      .where((t) => (t['id'] as num?)?.toInt() != null)
                      .map(
                        (trainer) => DropdownMenuItem<int?>(
                          value: (trainer['id'] as num).toInt(),
                          child: Text(
                            trainer['name']?.toString() ?? 'Trainer',
                          ),
                        ),
                      ),
                ],
                onChanged: (value) {
                  setState(() => _trainerId = value);
                  _reloadTrials();
                },
              );

              if (constraints.maxWidth < 480) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchField,
                    const SizedBox(height: 12),
                    branchField,
                    const SizedBox(height: 12),
                    trainerField,
                  ],
                );
              }
              if (constraints.maxWidth < 680) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchField,
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: branchField),
                        const SizedBox(width: 12),
                        Expanded(child: trainerField),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: searchField),
                  const SizedBox(width: 12),
                  SizedBox(width: 180, child: branchField),
                  const SizedBox(width: 12),
                  SizedBox(width: 180, child: trainerField),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _isPermissionError(_error)
              ? const EmptyState(
                  title: 'Permission denied',
                  message:
                      'The current role needs trial request access to view and manage this lead pipeline.',
                  icon: Icons.lock_outline_rounded,
                )
              : AsyncStateView(
                  isLoading: _loading,
                  error: _error,
                  onRetry: _loadOptionsAndTrials,
                  loadingChild: const _CollectionLoadingSkeleton(
                    destinationTitle: 'Payments',
                  ),
                  isEmpty: _trials.isEmpty && !_loading,
                  emptyTitle: 'No trial requests',
                  emptyMessage:
                      'No trial requests match the selected filters right now.',
                  emptyIcon: Icons.flag_outlined,
                  child: RefreshIndicator(
                    onRefresh: _reloadTrials,
                    child: ListView.separated(
                      itemCount: _trials.length + (_hasMore ? 1 : 0),
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index == _trials.length) {
                          return Center(
                            child: OutlinedButton.icon(
                              onPressed: _loading
                                  ? null
                                  : () async {
                                      setState(() {
                                        _page += 1;
                                        _loading = true;
                                      });
                                      try {
                                        await _fetchTrials(reset: false);
                                      } catch (exception) {
                                        _error = userFacingError(exception);
                                      }
                                      if (mounted) {
                                        setState(() => _loading = false);
                                      }
                                    },
                              icon: const Icon(Icons.expand_more_rounded),
                              label: const Text('Load more'),
                            ),
                          );
                        }
                        final trial = _trials[index];
                        return RevealOnBuild(
                          delay: Duration(milliseconds: 40 * (index % 8)),
                          child: _TrialRequestCard(
                            trial: trial,
                            onTap: () => _showTrialDetail(trial),
                            onAccept: () => _confirmAndRun(trial, 'accept'),
                            onReject: () => _confirmAndRun(trial, 'reject'),
                            onComplete: () => _confirmAndRun(trial, 'complete'),
                            onAssignTrainer: () =>
                                _showAssignTrainerSheet(trial),
                            onConvert: () => _showConvertSheet(trial),
                            onViewMember: trial['member_id'] != null
                                ? () => _openLinkedMember(trial)
                                : null,
                          ),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _TrialRequestCard extends StatelessWidget {
  const _TrialRequestCard({
    required this.trial,
    required this.onTap,
    required this.onAccept,
    required this.onReject,
    required this.onComplete,
    required this.onAssignTrainer,
    required this.onConvert,
    this.onViewMember,
  });

  final Map<String, dynamic> trial;
  final VoidCallback onTap;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onComplete;
  final VoidCallback onAssignTrainer;
  final VoidCallback onConvert;
  final VoidCallback? onViewMember;

  @override
  Widget build(BuildContext context) {
    final branch = _recordMap(trial['branch']);
    final trainer = _recordMap(trial['assigned_trainer']);
    final status = trial['status']?.toString() ?? 'pending';
    final canAccept = status == 'pending';
    final canReject = status == 'pending' || status == 'accepted';
    final canComplete = status == 'accepted';
    final canAssignTrainer = status != 'converted' && status != 'rejected';
    final canConvert = trial.containsKey('can_convert')
        ? trial['can_convert'] == true
        : status == 'accepted' || status == 'completed';
    final conversionBlockReason = trial['conversion_block_reason']?.toString();

    return PremiumCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trial['name']?.toString() ?? 'Trial request',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      trial['phone']?.toString().isNotEmpty == true
                          ? trial['phone'].toString()
                          : (trial['email']?.toString() ?? '--'),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              _TrialStatusBadge(status: status),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _MiniMetric(
                label: 'Preferred date',
                value: _formatDate(trial['preferred_date']),
                icon: Icons.event_rounded,
              ),
              _MiniMetric(
                label: 'Preferred time',
                value: trial['preferred_time']?.toString() ?? '--',
                icon: Icons.schedule_rounded,
              ),
              _MiniMetric(
                label: 'Branch',
                value: branch['name']?.toString() ?? '--',
                icon: Icons.location_city_rounded,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (trainer['name']?.toString().isNotEmpty == true)
                _InlineBadge(label: 'Trainer ${trainer['name']}'),
              if (trial['member_id'] != null)
                const _InlineBadge(label: 'Linked member'),
              if (trial['notes']?.toString().isNotEmpty == true)
                const _InlineBadge(label: 'Follow-up notes'),
            ],
          ),
          if (trial['notes']?.toString().isNotEmpty == true) ...[
            const SizedBox(height: 12),
            Text(
              trial['notes'].toString(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (canAccept)
                QuickActionButton(
                  label: 'Accept',
                  icon: Icons.check_circle_outline_rounded,
                  onPressed: onAccept,
                ),
              if (canReject)
                QuickActionButton(
                  label: 'Reject',
                  icon: Icons.cancel_outlined,
                  onPressed: onReject,
                ),
              if (canAssignTrainer)
                QuickActionButton(
                  label: 'Assign Trainer',
                  icon: Icons.person_add_alt_1_rounded,
                  onPressed: onAssignTrainer,
                ),
              if (canComplete)
                QuickActionButton(
                  label: 'Complete',
                  icon: Icons.flag_circle_rounded,
                  onPressed: onComplete,
                ),
              if (canConvert)
                QuickActionButton(
                  label: 'Convert',
                  icon: Icons.person_add_rounded,
                  onPressed: onConvert,
                ),
              if (onViewMember != null)
                QuickActionButton(
                  label: 'View Member',
                  icon: Icons.person_rounded,
                  onPressed: onViewMember!,
                ),
              if (!canConvert && conversionBlockReason?.isNotEmpty == true)
                _InlineBadge(label: conversionBlockReason!),
              QuickActionButton(
                label: 'Detail',
                icon: Icons.visibility_rounded,
                onPressed: onTap,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrialRequestDetailSheet extends StatelessWidget {
  const _TrialRequestDetailSheet({
    required this.trial,
    required this.onAccept,
    required this.onReject,
    required this.onComplete,
    required this.onAssignTrainer,
    required this.onConvert,
    this.onViewMember,
  });

  final Map<String, dynamic> trial;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onComplete;
  final VoidCallback onAssignTrainer;
  final VoidCallback onConvert;
  final VoidCallback? onViewMember;

  @override
  Widget build(BuildContext context) {
    final branch = _recordMap(trial['branch']);
    final trainer = _recordMap(trial['assigned_trainer']);
    final member = _recordMap(trial['member']);
    final status = trial['status']?.toString() ?? 'pending';
    final canAssignTrainer = status != 'converted' && status != 'rejected';
    final canConvert = trial.containsKey('can_convert')
        ? trial['can_convert'] == true
        : status == 'accepted' || status == 'completed';
    final conversionBlockReason = trial['conversion_block_reason']?.toString();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    trial['name']?.toString() ?? 'Trial request',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                _TrialStatusBadge(status: status),
              ],
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _InfoRow(
                    label: 'Phone',
                    value: trial['phone']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Email',
                    value: trial['email']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Preferred date',
                    value: _formatDate(trial['preferred_date']),
                  ),
                  _InfoRow(
                    label: 'Preferred time',
                    value: trial['preferred_time']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Branch',
                    value: branch['name']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Assigned trainer',
                    value: trainer['name']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Linked member',
                    value: member['name']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Notes',
                    value: trial['notes']?.toString().isNotEmpty == true
                        ? trial['notes'].toString()
                        : '--',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (status == 'pending')
                  QuickActionButton(
                    label: 'Accept',
                    icon: Icons.check_circle_outline_rounded,
                    onPressed: onAccept,
                  ),
                if (status == 'pending' || status == 'accepted')
                  QuickActionButton(
                    label: 'Reject',
                    icon: Icons.cancel_outlined,
                    onPressed: onReject,
                  ),
                if (canAssignTrainer)
                  QuickActionButton(
                    label: 'Assign Trainer',
                    icon: Icons.person_add_alt_1_rounded,
                    onPressed: onAssignTrainer,
                  ),
                if (status == 'accepted')
                  QuickActionButton(
                    label: 'Complete',
                    icon: Icons.flag_circle_rounded,
                    onPressed: onComplete,
                  ),
                if (canConvert)
                  QuickActionButton(
                    label: 'Convert',
                    icon: Icons.person_add_rounded,
                    onPressed: onConvert,
                  ),
                if (onViewMember != null)
                  QuickActionButton(
                    label: 'View Member',
                    icon: Icons.person_rounded,
                    onPressed: onViewMember!,
                  ),
                if (!canConvert && conversionBlockReason?.isNotEmpty == true)
                  _InlineBadge(label: conversionBlockReason!),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TrialStatusBadge extends StatelessWidget {
  const _TrialStatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    Color color;
    IconData icon;
    switch (normalized) {
      case 'accepted':
        color = AppColors.info;
        icon = Icons.check_circle_outline_rounded;
        break;
      case 'completed':
        color = AppColors.success;
        icon = Icons.flag_circle_rounded;
        break;
      case 'converted':
        color = AppColors.success;
        icon = Icons.person_add_alt_1_rounded;
        break;
      case 'rejected':
        color = AppColors.error;
        icon = Icons.cancel_outlined;
        break;
      default:
        color = AppColors.warning;
        icon = Icons.hourglass_top_rounded;
    }

    return StatusBadge(
      label: _dashboardTitleCase(status),
      color: color,
      icon: icon,
    );
  }
}

enum _AnnouncementAudienceOption {
  gymWide('gym_wide', 'All gym members'),
  branchSpecific('branch_specific', 'Branch members'),
  selectedMembers('selected_members', 'Selected members');

  const _AnnouncementAudienceOption(this.value, this.label);

  final String value;
  final String label;
}

class _AnnouncementsWorkspaceSection extends StatefulWidget {
  const _AnnouncementsWorkspaceSection({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<_AnnouncementsWorkspaceSection> createState() =>
      _AnnouncementsWorkspaceSectionState();
}

class _AnnouncementsWorkspaceSectionState
    extends State<_AnnouncementsWorkspaceSection> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _messageController = TextEditingController();
  List<Map<String, dynamic>> _announcements = const [];
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _members = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String? _successMessage;
  late _AnnouncementAudienceOption _audience;
  int _mobilePaneIndex = 0;
  int? _historyBranchId;
  int? _selectedBranchId;
  Set<int> _selectedMemberIds = <int>{};
  int _historyPage = 1;
  int _historyLastPage = 1;

  bool get _historyHasMore => _historyPage < _historyLastPage;

  bool get _isBranchManager => widget.appUser.activeRole == 'branch_manager';

  List<_AnnouncementAudienceOption> get _availableAudiences => _isBranchManager
      ? const [
          _AnnouncementAudienceOption.branchSpecific,
          _AnnouncementAudienceOption.selectedMembers,
        ]
      : _AnnouncementAudienceOption.values;

  bool get _canSendAnnouncements =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.activeRole == 'branch_manager' ||
      widget.appUser.hasAnyPermission([
        'announcement.manage',
        'send_announcements',
      ]);

  int? get _gymId =>
      widget.repository.activeGymId ??
      (_recordMap(
                widget.appUser.gyms.isNotEmpty
                    ? widget.appUser.gyms.first
                    : null,
              )['id']
              as num?)
          ?.toInt();

  @override
  void initState() {
    super.initState();
    _audience = _isBranchManager
        ? _AnnouncementAudienceOption.branchSpecific
        : _AnnouncementAudienceOption.gymWide;
    _mobilePaneIndex = _canSendAnnouncements ? 0 : 1;
    _selectedBranchId = widget.repository.activeBranchId;
    _historyBranchId = widget.repository.activeBranchId;
    _loadWorkspace();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _loadWorkspace() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/members', perPage: 100),
        widget.repository.fetchCollection(
          '/gym/announcements',
          perPage: 20,
          queryParameters: {'branch_id': _historyBranchId},
        ),
      ]);
      if (!mounted) {
        return;
      }
      final branches = results[0].items;
      final members = results[1].items;
      final announcements = results[2].items;
      final announcementPage = results[2];
      int? defaultBranchId = _selectedBranchId;
      if (defaultBranchId != null &&
          !branches.any((b) => (b['id'] as num?)?.toInt() == defaultBranchId)) {
        defaultBranchId = null;
      }
      if (_isBranchManager && branches.isNotEmpty) {
        defaultBranchId ??= (branches.first['id'] as num?)?.toInt();
      }
      if (_historyBranchId != null &&
          !branches.any(
            (b) => (b['id'] as num?)?.toInt() == _historyBranchId,
          )) {
        _historyBranchId = defaultBranchId;
      }
      setState(() {
        _branches = branches;
        _members = members;
        _announcements = announcements;
        _historyPage = announcementPage.currentPage;
        _historyLastPage = announcementPage.lastPage;
        _selectedBranchId = defaultBranchId;
        if (_isBranchManager) {
          _historyBranchId ??= defaultBranchId;
        }
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _reloadAnnouncements({bool reset = true}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _historyPage = 1;
        _historyLastPage = 1;
      }
    });
    try {
      final response = await widget.repository.fetchCollection(
        '/gym/announcements',
        page: _historyPage,
        perPage: 20,
        queryParameters: {'branch_id': _historyBranchId},
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _announcements = reset
            ? response.items
            : [..._announcements, ...response.items];
        _historyPage = response.currentPage;
        _historyLastPage = response.lastPage;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  String _branchName(int? branchId) {
    if (branchId == null) {
      return 'All branches';
    }
    for (final branch in _branches) {
      if ((branch['id'] as num?)?.toInt() == branchId) {
        return branch['name']?.toString() ?? 'Branch';
      }
    }
    return 'Branch #$branchId';
  }

  List<Map<String, dynamic>> _filteredMembers() {
    if (_selectedBranchId == null ||
        _audience == _AnnouncementAudienceOption.gymWide) {
      return _members;
    }
    return _members.where((member) {
      final branchId =
          (_recordMap(member['member_profile'])['branch_id'] as num?)
              ?.toInt() ??
          (_recordMap(member['branch'])['id'] as num?)?.toInt();
      return branchId == _selectedBranchId;
    }).toList();
  }

  Future<void> _submitAnnouncement() async {
    final messenger = ScaffoldMessenger.of(context);
    final title = _titleController.text.trim();
    final message = _messageController.text.trim();
    final branchRequired =
        _isBranchManager ||
        _audience == _AnnouncementAudienceOption.branchSpecific;

    if (title.isEmpty || message.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Title and message are required.')),
      );
      return;
    }
    if (branchRequired && _selectedBranchId == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Select a branch for this announcement.')),
      );
      return;
    }
    if (_audience == _AnnouncementAudienceOption.selectedMembers &&
        _selectedMemberIds.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Select at least one member.')),
      );
      return;
    }

    setState(() {
      _sending = true;
      _successMessage = null;
    });
    try {
      await widget.repository.publishAnnouncement(widget.appUser.activeRole, {
        if (_gymId != null) 'gym_id': _gymId,
        if (_audience != _AnnouncementAudienceOption.gymWide &&
            _selectedBranchId != null)
          'branch_id': _selectedBranchId,
        'audience_type': _audience.value,
        'title': title,
        'message': message,
        if (_selectedMemberIds.isNotEmpty)
          'member_ids': _selectedMemberIds.toList(),
      });
      if (!mounted) {
        return;
      }
      _titleController.clear();
      _messageController.clear();
      setState(() {
        _selectedMemberIds = <int>{};
        _audience = _isBranchManager
            ? _AnnouncementAudienceOption.branchSpecific
            : _AnnouncementAudienceOption.gymWide;
        _successMessage = 'Announcement sent successfully.';
      });
      await _reloadAnnouncements();
      messenger.showSnackBar(
        const SnackBar(content: Text('Announcement sent successfully.')),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<void> _deleteAnnouncement(Map<String, dynamic> announcement) async {
    final id = (announcement['id'] as num?)?.toInt();
    if (id == null || !_canSendAnnouncements) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ConfirmationDialog(
        title: 'Delete Announcement',
        message:
            'Delete "${announcement['title'] ?? 'this announcement'}" from history?',
        confirmLabel: 'Delete',
        isDestructive: true,
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.deleteAnnouncement(
        widget.appUser.activeRole,
        id,
      );
      if (!mounted) return;
      await _reloadAnnouncements();
      messenger.showSnackBar(
        const SnackBar(content: Text('Announcement deleted.')),
      );
    } catch (exception) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(userFacingError(exception))),
        );
      }
    }
  }

  Widget _buildComposerPane(
    BuildContext context,
    List<Map<String, dynamic>> selectedMembers,
  ) {
    final safeComposerBranchId = _branches.any(
      (b) => (b['id'] as num?)?.toInt() == _selectedBranchId,
    )
        ? _selectedBranchId
        : null;
    return ListView(
      children: [
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Create announcement',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (!_canSendAnnouncements)
                    const StatusBadge(
                      label: 'Permission required',
                      icon: Icons.lock_outline_rounded,
                      color: AppColors.warning,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _titleController,
                enabled: _canSendAnnouncements && !_sending,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _messageController,
                enabled: _canSendAnnouncements && !_sending,
                minLines: 4,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'Message'),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _availableAudiences.map((option) {
                  return ChoiceChip(
                    selected: _audience == option,
                    label: Text(option.label),
                    onSelected: !_canSendAnnouncements || _sending
                        ? null
                        : (_) => setState(() {
                            _audience = option;
                            if (option !=
                                _AnnouncementAudienceOption.selectedMembers) {
                              _selectedMemberIds = <int>{};
                            }
                          }),
                  );
                }).toList(),
              ),
              if (_audience != _AnnouncementAudienceOption.gymWide) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<int?>(
                  initialValue: safeComposerBranchId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Branch selector',
                  ),
                  items: [
                    if (!_isBranchManager &&
                        _audience ==
                            _AnnouncementAudienceOption.selectedMembers)
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('All branches'),
                      ),
                    ..._branches
                        .where((b) => (b['id'] as num?)?.toInt() != null)
                        .map(
                          (branch) => DropdownMenuItem<int?>(
                            value: (branch['id'] as num).toInt(),
                            child: Text(
                              branch['name']?.toString() ?? 'Branch',
                            ),
                          ),
                        ),
                  ],
                  onChanged: !_canSendAnnouncements || _sending
                      ? null
                      : (value) => setState(() {
                          _selectedBranchId = value;
                          _selectedMemberIds = _selectedMemberIds
                              .where(
                                (id) => _filteredMembers().any(
                                  (member) =>
                                      (member['id'] as num?)?.toInt() == id,
                                ),
                              )
                              .toSet();
                        }),
                ),
              ],
              if (_audience ==
                  _AnnouncementAudienceOption.selectedMembers) ...[
                const SizedBox(height: 14),
                Text(
                  'Selected members',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                if (_filteredMembers().isEmpty)
                  const EmptyState(
                    title: 'No members available',
                    message:
                        'There are no members in the current scope for a direct targeted announcement.',
                    icon: Icons.groups_outlined,
                  )
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: _filteredMembers().map((member) {
                      final memberId = (member['id'] as num?)?.toInt();
                      if (memberId == null) {
                        return const SizedBox.shrink();
                      }
                      final selected = _selectedMemberIds.contains(memberId);
                      return FilterChip(
                        selected: selected,
                        label: Text(
                          member['name']?.toString() ?? 'Member',
                        ),
                        onSelected: !_canSendAnnouncements || _sending
                            ? null
                            : (_) => setState(() {
                                selected
                                    ? _selectedMemberIds.remove(memberId)
                                    : _selectedMemberIds.add(memberId);
                              }),
                      );
                    }).toList(),
                  ),
              ],
              if (selectedMembers.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: selectedMembers.map((member) {
                    final memberId = (member['id'] as num?)?.toInt();
                    return Chip(
                      label: Text(
                        member['name']?.toString() ?? 'Member',
                      ),
                      onDeleted: !_canSendAnnouncements || _sending
                          ? null
                          : () => setState(() {
                              if (memberId != null) {
                                _selectedMemberIds.remove(memberId);
                              }
                            }),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 18),
              GradientButton(
                label: 'Send Announcement',
                icon: Icons.campaign_rounded,
                loading: _sending,
                expanded: true,
                onPressed: _canSendAnnouncements && !_sending
                    ? _submitAnnouncement
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryPane(BuildContext context) {
    final safeHistoryBranchId = _branches.any(
      (b) => (b['id'] as num?)?.toInt() == _historyBranchId,
    )
        ? _historyBranchId
        : null;
    return Column(
      children: [
        PremiumCard(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final branchFilterField = DropdownButtonFormField<int?>(
                initialValue: safeHistoryBranchId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'History branch filter',
                ),
                items: [
                  if (!_isBranchManager)
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All branches'),
                    ),
                  ..._branches
                      .where((b) => (b['id'] as num?)?.toInt() != null)
                      .map(
                        (branch) => DropdownMenuItem<int?>(
                          value: (branch['id'] as num).toInt(),
                          child: Text(
                            branch['name']?.toString() ?? 'Branch',
                          ),
                        ),
                      ),
                ],
                onChanged: (value) {
                  setState(() => _historyBranchId = value);
                  _reloadAnnouncements();
                },
              );
              if (constraints.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Announcement history',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    branchFilterField,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      'Announcement history',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(width: 220, child: branchFilterField),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _announcements.isEmpty
              ? const EmptyState(
                  title: 'No announcements yet',
                  message:
                      'Send your first gym announcement to start this communication timeline.',
                  icon: Icons.campaign_outlined,
                )
              : RefreshIndicator(
                  onRefresh: _reloadAnnouncements,
                  child: ListView.separated(
                    itemCount:
                        _announcements.length + (_historyHasMore ? 1 : 0),
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      if (index == _announcements.length) {
                        return Center(
                          child: OutlinedButton.icon(
                            onPressed: _loading
                                ? null
                                : () {
                                    setState(() => _historyPage += 1);
                                    _reloadAnnouncements(reset: false);
                                  },
                            icon: const Icon(Icons.expand_more_rounded),
                            label: const Text('Load more'),
                          ),
                        );
                      }
                      final announcement = _announcements[index];
                      return RevealOnBuild(
                        delay: Duration(milliseconds: 40 * (index % 8)),
                        child: _AnnouncementCard(
                          announcement: announcement,
                          branchLabel: _branchName(
                            (announcement['branch_id'] as num?)?.toInt(),
                          ),
                          onDelete: _canSendAnnouncements
                              ? () => _deleteAnnouncement(announcement)
                              : null,
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedMembers = _filteredMembers()
        .where(
          (member) =>
              _selectedMemberIds.contains((member['id'] as num?)?.toInt()),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Announcements',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Broadcast updates to your full gym, a single branch, or hand-picked members without leaving the operations shell.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _MiniHighlight(
                    label: 'Sent broadcasts',
                    value: '${_announcements.length}',
                  ),
                  _MiniHighlight(
                    label: 'Branches in scope',
                    value: '${_branches.length}',
                  ),
                  _MiniHighlight(
                    label: 'Selectable members',
                    value: '${_filteredMembers().length}',
                  ),
                ],
              ),
              if (_successMessage != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppColors.success.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Text(
                    _successMessage!,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _isPermissionError(_error)
              ? const EmptyState(
                  title: 'Permission denied',
                  message:
                      'The current role needs announcement access to view or send gym broadcasts.',
                  icon: Icons.lock_outline_rounded,
                )
              : AsyncStateView(
                  isLoading: _loading,
                  error: _error,
                  onRetry: _loadWorkspace,
                  loadingChild: const _CollectionLoadingSkeleton(
                    destinationTitle: 'Announcements',
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth < 860) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                ChoiceChip(
                                  label: const Text('Compose'),
                                  selected: _mobilePaneIndex == 0,
                                  onSelected: (_) =>
                                      setState(() => _mobilePaneIndex = 0),
                                ),
                                ChoiceChip(
                                  label: Text(
                                    'History (${_announcements.length})',
                                  ),
                                  selected: _mobilePaneIndex == 1,
                                  onSelected: (_) =>
                                      setState(() => _mobilePaneIndex = 1),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Expanded(
                              child: _mobilePaneIndex == 0
                                  ? _buildComposerPane(context, selectedMembers)
                                  : _buildHistoryPane(context),
                            ),
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: _buildComposerPane(context, selectedMembers),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 6,
                            child: _buildHistoryPane(context),
                          ),
                        ],
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({
    required this.announcement,
    required this.branchLabel,
    this.onDelete,
  });

  final Map<String, dynamic> announcement;
  final String branchLabel;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final audience = announcement['audience_type']?.toString() ?? 'gym_wide';
    final recipients = (announcement['recipient_count'] as num?)?.toInt() ?? 0;

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      announcement['title']?.toString() ?? 'Announcement',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatDateTime(announcement['created_at']),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              _AudienceBadge(audience: audience),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Delete announcement',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDelete,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.error,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            announcement['message']?.toString() ?? 'No announcement body.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _InlineBadge(label: branchLabel),
              _InlineBadge(label: '$recipients recipients'),
              if (announcement['status']?.toString().isNotEmpty == true)
                _InlineBadge(label: announcement['status'].toString()),
            ],
          ),
        ],
      ),
    );
  }
}

enum _NotificationFeedFilter { all, unread, read }

class _NotificationsWorkspaceSection extends StatefulWidget {
  const _NotificationsWorkspaceSection({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<_NotificationsWorkspaceSection> createState() =>
      _NotificationsWorkspaceSectionState();
}

class _NotificationsWorkspaceSectionState
    extends State<_NotificationsWorkspaceSection> {
  List<Map<String, dynamic>> _notifications = const [];
  bool _loading = true;
  bool _markingAll = false;
  String? _error;
  _NotificationFeedFilter _filter = _NotificationFeedFilter.all;
  int _page = 1;
  int _lastPage = 1;

  bool get _hasMore => _page < _lastPage;

  int? get _branchId =>
      widget.repository.activeBranchId ??
      (_recordMap(
                widget.appUser.branches.isNotEmpty
                    ? widget.appUser.branches.first
                    : null,
              )['id']
              as num?)
          ?.toInt();

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications({bool reset = true}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 1;
        _lastPage = 1;
      }
    });
    try {
      final response = await widget.repository.fetchNotifications(
        page: _page,
        perPage: 20,
        queryParameters: _filter == _NotificationFeedFilter.all
            ? null
            : {'read': _filter == _NotificationFeedFilter.read},
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _notifications = reset
            ? response.items
            : [..._notifications, ...response.items];
        _page = response.currentPage;
        _lastPage = response.lastPage;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  List<Map<String, dynamic>> _visibleNotifications() {
    return switch (_filter) {
      _NotificationFeedFilter.unread =>
        _notifications.where((item) => item['read_at'] == null).toList(),
      _NotificationFeedFilter.read =>
        _notifications.where((item) => item['read_at'] != null).toList(),
      _NotificationFeedFilter.all => _notifications,
    };
  }

  int get _unreadCount =>
      _notifications.where((item) => item['read_at'] == null).length;

  Future<void> _markRead(Map<String, dynamic> notification) async {
    final id = (notification['id'] as num?)?.toInt();
    if (id == null || notification['read_at'] != null) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.markNotificationRead(id);
      if (!mounted) {
        return;
      }
      setState(() {
        final index = _notifications.indexWhere(
          (item) => (item['id'] as num?)?.toInt() == id,
        );
        if (index >= 0) {
          _notifications[index] = {
            ..._notifications[index],
            'read_at': DateTime.now().toIso8601String(),
          };
        }
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    }
  }

  Future<void> _markAllRead() async {
    if (_unreadCount == 0) {
      return;
    }
    setState(() => _markingAll = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.markAllNotificationsRead(
        gymId: widget.repository.activeGymId,
        branchId: _branchId,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        final timestamp = DateTime.now().toIso8601String();
        _notifications = _notifications
            .map((item) => {...item, 'read_at': item['read_at'] ?? timestamp})
            .toList();
      });
      messenger.showSnackBar(
        const SnackBar(content: Text('All notifications marked as read.')),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    } finally {
      if (mounted) {
        setState(() => _markingAll = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _visibleNotifications();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Notifications',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (_unreadCount > 0)
                    StatusBadge(
                      label: '$_unreadCount unread',
                      icon: Icons.mark_email_unread_rounded,
                      color: AppColors.primaryBright,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Track announcements, dues, trainer assignments, retention nudges, and member-facing alerts from one inbox.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _MiniHighlight(label: 'Unread', value: '$_unreadCount'),
                  _MiniHighlight(
                    label: 'Total feed',
                    value: '${_notifications.length}',
                  ),
                  _MiniHighlight(
                    label: 'Read',
                    value: '${_notifications.length - _unreadCount}',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _isPermissionError(_error)
              ? const EmptyState(
                  title: 'Permission denied',
                  message:
                      'The current role does not have access to this notification feed.',
                  icon: Icons.lock_outline_rounded,
                )
              : AsyncStateView(
                  isLoading: _loading,
                  error: _error,
                  onRetry: _loadNotifications,
                  loadingChild: const _CollectionLoadingSkeleton(
                    destinationTitle: 'Notifications',
                  ),
                  child: Column(
                    children: [
                      PremiumCard(
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: _NotificationFeedFilter.values.map((
                                filter,
                              ) {
                                return ChoiceChip(
                                  selected: _filter == filter,
                                  label: Text(switch (filter) {
                                    _NotificationFeedFilter.all => 'All',
                                    _NotificationFeedFilter.unread => 'Unread',
                                    _NotificationFeedFilter.read => 'Read',
                                  }),
                                  onSelected: (_) {
                                    if (_filter == filter) return;
                                    setState(() => _filter = filter);
                                    _loadNotifications(reset: true);
                                  },
                                );
                              }).toList(),
                            ),
                            OutlinedButton.icon(
                              onPressed: _markingAll || _unreadCount == 0
                                  ? null
                                  : _markAllRead,
                              icon: const Icon(Icons.done_all_rounded),
                              label: Text(
                                _markingAll ? 'Updating...' : 'Read all',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                        child: visibleItems.isEmpty
                            ? const EmptyState(
                                title: 'No notifications',
                                message:
                                    'This inbox is clear for the selected filter right now.',
                                icon: Icons.notifications_none_rounded,
                              )
                            : RefreshIndicator(
                                onRefresh: _loadNotifications,
                                child: ListView.separated(
                                  itemCount:
                                      visibleItems.length + (_hasMore ? 1 : 0),
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, index) {
                                    if (index == visibleItems.length) {
                                      return Center(
                                        child: OutlinedButton.icon(
                                          onPressed: _loading
                                              ? null
                                              : () {
                                                  setState(() => _page += 1);
                                                  _loadNotifications(
                                                    reset: false,
                                                  );
                                                },
                                          icon: const Icon(
                                            Icons.expand_more_rounded,
                                          ),
                                          label: const Text('Load more'),
                                        ),
                                      );
                                    }
                                    return RevealOnBuild(
                                      delay: Duration(
                                        milliseconds: 40 * (index % 8),
                                      ),
                                      child: _NotificationCard(
                                        notification: visibleItems[index],
                                        onMarkRead: () =>
                                            _markRead(visibleItems[index]),
                                      ),
                                    );
                                  },
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.notification,
    required this.onMarkRead,
  });

  final Map<String, dynamic> notification;
  final VoidCallback onMarkRead;

  @override
  Widget build(BuildContext context) {
    final unread = notification['read_at'] == null;
    final type = notification['type']?.toString() ?? 'notification';

    return PremiumCard(
      onTap: unread ? onMarkRead : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: EdgeInsets.zero,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: unread
                ? AppColors.primaryBright.withValues(alpha: 0.42)
                : AppColors.stroke,
          ),
          gradient: unread
              ? LinearGradient(
                  colors: [
                    AppColors.primary.withValues(alpha: 0.18),
                    AppColors.surfaceStrong.withValues(alpha: 0.92),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        notification['title']?.toString() ?? 'Notification',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _formatDateTime(notification['created_at']),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                _NotificationTypeBadge(type: type),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              notification['body']?.toString() ?? 'No notification body.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (unread)
                  const StatusBadge(
                    label: 'Unread',
                    color: AppColors.primaryBright,
                    icon: Icons.circle_notifications_rounded,
                  )
                else
                  const StatusBadge(
                    label: 'Read',
                    color: AppColors.success,
                    icon: Icons.done_rounded,
                  ),
                const Spacer(),
                if (unread)
                  QuickActionButton(
                    label: 'Mark read',
                    icon: Icons.done_rounded,
                    onPressed: onMarkRead,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AudienceBadge extends StatelessWidget {
  const _AudienceBadge({required this.audience});

  final String audience;

  @override
  Widget build(BuildContext context) {
    return StatusBadge(
      label: _dashboardTitleCase(audience),
      icon: switch (audience) {
        'selected_members' => Icons.how_to_reg_rounded,
        'branch_specific' => Icons.location_city_rounded,
        _ => Icons.groups_rounded,
      },
      color: switch (audience) {
        'selected_members' => AppColors.primaryBright,
        'branch_specific' => AppColors.warning,
        _ => AppColors.info,
      },
    );
  }
}

class _NotificationTypeBadge extends StatelessWidget {
  const _NotificationTypeBadge({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final normalized = type.toLowerCase();
    return StatusBadge(
      label: _dashboardTitleCase(normalized),
      icon: switch (normalized) {
        'gym_announcement' => Icons.campaign_rounded,
        'payment_due' || 'custom_due' => Icons.payments_rounded,
        'membership_expiry' => Icons.event_busy_rounded,
        'trainer_assignment' => Icons.person_add_alt_1_rounded,
        'attendance_inactivity' => Icons.qr_code_scanner_rounded,
        'trial_booking' || 'trial_request_update' => Icons.flag_rounded,
        'workout_reminder' => Icons.fitness_center_rounded,
        'pr_achievement' => Icons.emoji_events_rounded,
        _ => Icons.notifications_active_rounded,
      },
      color: switch (normalized) {
        'gym_announcement' => AppColors.primaryBright,
        'payment_due' || 'custom_due' => AppColors.warning,
        'membership_expiry' => AppColors.error,
        'trainer_assignment' => AppColors.info,
        'attendance_inactivity' => AppColors.warning,
        'trial_booking' => AppColors.info,
        'trial_request_update' => AppColors.primary,
        'workout_reminder' => AppColors.success,
        'pr_achievement' => const Color(0xFFA78BFA),
        _ => AppColors.primary,
      },
    );
  }
}

class _GymReportsWorkspaceSection extends StatefulWidget {
  const _GymReportsWorkspaceSection({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<_GymReportsWorkspaceSection> createState() =>
      _GymReportsWorkspaceSectionState();
}

class _GymReportsWorkspaceSectionState
    extends State<_GymReportsWorkspaceSection> {
  static const Map<String, String> _defaultReportOptions = <String, String>{
    'overview': 'Reports Overview',
    'revenue': 'Revenue Report',
    'dues': 'Pending / Overdue Dues Report',
    'memberships': 'Membership Lifecycle Report',
    'attendance': 'Attendance Report',
    'trainers': 'Trainer Performance Report',
    'custom-fees': 'Custom Fee / Discount Report',
    'leads': 'Lead / Trial Conversion Report',
    'inactive-members': 'Inactive Members Report',
    'branch-comparison': 'Branch Comparison Report',
  };

  static const Map<String, String> _defaultStatusOptions = <String, String>{
    'active': 'Active',
    'expired': 'Expired',
    'expiring-soon': 'Expiring Soon',
    'partial': 'Partial',
    'overdue': 'Overdue',
    'pending': 'Pending',
    'completed': 'Completed',
    'converted': 'Converted',
  };

  String _reportKey = 'overview';
  bool _loading = true;
  bool _exporting = false;
  String? _error;
  Map<String, dynamic> _report = const {};
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _trainers = const [];
  List<Map<String, dynamic>> _plans = const [];
  Map<String, String> _statuses = _defaultStatusOptions;
  final TextEditingController _startDateController = TextEditingController();
  final TextEditingController _endDateController = TextEditingController();
  int? _branchId;
  int? _trainerId;
  int? _planId;
  String? _status;

  @override
  void initState() {
    super.initState();
    _branchId = widget.repository.activeBranchId;
    _loadOptions();
    _loadReport();
  }

  @override
  void dispose() {
    _startDateController.dispose();
    _endDateController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _normalizeTrainers(Iterable<dynamic> rawItems) {
    final normalized = <Map<String, dynamic>>[];
    final seenIds = <int>{};
    for (final entry in rawItems) {
      final map = _recordMap(entry);
      final user = _recordMap(map['user']);
      final id =
          (map['user_id'] as num?)?.toInt() ??
          (user['id'] as num?)?.toInt() ??
          (map['id'] as num?)?.toInt();
      if (id == null || !seenIds.add(id)) continue;
      final name =
          user['name']?.toString() ?? map['name']?.toString() ?? 'Trainer';
      normalized.add({'id': id, 'name': name});
    }
    return normalized;
  }

  Future<void> _loadOptions() async {
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/trainers', perPage: 100),
        widget.repository.fetchCollection(
          '/gym/membership-plans',
          perPage: 100,
        ),
      ]);
      if (!mounted) {
        return;
      }
      setState(() {
        if (_branches.isEmpty) {
          _branches = results[0].items;
        }
        if (_trainers.isEmpty) {
          _trainers = _normalizeTrainers(results[1].items);
        }
        if (_plans.isEmpty) {
          _plans = results[2].items;
        }
      });
    } catch (_) {
      // Filters remain usable via report['filter_options'].
    }
  }

  Future<void> _loadReport() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await widget.repository.fetchGymReport(
        _reportKey,
        queryParameters: {
          if (_startDateController.text.trim().isNotEmpty)
            'start_date': _startDateController.text.trim(),
          if (_endDateController.text.trim().isNotEmpty)
            'end_date': _endDateController.text.trim(),
          'branch_id': _branchId,
          if (_trainerId != null) 'trainer_id': _trainerId,
          if (_planId != null) 'plan_id': _planId,
          if (_status != null && _status!.isNotEmpty) 'status': _status,
        },
      );
      if (!mounted) {
        return;
      }
      final filters = _recordMap(report['filters']);
      final filterOptions = _recordMap(report['filter_options']);
      if (_startDateController.text.trim().isEmpty &&
          filters['start_date']?.toString().isNotEmpty == true) {
        _startDateController.text = filters['start_date'].toString();
      }
      if (_endDateController.text.trim().isEmpty &&
          filters['end_date']?.toString().isNotEmpty == true) {
        _endDateController.text = filters['end_date'].toString();
      }
      final optionBranches = filterOptions['branches'] is List
          ? (filterOptions['branches'] as List)
                .map((e) => _recordMap(e))
                .toList()
          : _branches;
      final optionTrainers = filterOptions['trainers'] is List
          ? _normalizeTrainers(filterOptions['trainers'] as List)
          : _trainers;
      final optionPlans = filterOptions['plans'] is List
          ? (filterOptions['plans'] as List).map((e) => _recordMap(e)).toList()
          : _plans;
      final rawStatuses = _recordMap(filterOptions['statuses']);
      final optionStatuses = rawStatuses.isNotEmpty
          ? rawStatuses.map((k, v) => MapEntry(k, v.toString()))
          : _statuses;
      setState(() {
        _report = report;
        if (optionBranches.isNotEmpty) _branches = optionBranches;
        if (optionTrainers.isNotEmpty) _trainers = optionTrainers;
        if (optionPlans.isNotEmpty) _plans = optionPlans;
        _statuses = optionStatuses;
        if (_branchId != null &&
            !_branches.any((b) => (b['id'] as num?)?.toInt() == _branchId)) {
          _branchId = null;
        }
        if (_trainerId != null &&
            !_trainers.any((t) => (t['id'] as num?)?.toInt() == _trainerId)) {
          _trainerId = null;
        }
        if (_planId != null &&
            !_plans.any((p) => (p['id'] as num?)?.toInt() == _planId)) {
          _planId = null;
        }
        if (_status != null && !_statuses.containsKey(_status)) {
          _status = null;
        }
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _exportReport() async {
    setState(() => _exporting = true);
    try {
      final bytes = await widget.repository.exportGymReport(
        _reportKey,
        filters: {
          if (_startDateController.text.trim().isNotEmpty)
            'start_date': _startDateController.text.trim(),
          if (_endDateController.text.trim().isNotEmpty)
            'end_date': _endDateController.text.trim(),
          'branch_id': _branchId,
          if (_trainerId != null) 'trainer_id': _trainerId,
          if (_planId != null) 'plan_id': _planId,
          if (_status != null && _status!.isNotEmpty) 'status': _status,
        },
      );
      if (!mounted) return;
      final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
      await shareAdminExport(
        bytes: bytes,
        fileName: 'gym-$_reportKey-$stamp.csv',
        mimeType: 'text/csv',
      );
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      }
    } finally {
    if (mounted) setState(() => _exporting = false);
    }
  }

  List<MetricChartPoint> _parseChartPoints(Object? rawSeries) {
    final entries = (rawSeries as List<dynamic>? ?? const []).whereType<Map>();
    return entries.map((entry) {
      final rawDate = entry['date']?.toString() ?? '';
      final parsedDate = DateTime.tryParse(rawDate);
      final label =
          entry['label']?.toString().trim().isNotEmpty == true
          ? entry['label'].toString()
          : (parsedDate != null
                ? DateFormat('dd MMM').format(parsedDate)
                : rawDate);
      final value =
          (entry['value'] as num?)?.toDouble() ??
          double.tryParse('${entry['value']}') ??
          0.0;
      return MetricChartPoint(
        label: label,
        value: value,
        timestamp: parsedDate,
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final serverOptions = _recordMap(_report['report_options']).map(
      (key, value) => MapEntry(key, value.toString()),
    );
    final reportOptions = <String, String>{
      ..._defaultReportOptions,
      ...serverOptions,
    };
    final summaryCards =
        (_report['summary_cards'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry))
            .toList();
    final chartCards = (_report['chart_cards'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final reportCharts = _recordMap(_report['charts']);
    final singleSeriesPoints = _parseChartPoints(_report['chart_series']);
    final overviewRevenuePoints = _parseChartPoints(reportCharts['revenue']);
    final overviewAttendancePoints = _parseChartPoints(
      reportCharts['attendance'],
    );
    final trendCharts = <Widget>[
      if (singleSeriesPoints.isNotEmpty)
        MetricTrendChart(
          title: _report['chart_title']?.toString() ?? 'Daily Trend',
          subtitle:
              _report['report_description']?.toString() ??
              _report['description']?.toString(),
          points: singleSeriesPoints,
          accentColor: _reportKey == 'revenue'
              ? AppColors.success
              : AppColors.primaryBright,
          unit: _report['chart_unit']?.toString() ?? '',
        ),
      if (singleSeriesPoints.isEmpty && overviewRevenuePoints.isNotEmpty)
        MetricTrendChart(
          title: 'Revenue Trend',
          subtitle: 'Recorded collections across selected period',
          points: overviewRevenuePoints,
          accentColor: AppColors.success,
          unit: 'Rs',
        ),
      if (singleSeriesPoints.isEmpty && overviewAttendancePoints.isNotEmpty)
        MetricTrendChart(
          title: 'Attendance Trend',
          subtitle: 'Member check-ins across selected period',
          points: overviewAttendancePoints,
          accentColor: AppColors.primaryBright,
          unit: 'visits',
        ),
    ];
    final rows = (_report['rows'] as List<dynamic>? ?? const [])
        .map(
          (entry) =>
              (entry as List<dynamic>).map((cell) => cell.toString()).toList(),
        )
        .toList();
    final columns = (_report['columns'] as List<dynamic>? ?? const [])
        .map((entry) => entry.toString())
        .toList();
    final emptyState = _recordMap(_report['empty_state']);

    final safeBranchId = _branches.any(
      (b) => (b['id'] as num?)?.toInt() == _branchId,
    )
        ? _branchId
        : null;
    final safeTrainerId = _trainers.any(
      (t) => (t['id'] as num?)?.toInt() == _trainerId,
    )
        ? _trainerId
        : null;
    final safePlanId = _plans.any(
      (p) => (p['id'] as num?)?.toInt() == _planId,
    )
        ? _planId
        : null;
    final safeStatus =
        _status != null && _statuses.containsKey(_status) ? _status : null;

    return RefreshIndicator(
      onRefresh: _loadReport,
      child: ListView(
        children: [
          PremiumCard(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 520;
                final exportButton = OutlinedButton.icon(
                  onPressed: _loading || _exporting ? null : _exportReport,
                  icon: _exporting
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.file_download_outlined),
                  label: Text(_exporting ? 'Preparing CSV' : 'Export CSV'),
                );
                final startField = TextFormField(
                  controller: _startDateController,
                  readOnly: true,
                  onTap: () => _pickIsoDateInto(
                    context,
                    _startDateController,
                    onChanged: () => setState(() {}),
                  ),
                  decoration: InputDecoration(
                    labelText: 'Start date',
                    suffixIcon: _startDateController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () =>
                                setState(() => _startDateController.clear()),
                          )
                        : const Icon(Icons.calendar_today_rounded, size: 18),
                  ),
                );
                final endField = TextFormField(
                  controller: _endDateController,
                  readOnly: true,
                  onTap: () => _pickIsoDateInto(
                    context,
                    _endDateController,
                    onChanged: () => setState(() {}),
                  ),
                  decoration: InputDecoration(
                    labelText: 'End date',
                    suffixIcon: _endDateController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () =>
                                setState(() => _endDateController.clear()),
                          )
                        : const Icon(Icons.calendar_today_rounded, size: 18),
                  ),
                );
                final branchField = DropdownButtonFormField<int?>(
                  initialValue: safeBranchId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Branch'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All branches'),
                    ),
                    ..._branches
                        .where((b) => (b['id'] as num?)?.toInt() != null)
                        .map(
                          (branch) => DropdownMenuItem<int?>(
                            value: (branch['id'] as num).toInt(),
                            child: Text(
                              branch['name']?.toString() ?? 'Branch',
                            ),
                          ),
                        ),
                  ],
                  onChanged: (value) => setState(() => _branchId = value),
                );
                final trainerField = DropdownButtonFormField<int?>(
                  initialValue: safeTrainerId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Trainer'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All trainers'),
                    ),
                    ..._trainers
                        .where((t) => (t['id'] as num?)?.toInt() != null)
                        .map(
                          (trainer) => DropdownMenuItem<int?>(
                            value: (trainer['id'] as num).toInt(),
                            child: Text(
                              trainer['name']?.toString() ?? 'Trainer',
                            ),
                          ),
                        ),
                  ],
                  onChanged: (value) => setState(() => _trainerId = value),
                );
                final planField = DropdownButtonFormField<int?>(
                  initialValue: safePlanId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Plan'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All plans'),
                    ),
                    ..._plans
                        .where((p) => (p['id'] as num?)?.toInt() != null)
                        .map(
                          (plan) => DropdownMenuItem<int?>(
                            value: (plan['id'] as num).toInt(),
                            child: Text(plan['name']?.toString() ?? 'Plan'),
                          ),
                        ),
                  ],
                  onChanged: (value) => setState(() => _planId = value),
                );
                final statusField = DropdownButtonFormField<String?>(
                  initialValue: safeStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All statuses'),
                    ),
                    ..._statuses.entries.map(
                      (entry) => DropdownMenuItem<String?>(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                    ),
                  ],
                  onChanged: (value) => setState(() => _status = value),
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (constraints.maxWidth < 460) ...[
                      Text(
                        'Gym Reports',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Monitor revenue, dues, memberships, attendance, trainers, custom fees, and lead conversion with gym-scoped filters.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      exportButton,
                    ] else
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Gym Reports',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Monitor revenue, dues, memberships, attendance, trainers, custom fees, and lead conversion with gym-scoped filters.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          exportButton,
                        ],
                      ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: reportOptions.entries.map((entry) {
                        return ChoiceChip(
                          selected: _reportKey == entry.key,
                          label: Text(entry.value),
                          onSelected: (_) {
                            setState(() => _reportKey = entry.key);
                            _loadReport();
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    if (narrow) ...[
                      startField,
                      const SizedBox(height: 12),
                      endField,
                      const SizedBox(height: 12),
                      branchField,
                      const SizedBox(height: 12),
                      trainerField,
                      const SizedBox(height: 12),
                      planField,
                      const SizedBox(height: 12),
                      statusField,
                    ] else ...[
                      Row(
                        children: [
                          Expanded(child: startField),
                          const SizedBox(width: 12),
                          Expanded(child: endField),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: branchField),
                          const SizedBox(width: 12),
                          Expanded(child: trainerField),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: planField),
                          const SizedBox(width: 12),
                          Expanded(child: statusField),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        GradientButton(
                          label: 'Apply Filters',
                          icon: Icons.filter_alt_rounded,
                          onPressed: _loadReport,
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            _startDateController.clear();
                            _endDateController.clear();
                            setState(() {
                              _branchId = null;
                              _trainerId = null;
                              _planId = null;
                              _status = null;
                            });
                            _loadReport();
                          },
                          icon: const Icon(Icons.restart_alt_rounded),
                          label: const Text('Reset'),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          if (_isPermissionError(_error))
            const EmptyState(
              title: 'Permission denied',
              message:
                  'The current role needs report access to open this reporting workspace.',
              icon: Icons.lock_outline_rounded,
            )
          else if (_loading)
            const LoadingState(label: 'Loading reports...')
          else if (_error != null)
            ErrorState(message: _error!, onRetry: _loadReport)
          else ...[
            if (summaryCards.isNotEmpty) ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  final fullWidth = constraints.maxWidth < 520;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: summaryCards
                        .map(
                          (card) => SizedBox(
                            width: fullWidth ? double.infinity : 220,
                            child: StatCard(
                              label: card['label']?.toString() ?? 'Metric',
                              value: card['value']?.toString() ?? '--',
                              caption: card['hint']?.toString(),
                              icon: Icons.auto_graph_rounded,
                            ),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
              const SizedBox(height: 16),
            ],
            if (trendCharts.isNotEmpty) ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 900 || trendCharts.length == 1) {
                    return Column(
                      children: [
                        for (var i = 0; i < trendCharts.length; i++) ...[
                          if (i > 0) const SizedBox(height: 16),
                          trendCharts[i],
                        ],
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: trendCharts[0]),
                      const SizedBox(width: 16),
                      Expanded(child: trendCharts[1]),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
            ],
            if (chartCards.isNotEmpty) ...[
              PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Period Highlights',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final fullWidth = constraints.maxWidth < 520;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: chartCards
                              .map(
                                (card) => SizedBox(
                                  width: fullWidth ? double.infinity : 220,
                                  child: StatCard(
                                    label: card['label']?.toString() ?? 'Trend',
                                    value: card['value']?.toString() ?? '--',
                                    caption: card['hint']?.toString(),
                                    icon: Icons.insights_rounded,
                                    color: AppColors.accentPurple,
                                  ),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    columns.isNotEmpty ? 'Report Table' : 'Report Output',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (rows.isEmpty)
                    EmptyState(
                      title:
                          emptyState['title']?.toString() ?? 'No report data',
                      message:
                          emptyState['message']?.toString() ??
                          'The selected filters returned no rows.',
                      icon: Icons.inbox_rounded,
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: columns
                            .map((column) => DataColumn(label: Text(column)))
                            .toList(),
                        rows: rows
                            .map(
                              (row) => DataRow(
                                cells: row
                                    .map((cell) => DataCell(Text(cell)))
                                    .toList(),
                              ),
                            )
                            .toList(),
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

class _GymSettingsWorkspaceSection extends StatefulWidget {
  const _GymSettingsWorkspaceSection({
    super.key,
    required this.appUser,
    required this.repository,
    required this.visibleDestinationTitles,
    required this.onOpenNotificationPreferences,
    required this.onOpenSection,
    this.onOpenPrivacyConsents,
    this.onOpenPrivacyRequests,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Set<String> visibleDestinationTitles;
  final Future<void> Function() onOpenNotificationPreferences;
  final ValueChanged<String> onOpenSection;
  final Future<void> Function()? onOpenPrivacyConsents;
  final Future<void> Function()? onOpenPrivacyRequests;

  @override
  State<_GymSettingsWorkspaceSection> createState() =>
      _GymSettingsWorkspaceSectionState();
}

class _GymSettingsWorkspaceSectionState
    extends State<_GymSettingsWorkspaceSection> {
  final TextEditingController _billingController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _successMessage;
  bool _preventDuplicateCheckIns = true;
  bool _transactionalEmailsEnabled = true;
  List<Map<String, dynamic>> _recentEmailDeliveries = const [];
  Set<String> _staffPermissionDefaults = <String>{};

  static const List<String> _permissionOptions = <String>[
    'view_billing',
    'collect_payment',
    'edit_custom_fee',
    'manage_attendance',
    'manage_members',
    'manage_trainers',
    'send_announcements',
    'view_reports',
    'manage_staff',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _billingController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final settings = await widget.repository.fetchGymSettings();
      if (!mounted) {
        return;
      }
      _billingController.text =
          settings['billing_settings_placeholder']?.toString() ?? '';
      setState(() {
        _preventDuplicateCheckIns =
            settings['attendance_duplicate_checkin_rule'] == true;
        _transactionalEmailsEnabled =
            settings['transactional_email_enabled'] != false;
        _recentEmailDeliveries =
            (settings['recent_email_deliveries'] as List<dynamic>? ?? const [])
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
        _staffPermissionDefaults =
            (settings['staff_permission_defaults'] as List<dynamic>? ??
                    const [])
                .map((entry) => entry.toString())
                .toSet();
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _successMessage = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.updateGymSettings({
        'attendance_duplicate_checkin_rule': _preventDuplicateCheckIns,
        'transactional_email_enabled': _transactionalEmailsEnabled,
        'billing_settings_placeholder': _billingController.text.trim().isEmpty
            ? null
            : _billingController.text.trim(),
        'staff_permission_defaults': _staffPermissionDefaults.toList(),
      });
      if (!mounted) {
        return;
      }
      setState(() => _successMessage = 'Settings saved successfully.');
      messenger.showSnackBar(
        const SnackBar(content: Text('Gym settings updated successfully.')),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(label: 'Loading gym settings...'),
      child: ListView(
        children: [
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Gym Settings',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'Control attendance policy, notification preference access, billing placeholder notes, and default staff permissions from one surface.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (_successMessage != null) ...[
                  const SizedBox(height: 16),
                  StatusBadge(
                    label: _successMessage!,
                    color: AppColors.success,
                    icon: Icons.check_circle_rounded,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Member Email',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Send transactional emails'),
                  subtitle: const Text(
                    'Controls member invitations, trial updates, payment receipts, and scheduled membership reminders.',
                  ),
                  value: _transactionalEmailsEnabled,
                  onChanged: _saving
                      ? null
                      : (value) =>
                            setState(() => _transactionalEmailsEnabled = value),
                ),
                const SizedBox(height: 8),
                Text(
                  'Recent delivery',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                if (_recentEmailDeliveries.isEmpty)
                  const Text('No transactional email has been recorded yet.')
                else
                  ..._recentEmailDeliveries.map(
                    (delivery) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(delivery['subject']?.toString() ?? 'Email'),
                      subtitle: Text(
                        '${delivery['recipient_email'] ?? ''} · ${_formatDateTime(delivery['created_at'] ?? delivery['sent_at'])}',
                      ),
                      trailing: Text(delivery['status']?.toString() ?? ''),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Attendance Rule',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Prevent duplicate same-day check-ins'),
                  subtitle: const Text(
                    'Keep repeat same-day attendance records blocked unless the backend override allows it.',
                  ),
                  value: _preventDuplicateCheckIns,
                  onChanged: _saving
                      ? null
                      : (value) =>
                            setState(() => _preventDuplicateCheckIns = value),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Billing & Invoice Notes',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _billingController,
                  minLines: 4,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Billing notes',
                    hintText:
                        'Capture internal billing instructions, invoice footer notes, or front-desk collection guidelines.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Staff Permission Defaults',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _permissionOptions.map((permission) {
                    final selected = _staffPermissionDefaults.contains(
                      permission,
                    );
                    return FilterChip(
                      selected: selected,
                      label: Text(_dashboardTitleCase(permission)),
                      onSelected: _saving
                          ? null
                          : (_) => setState(() {
                              selected
                                  ? _staffPermissionDefaults.remove(permission)
                                  : _staffPermissionDefaults.add(permission);
                            }),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Shortcuts',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    QuickActionButton(
                      label: 'Notification Preferences',
                      icon: Icons.notifications_active_rounded,
                      onPressed: widget.onOpenNotificationPreferences,
                    ),
                    if (widget.visibleDestinationTitles.contains('Gym Profile'))
                      QuickActionButton(
                        label: 'Gym Profile',
                        icon: Icons.store_mall_directory_rounded,
                        onPressed: () => widget.onOpenSection('Gym Profile'),
                      ),
                    if (widget.visibleDestinationTitles.contains('Staff'))
                      QuickActionButton(
                        label: 'Permissions',
                        icon: Icons.badge_rounded,
                        onPressed: () => widget.onOpenSection('Staff'),
                      ),
                    if (widget.onOpenPrivacyConsents != null)
                      QuickActionButton(
                        label: 'Privacy & Consent',
                        icon: Icons.verified_user_outlined,
                        onPressed: widget.onOpenPrivacyConsents,
                      ),
                    if (widget.onOpenPrivacyRequests != null)
                      QuickActionButton(
                        label: 'Data & Deletion',
                        icon: Icons.privacy_tip_outlined,
                        onPressed: widget.onOpenPrivacyRequests,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          GradientButton(
            label: 'Save Settings',
            icon: Icons.save_rounded,
            loading: _saving,
            expanded: true,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _PlatformSettingsWorkspaceSection extends StatefulWidget {
  const _PlatformSettingsWorkspaceSection({
    required this.repository,
    required this.onOpenNotificationPreferences,
    required this.onOpenSection,
  });

  final AdminRepository repository;
  final Future<void> Function() onOpenNotificationPreferences;
  final ValueChanged<String> onOpenSection;

  @override
  State<_PlatformSettingsWorkspaceSection> createState() =>
      _PlatformSettingsWorkspaceSectionState();
}

class _PlatformSettingsWorkspaceSectionState
    extends State<_PlatformSettingsWorkspaceSection> {
  final _supportEmailController = TextEditingController();
  final _supportPhoneController = TextEditingController();
  final _privacyUrlController = TextEditingController();
  final _termsUrlController = TextEditingController();
  final _commissionController = TextEditingController();
  final _promotedPriceController = TextEditingController();
  final _featuredPriceController = TextEditingController();
  final _bannersPlaceholderController = TextEditingController();
  final _featureFlagsController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _successMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _supportEmailController.dispose();
    _supportPhoneController.dispose();
    _privacyUrlController.dispose();
    _termsUrlController.dispose();
    _commissionController.dispose();
    _promotedPriceController.dispose();
    _featuredPriceController.dispose();
    _bannersPlaceholderController.dispose();
    _featureFlagsController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final settings = await widget.repository.fetchPlatformSettings();
      if (!mounted) {
        return;
      }
      _supportEmailController.text =
          settings['support_email']?.toString() ?? '';
      _supportPhoneController.text =
          settings['support_phone']?.toString() ?? '';
      _privacyUrlController.text =
          settings['privacy_policy_url']?.toString() ?? '';
      _termsUrlController.text = settings['terms_url']?.toString() ?? '';
      _commissionController.text =
          settings['default_commission_percentage']?.toString() ?? '';
      _promotedPriceController.text =
          settings['promoted_listing_price']?.toString() ?? '';
      _featuredPriceController.text =
          settings['featured_listing_price']?.toString() ?? '';
      _bannersPlaceholderController.text =
          settings['app_banners_placeholder']?.toString() ?? '';
      _featureFlagsController.text =
          settings['feature_flags_placeholder']?.toString() ?? '';
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _successMessage = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.updatePlatformSettings({
        'support_email': _nullable(_supportEmailController.text),
        'support_phone': _nullable(_supportPhoneController.text),
        'privacy_policy_url': _nullable(_privacyUrlController.text),
        'terms_url': _nullable(_termsUrlController.text),
        'default_commission_percentage': _numberOrNull(
          _commissionController.text,
        ),
        'promoted_listing_price': _numberOrNull(_promotedPriceController.text),
        'featured_listing_price': _numberOrNull(_featuredPriceController.text),
        'app_banners_placeholder': _nullable(
          _bannersPlaceholderController.text,
        ),
        'feature_flags_placeholder': _nullable(_featureFlagsController.text),
      });
      if (!mounted) {
        return;
      }
      setState(() => _successMessage = 'Platform settings saved.');
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Platform settings updated successfully.'),
        ),
      );
    } catch (exception) {
      if (!mounted) {
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(userFacingError(exception))),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  String? _nullable(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  double? _numberOrNull(String value) => double.tryParse(value.trim());

  @override
  Widget build(BuildContext context) {
    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(label: 'Loading platform settings...'),
      child: ListView(
        children: [
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Platform Settings',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'Control support contacts, policy links, listing prices, and placeholder platform feature flags.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (_successMessage != null) ...[
                  const SizedBox(height: 16),
                  StatusBadge(
                    label: _successMessage!,
                    color: AppColors.success,
                    icon: Icons.check_circle_rounded,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Support', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                TextField(
                  controller: _supportEmailController,
                  decoration: const InputDecoration(labelText: 'Support email'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _supportPhoneController,
                  decoration: const InputDecoration(labelText: 'Support phone'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _privacyUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Privacy policy URL',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _termsUrlController,
                  decoration: const InputDecoration(labelText: 'Terms URL'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Commercial Controls',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _commissionController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Default commission %',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _promotedPriceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Promoted listing price',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _featuredPriceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Featured listing price',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Platform Placeholders',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bannersPlaceholderController,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'App banners placeholder',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _featureFlagsController,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Feature flags placeholder',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                QuickActionButton(
                  label: 'Notification Preferences',
                  icon: Icons.notifications_active_rounded,
                  onPressed: widget.onOpenNotificationPreferences,
                ),
                QuickActionButton(
                  label: 'Banners',
                  icon: Icons.view_day_rounded,
                  onPressed: () => widget.onOpenSection('Banners'),
                ),
                QuickActionButton(
                  label: 'Audit Logs',
                  icon: Icons.history_rounded,
                  onPressed: () => widget.onOpenSection('Audit Logs'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          GradientButton(
            label: 'Save Platform Settings',
            icon: Icons.save_rounded,
            loading: _saving,
            expanded: true,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _GymAuditLogsWorkspaceSection extends StatefulWidget {
  const _GymAuditLogsWorkspaceSection({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<_GymAuditLogsWorkspaceSection> createState() =>
      _GymAuditLogsWorkspaceSectionState();
}

class _GymAuditLogsWorkspaceSectionState
    extends State<_GymAuditLogsWorkspaceSection> {
  final TextEditingController _actionController = TextEditingController();
  final TextEditingController _actorController = TextEditingController();
  final TextEditingController _startDateController = TextEditingController();
  final TextEditingController _endDateController = TextEditingController();
  final Set<int> _expandedLogIds = <int>{};
  List<Map<String, dynamic>> _logs = const [];
  List<Map<String, dynamic>> _branches = const [];
  bool _loading = true;
  bool _exporting = false;
  String? _error;
  int _page = 1;
  int _lastPage = 1;
  int? _branchId;

  bool get _hasMore => _page < _lastPage;

  @override
  void initState() {
    super.initState();
    _branchId = widget.repository.activeBranchId;
    _loadBranches();
    _load(reset: true);
  }

  @override
  void dispose() {
    _actionController.dispose();
    _actorController.dispose();
    _startDateController.dispose();
    _endDateController.dispose();
    super.dispose();
  }

  Future<void> _loadBranches() async {
    try {
      final response = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _branches = response.items;
        if (_branchId != null &&
            !_branches.any((b) => (b['id'] as num?)?.toInt() == _branchId)) {
          _branchId = null;
        }
      });
    } catch (_) {
      // Keep audit list usable without branch options.
    }
  }

  Future<void> _load({bool reset = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 1;
        _lastPage = 1;
      }
    });
    try {
      final response = await widget.repository.fetchGymAuditLogs(
        page: _page,
        perPage: 20,
        queryParameters: {
          if (_actionController.text.trim().isNotEmpty)
            'action': _actionController.text.trim(),
          if (_actorController.text.trim().isNotEmpty)
            'actor': _actorController.text.trim(),
          if (_startDateController.text.trim().isNotEmpty)
            'start_date': _startDateController.text.trim(),
          if (_endDateController.text.trim().isNotEmpty)
            'end_date': _endDateController.text.trim(),
          'branch_id': _branchId,
        },
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _logs = reset ? response.items : [..._logs, ...response.items];
        _page = response.currentPage;
        _lastPage = response.lastPage;
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _exportLogs() async {
    setState(() => _exporting = true);
    try {
      final bytes = await widget.repository.exportGymAuditLogs(
        filters: {
          if (_actionController.text.trim().isNotEmpty)
            'action': _actionController.text.trim(),
          if (_actorController.text.trim().isNotEmpty)
            'actor': _actorController.text.trim(),
          if (_startDateController.text.trim().isNotEmpty)
            'start_date': _startDateController.text.trim(),
          if (_endDateController.text.trim().isNotEmpty)
            'end_date': _endDateController.text.trim(),
          'branch_id': _branchId,
        },
      );
      if (!mounted) return;
      final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
      await shareAdminExport(
        bytes: bytes,
        fileName: 'gym-audit-logs-$stamp.csv',
        mimeType: 'text/csv',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _serializeAuditValue(Object? raw) {
    if (raw == null) {
      return '--';
    }
    if (raw is Map || raw is List) {
      return const JsonEncoder.withIndent('  ').convert(raw);
    }
    return raw.toString();
  }

  bool _isTruncatable(Object? oldValues, Object? newValues) {
    return _serializeAuditValue(oldValues).length > 320 ||
        _serializeAuditValue(newValues).length > 320;
  }

  String _valuePreview(Object? raw, {required bool expanded}) {
    final text = _serializeAuditValue(raw);
    if (expanded || text.length <= 320) {
      return text;
    }
    return '${text.substring(0, 320)}...';
  }

  Widget _buildValueBox(BuildContext context, String label, String content) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceStrong.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SelectableText(content, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeBranchId = _branches.any(
      (b) => (b['id'] as num?)?.toInt() == _branchId,
    )
        ? _branchId
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PremiumCard(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 520;
              final actionField = TextFormField(
                controller: _actionController,
                decoration: const InputDecoration(labelText: 'Action'),
              );
              final actorField = TextFormField(
                controller: _actorController,
                decoration: const InputDecoration(labelText: 'Actor'),
              );
              final startField = TextFormField(
                controller: _startDateController,
                readOnly: true,
                onTap: () => _pickIsoDateInto(
                  context,
                  _startDateController,
                  onChanged: () => setState(() {}),
                ),
                decoration: InputDecoration(
                  labelText: 'Start date',
                  suffixIcon: _startDateController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () =>
                              setState(() => _startDateController.clear()),
                        )
                      : const Icon(Icons.calendar_today_rounded, size: 18),
                ),
              );
              final endField = TextFormField(
                controller: _endDateController,
                readOnly: true,
                onTap: () => _pickIsoDateInto(
                  context,
                  _endDateController,
                  onChanged: () => setState(() {}),
                ),
                decoration: InputDecoration(
                  labelText: 'End date',
                  suffixIcon: _endDateController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () =>
                              setState(() => _endDateController.clear()),
                        )
                      : const Icon(Icons.calendar_today_rounded, size: 18),
                ),
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Audit Logs',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Inspect scoped operational changes across members, attendance, payments, public listing, permissions, and other gym activity.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  if (narrow) ...[
                    actionField,
                    const SizedBox(height: 12),
                    actorField,
                    const SizedBox(height: 12),
                    startField,
                    const SizedBox(height: 12),
                    endField,
                  ] else ...[
                    Row(
                      children: [
                        Expanded(child: actionField),
                        const SizedBox(width: 12),
                        Expanded(child: actorField),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: startField),
                        const SizedBox(width: 12),
                        Expanded(child: endField),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    initialValue: safeBranchId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Branch'),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('All branches'),
                      ),
                      ..._branches
                          .where((b) => (b['id'] as num?)?.toInt() != null)
                          .map(
                            (branch) => DropdownMenuItem<int?>(
                              value: (branch['id'] as num).toInt(),
                              child: Text(
                                branch['name']?.toString() ?? 'Branch',
                              ),
                            ),
                          ),
                    ],
                    onChanged: (value) => setState(() => _branchId = value),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      GradientButton(
                        label: 'Apply Filters',
                        icon: Icons.filter_alt_rounded,
                        onPressed: () => _load(reset: true),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          _actionController.clear();
                          _actorController.clear();
                          _startDateController.clear();
                          _endDateController.clear();
                          setState(() => _branchId = null);
                          _load(reset: true);
                        },
                        icon: const Icon(Icons.restart_alt_rounded),
                        label: const Text('Reset'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _loading || _exporting ? null : _exportLogs,
                        icon: const Icon(Icons.download_rounded),
                        label: Text(
                          _exporting ? 'Preparing CSV' : 'Export CSV',
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _isPermissionError(_error)
              ? const EmptyState(
                  title: 'Permission denied',
                  message:
                      'The current role needs audit-log access to inspect this activity timeline.',
                  icon: Icons.lock_outline_rounded,
                )
              : AsyncStateView(
                  isLoading: _loading && _logs.isEmpty,
                  error: _error,
                  onRetry: () => _load(reset: true),
                  loadingChild: const _CollectionLoadingSkeleton(
                    destinationTitle: 'Notifications',
                  ),
                  isEmpty: _logs.isEmpty && !_loading,
                  emptyTitle: 'No audit logs',
                  emptyMessage:
                      'No audit events match the selected filters right now.',
                  emptyIcon: Icons.history_toggle_off_rounded,
                  child: RefreshIndicator(
                    onRefresh: () => _load(reset: true),
                    child: ListView.separated(
                      itemCount: _logs.length + (_hasMore ? 1 : 0),
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index >= _logs.length) {
                          return Center(
                            child: OutlinedButton.icon(
                              onPressed: _loading
                                  ? null
                                  : () {
                                      setState(() => _page += 1);
                                      _load();
                                    },
                              icon: const Icon(Icons.expand_more_rounded),
                              label: const Text('Load more'),
                            ),
                          );
                        }
                        final log = _logs[index];
                        final logKey = (log['id'] as num?)?.toInt() ?? -index;
                        final expanded = _expandedLogIds.contains(logKey);
                        final actor = _recordMap(log['actor']);
                        final branch = _recordMap(log['branch']);
                        final oldValues = log['old_values'];
                        final newValues = log['new_values'];
                        final truncatable = _isTruncatable(
                          oldValues,
                          newValues,
                        );
                        return RevealOnBuild(
                          delay: Duration(milliseconds: 40 * (index % 8)),
                          child: PremiumCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            log['action']?.toString() ??
                                                'Audit event',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleLarge,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${actor['name'] ?? log['actor_role'] ?? 'System'} • ${_formatDateTime(log['occurred_at'] ?? log['created_at'])}',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (branch['name']?.toString().isNotEmpty ==
                                        true)
                                      StatusBadge(
                                        label: branch['name'].toString(),
                                        icon: Icons.location_city_rounded,
                                        color: AppColors.info,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (log['subject']?.toString().isNotEmpty ==
                                        true)
                                      _InlineBadge(
                                        label: log['subject'].toString(),
                                      ),
                                    if (log['event']?.toString().isNotEmpty ==
                                        true)
                                      _InlineBadge(
                                        label: log['event'].toString(),
                                      ),
                                  ],
                                ),
                                if (oldValues != null || newValues != null) ...[
                                  const SizedBox(height: 14),
                                  LayoutBuilder(
                                    builder: (context, constraints) {
                                      final oldBox = _buildValueBox(
                                        context,
                                        'Old values',
                                        _valuePreview(
                                          oldValues,
                                          expanded: expanded,
                                        ),
                                      );
                                      final newBox = _buildValueBox(
                                        context,
                                        'New values',
                                        _valuePreview(
                                          newValues,
                                          expanded: expanded,
                                        ),
                                      );
                                      if (constraints.maxWidth < 640) {
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            oldBox,
                                            const SizedBox(height: 10),
                                            newBox,
                                          ],
                                        );
                                      }
                                      return Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(child: oldBox),
                                          const SizedBox(width: 12),
                                          Expanded(child: newBox),
                                        ],
                                      );
                                    },
                                  ),
                                  if (truncatable)
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton.icon(
                                        onPressed: () => setState(() {
                                          expanded
                                              ? _expandedLogIds.remove(logKey)
                                              : _expandedLogIds.add(logKey);
                                        }),
                                        icon: Icon(
                                          expanded
                                              ? Icons.unfold_less_rounded
                                              : Icons.unfold_more_rounded,
                                          size: 18,
                                        ),
                                        label: Text(
                                          expanded
                                              ? 'Collapse'
                                              : 'Show full JSON',
                                        ),
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _CollectionLoadingSkeleton extends StatelessWidget {
  const _CollectionLoadingSkeleton({required this.destinationTitle});

  final String destinationTitle;

  @override
  Widget build(BuildContext context) {
    Widget content;

    switch (destinationTitle) {
      case 'Members':
        content = Column(
          children: const [
            SkeletonListCard(lines: 3),
            SizedBox(height: 10),
            SkeletonListCard(lines: 3),
            SizedBox(height: 10),
            SkeletonListCard(lines: 3),
          ],
        );
        break;
      case 'Trainers':
      case 'Staff':
        content = Column(
          children: const [
            SkeletonListCard(lines: 2),
            SizedBox(height: 10),
            SkeletonListCard(lines: 2),
            SizedBox(height: 10),
            SkeletonListCard(lines: 2),
          ],
        );
        break;
      case 'Notifications':
      case 'Announcements':
        content = const SkeletonNotificationsList(items: 5);
        break;
      case 'Payments':
        content = const SkeletonHistoryList(items: 5);
        break;
      default:
        content = const SkeletonReportsTable(rows: 5, columns: 4);
    }

    return SkeletonPulse(
      child: Column(
        children: [
          Row(
            children: const [
              Expanded(child: SkeletonBox(height: 54, radius: 18)),
              SizedBox(width: 12),
              SkeletonBox(height: 46, width: 92, radius: 16),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(child: SingleChildScrollView(child: content)),
        ],
      ),
    );
  }
}

class _CollectionRecordCard extends StatelessWidget {
  const _CollectionRecordCard({
    required this.appUser,
    this.activeGymId,
    required this.destinationTitle,
    required this.item,
    required this.title,
    required this.subtitle,
    required this.onOpenMemberDetail,
    required this.onCollectPayment,
    required this.onSetCustomFee,
    required this.onMarkAttendance,
    required this.onAssignTrainer,
    required this.onRenewMembership,
    required this.onSendReminder,
    required this.onAssignMembers,
    required this.onViewTrainerPerformance,
    required this.onDeactivateTrainer,
    this.onDeleteTrainer,
    required this.onPlatformApprove,
    required this.onPlatformReject,
    required this.onPlatformVerify,
    required this.onPlatformFeature,
    required this.onPlatformPromote,
    required this.onPlatformDeactivate,
    required this.onPlatformViewDetails,
    required this.onPlatformUserViewDetails,
    required this.onPlatformUserToggle,
    required this.onPlatformGymOwnerViewDetails,
    required this.onPlatformGymOwnerToggle,
    required this.onPlatformFacilityViewDetails,
    required this.onPlatformFacilityToggle,
    required this.onPlatformFacilityDelete,
    required this.onPlatformFacilityEdit,
    required this.onStaffViewDetails,
    this.onStaffToggle,
    this.onStaffDelete,
    this.onStaffEdit,
    required this.onBranchViewDetails,
    this.onBranchToggle,
    this.onBranchDelete,
    this.onBranchEdit,
    required this.onMembershipPlanViewDetails,
    this.onMembershipPlanToggle,
    required this.onMembershipViewDetails,
    this.onTap,
  });

  final AppUser appUser;
  final int? activeGymId;
  final String destinationTitle;
  final Map<String, dynamic> item;
  final String title;
  final String subtitle;
  final VoidCallback onOpenMemberDetail;
  final VoidCallback onCollectPayment;
  final VoidCallback onSetCustomFee;
  final VoidCallback onMarkAttendance;
  final VoidCallback onAssignTrainer;
  final VoidCallback onRenewMembership;
  final VoidCallback onSendReminder;
  final VoidCallback onAssignMembers;
  final VoidCallback onViewTrainerPerformance;
  final VoidCallback onDeactivateTrainer;
  final VoidCallback? onDeleteTrainer;
  final VoidCallback onPlatformApprove;
  final VoidCallback onPlatformReject;
  final VoidCallback onPlatformVerify;
  final VoidCallback onPlatformFeature;
  final VoidCallback onPlatformPromote;
  final VoidCallback onPlatformDeactivate;
  final VoidCallback onPlatformViewDetails;
  final VoidCallback onPlatformUserViewDetails;
  final VoidCallback onPlatformUserToggle;
  final VoidCallback onPlatformGymOwnerViewDetails;
  final VoidCallback onPlatformGymOwnerToggle;
  final VoidCallback onPlatformFacilityViewDetails;
  final VoidCallback onPlatformFacilityToggle;
  final VoidCallback onPlatformFacilityDelete;
  final VoidCallback onPlatformFacilityEdit;
  final VoidCallback onStaffViewDetails;
  final VoidCallback? onStaffToggle;
  final VoidCallback? onStaffDelete;
  final VoidCallback? onStaffEdit;
  final VoidCallback onBranchViewDetails;
  final VoidCallback? onBranchToggle;
  final VoidCallback? onBranchDelete;
  final VoidCallback? onBranchEdit;
  final VoidCallback onMembershipPlanViewDetails;
  final VoidCallback? onMembershipPlanToggle;
  final VoidCallback onMembershipViewDetails;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final memberProfile = Map<String, dynamic>.from(
      item['member_profile'] as Map? ?? const {},
    );
    final trainerProfile = _recordMap(
      item['trainer_profile'] ?? item['managed_trainer_profile'],
    );
    final roles = (item['roles'] as List<dynamic>? ?? const [])
        .map((role) => role.toString())
        .toList();
    final dueAmount = _toDouble(item['due_amount']);
    final paidAmount = _toDouble(item['amount_paid']);
    final payableAmount = _toDouble(item['final_payable_amount']);
    final overdue =
        (item['payment_status']?.toString().toLowerCase() == 'overdue');

    if (destinationTitle == 'Members') {
      return _AdminMemberSmartCard(
        appUser: appUser,
        item: item,
        memberProfile: memberProfile,
        title: title,
        subtitle: subtitle,
        onOpenProfile: onOpenMemberDetail,
        onCollectPayment: onCollectPayment,
        onSetCustomFee: onSetCustomFee,
        onMarkAttendance: onMarkAttendance,
        onAssignTrainer: onAssignTrainer,
        onRenewMembership: onRenewMembership,
        onSendReminder: onSendReminder,
      );
    }

    if (destinationTitle == 'Custom Fees') {
      return _CustomFeeSmartCard(
        item: item,
        title: title,
        onTap: onTap ?? onSetCustomFee,
        onEdit: onSetCustomFee,
      );
    }

    if (destinationTitle == 'Scheduled Reminders') {
      return _ScheduledReminderSmartCard(item: item, title: title);
    }

    if (destinationTitle == 'Payments' ||
        destinationTitle == 'Dues' ||
        destinationTitle == 'Memberships') {
      if (destinationTitle == 'Memberships') {
        return _GymMembershipSmartCard(
          item: item,
          title: title,
          onCollectPayment: onCollectPayment,
          onViewDetails: onMembershipViewDetails,
        );
      }
      return _PaymentDueSmartCard(
        item: item,
        title: title,
        dueAmount: dueAmount,
        paidAmount: paidAmount,
        payableAmount: payableAmount,
        overdue: overdue,
        onCollectPayment: onCollectPayment,
        onOpenProfile: onTap,
      );
    }

    if (destinationTitle == 'Trainers') {
      return _AdminTrainerSmartCard(
        appUser: appUser,
        item: item,
        title: title,
        subtitle: subtitle,
        onAssignMembers: onAssignMembers,
        onViewPerformance: onViewTrainerPerformance,
        onDeactivateTrainer: onDeactivateTrainer,
        onDeleteTrainer: onDeleteTrainer,
      );
    }

    if (destinationTitle == 'Membership Plans') {
      return _MembershipPlanSmartCard(
        item: item,
        title: title,
        subtitle: subtitle,
        onViewDetails: onMembershipPlanViewDetails,
        onToggleStatus: onMembershipPlanToggle,
      );
    }

    if (destinationTitle == 'Gyms') {
      return _PlatformGymSmartCard(
        item: item,
        title: title,
        subtitle: subtitle,
        onApprove: onPlatformApprove,
        onReject: onPlatformReject,
        onVerify: onPlatformVerify,
        onFeature: onPlatformFeature,
        onPromote: onPlatformPromote,
        onDeactivate: onPlatformDeactivate,
        onViewDetails: onPlatformViewDetails,
      );
    }

    if (destinationTitle == 'Users') {
      return _PlatformUserSmartCard(
        item: item,
        title: title,
        subtitle: subtitle,
        onViewDetails: onPlatformUserViewDetails,
        onActivateOrDeactivate: onPlatformUserToggle,
      );
    }

    if (destinationTitle == 'Gym Owners') {
      return _PlatformGymOwnerSmartCard(
        item: item,
        title: title,
        subtitle: subtitle,
        onViewDetails: onPlatformGymOwnerViewDetails,
        onActivateOrDeactivate: onPlatformGymOwnerToggle,
      );
    }

    if (destinationTitle == 'Facilities') {
      return _PlatformFacilitySmartCard(
        item: item,
        title: title,
        subtitle: subtitle,
        onViewDetails: onPlatformFacilityViewDetails,
        onToggleStatus: onPlatformFacilityToggle,
        onDelete: onPlatformFacilityDelete,
        onEdit: onPlatformFacilityEdit,
      );
    }

    if (destinationTitle == 'Staff') {
      return _GymStaffSmartCard(
        item: item,
        activeGymId: activeGymId,
        title: title,
        subtitle: subtitle,
        onViewDetails: onStaffViewDetails,
        onActivateOrDeactivate: onStaffToggle,
        onEdit: onStaffEdit,
        onDelete: onStaffDelete,
      );
    }

    if (destinationTitle == 'Branches') {
      return _GymBranchSmartCard(
        item: item,
        title: title,
        subtitle: subtitle,
        onViewDetails: onBranchViewDetails,
        onToggleStatus: onBranchToggle,
        onDelete: onBranchDelete,
        onEdit: onBranchEdit,
      );
    }

    return PremiumCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (_statusText().isNotEmpty) _InlineBadge(label: _statusText()),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _primarySubtitle(memberProfile, trainerProfile, roles, subtitle),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _chips(memberProfile, trainerProfile, roles),
          ),
        ],
      ),
    );
  }

  String _primarySubtitle(
    Map<String, dynamic> memberProfile,
    Map<String, dynamic> trainerProfile,
    List<String> roles,
    String fallback,
  ) {
    switch (destinationTitle) {
      case 'Members':
        return memberProfile['fitness_goal']?.toString() ??
            memberProfile['experience_level']?.toString() ??
            fallback;
      case 'Trainers':
        return trainerProfile['specialization']?.toString() ?? fallback;
      case 'Staff':
        return roles.join(', ').replaceAll('_', ' ');
      case 'Membership Plans':
        return 'Duration ${item['duration_days'] ?? '--'} days • Price ${_formatCurrency(item['plan_price'])}';
      case 'Payments':
      case 'Dues':
        return 'Due ${_formatCurrency(item['due_amount'])} • Paid ${_formatCurrency(item['amount_paid'])}';
      case 'Announcements':
        return item['message']?.toString() ?? fallback;
      case 'Exercises':
        return [
              item['body_part_label'],
              item['target_muscle'] ?? item['muscle_group'],
              item['equipment'],
            ]
            .where((value) => value?.toString().trim().isNotEmpty == true)
            .join(' • ');
      default:
        return fallback;
    }
  }

  String _statusText() {
    if (destinationTitle == 'Exercises' && item['review_status'] != null) {
      return item['review_status']
          .toString()
          .replaceAll('_', ' ')
          .toUpperCase();
    }
    if (item['payment_status'] != null) {
      return item['payment_status'].toString().toUpperCase();
    }
    if (item['status'] != null) {
      return item['status'].toString().toUpperCase();
    }
    if (item['approval_status'] != null) {
      return item['approval_status'].toString().toUpperCase();
    }
    return '';
  }

  List<Widget> _chips(
    Map<String, dynamic> memberProfile,
    Map<String, dynamic> trainerProfile,
    List<String> roles,
  ) {
    switch (destinationTitle) {
      case 'Members':
        return [
          _InlineBadge(
            label: memberProfile['membership_status']?.toString() ?? 'Member',
          ),
          if (memberProfile['assigned_trainer_user_id'] != null)
            _InlineBadge(label: 'Trainer Assigned'),
        ];
      case 'Trainers':
        return [
          _InlineBadge(
            label: '${trainerProfile['experience_years'] ?? 0} yrs exp',
          ),
        ];
      case 'Staff':
        return roles
            .map((role) => _InlineBadge(label: role.replaceAll('_', ' ')))
            .toList();
      case 'Payments':
      case 'Dues':
        return [
          _InlineBadge(label: 'Expiry ${item['expiry_date'] ?? '--'}'),
          if ((item['due_amount'] as num?)?.toDouble() != 0)
            const _InlineBadge(label: 'Attention'),
        ];
      case 'Exercises':
        final sources = (item['sources'] as List<dynamic>? ?? const []);
        final source = sources.isNotEmpty && sources.first is Map
            ? Map<String, dynamic>.from(sources.first as Map)
            : const <String, dynamic>{};
        return [
          _InlineBadge(
            label: item['is_active'] == true ? 'Active' : 'Inactive',
          ),
          _InlineBadge(
            label: '${item['translations_count'] ?? 0} translations',
          ),
          _InlineBadge(
            label: item['preview_media'] != null
                ? 'Preview ready'
                : 'Preview missing',
          ),
          if (source['source_key'] != null)
            _InlineBadge(label: source['source_key'].toString()),
        ];
      default:
        return const <Widget>[];
    }
  }
}

class _ScheduledReminderSmartCard extends StatelessWidget {
  const _ScheduledReminderSmartCard({
    required this.item,
    required this.title,
  });

  final Map<String, dynamic> item;
  final String title;

  @override
  Widget build(BuildContext context) {
    final user = _recordMap(item['user']);
    final branch = _recordMap(item['branch']);
    final status = item['status']?.toString() ?? 'pending';
    final isSent = status.toLowerCase() == 'sent';
    final typeLabel = _dashboardTitleCase(item['type']?.toString() ?? 'reminder');
    final body =
        item['body']?.toString() ?? item['message']?.toString() ?? '';
    final recipientName = user['name']?.toString() ?? 'Member';
    final recipientEmail = user['email']?.toString();

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['title']?.toString() ?? title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      recipientEmail != null && recipientEmail.isNotEmpty
                          ? '$recipientName • $recipientEmail'
                          : recipientName,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: isSent ? 'Sent' : 'Pending',
                color: isSent ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          if (body.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(body, style: Theme.of(context).textTheme.bodyMedium),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InlineBadge(label: typeLabel),
              if (branch['name']?.toString().isNotEmpty == true)
                _InlineBadge(label: branch['name'].toString()),
              _InlineBadge(
                label: 'Scheduled ${_formatDateTime(item['scheduled_for'])}',
              ),
              if (item['sent_at'] != null)
                _InlineBadge(
                  label: 'Sent ${_formatDateTime(item['sent_at'])}',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AdminMemberSmartCard extends StatelessWidget {
  const _AdminMemberSmartCard({
    required this.appUser,
    required this.item,
    required this.memberProfile,
    required this.title,
    required this.subtitle,
    required this.onOpenProfile,
    required this.onCollectPayment,
    required this.onSetCustomFee,
    required this.onMarkAttendance,
    required this.onAssignTrainer,
    required this.onRenewMembership,
    required this.onSendReminder,
  });

  final AppUser appUser;
  final Map<String, dynamic> item;
  final Map<String, dynamic> memberProfile;
  final String title;
  final String subtitle;
  final VoidCallback onOpenProfile;
  final VoidCallback onCollectPayment;
  final VoidCallback onSetCustomFee;
  final VoidCallback onMarkAttendance;
  final VoidCallback onAssignTrainer;
  final VoidCallback onRenewMembership;
  final VoidCallback onSendReminder;

  bool _canAny(List<String> permissions) {
    return _hasAnyAdminPermission(appUser, permissions);
  }

  @override
  Widget build(BuildContext context) {
    final dueAmount = _toDouble(
      memberProfile['due_amount'] ?? item['due_amount'],
    );
    final assignedTrainerId = memberProfile['assigned_trainer_user_id'];
    final membershipStatus =
        memberProfile['membership_status']?.toString() ?? 'active';
    final engagement = Map<String, dynamic>.from(
      item['engagement_score'] as Map? ?? const {},
    );
    final engagementCategory = engagement['category']?.toString();
    final engagementScore = (engagement['score'] as num?)?.toInt();

    return PremiumCard(
      onTap: onOpenProfile,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 28,
                backgroundImage: item['avatar']?.toString().isNotEmpty == true
                    ? NetworkImage(item['avatar'].toString())
                    : null,
                child: item['avatar']?.toString().isNotEmpty == true
                    ? null
                    : const Icon(Icons.person_outline_rounded),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      item['email']?.toString().isNotEmpty == true
                          ? item['email'].toString()
                          : subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _InlineBadge(
                          label: membershipStatus.replaceAll('_', ' '),
                        ),
                        if (engagementCategory != null)
                          _InlineBadge(
                            label:
                                '$engagementCategory ${engagementScore ?? '--'}/100',
                          ),
                        if (dueAmount > 0)
                          _InlineBadge(
                            label: 'Due ${_formatCurrency(dueAmount)}',
                          ),
                        _InlineBadge(
                          label: assignedTrainerId != null
                              ? 'Trainer assigned'
                              : 'Trainer pending',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Engagement',
                  value: engagementCategory ?? 'Pending',
                  icon: Icons.qr_code_scanner_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Last check-in',
                  value:
                      ((engagement['days_since_last_check_in'] as num?)
                              ?.toInt()) !=
                          null
                      ? '${(engagement['days_since_last_check_in'] as num).toInt()}d ago'
                      : 'No check-in',
                  icon: Icons.history_toggle_off_rounded,
                ),
              ),
            ],
          ),
          if (engagement['summary']?.toString().isNotEmpty == true) ...[
            const SizedBox(height: 12),
            Text(
              engagement['summary'].toString(),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (_canAny([
                'payment.manage',
                'payment.view',
                'collect_payment',
                'view_billing',
              ]))
                QuickActionButton(
                  label: 'Collect',
                  icon: Icons.payments_rounded,
                  onPressed: onCollectPayment,
                ),
              if (_canAny(['member.manage', 'manage_members']))
                QuickActionButton(
                  label: 'Assign Trainer',
                  icon: Icons.person_add_alt_1_rounded,
                  onPressed: onAssignTrainer,
                ),
              if (_canAny(['membership.manage']))
                QuickActionButton(
                  label: 'Assign Membership',
                  icon: Icons.autorenew_rounded,
                  onPressed: onRenewMembership,
                ),
              if (_canAny(['edit_custom_fee']))
                QuickActionButton(
                  label: 'Custom Fee',
                  icon: Icons.tune_rounded,
                  onPressed: onSetCustomFee,
                ),
              if (_canAny(['attendance.manage', 'manage_attendance']))
                QuickActionButton(
                  label: 'Attendance',
                  icon: Icons.how_to_reg_rounded,
                  onPressed: onMarkAttendance,
                ),
              if (_canAny([
                'announcement.manage',
                'announcement.view',
                'notification.manage',
                'send_announcements',
              ]))
                QuickActionButton(
                  label: 'Reminder',
                  icon: Icons.notifications_active_rounded,
                  onPressed: onSendReminder,
                ),
              QuickActionButton(
                label: 'Profile',
                icon: Icons.visibility_rounded,
                onPressed: onOpenProfile,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CustomFeeSmartCard extends StatelessWidget {
  const _CustomFeeSmartCard({
    required this.item,
    required this.title,
    required this.onTap,
    required this.onEdit,
  });

  final Map<String, dynamic> item;
  final String title;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final member = _recordMap(item['member']);
    final plan = _recordMap(item['membership_plan']);
    final branchName =
        _recordMap(item['branch'])['name']?.toString() ?? 'Gym-wide';
    final originalPrice = _toDouble(item['default_plan_price']);
    final finalPayable = _toDouble(item['final_payable_amount']);
    final paid = _toDouble(item['amount_paid']);
    final due = _toDouble(item['due_amount']);
    final reason =
        item['custom_fee_reason']?.toString() ?? 'Reason not provided';
    final updatedBy =
        _recordMap(
          item['latest_custom_fee_audit_log'],
        )['changed_by']?.toString() ??
        _recordMap(
          item['latest_custom_fee_audit_log'],
        )['changed_by_name']?.toString() ??
        '--';

    return PremiumCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member['name']?.toString() ?? title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${plan['name'] ?? 'Membership plan'} • $branchName',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: due > 0 ? 'Due' : 'Settled',
                color: due > 0 ? AppColors.warning : AppColors.success,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Original',
                  value: _formatCurrency(originalPrice),
                  icon: Icons.receipt_long_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Final',
                  value: _formatCurrency(finalPayable),
                  icon: Icons.tune_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Due',
                  value: _formatCurrency(due),
                  icon: Icons.payments_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(reason, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InlineBadge(label: 'Paid ${_formatCurrency(paid)}'),
              _InlineBadge(label: 'Updated by $updatedBy'),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Review',
                icon: Icons.visibility_rounded,
                onPressed: onTap,
              ),
              QuickActionButton(
                label: 'Edit',
                icon: Icons.edit_rounded,
                onPressed: onEdit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MembershipPlanSmartCard extends StatelessWidget {
  const _MembershipPlanSmartCard({
    required this.item,
    required this.title,
    required this.subtitle,
    required this.onViewDetails,
    this.onToggleStatus,
  });

  final Map<String, dynamic> item;
  final String title;
  final String subtitle;
  final VoidCallback onViewDetails;
  final VoidCallback? onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final branch = _recordMap(item['branch']);
    final branchLabel = branch['name']?.toString() ?? 'Gym-wide plan';
    final isActive = item['status']?.toString() == 'active';
    return PremiumCard(
      onTap: onViewDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      branchLabel,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: isActive ? 'Active' : 'Inactive',
                color: isActive ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Duration',
                  value: '${item['duration_days'] ?? '--'} days',
                  icon: Icons.timelapse_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Price',
                  value: _formatCurrency(item['plan_price']),
                  icon: Icons.currency_rupee_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Members',
                  value: '${item['member_memberships_count'] ?? 0}',
                  icon: Icons.groups_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Details',
                icon: Icons.visibility_rounded,
                onPressed: onViewDetails,
              ),
              if (onToggleStatus != null)
                QuickActionButton(
                  label: isActive ? 'Deactivate' : 'Activate',
                  icon: Icons.power_settings_new_rounded,
                  onPressed: onToggleStatus,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GymMembershipSmartCard extends StatelessWidget {
  const _GymMembershipSmartCard({
    required this.item,
    required this.title,
    required this.onCollectPayment,
    required this.onViewDetails,
  });

  final Map<String, dynamic> item;
  final String title;
  final VoidCallback onCollectPayment;
  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    final plan = _recordMap(item['membership_plan']);
    final member = _recordMap(item['member']);
    final branch = _recordMap(item['branch']);
    final status = item['status']?.toString() ?? 'active';
    final paymentStatus = item['payment_status']?.toString() ?? '--';
    final resolvedTitle = member['name']?.toString().isNotEmpty == true
        ? member['name'].toString()
        : title;
    final resolvedSubtitle =
        '${plan['name'] ?? 'Membership plan'} • ${branch['name'] ?? 'Gym-wide'}';
    return PremiumCard(
      onTap: onViewDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      resolvedTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      resolvedSubtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: status.replaceAll('_', ' '),
                color: _badgeColorForLabel(status),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InlineBadge(
                label: 'Payment ${paymentStatus.replaceAll('_', ' ')}',
              ),
              _InlineBadge(label: 'Expiry ${_formatDate(item['expiry_date'])}'),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Payable',
                  value: _formatCurrency(item['final_payable_amount']),
                  icon: Icons.receipt_long_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Paid',
                  value: _formatCurrency(item['amount_paid']),
                  icon: Icons.check_circle_outline_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Due',
                  value: _formatCurrency(item['due_amount']),
                  icon: Icons.payments_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Details',
                icon: Icons.visibility_rounded,
                onPressed: onViewDetails,
              ),
              QuickActionButton(
                label: 'Collect',
                icon: Icons.currency_rupee_rounded,
                onPressed: onCollectPayment,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AdminTrainerSmartCard extends StatelessWidget {
  const _AdminTrainerSmartCard({
    required this.appUser,
    required this.item,
    required this.title,
    required this.subtitle,
    required this.onAssignMembers,
    required this.onViewPerformance,
    required this.onDeactivateTrainer,
    this.onDeleteTrainer,
  });

  final AppUser appUser;
  final Map<String, dynamic> item;
  final String title;
  final String subtitle;
  final VoidCallback onAssignMembers;
  final VoidCallback onViewPerformance;
  final VoidCallback onDeactivateTrainer;
  final VoidCallback? onDeleteTrainer;

  bool _canAny(List<String> permissions) {
    return _hasAnyAdminPermission(appUser, permissions);
  }

  @override
  Widget build(BuildContext context) {
    final profile = _recordMap(
      item['trainer_profile'] ?? item['managed_trainer_profile'],
    );
    final branch = _recordMap(profile['assigned_branch'] ?? profile['branch']);
    final isActive = item['is_active'] == true || profile['is_active'] == true;
    final certifications =
        (profile['certifications'] as List<dynamic>? ?? const [])
            .map((entry) => entry.toString())
            .where((entry) => entry.isNotEmpty)
            .take(2)
            .toList();
    final memberCountLabel =
        profile['client_count_placeholder']?['label']?.toString() ??
        '${profile['client_count'] ?? item['assigned_members_count'] ?? 0} active Members';
    final photoUrl = profile['profile_photo_url']?.toString().isNotEmpty == true
        ? profile['profile_photo_url'].toString()
        : (item['avatar']?.toString() ?? '');

    return PremiumCard(
      onTap: onViewPerformance,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 28,
                backgroundImage: photoUrl.isNotEmpty
                    ? NetworkImage(photoUrl)
                    : null,
                child: photoUrl.isNotEmpty
                    ? null
                    : const Icon(Icons.fitness_center_rounded),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      profile['primary_specialization']?.toString() ??
                          profile['specialization']?.toString() ??
                          subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _InlineBadge(label: memberCountLabel),
                        if (branch.isNotEmpty)
                          _InlineBadge(
                            label: branch['name']?.toString() ?? 'Branch',
                          ),
                        _InlineBadge(
                          label:
                              '${profile['profile_completion_percentage'] ?? 0}% complete',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: isActive ? 'Active' : 'Inactive',
                color: isActive ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (certifications.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                certifications.join(' • '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (_canAny(['trainer.manage', 'manage_trainers']))
                QuickActionButton(
                  label: 'Assign Members',
                  icon: Icons.group_add_rounded,
                  onPressed: onAssignMembers,
                ),
              QuickActionButton(
                label: 'Profile',
                icon: Icons.visibility_rounded,
                onPressed: onViewPerformance,
              ),
              if (_canAny(['trainer.manage', 'manage_trainers']))
                QuickActionButton(
                  label: isActive ? 'Release' : 'Activate',
                  icon: isActive
                      ? Icons.person_off_rounded
                      : Icons.person_add_alt_1_rounded,
                  onPressed: onDeactivateTrainer,
                ),
              if (_canAny(['trainer.manage', 'manage_trainers']) &&
                  onDeleteTrainer != null)
                QuickActionButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  onPressed: onDeleteTrainer,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GymTrainerDetailSheet extends StatelessWidget {
  const _GymTrainerDetailSheet({
    required this.trainer,
    this.onEdit,
    this.onAssignMembers,
    this.onActivateOrDeactivate,
    this.onDelete,
  });

  final Map<String, dynamic> trainer;
  final VoidCallback? onEdit;
  final VoidCallback? onAssignMembers;
  final VoidCallback? onActivateOrDeactivate;
  final VoidCallback? onDelete;

  Widget _responsiveMetrics(BuildContext context, List<Widget> metrics) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 480) {
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: metrics
                .map(
                  (child) => SizedBox(
                    width: (constraints.maxWidth - 10) / 2,
                    child: child,
                  ),
                )
                .toList(),
          );
        }
        return Row(
          children: [
            for (var i = 0; i < metrics.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: metrics[i]),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _recordMap(
      trainer['trainer_profile'] ?? trainer['managed_trainer_profile'],
    );
    final gym = _recordMap(profile['assigned_gym'] ?? profile['gym']);
    final branch = _recordMap(profile['assigned_branch'] ?? profile['branch']);
    final assignedMembers =
        (trainer['assigned_members'] as List<dynamic>? ??
                trainer['assignedMembers'] as List<dynamic>? ??
                const [])
            .map((entry) => _recordMap(entry))
            .toList();
    final specializations =
        (profile['specializations'] as List<dynamic>? ?? const [])
            .map((entry) => entry.toString())
            .where((entry) => entry.isNotEmpty)
            .toList();
    final certifications =
        (profile['certifications'] as List<dynamic>? ?? const [])
            .map((entry) => entry.toString())
            .where((entry) => entry.isNotEmpty)
            .toList();
    final availability =
        (profile['availability_slots'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry))
            .where((slot) => slot.isNotEmpty)
            .take(3)
            .toList();
    final assignedMemberCount =
        (trainer['assigned_members_count'] as num?)?.toInt() ??
        (profile['assigned_members_count'] as num?)?.toInt() ??
        (profile['client_count'] as num?)?.toInt() ??
        assignedMembers.length;
    final isActive =
        trainer['is_active'] == true || profile['is_active'] == true;
    final photoUrl = profile['profile_photo_url']?.toString().isNotEmpty == true
        ? profile['profile_photo_url']?.toString()
        : trainer['avatar']?.toString();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundImage: photoUrl != null && photoUrl.isNotEmpty
                      ? NetworkImage(photoUrl)
                      : null,
                  child: photoUrl != null && photoUrl.isNotEmpty
                      ? null
                      : const Icon(Icons.fitness_center_rounded),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trainer['name']?.toString() ?? 'Trainer detail',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        profile['experience_label']?.toString() ??
                            profile['primary_specialization']?.toString() ??
                            trainer['email']?.toString() ??
                            '--',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          StatusBadge(
                            label: isActive ? 'Active' : 'Inactive',
                            color: isActive
                                ? AppColors.success
                                : AppColors.warning,
                          ),
                          _InlineBadge(
                            label: '$assignedMemberCount assigned members',
                          ),
                          _InlineBadge(
                            label:
                                '${profile['profile_completion_percentage'] ?? 0}% profile complete',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _responsiveMetrics(context, [
              _MiniMetric(
                label: 'Branch',
                value: branch['name']?.toString() ?? '--',
                icon: Icons.location_city_rounded,
              ),
              _MiniMetric(
                label: 'Gym',
                value: gym['name']?.toString() ?? '--',
                icon: Icons.store_mall_directory_rounded,
              ),
              _MiniMetric(
                label: 'Experience',
                value: '${profile['experience_years'] ?? 0} yrs',
                icon: Icons.workspace_premium_rounded,
              ),
            ]),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Profile',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Email',
                    value: trainer['email']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Phone',
                    value: trainer['phone']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Specialization',
                    value:
                        profile['primary_specialization']?.toString() ??
                        profile['specialization']?.toString() ??
                        '--',
                  ),
                  _InfoRow(
                    label: 'Bio',
                    value: profile['bio']?.toString() ?? '--',
                  ),
                  if (specializations.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: specializations
                          .map(
                            (specialization) =>
                                _InlineBadge(label: specialization),
                          )
                          .toList(),
                    ),
                  ],
                  if (certifications.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Certifications',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: certifications
                          .map(
                            (certification) =>
                                _InlineBadge(label: certification),
                          )
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Workload Summary',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _MiniMetric(
                          label: 'Assigned Members',
                          value: '$assignedMemberCount',
                          icon: Icons.groups_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _MiniMetric(
                          label: 'Availability',
                          value: availability.isEmpty
                              ? 'Pending'
                              : '${availability.length} slots',
                          icon: Icons.schedule_rounded,
                        ),
                      ),
                    ],
                  ),
                  if (availability.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: availability.map((slot) {
                        final dayLabel =
                            slot['day']?.toString() ??
                            slot['label']?.toString() ??
                            'Slot';
                        final start = slot['start_time']?.toString() ?? '';
                        final end = slot['end_time']?.toString() ?? '';
                        final timeLabel = start.isNotEmpty || end.isNotEmpty
                            ? ' $start-$end'
                            : '';
                        return _InlineBadge(
                          label: '$dayLabel$timeLabel'.trim(),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Assigned Members',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (assignedMembers.isEmpty)
                    const EmptyState(
                      title: 'No members assigned',
                      message:
                          'This trainer does not have assigned members yet.',
                      icon: Icons.group_off_rounded,
                    )
                  else
                    ...assignedMembers.map((member) {
                      final memberProfile = _recordMap(
                        member['member_profile'],
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surface.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.strokeStrong),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                member['name']?.toString() ?? 'Member',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                memberProfile['fitness_goal']?.toString() ??
                                    member['email']?.toString() ??
                                    '--',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final perf = _recordMap(trainer['performance_snapshot']);
                final timeline =
                    (trainer['activity_timeline'] as List<dynamic>? ?? const [])
                        .whereType<Map>()
                        .map((entry) => Map<String, dynamic>.from(entry))
                        .toList();
                return PremiumCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Performance Snapshot',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      if (perf.isNotEmpty) ...[
                        _responsiveMetrics(context, [
                          _MiniMetric(
                            label: 'Monthly Member Check-ins',
                            value:
                                '${perf['monthly_attendance_count'] ?? perf['monthly_member_checkins'] ?? 0}',
                            icon: Icons.how_to_reg_rounded,
                          ),
                          _MiniMetric(
                            label: 'Active Attending Clients',
                            value:
                                '${perf['members_with_attendance'] ?? perf['active_attending_clients'] ?? 0}',
                            icon: Icons.groups_rounded,
                          ),
                          _MiniMetric(
                            label: 'Recent Coaching Actions',
                            value:
                                '${perf['recent_activity_count'] ?? perf['recent_coaching_actions'] ?? 0}',
                            icon: Icons.bolt_rounded,
                          ),
                        ]),
                      ] else
                        const Text(
                          'Monthly member attendance and coaching metrics will populate once member sessions are logged.',
                        ),
                      if (timeline.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Recent Coaching Activity',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        ...timeline.take(5).map(
                          (event) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _InfoRow(
                              label:
                                  event['title']?.toString() ??
                                  event['action']?.toString() ??
                                  'Activity',
                              value:
                                  event['date']?.toString() ??
                                  prettyDateTime(event['occurred_at']),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (onEdit != null)
                  QuickActionButton(
                    label: 'Edit',
                    icon: Icons.edit_rounded,
                    onPressed: onEdit,
                  ),
                if (onAssignMembers != null)
                  QuickActionButton(
                    label: 'Assign Members',
                    icon: Icons.group_add_rounded,
                    onPressed: onAssignMembers,
                  ),
                if (onActivateOrDeactivate != null)
                  QuickActionButton(
                    label: isActive ? 'Release' : 'Activate',
                    icon: Icons.power_settings_new_rounded,
                    onPressed: onActivateOrDeactivate,
                  ),
                if (onDelete != null)
                  QuickActionButton(
                    label: 'Delete',
                    icon: Icons.delete_outline_rounded,
                    onPressed: onDelete,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PlatformGymSmartCard extends StatelessWidget {
  const _PlatformGymSmartCard({
    required this.item,
    required this.title,
    required this.subtitle,
    required this.onApprove,
    required this.onReject,
    required this.onVerify,
    required this.onFeature,
    required this.onPromote,
    required this.onDeactivate,
    required this.onViewDetails,
  });

  final Map<String, dynamic> item;
  final String title;
  final String subtitle;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onVerify;
  final VoidCallback onFeature;
  final VoidCallback onPromote;
  final VoidCallback onDeactivate;
  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    final owner = _recordMap(item['owner']);
    final logoUrl = item['logo_url']?.toString();
    final city = item['city']?.toString() ?? '--';
    final branchesCount = (item['branches_count'] as num?)?.toInt() ?? 0;
    final membersCount = (item['member_profiles_count'] as num?)?.toInt() ?? 0;
    final trainersCount =
        (item['trainer_profiles_count'] as num?)?.toInt() ?? 0;

    return PremiumCard(
      onTap: onViewDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 26,
                backgroundImage: logoUrl != null && logoUrl.isNotEmpty
                    ? NetworkImage(logoUrl)
                    : null,
                child: logoUrl != null && logoUrl.isNotEmpty
                    ? null
                    : const Icon(Icons.storefront_rounded),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      owner['name']?.toString().isNotEmpty == true
                          ? '${owner['name']} • $city'
                          : city,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: item['is_active'] == true ? 'Active' : 'Inactive',
                color: item['is_active'] == true
                    ? AppColors.success
                    : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatusBadge(
                label: item['approval_status']?.toString() ?? 'pending',
                color: _statusChipColor(item['approval_status']?.toString()),
              ),
              _InlineBadge(
                label: item['is_verified'] == true
                    ? 'Verified'
                    : 'Not verified',
              ),
              if (item['is_featured'] == true)
                const _InlineBadge(label: 'Featured'),
              if (item['is_promoted'] == true)
                const _InlineBadge(label: 'Promoted'),
              if (item['is_active'] == false)
                const _InlineBadge(label: 'Inactive'),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Branches',
                  value: '$branchesCount',
                  icon: Icons.location_city_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Members',
                  value: '$membersCount',
                  icon: Icons.groups_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Trainers',
                  value: '$trainersCount',
                  icon: Icons.fitness_center_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Approve',
                icon: Icons.check_circle_rounded,
                onPressed: onApprove,
              ),
              QuickActionButton(
                label: 'Reject',
                icon: Icons.cancel_rounded,
                onPressed: onReject,
              ),
              QuickActionButton(
                label: 'Verify',
                icon: Icons.verified_rounded,
                onPressed: onVerify,
              ),
              QuickActionButton(
                label: 'Feature',
                icon: Icons.workspace_premium_rounded,
                onPressed: onFeature,
              ),
              QuickActionButton(
                label: 'Promote',
                icon: Icons.trending_up_rounded,
                onPressed: onPromote,
              ),
              QuickActionButton(
                label: item['is_active'] == false ? 'Activate' : 'Deactivate',
                icon: Icons.power_settings_new_rounded,
                onPressed: onDeactivate,
              ),
              QuickActionButton(
                label: 'Details',
                icon: Icons.visibility_rounded,
                onPressed: onViewDetails,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlatformGymDetailSheet extends StatelessWidget {
  const _PlatformGymDetailSheet({
    required this.gym,
    this.onApprove,
    this.onReject,
    this.onActivateOrDeactivate,
    this.onVerify,
    this.onFeature,
    this.onPromote,
    this.onEdit,
  });

  final Map<String, dynamic> gym;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onActivateOrDeactivate;
  final VoidCallback? onVerify;
  final VoidCallback? onFeature;
  final VoidCallback? onPromote;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final owner = _recordMap(gym['owner']);
    final branches = (gym['branches'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final facilities = (gym['facilities'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final locationText = [
      gym['city']?.toString(),
      gym['state']?.toString(),
    ].where((value) => value != null && value.isNotEmpty).join(', ');
    final countCards = [
      _MetricConfig(
        'Branches',
        '${gym['branches_count'] ?? branches.length}',
        Icons.location_city_rounded,
      ),
      _MetricConfig(
        'Members',
        '${gym['member_profiles_count'] ?? 0}',
        Icons.groups_rounded,
      ),
      _MetricConfig(
        'Trainers',
        '${gym['trainer_profiles_count'] ?? 0}',
        Icons.fitness_center_rounded,
      ),
      _MetricConfig(
        'Plans',
        '${gym['membership_plans_count'] ?? 0}',
        Icons.workspace_premium_rounded,
      ),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundImage:
                      gym['logo_url']?.toString().isNotEmpty == true
                      ? NetworkImage(gym['logo_url'].toString())
                      : null,
                  child: gym['logo_url']?.toString().isNotEmpty == true
                      ? null
                      : const Icon(Icons.storefront_rounded),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        gym['name']?.toString() ?? 'Gym detail',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        locationText.isEmpty ? '--' : locationText,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                StatusBadge(
                  label: gym['is_active'] == true ? 'Active' : 'Inactive',
                  color: gym['is_active'] == true
                      ? AppColors.success
                      : AppColors.warning,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusBadge(
                  label: gym['approval_status']?.toString() ?? 'pending',
                  color: _statusChipColor(gym['approval_status']?.toString()),
                ),
                StatusBadge(
                  label: gym['is_verified'] == true ? 'Verified' : 'Unverified',
                  color: gym['is_verified'] == true
                      ? AppColors.info
                      : AppColors.warning,
                ),
                if (gym['is_featured'] == true)
                  const StatusBadge(
                    label: 'Featured',
                    color: AppColors.accentPurple,
                  ),
                if (gym['is_promoted'] == true)
                  const StatusBadge(label: 'Promoted', color: AppColors.accent),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: countCards
                  .map(
                    (metric) => SizedBox(
                      width: 170,
                      child: StatCard(
                        label: metric.label,
                        value: metric.value,
                        icon: metric.icon,
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Profile',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Owner',
                    value: owner['name']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Owner Email',
                    value: owner['email']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Address',
                    value: gym['address']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'City',
                    value: gym['city']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Status',
                    value: gym['status']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Description',
                    value: gym['description']?.toString().isNotEmpty == true
                        ? gym['description'].toString()
                        : '--',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Public Listing',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Listing Enabled',
                    value: gym['public_listing_enabled'] == true ? 'Yes' : 'No',
                  ),
                  _InfoRow(
                    label: 'Listing Approval',
                    value:
                        gym['public_listing_approval_status']?.toString() ??
                        '--',
                  ),
                  _InfoRow(
                    label: 'Pricing Visible',
                    value:
                        gym['show_pricing'] == true ||
                            gym['pricing_visible'] == true
                        ? 'Yes'
                        : 'No',
                  ),
                  _InfoRow(
                    label: 'Trial Available',
                    value: gym['trial_available'] == true ? 'Yes' : 'No',
                  ),
                  _InfoRow(
                    label: 'Contact Visible',
                    value: gym['contact_visible'] == true ? 'Yes' : 'No',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Branches',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (branches.isEmpty)
                    const EmptyState(
                      title: 'No branches yet',
                      message: 'This gym has not added any branches yet.',
                      icon: Icons.location_city_outlined,
                    )
                  else
                    ...branches.map(
                      (branch) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surface.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.strokeStrong),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                branch['name']?.toString() ?? 'Branch',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                branch['address']?.toString() ??
                                    branch['address_line']?.toString() ??
                                    branch['city']?.toString() ??
                                    '--',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Facilities',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (facilities.isEmpty)
                    const EmptyState(
                      title: 'No facilities linked',
                      message: 'This gym does not have facility metadata yet.',
                      icon: Icons.spa_outlined,
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: facilities
                          .map(
                            (facility) => _InlineBadge(
                              label: facility['name']?.toString() ?? 'Facility',
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (onApprove != null)
                  QuickActionButton(
                    label: 'Approve',
                    icon: Icons.check_circle_rounded,
                    onPressed: onApprove,
                  ),
                if (onReject != null)
                  QuickActionButton(
                    label: 'Reject',
                    icon: Icons.cancel_rounded,
                    onPressed: onReject,
                  ),
                if (onActivateOrDeactivate != null)
                  QuickActionButton(
                    label: gym['is_active'] == true ? 'Deactivate' : 'Activate',
                    icon: Icons.power_settings_new_rounded,
                    onPressed: onActivateOrDeactivate,
                  ),
                if (onVerify != null)
                  QuickActionButton(
                    label: 'Verify',
                    icon: Icons.verified_rounded,
                    onPressed: onVerify,
                  ),
                if (onFeature != null)
                  QuickActionButton(
                    label: gym['is_featured'] == true ? 'Unfeature' : 'Feature',
                    icon: Icons.workspace_premium_rounded,
                    onPressed: onFeature,
                  ),
                if (onPromote != null)
                  QuickActionButton(
                    label: gym['is_promoted'] == true ? 'Unpromote' : 'Promote',
                    icon: Icons.trending_up_rounded,
                    onPressed: onPromote,
                  ),
                if (onEdit != null)
                  QuickActionButton(
                    label: 'Edit',
                    icon: Icons.edit_rounded,
                    onPressed: onEdit,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PlatformUserSmartCard extends StatelessWidget {
  const _PlatformUserSmartCard({
    required this.item,
    required this.title,
    required this.subtitle,
    required this.onViewDetails,
    required this.onActivateOrDeactivate,
  });

  final Map<String, dynamic> item;
  final String title;
  final String subtitle;
  final VoidCallback onViewDetails;
  final VoidCallback onActivateOrDeactivate;

  @override
  Widget build(BuildContext context) {
    final roles = (item['roles'] as List<dynamic>? ?? const [])
        .map((entry) => entry.toString())
        .toList();
    final gyms = (item['gyms'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final branches = (item['branches'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();

    return PremiumCard(
      onTap: onViewDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 26,
                backgroundImage: item['avatar']?.toString().isNotEmpty == true
                    ? NetworkImage(item['avatar'].toString())
                    : null,
                child: item['avatar']?.toString().isNotEmpty == true
                    ? null
                    : const Icon(Icons.person_outline_rounded),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        StatusBadge(
                          label: item['is_active'] == true
                              ? 'Active'
                              : 'Inactive',
                          color: item['is_active'] == true
                              ? AppColors.success
                              : AppColors.warning,
                        ),
                        ...roles
                            .take(3)
                            .map(
                              (role) => _InlineBadge(
                                label: role.replaceAll('_', ' '),
                              ),
                            ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Active role',
                  value:
                      item['active_role']?.toString().replaceAll('_', ' ') ??
                      '--',
                  icon: Icons.verified_user_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Gyms',
                  value: '${gyms.length}',
                  icon: Icons.store_mall_directory_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Branches',
                  value: '${branches.length}',
                  icon: Icons.location_city_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Details',
                icon: Icons.visibility_rounded,
                onPressed: onViewDetails,
              ),
              QuickActionButton(
                label: item['is_active'] == true ? 'Deactivate' : 'Activate',
                icon: Icons.power_settings_new_rounded,
                onPressed: onActivateOrDeactivate,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlatformGymOwnerSmartCard extends StatelessWidget {
  const _PlatformGymOwnerSmartCard({
    required this.item,
    required this.title,
    required this.subtitle,
    required this.onViewDetails,
    required this.onActivateOrDeactivate,
  });

  final Map<String, dynamic> item;
  final String title;
  final String subtitle;
  final VoidCallback onViewDetails;
  final VoidCallback onActivateOrDeactivate;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      onTap: onViewDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 26,
                child: Text(
                  title.isNotEmpty ? title[0].toUpperCase() : 'G',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        StatusBadge(
                          label: item['is_active'] == true
                              ? 'Active'
                              : 'Inactive',
                          color: item['is_active'] == true
                              ? AppColors.success
                              : AppColors.warning,
                        ),
                        _InlineBadge(
                          label: '${item['owned_gyms_count'] ?? 0} gyms',
                        ),
                        _InlineBadge(
                          label:
                              '${item['active_owned_gyms_count'] ?? 0} active',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Details',
                icon: Icons.visibility_rounded,
                onPressed: onViewDetails,
              ),
              QuickActionButton(
                label: item['is_active'] == true ? 'Deactivate' : 'Activate',
                icon: Icons.power_settings_new_rounded,
                onPressed: onActivateOrDeactivate,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlatformUserDetailSheet extends StatelessWidget {
  const _PlatformUserDetailSheet({
    required this.user,
    this.onActivateOrDeactivate,
  });

  final Map<String, dynamic> user;
  final VoidCallback? onActivateOrDeactivate;

  @override
  Widget build(BuildContext context) {
    final roles = (user['roles'] as List<dynamic>? ?? const [])
        .map((entry) => entry.toString())
        .toList();
    final permissions = (user['permissions'] as List<dynamic>? ?? const [])
        .map((entry) => entry.toString())
        .toList();
    final consents = (user['consents'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final whatsappConsents =
        (user['whatsapp_consents'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry))
            .toList();
    final gyms = (user['gyms'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final branches = (user['branches'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final activityLogs = (user['activity_logs'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final isMember =
        roles.contains('member') || user['active_role'] == 'member';
    final memberProfiles =
        (user['member_profiles'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry))
            .toList();
    final photo = user['avatar']?.toString().trim() ?? '';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Row(
              children: [
                if (isMember && photo.isNotEmpty) ...[
                  CircleAvatar(
                    radius: 28,
                    backgroundImage: NetworkImage(photo),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user['name']?.toString() ?? 'User detail',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        user['email']?.toString() ?? '--',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusBadge(
                  label: user['is_active'] == true ? 'Active' : 'Inactive',
                  color: user['is_active'] == true
                      ? AppColors.success
                      : AppColors.warning,
                ),
                ...roles.map(
                  (role) => _InlineBadge(label: role.replaceAll('_', ' ')),
                ),
              ],
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Profile',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Phone',
                    value: user['phone']?.toString() ?? '--',
                  ),
                  if (isMember) ...[
                    _InfoRow(
                      label: 'Date of birth',
                      value: _formatDate(user['date_of_birth']),
                    ),
                    _InfoRow(
                      label: 'Gender',
                      value: user['gender']?.toString().isNotEmpty == true
                          ? user['gender'].toString().replaceAll('_', ' ')
                          : (memberProfiles.isNotEmpty
                                ? memberProfiles.first['gender']?.toString() ??
                                      'Not added'
                                : 'Not added'),
                    ),
                    _InfoRow(
                      label: 'Profile photo',
                      value: photo.isNotEmpty ? 'Added' : 'Not added',
                    ),
                  ],
                  _InfoRow(
                    label: 'Auth Provider',
                    value: user['auth_provider']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Active Role',
                    value:
                        user['active_role']?.toString().replaceAll('_', ' ') ??
                        '--',
                  ),
                  _InfoRow(
                    label: 'Last Login',
                    value: _formatDateTime(user['last_login_at']),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (isMember) ...[
              if (memberProfiles.isEmpty)
                const PremiumCard(
                  child: EmptyState(
                    title: 'No member profile yet',
                    message:
                        'Fitness and gym details will appear after onboarding.',
                    icon: Icons.person_outline_rounded,
                  ),
                )
              else
                ...memberProfiles.map((profile) {
                  final goals =
                      (profile['fitness_goals'] as List<dynamic>? ?? const [])
                          .map(
                            (goal) =>
                                _recordMap(goal)['name']?.toString() ?? '',
                          )
                          .where((name) => name.isNotEmpty)
                          .toList();
                  final goalLabel = goals.isNotEmpty
                      ? goals.join(', ')
                      : (profile['fitness_goal']?.toString().isNotEmpty == true
                            ? profile['fitness_goal'].toString()
                            : 'Not added');
                  final gymName = profile['gym_name']?.toString();
                  final branchName = profile['branch_name']?.toString();
                  final location = gymName?.isNotEmpty == true
                      ? gymName!
                      : 'Independent member';
                  final emergencyContact =
                      [
                            profile['emergency_contact_name'],
                            profile['emergency_contact_phone'],
                          ]
                          .where(
                            (value) =>
                                value != null &&
                                value.toString().trim().isNotEmpty,
                          )
                          .join(' · ');

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: PremiumCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            location,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (branchName?.isNotEmpty == true) ...[
                            const SizedBox(height: 4),
                            Text(
                              branchName!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          const SizedBox(height: 12),
                          _InfoRow(label: 'Fitness goals', value: goalLabel),
                          _InfoRow(
                            label: 'Experience',
                            value:
                                profile['experience_level']?.toString() ??
                                'Not added',
                          ),
                          _InfoRow(
                            label: 'Height',
                            value: profile['height_cm'] == null
                                ? 'Not added'
                                : '${profile['height_cm']} cm',
                          ),
                          _InfoRow(
                            label: 'Weight',
                            value: profile['weight_kg'] == null
                                ? 'Not added'
                                : '${profile['weight_kg']} kg',
                          ),
                          _InfoRow(
                            label: 'Trainer',
                            value:
                                profile['assigned_trainer_name']?.toString() ??
                                'Not assigned',
                          ),
                          _InfoRow(
                            label: 'Medical notes',
                            value:
                                profile['medical_notes']?.toString() ??
                                'None recorded',
                          ),
                          _InfoRow(
                            label: 'Injury notes',
                            value:
                                profile['injury_notes']?.toString() ??
                                'None recorded',
                          ),
                          _InfoRow(
                            label: 'Emergency contact',
                            value: emergencyContact.isEmpty
                                ? 'Not added'
                                : emergencyContact,
                          ),
                          _InfoRow(
                            label: 'Membership',
                            value:
                                profile['membership_status']?.toString() ??
                                'Not active',
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 16),
            ],
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Assignments',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Gyms',
                    value: gyms.isEmpty
                        ? '--'
                        : gyms.map((gym) => gym['name']).join(', '),
                  ),
                  _InfoRow(
                    label: 'Branches',
                    value: branches.isEmpty
                        ? '--'
                        : branches.map((branch) => branch['name']).join(', '),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (isMember)
              PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Consent & app access',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Review what the member has enabled. The member controls these choices from the app.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    if (consents.isEmpty && whatsappConsents.isEmpty)
                      const Text('No consent choices recorded yet.')
                    else ...[
                      ...consents.map(
                        (consent) => _InfoRow(
                          label:
                              consent['title']?.toString() ??
                              consent['purpose']?.toString() ??
                              'Consent',
                          value: consent['granted'] == true
                              ? 'Enabled'
                              : 'Not enabled',
                        ),
                      ),
                      ...whatsappConsents.map(
                        (consent) => _InfoRow(
                          label:
                              'WhatsApp ${consent['purpose']?.toString() ?? 'choice'}',
                          value: consent['granted'] == true
                              ? 'Enabled'
                              : 'Not enabled',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (isMember) const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Permissions',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (permissions.isEmpty)
                    const EmptyState(
                      title: 'No direct permissions',
                      message:
                          'This user currently inherits access through roles.',
                      icon: Icons.lock_outline_rounded,
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: permissions
                          .take(20)
                          .map((permission) => _InlineBadge(label: permission))
                          .toList(),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (activityLogs.isNotEmpty)
              PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recent Activity',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    ...activityLogs
                        .take(6)
                        .map(
                          (log) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _InfoRow(
                              label: log['event']?.toString() ?? 'Activity',
                              value: _formatDateTime(log['occurred_at']),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            if (onActivateOrDeactivate != null) ...[
              const SizedBox(height: 16),
              QuickActionButton(
                label: user['is_active'] == true ? 'Deactivate' : 'Activate',
                icon: Icons.power_settings_new_rounded,
                onPressed: onActivateOrDeactivate,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlatformGymOwnerDetailSheet extends StatelessWidget {
  const _PlatformGymOwnerDetailSheet({
    required this.owner,
    this.onActivateOrDeactivate,
  });

  final Map<String, dynamic> owner;
  final VoidCallback? onActivateOrDeactivate;

  @override
  Widget build(BuildContext context) {
    final ownedGyms = (owner['owned_gyms'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              owner['name']?.toString() ?? 'Gym owner detail',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              owner['email']?.toString() ?? '--',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusBadge(
                  label: owner['is_active'] == true ? 'Active' : 'Inactive',
                  color: owner['is_active'] == true
                      ? AppColors.success
                      : AppColors.warning,
                ),
                _InlineBadge(label: '${owner['owned_gyms_count'] ?? 0} gyms'),
                _InlineBadge(
                  label: '${owner['active_owned_gyms_count'] ?? 0} active gyms',
                ),
              ],
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Owner Profile',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Phone',
                    value: owner['phone']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Active Role',
                    value:
                        owner['active_role']?.toString().replaceAll('_', ' ') ??
                        '--',
                  ),
                  if (owner['temporary_password'] != null)
                    _InfoRow(
                      label: 'Temporary Password',
                      value: owner['temporary_password']?.toString() ?? '--',
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Owned Gyms',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (ownedGyms.isEmpty)
                    const EmptyState(
                      title: 'No gyms assigned',
                      message: 'This owner does not currently own any gyms.',
                      icon: Icons.store_mall_directory_outlined,
                    )
                  else
                    ...ownedGyms.map(
                      (gym) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surface.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.strokeStrong),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                gym['name']?.toString() ?? 'Gym',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${gym['city'] ?? '--'} • ${gym['branches_count'] ?? 0} branches • ${gym['member_profiles_count'] ?? 0} members',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (onActivateOrDeactivate != null) ...[
              const SizedBox(height: 16),
              QuickActionButton(
                label: owner['is_active'] == true ? 'Deactivate' : 'Activate',
                icon: Icons.power_settings_new_rounded,
                onPressed: onActivateOrDeactivate,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlatformFacilitySmartCard extends StatelessWidget {
  const _PlatformFacilitySmartCard({
    required this.item,
    required this.title,
    required this.subtitle,
    required this.onViewDetails,
    required this.onToggleStatus,
    required this.onDelete,
    required this.onEdit,
  });

  final Map<String, dynamic> item;
  final String title;
  final String subtitle;
  final VoidCallback onViewDetails;
  final VoidCallback onToggleStatus;
  final VoidCallback onDelete;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final usageCount = (item['usage_count'] as num?)?.toInt() ?? 0;
    final gymsCount = (item['gyms_count'] as num?)?.toInt() ?? 0;
    final branchesCount = (item['branches_count'] as num?)?.toInt() ?? 0;

    return PremiumCard(
      onTap: onViewDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 26,
                child: Icon(
                  Icons.spa_rounded,
                  color: Theme.of(context).colorScheme.secondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      item['slug']?.toString() ?? subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        StatusBadge(
                          label: item['is_active'] == true
                              ? 'Active'
                              : 'Inactive',
                          color: item['is_active'] == true
                              ? AppColors.success
                              : AppColors.warning,
                        ),
                        _InlineBadge(label: '$usageCount usages'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Gyms',
                  value: '$gymsCount',
                  icon: Icons.store_mall_directory_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Branches',
                  value: '$branchesCount',
                  icon: Icons.location_city_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Icon',
                  value: item['icon']?.toString().isNotEmpty == true
                      ? item['icon'].toString()
                      : '--',
                  icon: Icons.tag_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Details',
                icon: Icons.visibility_rounded,
                onPressed: onViewDetails,
              ),
              QuickActionButton(
                label: 'Edit',
                icon: Icons.edit_rounded,
                onPressed: onEdit,
              ),
              QuickActionButton(
                label: item['is_active'] == true ? 'Deactivate' : 'Activate',
                icon: Icons.power_settings_new_rounded,
                onPressed: onToggleStatus,
              ),
              QuickActionButton(
                label: 'Delete',
                icon: Icons.delete_outline_rounded,
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlatformFacilityDetailSheet extends StatelessWidget {
  const _PlatformFacilityDetailSheet({
    required this.facility,
    this.onEdit,
    this.onToggleStatus,
    this.onDelete,
  });

  final Map<String, dynamic> facility;
  final VoidCallback? onEdit;
  final VoidCallback? onToggleStatus;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              facility['name']?.toString() ?? 'Facility detail',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusBadge(
                  label: facility['is_active'] == true ? 'Active' : 'Inactive',
                  color: facility['is_active'] == true
                      ? AppColors.success
                      : AppColors.warning,
                ),
                _InlineBadge(label: '${facility['usage_count'] ?? 0} usages'),
              ],
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Facility Profile',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Slug',
                    value: facility['slug']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Icon',
                    value: facility['icon']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Gyms',
                    value: '${facility['gyms_count'] ?? 0}',
                  ),
                  _InfoRow(
                    label: 'Branches',
                    value: '${facility['branches_count'] ?? 0}',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (onEdit != null)
                  QuickActionButton(
                    label: 'Edit',
                    icon: Icons.edit_rounded,
                    onPressed: onEdit,
                  ),
                if (onToggleStatus != null)
                  QuickActionButton(
                    label: facility['is_active'] == true
                        ? 'Deactivate'
                        : 'Activate',
                    icon: Icons.power_settings_new_rounded,
                    onPressed: onToggleStatus,
                  ),
                if (onDelete != null)
                  QuickActionButton(
                    label: 'Delete',
                    icon: Icons.delete_outline_rounded,
                    onPressed: onDelete,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GymProfileWorkspace extends StatefulWidget {
  const _GymProfileWorkspace({
    required this.appUser,
    required this.repository,
    required this.onEdit,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final ValueChanged<Map<String, dynamic>> onEdit;

  @override
  State<_GymProfileWorkspace> createState() => _GymProfileWorkspaceState();
}

class _GymProfileWorkspaceState extends State<_GymProfileWorkspace> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _profile = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _profile = await widget.repository.fetchGymProfile();
    } catch (exception) {
      _error = userFacingError(exception);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullWidthCards = MediaQuery.sizeOf(context).width < 600;
    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(label: 'Loading gym profile...'),
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_profile['cover_image_url']?.toString().isNotEmpty ==
                      true)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: AspectRatio(
                        aspectRatio: 16 / 7,
                        child: Image.network(
                          _profile['cover_image_url'].toString(),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: AppColors.surfaceSoft,
                            child: const Icon(Icons.image_outlined, size: 40),
                          ),
                        ),
                      ),
                    ),
                  if (_profile['cover_image_url']?.toString().isNotEmpty ==
                      true)
                    const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final headerIdentity = Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            radius: 32,
                            backgroundImage:
                                _profile['logo_url']?.toString().isNotEmpty ==
                                    true
                                ? NetworkImage(_profile['logo_url'].toString())
                                : null,
                            child:
                                _profile['logo_url']?.toString().isNotEmpty ==
                                    true
                                ? null
                                : const Icon(Icons.storefront_rounded),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _profile['name']?.toString() ?? 'Gym profile',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  [
                                        _profile['city']?.toString(),
                                        _profile['state']?.toString(),
                                        _profile['pincode']?.toString(),
                                      ]
                                      .where(
                                        (item) =>
                                            item != null && item.isNotEmpty,
                                      )
                                      .join(' • '),
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _InlineBadge(
                                      label:
                                          _profile['timezone']?.toString() ??
                                          'Timezone pending',
                                    ),
                                    if (_profile['opening_time']
                                                ?.toString()
                                                .isNotEmpty ==
                                            true ||
                                        _profile['closing_time']
                                                ?.toString()
                                                .isNotEmpty ==
                                            true)
                                      _InlineBadge(
                                        label:
                                            '${_profile['opening_time'] ?? '--'} - ${_profile['closing_time'] ?? '--'}',
                                      ),
                                    if (_profile['women_only'] == true)
                                      const _InlineBadge(label: 'Women-only')
                                    else if (_profile['women_friendly'] == true)
                                      const _InlineBadge(
                                        label: 'Women-friendly',
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                      if (constraints.maxWidth < 420) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            headerIdentity,
                            const SizedBox(height: 12),
                            AppPrimaryButton(
                              label: 'Edit',
                              icon: Icons.edit_rounded,
                              onPressed: () => widget.onEdit(_profile),
                            ),
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: headerIdentity),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 112,
                            child: AppPrimaryButton(
                              label: 'Edit',
                              icon: Icons.edit_rounded,
                              onPressed: () => widget.onEdit(_profile),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _profile['description']?.toString().isNotEmpty == true
                        ? _profile['description'].toString()
                        : 'Add a description to strengthen the public and internal gym profile.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            GymMediaManager(
              repository: widget.repository,
              profile: _profile,
              canEdit: widget.appUser.activeRole == 'gym_owner',
              onUpdated: (updated) => setState(() => _profile = updated),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: fullWidthCards ? double.infinity : 360,
                  child: PremiumCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Location & Contact',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        _InfoRow(
                          label: 'Address',
                          value:
                              _profile['address_line']?.toString() ??
                              _profile['address']?.toString() ??
                              '--',
                        ),
                        _InfoRow(
                          label: 'City',
                          value: _profile['city']?.toString() ?? '--',
                        ),
                        _InfoRow(
                          label: 'State',
                          value: _profile['state']?.toString() ?? '--',
                        ),
                        _InfoRow(
                          label: 'Country',
                          value: _profile['country']?.toString() ?? '--',
                        ),
                        _InfoRow(
                          label: 'Contact number',
                          value:
                              _profile['contact_number']
                                      ?.toString()
                                      .isNotEmpty ==
                                  true
                              ? _profile['contact_number'].toString()
                              : '--',
                        ),
                        _InfoRow(
                          label: 'Instagram',
                          value:
                              _profile['instagram_profile']
                                      ?.toString()
                                      .isNotEmpty ==
                                  true
                              ? _profile['instagram_profile'].toString()
                              : '--',
                        ),
                        _InfoRow(
                          label: 'Audience',
                          value: _profile['women_only'] == true
                              ? 'Women-only'
                              : (_profile['women_friendly'] == true
                                    ? 'Women-friendly'
                                    : 'Open to all'),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: fullWidthCards ? double.infinity : 360,
                  child: PremiumCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Facilities',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        if ((_profile['facilities'] as List<dynamic>? ??
                                const [])
                            .isEmpty)
                          const EmptyState(
                            title: 'No facilities mapped',
                            message:
                                'Select facilities so the gym and its branches show stronger capability cues.',
                            icon: Icons.spa_outlined,
                          )
                        else
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children:
                                (_profile['facilities'] as List<dynamic>? ??
                                        const [])
                                    .map(
                                      (entry) => _InlineBadge(
                                        label:
                                            _recordMap(
                                              entry,
                                            )['name']?.toString() ??
                                            'Facility',
                                      ),
                                    )
                                    .toList(),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GymPublicListingWorkspace extends StatefulWidget {
  const _GymPublicListingWorkspace({
    required this.repository,
    required this.onEdit,
  });

  final AdminRepository repository;
  final ValueChanged<Map<String, dynamic>> onEdit;

  @override
  State<_GymPublicListingWorkspace> createState() =>
      _GymPublicListingWorkspaceState();
}

class _GymPublicListingWorkspaceState
    extends State<_GymPublicListingWorkspace> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _settings = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _settings = await widget.repository.fetchGymPublicListingSettings();
    } catch (exception) {
      _error = userFacingError(exception);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Widget _settingCard(
    BuildContext context,
    String title,
    String subtitle,
    bool value,
    IconData icon,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.strokeStrong),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: (value ? AppColors.success : AppColors.surfaceSoft)
                  .withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              icon,
              color: value ? AppColors.success : AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          StatusBadge(
            label: value ? 'Enabled' : 'Hidden',
            color: value ? AppColors.success : AppColors.warning,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final approvalStatus =
        (_settings['public_listing_approval_status'] ??
                _settings['approval_status'] ??
                'pending')
            .toString();
    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(
        label: 'Loading public listing settings...',
      ),
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (approvalStatus != 'approved') ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Public listing approval status is "$approvalStatus". Settings saved here will take effect on public discovery once platform approval is granted.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            PremiumCard(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final headerInfo = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Public Listing Controls',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Control public discovery, pricing visibility, trial CTA exposure, and contact availability from one clean surface.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          StatusBadge(
                            label: 'Approval: $approvalStatus',
                            color: approvalStatus == 'approved'
                                ? AppColors.success
                                : AppColors.warning,
                          ),
                          if (_settings['slug']?.toString().isNotEmpty == true)
                            _InlineBadge(label: 'Slug: ${_settings['slug']}'),
                        ],
                      ),
                    ],
                  );
                  if (constraints.maxWidth < 420) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        headerInfo,
                        const SizedBox(height: 12),
                        AppPrimaryButton(
                          label: 'Edit',
                          icon: Icons.tune_rounded,
                          onPressed: () => widget.onEdit(_settings),
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: headerInfo),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 112,
                        child: AppPrimaryButton(
                          label: 'Edit',
                          icon: Icons.tune_rounded,
                          onPressed: () => widget.onEdit(_settings),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            _settingCard(
              context,
              'Public listing enabled',
              'Whether this gym is allowed to appear in the public discovery layer.',
              _settings['public_listing_enabled'] == true,
              Icons.public_rounded,
            ),
            const SizedBox(height: 12),
            _settingCard(
              context,
              'Show pricing',
              'Whether membership pricing can be displayed on discovery and detail pages.',
              _settings['show_pricing'] == true ||
                  _settings['pricing_visible'] == true,
              Icons.sell_rounded,
            ),
            const SizedBox(height: 12),
            _settingCard(
              context,
              'Trial available',
              'Whether visitors can request trials from public pages.',
              _settings['trial_available'] == true,
              Icons.flag_rounded,
            ),
            const SizedBox(height: 12),
            _settingCard(
              context,
              'Contact visible',
              'Whether public contact visibility is exposed alongside listing CTAs.',
              _settings['contact_visible'] == true,
              Icons.call_rounded,
            ),
          ],
        ),
      ),
    );
  }
}

class _GymBranchSmartCard extends StatelessWidget {
  const _GymBranchSmartCard({
    required this.item,
    required this.title,
    required this.subtitle,
    required this.onViewDetails,
    this.onToggleStatus,
    this.onDelete,
    this.onEdit,
  });

  final Map<String, dynamic> item;
  final String title;
  final String subtitle;
  final VoidCallback onViewDetails;
  final VoidCallback? onToggleStatus;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final facilities = (item['facilities'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry)['name']?.toString() ?? 'Facility')
        .where((entry) => entry.isNotEmpty)
        .take(4)
        .toList();

    return PremiumCard(
      onTap: onViewDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      item['address']?.toString().isNotEmpty == true
                          ? item['address'].toString()
                          : subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: item['status']?.toString() ?? 'active',
                color: item['is_active'] == false
                    ? AppColors.warning
                    : AppColors.success,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Members',
                  value: '${item['member_profiles_count'] ?? 0}',
                  icon: Icons.groups_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Trainers',
                  value: '${item['trainer_profiles_count'] ?? 0}',
                  icon: Icons.fitness_center_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Check-ins',
                  value: '${item['today_check_ins_count'] ?? 0}',
                  icon: Icons.qr_code_scanner_rounded,
                ),
              ),
            ],
          ),
          if (facilities.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: facilities
                  .map((label) => _InlineBadge(label: label))
                  .toList(),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Details',
                icon: Icons.visibility_rounded,
                onPressed: onViewDetails,
              ),
              if (onEdit != null)
                QuickActionButton(
                  label: 'Edit',
                  icon: Icons.edit_rounded,
                  onPressed: onEdit,
                ),
              if (onToggleStatus != null)
                QuickActionButton(
                  label: item['is_active'] == false ? 'Activate' : 'Deactivate',
                  icon: Icons.power_settings_new_rounded,
                  onPressed: onToggleStatus,
                ),
              if (onDelete != null)
                QuickActionButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  onPressed: onDelete,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GymBranchDetailSheet extends StatefulWidget {
  const _GymBranchDetailSheet({
    required this.branch,
    this.repository,
    this.canEdit = false,
    this.onBranchUpdated,
    this.onEdit,
    this.onToggleStatus,
    this.onDelete,
  });

  final Map<String, dynamic> branch;
  final AdminRepository? repository;
  final bool canEdit;
  final ValueChanged<Map<String, dynamic>>? onBranchUpdated;
  final VoidCallback? onEdit;
  final VoidCallback? onToggleStatus;
  final VoidCallback? onDelete;

  @override
  State<_GymBranchDetailSheet> createState() => _GymBranchDetailSheetState();
}

class _GymBranchDetailSheetState extends State<_GymBranchDetailSheet> {
  late Map<String, dynamic> _branch = Map<String, dynamic>.from(widget.branch);

  @override
  Widget build(BuildContext context) {
    final facilities = (_branch['facilities'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _branch['name']?.toString() ?? 'Branch',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _branch['address_line']?.toString() ??
                            _branch['address']?.toString() ??
                            '--',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                StatusBadge(
                  label: _branch['status']?.toString() ?? 'active',
                  color: _branch['is_active'] == false
                      ? AppColors.warning
                      : AppColors.success,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 170,
                  child: StatCard(
                    label: 'Members',
                    value: '${_branch['member_profiles_count'] ?? 0}',
                    icon: Icons.groups_rounded,
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: StatCard(
                    label: 'Trainers',
                    value: '${_branch['trainer_profiles_count'] ?? 0}',
                    icon: Icons.fitness_center_rounded,
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: StatCard(
                    label: 'Today Check-ins',
                    value: '${_branch['today_check_ins_count'] ?? 0}',
                    icon: Icons.qr_code_scanner_rounded,
                  ),
                ),
              ],
            ),
            if (widget.repository != null) ...[
              const SizedBox(height: 16),
              BranchMediaManager(
                repository: widget.repository!,
                branch: _branch,
                canEdit: widget.canEdit,
                onUpdated: (updated) {
                  setState(() => _branch = updated);
                  widget.onBranchUpdated?.call(updated);
                },
              ),
            ],
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Branch Details',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'City',
                    value: _branch['city']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'State',
                    value: _branch['state']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Pincode',
                    value: _branch['pincode']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Timezone',
                    value: _branch['timezone']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Timings',
                    value:
                        '${_branch['opening_time'] ?? '--'} - ${_branch['closing_time'] ?? '--'}',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Facilities',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (facilities.isEmpty)
                    const EmptyState(
                      title: 'No facilities mapped',
                      message:
                          'Attach facilities to this branch for stronger discovery and ops visibility.',
                      icon: Icons.spa_outlined,
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: facilities
                          .map(
                            (facility) => _InlineBadge(
                              label: facility['name']?.toString() ?? 'Facility',
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
            if (widget.onEdit != null ||
                widget.onToggleStatus != null ||
                widget.onDelete != null) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (widget.onEdit != null)
                    QuickActionButton(
                      label: 'Edit',
                      icon: Icons.edit_rounded,
                      onPressed: widget.onEdit,
                    ),
                  if (widget.onToggleStatus != null)
                    QuickActionButton(
                      label: _branch['is_active'] == false
                          ? 'Activate'
                          : 'Deactivate',
                      icon: Icons.power_settings_new_rounded,
                      onPressed: widget.onToggleStatus,
                    ),
                  if (widget.onDelete != null)
                    QuickActionButton(
                      label: 'Delete',
                      icon: Icons.delete_outline_rounded,
                      onPressed: widget.onDelete,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GymStaffSmartCard extends StatelessWidget {
  const _GymStaffSmartCard({
    required this.item,
    this.activeGymId,
    required this.title,
    required this.subtitle,
    required this.onViewDetails,
    this.onActivateOrDeactivate,
    this.onEdit,
    this.onDelete,
  });

  final Map<String, dynamic> item;
  final int? activeGymId;
  final String title;
  final String subtitle;
  final VoidCallback onViewDetails;
  final VoidCallback? onActivateOrDeactivate;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final roles = (item['roles'] as List<dynamic>? ?? const [])
        .map((entry) => entry.toString())
        .toList();
    final branches = (item['branches'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .where(
          (branch) =>
              activeGymId == null ||
              branch['gym_id'] == null ||
              (branch['gym_id'] as num?)?.toInt() == activeGymId,
        )
        .map((branch) => branch['name']?.toString() ?? 'Branch')
        .where((entry) => entry.isNotEmpty)
        .toList();
    final assignments =
        (item['staff_assignments'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry))
            .where(
              (assignment) =>
                  activeGymId == null ||
                  (assignment['gym_id'] as num?)?.toInt() == activeGymId,
            )
            .toList();
    final customPermissions = assignments
        .expand(
          (assignment) =>
              (assignment['custom_permissions'] as List<dynamic>? ?? const [])
                  .map((permission) => permission.toString()),
        )
        .toSet()
        .toList();

    return PremiumCard(
      onTap: onViewDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundImage: item['avatar']?.toString().isNotEmpty == true
                    ? NetworkImage(item['avatar'].toString())
                    : null,
                child: item['avatar']?.toString().isNotEmpty == true
                    ? null
                    : const Icon(Icons.badge_rounded),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      item['email']?.toString().isNotEmpty == true
                          ? item['email'].toString()
                          : subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: item['is_active'] == true ? 'Active' : 'Inactive',
                color: item['is_active'] == true
                    ? AppColors.success
                    : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ...roles.map(
                (role) => _InlineBadge(label: role.replaceAll('_', ' ')),
              ),
              ...branches.take(2).map((branch) => _InlineBadge(label: branch)),
              if (customPermissions.isNotEmpty)
                _InlineBadge(label: '${customPermissions.length} permissions'),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              QuickActionButton(
                label: 'Details',
                icon: Icons.visibility_rounded,
                onPressed: onViewDetails,
              ),
              if (onEdit != null)
                QuickActionButton(
                  label: 'Edit',
                  icon: Icons.edit_rounded,
                  onPressed: onEdit,
                ),
              if (onActivateOrDeactivate != null)
                QuickActionButton(
                  label: item['is_active'] == true ? 'Deactivate' : 'Activate',
                  icon: Icons.power_settings_new_rounded,
                  onPressed: onActivateOrDeactivate,
                ),
              if (onDelete != null)
                QuickActionButton(
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  onPressed: onDelete,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GymStaffDetailSheet extends StatelessWidget {
  const _GymStaffDetailSheet({
    required this.user,
    this.activeGymId,
    this.onEdit,
    this.onActivateOrDeactivate,
    this.onDelete,
  });

  final Map<String, dynamic> user;
  final int? activeGymId;
  final VoidCallback? onEdit;
  final VoidCallback? onActivateOrDeactivate;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final roles = (user['roles'] as List<dynamic>? ?? const [])
        .map((entry) => entry.toString())
        .toList();
    final branches = (user['branches'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .where(
          (branch) =>
              activeGymId == null ||
              branch['gym_id'] == null ||
              (branch['gym_id'] as num?)?.toInt() == activeGymId,
        )
        .toList();
    final assignments =
        (user['staff_assignments'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry))
            .where(
              (assignment) =>
                  activeGymId == null ||
                  (assignment['gym_id'] as num?)?.toInt() == activeGymId,
            )
            .toList();
    final permissions = assignments
        .expand(
          (assignment) =>
              (assignment['custom_permissions'] as List<dynamic>? ?? const [])
                  .map((permission) => permission.toString()),
        )
        .toSet()
        .toList();
    final avatarUrl = user['avatar']?.toString().trim() ?? '';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundImage: avatarUrl.isNotEmpty
                      ? NetworkImage(avatarUrl)
                      : null,
                  child: avatarUrl.isNotEmpty
                      ? null
                      : const Icon(Icons.badge_rounded),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user['name']?.toString() ?? 'Staff detail',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        user['email']?.toString() ?? '--',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusBadge(
                  label: user['is_active'] == true ? 'Active' : 'Inactive',
                  color: user['is_active'] == true
                      ? AppColors.success
                      : AppColors.warning,
                ),
                ...roles.map(
                  (role) => _InlineBadge(label: role.replaceAll('_', ' ')),
                ),
                ...branches.map(
                  (branch) => _InlineBadge(
                    label: branch['name']?.toString() ?? 'Branch',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Profile',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Phone',
                    value: user['phone']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Role',
                    value: roles.isEmpty
                        ? '--'
                        : roles
                              .map((role) => role.replaceAll('_', ' '))
                              .join(', '),
                  ),
                  _InfoRow(
                    label: 'Branches',
                    value: branches.isEmpty
                        ? '--'
                        : branches.map((branch) => branch['name']).join(', '),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Granted Permissions',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (permissions.isEmpty)
                    const EmptyState(
                      title: 'No custom permissions',
                      message:
                          'This staff member currently relies on role-level access only.',
                      icon: Icons.lock_outline_rounded,
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: permissions
                          .map(
                            (permission) => _InlineBadge(
                              label: permission.replaceAll('_', ' '),
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
            if (onEdit != null ||
                onActivateOrDeactivate != null ||
                onDelete != null) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (onEdit != null)
                    QuickActionButton(
                      label: 'Edit',
                      icon: Icons.edit_rounded,
                      onPressed: onEdit,
                    ),
                  if (onActivateOrDeactivate != null)
                    QuickActionButton(
                      label: user['is_active'] == true
                          ? 'Deactivate'
                          : 'Activate',
                      icon: Icons.power_settings_new_rounded,
                      onPressed: onActivateOrDeactivate,
                    ),
                  if (onDelete != null)
                    QuickActionButton(
                      label: 'Delete',
                      icon: Icons.delete_outline_rounded,
                      onPressed: onDelete,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlatformReportsWorkspace extends StatefulWidget {
  const _PlatformReportsWorkspace({required this.repository});

  final AdminRepository repository;

  @override
  State<_PlatformReportsWorkspace> createState() =>
      _PlatformReportsWorkspaceState();
}

class _PlatformReportsWorkspaceState extends State<_PlatformReportsWorkspace> {
  String _reportKey = 'overview';
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _report = const {};
  List<Map<String, dynamic>> _gyms = const [];
  final TextEditingController _startDateController = TextEditingController();
  final TextEditingController _endDateController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  String? _status;
  int? _gymId;

  @override
  void initState() {
    super.initState();
    _loadGyms();
    _loadReport();
  }

  @override
  void dispose() {
    _startDateController.dispose();
    _endDateController.dispose();
    _cityController.dispose();
    super.dispose();
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(controller.text.trim()) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) {
      setState(() => controller.text = DateFormat('yyyy-MM-dd').format(picked));
    }
  }

  Future<void> _loadGyms() async {
    try {
      final gyms = await widget.repository.fetchPlatformGyms();
      if (!mounted) {
        return;
      }
      setState(() => _gyms = gyms);
    } catch (_) {
      // Keep report surface usable even if gym filter options fail.
    }
  }

  Future<void> _loadReport() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await widget.repository.fetchPlatformReport(
        _reportKey,
        queryParameters: {
          if (_startDateController.text.trim().isNotEmpty)
            'start_date': _startDateController.text.trim(),
          if (_endDateController.text.trim().isNotEmpty)
            'end_date': _endDateController.text.trim(),
          if (_cityController.text.trim().isNotEmpty)
            'city': _cityController.text.trim(),
          if (_status != null && _status!.isNotEmpty) 'status': _status,
          if (_gymId != null) 'gym': _gymId,
        },
      );
      if (!mounted) {
        return;
      }
      setState(() => _report = report);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final reportOptions = _recordMap(_report['report_options']);
    final summaryCards =
        (_report['summary_cards'] as List<dynamic>? ?? const [])
            .map((entry) => _recordMap(entry))
            .toList();
    final chartCards = (_report['chart_cards'] as List<dynamic>? ?? const [])
        .map((entry) => _recordMap(entry))
        .toList();
    final rows = (_report['rows'] as List<dynamic>? ?? const [])
        .map(
          (entry) =>
              (entry as List<dynamic>).map((cell) => cell.toString()).toList(),
        )
        .toList();
    final columns = (_report['columns'] as List<dynamic>? ?? const [])
        .map((entry) => entry.toString())
        .toList();
    final emptyState = _recordMap(_report['empty_state']);
    final resolvedGymId = _gyms.any(
      (g) => (g['id'] as num?)?.toInt() == _gymId,
    )
        ? _gymId
        : null;

    return RefreshIndicator(
      onRefresh: _loadReport,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            _report['report_title']?.toString() ?? 'Platform Reports',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            _report['report_description']?.toString() ??
                'Platform-wide reporting for growth, users, payments, attendance, custom fee usage, and trials.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          PremiumCard(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 520;
                final startDateField = TextFormField(
                  controller: _startDateController,
                  readOnly: true,
                  onTap: () => _pickDate(_startDateController),
                  decoration: InputDecoration(
                    labelText: 'Start date (YYYY-MM-DD)',
                    suffixIcon: _startDateController.text.trim().isEmpty
                        ? const Icon(Icons.calendar_today_rounded, size: 18)
                        : IconButton(
                            onPressed: () =>
                                setState(_startDateController.clear),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                  ),
                );
                final endDateField = TextFormField(
                  controller: _endDateController,
                  readOnly: true,
                  onTap: () => _pickDate(_endDateController),
                  decoration: InputDecoration(
                    labelText: 'End date (YYYY-MM-DD)',
                    suffixIcon: _endDateController.text.trim().isEmpty
                        ? const Icon(Icons.calendar_today_rounded, size: 18)
                        : IconButton(
                            onPressed: () => setState(_endDateController.clear),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                  ),
                );
                final cityField = TextFormField(
                  controller: _cityController,
                  decoration: const InputDecoration(labelText: 'City'),
                );
                final statusField = DropdownButtonFormField<String?>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All statuses'),
                    ),
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                    DropdownMenuItem(
                      value: 'inactive',
                      child: Text('Inactive'),
                    ),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(
                      value: 'approved',
                      child: Text('Approved'),
                    ),
                    DropdownMenuItem(
                      value: 'rejected',
                      child: Text('Rejected'),
                    ),
                    DropdownMenuItem(value: 'paid', child: Text('Paid')),
                    DropdownMenuItem(value: 'overdue', child: Text('Overdue')),
                    DropdownMenuItem(
                      value: 'converted',
                      child: Text('Converted'),
                    ),
                  ],
                  onChanged: (value) => setState(() => _status = value),
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Report Type',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: reportOptions.entries.map((entry) {
                        return FilterChip(
                          selected: _reportKey == entry.key,
                          label: Text(entry.value.toString()),
                          onSelected: (_) {
                            setState(() => _reportKey = entry.key);
                            _loadReport();
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    if (narrow) ...[
                      startDateField,
                      const SizedBox(height: 12),
                      endDateField,
                      const SizedBox(height: 12),
                      cityField,
                      const SizedBox(height: 12),
                      statusField,
                    ] else ...[
                      Row(
                        children: [
                          Expanded(child: startDateField),
                          const SizedBox(width: 12),
                          Expanded(child: endDateField),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: cityField),
                          const SizedBox(width: 12),
                          Expanded(child: statusField),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      initialValue: resolvedGymId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Gym'),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('All gyms'),
                        ),
                        ..._gyms.map(
                          (gym) => DropdownMenuItem<int?>(
                            value: (gym['id'] as num?)?.toInt(),
                            child: Text(
                              gym['name']?.toString() ?? 'Gym',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (value) => setState(() => _gymId = value),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        GradientButton(
                          label: 'Apply Filters',
                          icon: Icons.filter_alt_rounded,
                          onPressed: _loadReport,
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            _startDateController.clear();
                            _endDateController.clear();
                            _cityController.clear();
                            setState(() {
                              _status = null;
                              _gymId = null;
                            });
                            _loadReport();
                          },
                          icon: const Icon(Icons.restart_alt_rounded),
                          label: const Text('Reset'),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const LoadingState(label: 'Loading reports...')
          else if (_error != null)
            ErrorState(message: _error!, onRetry: _loadReport)
          else ...[
            if (summaryCards.isNotEmpty)
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: summaryCards
                    .map(
                      (card) => SizedBox(
                        width: 220,
                        child: StatCard(
                          label: card['label']?.toString() ?? 'Metric',
                          value: card['value']?.toString() ?? '--',
                          caption: card['hint']?.toString(),
                          icon: Icons.auto_graph_rounded,
                        ),
                      ),
                    )
                    .toList(),
              ),
            if (chartCards.isNotEmpty) ...[
              const SizedBox(height: 16),
              PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Trend Cards',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: chartCards
                          .map(
                            (card) => SizedBox(
                              width: 220,
                              child: StatCard(
                                label: card['label']?.toString() ?? 'Trend',
                                value: card['value']?.toString() ?? '--',
                                caption: card['hint']?.toString(),
                                icon: Icons.trending_up_rounded,
                                color: AppColors.accentPurple,
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    columns.isNotEmpty ? 'Report Table' : 'Report Output',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (rows.isEmpty)
                    EmptyState(
                      title:
                          emptyState['title']?.toString() ?? 'No report data',
                      message:
                          emptyState['message']?.toString() ??
                          'The selected filters returned no rows.',
                      icon: Icons.inbox_rounded,
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: columns
                            .map((column) => DataColumn(label: Text(column)))
                            .toList(),
                        rows: rows
                            .map(
                              (row) => DataRow(
                                cells: row
                                    .map((cell) => DataCell(Text(cell)))
                                    .toList(),
                              ),
                            )
                            .toList(),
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

class _PaymentDueSmartCard extends StatelessWidget {
  const _PaymentDueSmartCard({
    required this.item,
    required this.title,
    required this.payableAmount,
    required this.paidAmount,
    required this.dueAmount,
    required this.overdue,
    required this.onCollectPayment,
    this.onOpenProfile,
  });

  final Map<String, dynamic> item;
  final String title;
  final double payableAmount;
  final double paidAmount;
  final double dueAmount;
  final bool overdue;
  final VoidCallback onCollectPayment;
  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final plan = Map<String, dynamic>.from(
      item['membership_plan'] as Map? ?? item['plan'] as Map? ?? const {},
    );

    return PremiumCard(
      onTap: onOpenProfile,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      plan['name']?.toString() ?? 'Membership plan',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              if (overdue)
                const StatusBadge(
                  label: 'Overdue',
                  color: AppColors.error,
                  icon: Icons.warning_amber_rounded,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MiniMetric(
                  label: 'Payable',
                  value: _formatCurrency(payableAmount),
                  icon: Icons.receipt_long_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Paid',
                  value: _formatCurrency(paidAmount),
                  icon: Icons.check_circle_outline_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniMetric(
                  label: 'Due',
                  value: _formatCurrency(dueAmount),
                  icon: Icons.payments_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Due date: ${_formatDate(item['due_date'])}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              QuickActionButton(
                label: 'Collect Payment',
                icon: Icons.currency_rupee_rounded,
                onPressed: onCollectPayment,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GymMembershipDetailSheet extends StatelessWidget {
  const _GymMembershipDetailSheet({
    required this.membership,
    this.onEditCommissions,
    this.onRenew,
    this.onFreeze,
    this.onReactivate,
    this.onExtend,
    this.onCancel,
  });

  final Map<String, dynamic> membership;
  final VoidCallback? onEditCommissions;
  final VoidCallback? onRenew;
  final VoidCallback? onFreeze;
  final VoidCallback? onReactivate;
  final VoidCallback? onExtend;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final member = _recordMap(membership['member']);
    final plan = _recordMap(membership['membership_plan']);
    final status = membership['status']?.toString() ?? 'active';
    final allocations =
        (membership['commission_allocations'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((entry) => Map<String, dynamic>.from(entry))
            .toList();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              member['name']?.toString() ?? 'Membership detail',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              plan['name']?.toString() ?? 'Membership plan',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _InfoRow(label: 'Status', value: status.replaceAll('_', ' ')),
                  _InfoRow(
                    label: 'Start date',
                    value: _formatDate(membership['start_date']),
                  ),
                  _InfoRow(
                    label: 'Expiry date',
                    value: _formatDate(membership['expiry_date']),
                  ),
                  _InfoRow(
                    label: 'Payment status',
                    value: membership['payment_status']?.toString() ?? '--',
                  ),
                  _InfoRow(
                    label: 'Final payable',
                    value: _formatCurrency(membership['final_payable_amount']),
                  ),
                  _InfoRow(
                    label: 'Amount paid',
                    value: _formatCurrency(membership['amount_paid']),
                  ),
                  _InfoRow(
                    label: 'Due amount',
                    value: _formatCurrency(membership['due_amount']),
                  ),
                  _InfoRow(
                    label: 'Due date',
                    value: _formatDate(membership['due_date']),
                  ),
                  if (_toDouble(membership['pt_custom_fee']) > 0)
                    _InfoRow(
                      label: 'PT / Extra fee',
                      value: _formatCurrency(membership['pt_custom_fee']),
                    ),
                  if (membership['custom_fee_enabled'] == true)
                    _InfoRow(label: 'Custom fee', value: 'Applied'),
                ],
              ),
            ),
            if (allocations.isNotEmpty) ...[
              const SizedBox(height: 16),
              PremiumCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Commission Allocations',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    ...allocations.map((allocation) {
                      final recipient = _recordMap(allocation['recipient']);
                      final name =
                          recipient['name']?.toString() ??
                          allocation['recipient_name']?.toString() ??
                          'Recipient #${allocation['recipient_user_id'] ?? '--'}';
                      final calculationType =
                          allocation['calculation_type']?.toString() ??
                          allocation['share_type']?.toString() ??
                          allocation['allocation_type']?.toString() ??
                          'fixed';
                      final shareValue =
                          allocation['value'] ?? allocation['share_value'] ?? 0;
                      final expectedAmount =
                          allocation['expected_commission_amount'] ??
                          allocation['allocated_amount'] ??
                          allocation['amount'] ??
                          0;
                      final shareLabel = calculationType == 'percentage'
                          ? '$shareValue% (${_formatCurrency(expectedAmount)})'
                          : _formatCurrency(
                              _toDouble(expectedAmount) != 0
                                  ? expectedAmount
                                  : shareValue,
                            );
                      return _InfoRow(label: name, value: shareLabel);
                    }),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (onEditCommissions != null)
                  QuickActionButton(
                    label: 'Edit Commissions',
                    icon: Icons.pie_chart_outline_rounded,
                    onPressed: onEditCommissions,
                  ),
                if (onRenew != null)
                  QuickActionButton(
                    label: 'Renew',
                    icon: Icons.autorenew_rounded,
                    onPressed: onRenew,
                  ),
                if (status == 'active' && onFreeze != null)
                  QuickActionButton(
                    label: 'Freeze',
                    icon: Icons.ac_unit_rounded,
                    onPressed: onFreeze,
                  ),
                if (status == 'frozen' && onReactivate != null)
                  QuickActionButton(
                    label: 'Reactivate',
                    icon: Icons.play_circle_outline_rounded,
                    onPressed: onReactivate,
                  ),
                if (onExtend != null)
                  QuickActionButton(
                    label: 'Extend',
                    icon: Icons.add_circle_outline_rounded,
                    onPressed: onExtend,
                  ),
                if (status != 'cancelled' && onCancel != null)
                  QuickActionButton(
                    label: 'Cancel',
                    icon: Icons.cancel_rounded,
                    onPressed: onCancel,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberDetailSheet extends StatelessWidget {
  const _MemberDetailSheet({
    required this.appUser,
    required this.detail,
    required this.repository,
    required this.onOpenForm,
    this.scrollController,
    this.onMutated,
    this.onNavigateSection,
  });

  final AppUser appUser;
  final Map<String, dynamic> detail;
  final AdminRepository repository;
  final Future<void> Function(
    _AdminFormType? type, {
    Map<String, dynamic>? prefill,
  })
  onOpenForm;
  final ScrollController? scrollController;
  final VoidCallback? onMutated;
  final ValueChanged<String>? onNavigateSection;

  bool _canAny(List<String> permissions) {
    return _hasAnyAdminPermission(appUser, permissions);
  }

  Future<void> _assignTrainer(
    BuildContext context,
    int memberId,
    Map<String, dynamic> profile,
  ) async {
    final branchId = (profile['branch_id'] as num?)?.toInt();
    int? selectedTrainerId = (profile['assigned_trainer_user_id'] as num?)
        ?.toInt();
    List<Map<String, dynamic>> trainers = const [];
    String? loadError;
    var busy = false;

    try {
      final response = await repository.fetchCollection(
        '/gym/trainers',
        perPage: 100,
        queryParameters: {
          if (branchId != null) 'branch_id': branchId,
          'status': 'active',
        },
      );
      trainers = response.items;
    } catch (exception) {
      loadError = userFacingError(exception);
    }

    if (!context.mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Assign Trainer',
                style: Theme.of(sheetContext).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              if (loadError != null)
                ErrorState(
                  message: loadError,
                  onRetry: () => Navigator.of(sheetContext).pop(),
                )
              else
                DropdownButtonFormField<int?>(
                  initialValue: trainers.any(
                    (t) => (t['id'] as num?)?.toInt() == selectedTrainerId,
                  )
                      ? selectedTrainerId
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Trainer'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('No trainer assigned'),
                    ),
                    ...trainers.map(
                      (trainer) => DropdownMenuItem<int?>(
                        value: (trainer['id'] as num?)?.toInt(),
                        child: Text(
                          trainer['name']?.toString() ?? 'Trainer',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) =>
                      setModalState(() => selectedTrainerId = value),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.of(sheetContext).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Save Assignment',
                      loading: busy,
                      onPressed: () async {
                        setModalState(() => busy = true);
                        try {
                          await repository.assignMemberTrainer(
                            memberId,
                            assignedTrainerUserId: selectedTrainerId,
                          );
                          onMutated?.call();
                          if (sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          }
                          if (context.mounted) {
                            Navigator.of(context).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Trainer assignment updated.'),
                              ),
                            );
                          }
                        } catch (exception) {
                          setModalState(() => busy = false);
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(sheetContext).showSnackBar(
                              SnackBar(
                                content: Text(userFacingError(exception)),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setMemberActive(
    BuildContext context,
    int memberId,
    bool active,
  ) async {
    final action = active ? 'activate' : 'deactivate';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: '${_dashboardTitleCase(action)} member',
        message: '${_dashboardTitleCase(action)} this member’s gym account?',
        confirmLabel: _dashboardTitleCase(action),
      ),
    );
    if (confirmed != true) return;
    try {
      if (active) {
        await repository.activateMember(memberId);
      } else {
        await repository.deactivateMember(memberId);
      }
      onMutated?.call();
      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Member ${active ? 'activated' : 'deactivated'}.'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    }
  }

  Future<void> _removeMember(BuildContext context, int memberId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => const ConfirmationDialog(
        title: 'Remove member from gym?',
        message:
            'Gym access will end. Payment, attendance, and membership history will remain available for audit.',
        confirmLabel: 'Remove member',
      ),
    );
    if (confirmed != true) return;
    try {
      await repository.removeMemberFromGym(memberId);
      onMutated?.call();
      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Member removed from this gym. History was retained.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    }
  }

  Future<void> _manageBiometrics(BuildContext context, int memberId) async {
    try {
      final results = await Future.wait([
        repository.fetchMemberBiometricEnrollments(memberId),
        repository.fetchBiometricDevices(),
      ]);
      if (!context.mounted) return;
      final links = (results[0]['links'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final topLevelInstructions =
          results[0]['device_instructions']?.toString().trim() ?? '';
      final devices = (results[1]['devices'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final selectedDevices = <int>{};
      final modalities = <String>{'fingerprint'};
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Member biometrics',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                if (topLevelInstructions.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      topLevelInstructions,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (links.isEmpty)
                  const Text(
                    'No biometric links have been created for this member.',
                  ),
                ...links.map((link) {
                  final rawModalities = link['modalities'];
                  final modalitiesText = rawModalities is List
                      ? rawModalities
                            .map((e) => e.toString().trim())
                            .where((e) => e.isNotEmpty)
                            .join(', ')
                      : (rawModalities?.toString().trim() ?? '');
                  final externalUserId =
                      link['external_user_id']?.toString().trim() ?? '';
                  final deviceInstructions =
                      link['device_instructions']?.toString().trim() ?? '';
                  final subtitleLines = <String>[
                    [
                      link['status']?.toString() ?? 'unknown',
                      if (modalitiesText.isNotEmpty) modalitiesText,
                      if (externalUserId.isNotEmpty)
                        'Device ID: $externalUserId',
                    ].join(' · '),
                    if (deviceInstructions.isNotEmpty) deviceInstructions,
                  ];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(link['device_name']?.toString() ?? 'Device'),
                    subtitle: Text(subtitleLines.join('\n')),
                    isThreeLine: deviceInstructions.isNotEmpty,
                    trailing: Wrap(
                      children: [
                        if (link['status'] == 'pending')
                          IconButton(
                            tooltip: 'Confirm',
                            icon: const Icon(Icons.check_circle_outline),
                            onPressed: () async {
                              try {
                                await repository.confirmBiometricEnrollment(
                                  (link['id'] as num).toInt(),
                                );
                                onMutated?.call();
                                if (sheetContext.mounted) {
                                  Navigator.pop(sheetContext);
                                }
                                if (!context.mounted) return;
                                await _manageBiometrics(context, memberId);
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(userFacingError(e))),
                                  );
                                }
                              }
                            },
                          ),
                        if (link['status'] != 'revoked')
                          IconButton(
                            tooltip: 'Revoke',
                            icon: const Icon(Icons.block_rounded),
                            onPressed: () async {
                              try {
                                await repository.revokeBiometricEnrollment(
                                  (link['id'] as num).toInt(),
                                );
                                onMutated?.call();
                                if (sheetContext.mounted) {
                                  Navigator.pop(sheetContext);
                                }
                                if (!context.mounted) return;
                                await _manageBiometrics(context, memberId);
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(userFacingError(e))),
                                  );
                                }
                              }
                            },
                          ),
                      ],
                    ),
                  );
                }),
                const Divider(),
                Text(
                  'Prepare enrollment',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (devices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Add a biometric device before preparing an enrollment.',
                    ),
                  ),
                ...devices.map((device) {
                  final id = (device['id'] as num).toInt();
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(device['name']?.toString() ?? 'Device'),
                    subtitle: Text(device['branch_name']?.toString() ?? ''),
                    value: selectedDevices.contains(id),
                    onChanged: (checked) => setSheetState(
                      () => checked == true
                          ? selectedDevices.add(id)
                          : selectedDevices.remove(id),
                    ),
                  );
                }),
                Wrap(
                  spacing: 6,
                  children: ['face', 'fingerprint', 'palm', 'card']
                      .map(
                        (modality) => FilterChip(
                          label: Text(modality),
                          selected: modalities.contains(modality),
                          onSelected: (selected) => setSheetState(
                            () => selected
                                ? modalities.add(modality)
                                : modalities.remove(modality),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: selectedDevices.isEmpty || modalities.isEmpty
                      ? null
                      : () async {
                          try {
                            await repository.requestMemberBiometricEnrollment(
                              memberId,
                              deviceIds: selectedDevices.toList(),
                              modalities: modalities.toList(),
                            );
                            onMutated?.call();
                            if (sheetContext.mounted) {
                              Navigator.pop(sheetContext);
                            }
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Enrollment request prepared. Confirm it after setup on the device.',
                                  ),
                                ),
                              );
                            }
                            if (!context.mounted) return;
                            await _manageBiometrics(context, memberId);
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(userFacingError(e))),
                              );
                            }
                          }
                        },
                  child: const Text('Prepare enrollment'),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final member = Map<String, dynamic>.from(
      detail['member'] as Map? ?? detail,
    );
    final profile = Map<String, dynamic>.from(
      detail['member_profile'] as Map? ??
          member['member_profile'] as Map? ??
          const {},
    );
    final engagement = Map<String, dynamic>.from(
      (member['engagement_score'] as Map?) ??
          (profile['engagement_score'] as Map?) ??
          const {},
    );
    final memberTimeline =
        (detail['member_timeline'] as List<dynamic>? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
    final activityTimeline =
        (detail['activity_timeline'] as List<dynamic>? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();

    final memberId = (member['id'] as num?)?.toInt() ?? 0;
    final assignedTrainerId = (profile['assigned_trainer_user_id'] as num?)
        ?.toInt();
    final membershipStatus = profile['membership_status']?.toString() ?? '--';
    final membershipExpiry = _formatDate(profile['membership_expires_on']);
    final currentMembershipId = (member['current_membership_id'] as num?)
        ?.toInt();
    final appPresence = _recordMap(detail['member_app_presence']);
    final bluetoothPermission = _recordMap(appPresence['bluetooth_permission']);
    final consentItems =
        (detail['consent_state']?['items'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
    final emergencyContactDisplay = [
      profile['emergency_contact_name'],
      profile['emergency_contact_phone'],
    ]
        .map((v) => v?.toString().trim() ?? '')
        .where((v) => v.isNotEmpty)
        .join(' • ');
    final lastSeenDisplay =
        appPresence['last_seen_at']?.toString().trim().isNotEmpty == true
        ? _formatDateTime(appPresence['last_seen_at'])
        : 'Never';

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          member['name']?.toString() ?? 'Member Detail',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          member['email']?.toString() ?? 'No email available',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Profile Snapshot',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              _InfoRow(
                label: 'Branch',
                value:
                    detail['branch_name']?.toString() ??
                    _recordMap(detail['branch'])['name']?.toString() ??
                    _recordMap(profile['branch'])['name']?.toString() ??
                    profile['branch_name']?.toString() ??
                    (profile['branch_id'] != null
                        ? 'Branch #${profile['branch_id']}'
                        : '--'),
              ),
              _InfoRow(
                label: 'Assigned trainer',
                value:
                    detail['assigned_trainer_name']?.toString() ??
                    _recordMap(
                      detail['assigned_trainer'],
                    )['name']?.toString() ??
                    _recordMap(
                      profile['assigned_trainer'],
                    )['name']?.toString() ??
                    profile['assigned_trainer_name']?.toString() ??
                    (assignedTrainerId != null
                        ? 'Trainer #$assignedTrainerId'
                        : 'Not assigned'),
              ),
              _InfoRow(
                label: 'Fitness goal',
                value: profile['fitness_goal']?.toString() ?? 'Not set',
              ),
              _InfoRow(
                label: 'Experience',
                value: profile['experience_level']?.toString() ?? 'Unknown',
              ),
              _InfoRow(
                label: 'Height',
                value: profile['height_cm']?.toString().isNotEmpty == true
                    ? '${profile['height_cm']} cm'
                    : '--',
              ),
              _InfoRow(
                label: 'Weight',
                value: profile['weight_kg']?.toString().isNotEmpty == true
                    ? '${profile['weight_kg']} kg'
                    : '--',
              ),
              _InfoRow(
                label: 'Medical notes',
                value: profile['medical_notes']?.toString() ?? 'None recorded',
              ),
              _InfoRow(
                label: 'Injury notes',
                value: profile['injury_notes']?.toString() ?? 'None recorded',
              ),
              _InfoRow(
                label: 'Emergency contact',
                value: emergencyContactDisplay.isNotEmpty
                    ? emergencyContactDisplay
                    : 'Not provided',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Consent & App Access',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              _InfoRow(
                label: 'Gym Atlas app',
                value: appPresence['label']?.toString() ?? 'Not reported',
              ),
              _InfoRow(label: 'Last app open', value: lastSeenDisplay),
              _InfoRow(
                label: 'Known devices',
                value: appPresence['device_count']?.toString() ?? '0',
              ),
              _InfoRow(
                label: 'Bluetooth permission',
                value:
                    bluetoothPermission['label']?.toString() ??
                    'Awaiting app report',
              ),
              if (consentItems.isNotEmpty) ...[
                const Divider(height: 22),
                ...consentItems.map(
                  (consent) => _InfoRow(
                    label:
                        consent['title']?.toString() ??
                        consent['purpose']?.toString() ??
                        'Consent',
                    value: consent['granted'] == true
                        ? 'Enabled'
                        : 'Not enabled',
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Membership Summary',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              _InfoRow(
                label: 'Status',
                value: membershipStatus.replaceAll('_', ' '),
              ),
              _InfoRow(label: 'Expiry date', value: membershipExpiry),
              _InfoRow(
                label: 'Current membership',
                value: currentMembershipId != null
                    ? '#$currentMembershipId'
                    : 'No active membership',
              ),
            ],
          ),
        ),
        if (engagement.isNotEmpty) ...[
          const SizedBox(height: 16),
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Engagement Score',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _MiniHighlight(
                      label: 'Score',
                      value: '${engagement['score'] ?? '--'}/100',
                    ),
                    _MiniHighlight(
                      label: 'Category',
                      value: engagement['category']?.toString() ?? '--',
                    ),
                    _MiniHighlight(
                      label: 'Attendance 30d',
                      value: '${engagement['attendance_last_30_days'] ?? 0}',
                    ),
                    _MiniHighlight(
                      label: 'Workouts this week',
                      value:
                          '${engagement['workouts_completed_this_week'] ?? 0}',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  engagement['summary']?.toString() ??
                      'No engagement summary available yet.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
        if (memberTimeline.isNotEmpty) ...[
          const SizedBox(height: 16),
          _SectionHeader(
            title: 'Membership Timeline',
            subtitle:
                'Member lifecycle, billing, attendance, coaching, and progress history.',
          ),
          const SizedBox(height: 12),
          _TimelineCard(
            items: memberTimeline
                .map(
                  (item) => _TimelineEntry(
                    title: item['title']?.toString() ?? 'Audit event',
                    subtitle:
                        item['change_summary']?.toString().isNotEmpty == true
                        ? item['change_summary'].toString()
                        : (item['reason']?.toString().isNotEmpty == true
                              ? item['reason'].toString()
                              : 'Activity recorded in the gym timeline'),
                    valueLabel:
                        item['amount_label']?.toString().isNotEmpty == true
                        ? item['amount_label'].toString()
                        : 'When',
                    value: item['amount_value']?.toString().isNotEmpty == true
                        ? item['amount_value'].toString()
                        : item['date']?.toString() ?? '--',
                    meta:
                        '${item['changed_by'] ?? 'System'} • ${item['date'] ?? '--'}',
                    iconName: item['icon']?.toString(),
                  ),
                )
                .toList(),
          ),
        ],
        const SizedBox(height: 16),
        _MemberDetailAsyncHistorySection(
          memberId: memberId,
          repository: repository,
        ),
        if (activityTimeline.isNotEmpty) ...[
          const SizedBox(height: 16),
          _SectionHeader(
            title: 'Attendance and Payment Activity',
            subtitle: 'Recent operational events tracked against this member.',
          ),
          const SizedBox(height: 12),
          _TimelineCard(
            items: activityTimeline
                .take(8)
                .map(
                  (item) => _TimelineEntry(
                    title: item['title']?.toString() ?? 'Activity',
                    subtitle:
                        item['description']?.toString() ??
                        'Recorded in member history',
                    valueLabel: 'When',
                    value: item['date']?.toString() ?? '--',
                    meta: item['changed_by']?.toString() ?? 'System',
                    iconName: item['icon']?.toString(),
                  ),
                )
                .toList(),
          ),
        ],
        const SizedBox(height: 16),
        Builder(
          builder: (context) {
            final workoutSummary = _recordMap(detail['workout_summary']);
            final recentSessions =
                (detail['recent_workout_sessions'] as List<dynamic>? ??
                        const [])
                    .whereType<Map>()
                    .map((item) => Map<String, dynamic>.from(item))
                    .toList();
            return PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Workout Summary & Recent Sessions',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (workoutSummary.isEmpty && recentSessions.isEmpty)
                    const Text(
                      'No logged workout sessions yet. Assigned routines and completed member sessions will appear here.',
                    )
                  else ...[
                    if (workoutSummary.isNotEmpty) ...[
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _MiniHighlight(
                            label: 'Total Sessions',
                            value:
                                '${workoutSummary['total_sessions'] ?? workoutSummary['completed_sessions'] ?? 0}',
                          ),
                          _MiniHighlight(
                            label: 'Last 30 Days',
                            value:
                                '${workoutSummary['sessions_last_30_days'] ?? workoutSummary['this_month_sessions'] ?? 0}',
                          ),
                          if (workoutSummary['workouts_this_week'] != null)
                            _MiniHighlight(
                              label: 'This Week',
                              value: '${workoutSummary['workouts_this_week']}',
                            ),
                          if (workoutSummary['active_plan_name']
                                  ?.toString()
                                  .isNotEmpty ==
                              true)
                            _MiniHighlight(
                              label: 'Active Plan',
                              value: workoutSummary['active_plan_name']
                                  .toString(),
                            ),
                        ],
                      ),
                      if (workoutSummary['last_workout_at'] != null) ...[
                        const SizedBox(height: 10),
                        _InfoRow(
                          label: 'Last workout',
                          value: prettyDateTime(
                            workoutSummary['last_workout_at'],
                          ),
                        ),
                      ],
                    ],
                    if (recentSessions.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Recent Sessions',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      ...recentSessions.take(6).map((session) {
                        final sessionTitle =
                            session['title']?.toString() ??
                            session['workout_name']?.toString() ??
                            session['day_name']?.toString() ??
                            session['plan_name']?.toString() ??
                            _recordMap(session['plan'])['name']?.toString() ??
                            'Workout session';
                        final whenLabel =
                            session['completed_at'] ??
                            session['session_date'] ??
                            session['started_at'];
                        final duration = session['duration_minutes'];
                        final status = session['status']?.toString();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surface.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.strokeStrong),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        sessionTitle,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleSmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${prettyDateTime(whenLabel)}'
                                        '${duration != null ? ' • ${duration}m' : ''}',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                if (status != null && status.isNotEmpty)
                                  _InlineBadge(
                                    label: status.replaceAll('_', ' '),
                                  ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ],
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (_canAny(['member.manage', 'manage_members']))
              QuickActionButton(
                label: member['is_active'] == true
                    ? 'Deactivate Member'
                    : 'Activate Member',
                icon: member['is_active'] == true
                    ? Icons.person_off_rounded
                    : Icons.person_add_alt_1_rounded,
                onPressed: () => _setMemberActive(
                  context,
                  memberId,
                  member['is_active'] != true,
                ),
              ),
            if (appUser.activeRole == 'gym_owner')
              QuickActionButton(
                label: 'Remove from Gym',
                icon: Icons.person_remove_rounded,
                onPressed: () => _removeMember(context, memberId),
              ),
            if (_canAny(['attendance.manage', 'manage_attendance']))
              QuickActionButton(
                label: 'Manage Biometrics',
                icon: Icons.fingerprint_rounded,
                onPressed: () => _manageBiometrics(context, memberId),
              ),
            if (_canAny(['member.manage', 'manage_members']))
              QuickActionButton(
                label: 'Edit',
                icon: Icons.edit_rounded,
                onPressed: () async {
                  await onOpenForm(_AdminFormType.member, prefill: member);
                  onMutated?.call();
                },
              ),
            if (_canAny(['member.manage', 'manage_members']))
              QuickActionButton(
                label: 'Assign Trainer',
                icon: Icons.person_add_alt_1_rounded,
                onPressed: () => _assignTrainer(context, memberId, profile),
              ),
            if (_canAny(['membership.manage']))
              QuickActionButton(
                label: 'Assign Membership',
                icon: Icons.autorenew_rounded,
                onPressed: () async {
                  await onOpenForm(
                    _AdminFormType.membershipAssign,
                    prefill: {'member_id': memberId},
                  );
                  onMutated?.call();
                },
              ),
            if (_canAny([
              'payment.manage',
              'payment.view',
              'collect_payment',
              'view_billing',
            ]))
              QuickActionButton(
                label: 'Collect',
                icon: Icons.payments_rounded,
                onPressed: () async {
                  await onOpenForm(
                    _AdminFormType.payment,
                    prefill: {
                      'member_id': memberId,
                      if (currentMembershipId != null)
                        'member_membership_id': currentMembershipId,
                    },
                  );
                  onMutated?.call();
                },
              ),
            if (_canAny(['edit_custom_fee']))
              QuickActionButton(
                label: 'Custom Fee',
                icon: Icons.tune_rounded,
                onPressed: () async {
                  await onOpenForm(
                    _AdminFormType.customFee,
                    prefill: {
                      'member_id': memberId,
                      if (currentMembershipId != null)
                        'member_membership_id': currentMembershipId,
                    },
                  );
                  onMutated?.call();
                },
              ),
            if (_canAny(['attendance.manage', 'manage_attendance']))
              QuickActionButton(
                label: 'Attendance',
                icon: Icons.how_to_reg_rounded,
                onPressed: () async {
                  await onOpenForm(
                    _AdminFormType.manualAttendance,
                    prefill: {
                      'gym_id':
                          (profile['gym_id'] as num?)?.toInt() ??
                          (member['gym_id'] as num?)?.toInt() ??
                          repository.activeGymId,
                      'branch_id':
                          (profile['branch_id'] as num?)?.toInt() ??
                          (member['branch_id'] as num?)?.toInt() ??
                          repository.activeBranchId,
                      'member_id': memberId,
                      'checked_in_at': DateTime.now().toIso8601String(),
                      'notes': 'Front-desk manual check-in',
                    },
                  );
                  onMutated?.call();
                },
              ),
            if (_canAny([
              'announcement.manage',
              'announcement.view',
              'notification.manage',
              'send_announcements',
            ]))
              QuickActionButton(
                label: 'Reminder',
                icon: Icons.notifications_active_rounded,
                onPressed: () => onOpenForm(
                  _AdminFormType.announcement,
                  prefill: {
                    'audience_type': 'selected_members',
                    'gym_id':
                        (profile['gym_id'] as num?)?.toInt() ??
                        (member['gym_id'] as num?)?.toInt() ??
                        repository.activeGymId,
                    'branch_id':
                        (profile['branch_id'] as num?)?.toInt() ??
                        (member['branch_id'] as num?)?.toInt() ??
                        repository.activeBranchId,
                    'member_ids': '$memberId',
                    'title': 'Friendly reminder',
                  },
                ),
              ),
            QuickActionButton(
              label: 'Audit Log',
              icon: Icons.history_rounded,
              onPressed: () {
                Navigator.of(context).pop();
                onNavigateSection?.call('Audit Logs');
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _MemberDetailAsyncHistorySection extends StatefulWidget {
  const _MemberDetailAsyncHistorySection({
    required this.memberId,
    required this.repository,
  });

  final int memberId;
  final AdminRepository repository;

  @override
  State<_MemberDetailAsyncHistorySection> createState() =>
      _MemberDetailAsyncHistorySectionState();
}

class _MemberDetailAsyncHistorySectionState
    extends State<_MemberDetailAsyncHistorySection> {
  late Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> _future;

  @override
  void initState() {
    super.initState();
    _future = _fetch();
  }

  @override
  void didUpdateWidget(covariant _MemberDetailAsyncHistorySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.memberId != widget.memberId) {
      _future = _fetch();
    }
  }

  Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)>
  _fetch() async {
    final payments = await widget.repository.fetchMemberPayments(
      widget.memberId,
    );
    final attendance = await widget.repository.fetchMemberAttendance(
      widget.memberId,
    );
    return (payments, attendance);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<
      (List<Map<String, dynamic>>, List<Map<String, dynamic>>)
    >(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const PremiumCard(
            child: LoadingState(label: 'Loading member activity...'),
          );
        }

        if (snapshot.hasError) {
          return PremiumCard(
            child: ErrorState(
              message: userFacingError(snapshot.error!),
              onRetry: () => setState(() => _future = _fetch()),
            ),
          );
        }

        final payments = snapshot.data?.$1 ?? const <Map<String, dynamic>>[];
        final attendance = snapshot.data?.$2 ?? const <Map<String, dynamic>>[];

        return Column(
          children: [
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Payment History',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (payments.isEmpty)
                    const EmptyState(
                      title: 'No payments yet',
                      message:
                          'Payment history for this member will appear here.',
                      icon: Icons.payments_outlined,
                    )
                  else
                    ...payments
                        .take(6)
                        .map(
                          (payment) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _InfoRow(
                              label:
                                  '${payment['payment_mode'] ?? 'Payment'} • ${payment['status'] ?? payment['payment_status'] ?? '--'}',
                              value:
                                  '${_formatCurrency(payment['amount'])} • ${_formatDateTime(payment['paid_at'] ?? payment['payment_date'])}',
                            ),
                          ),
                        ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Attendance History',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (attendance.isEmpty)
                    const EmptyState(
                      title: 'No attendance yet',
                      message: 'Member attendance entries will appear here.',
                      icon: Icons.event_busy_rounded,
                    )
                  else
                    ...attendance.take(6).map((entry) {
                      final branchLabel =
                          _recordMap(entry['branch'])['name']?.toString() ??
                          entry['branch_name']?.toString() ??
                          '--';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _InfoRow(
                          label:
                              '${entry['check_in_method'] ?? 'manual'} • $branchLabel',
                          value: _formatDateTime(entry['checked_in_at']),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MembershipOverviewCard extends StatelessWidget {
  const _MembershipOverviewCard({
    required this.membershipDetail,
    required this.planName,
    required this.loading,
  });

  final Map<String, dynamic> membershipDetail;
  final String planName;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Selected Membership',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (loading)
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _InfoRow(label: 'Plan', value: planName),
          _InfoRow(
            label: 'Default plan price',
            value: _formatCurrency(membershipDetail['default_plan_price']),
          ),
          _InfoRow(
            label: 'Joining fee',
            value: _formatCurrency(membershipDetail['default_joining_fee']),
          ),
          _InfoRow(
            label: 'Paid',
            value: _formatCurrency(membershipDetail['amount_paid']),
          ),
          _InfoRow(
            label: 'Due',
            value: _formatCurrency(membershipDetail['due_amount']),
          ),
        ],
      ),
    );
  }
}

class _TimelineCard extends StatelessWidget {
  const _TimelineCard({required this.items});

  final List<_TimelineEntry> items;

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      child: Column(
        children: items.asMap().entries.map((entry) {
          final item = entry.value;
          final isLast = entry.key == items.length - 1;
          final accent = _timelineColorForIcon(item.iconName);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: 0.14),
                      border: Border.all(color: accent.withValues(alpha: 0.28)),
                    ),
                    child: Icon(
                      _timelineIconForName(item.iconName),
                      color: accent,
                      size: 18,
                    ),
                  ),
                  if (!isLast)
                    Container(width: 1.5, height: 54, color: AppColors.stroke),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: isLast ? 0 : 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.subtitle,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if (item.meta != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.meta!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        '${item.valueLabel}: ${item.value}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}

class _MiniHighlight extends StatelessWidget {
  const _MiniHighlight({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: AppColors.surfaceSoft,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }
}

class _InlineBadge extends StatelessWidget {
  const _InlineBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final accent = _badgeColorForLabel(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: accent.withValues(alpha: 0.16),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: accent,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _TimelineEntry {
  const _TimelineEntry({
    required this.title,
    required this.subtitle,
    required this.valueLabel,
    required this.value,
    this.meta,
    this.iconName,
  });

  final String title;
  final String subtitle;
  final String valueLabel;
  final String value;
  final String? meta;
  final String? iconName;
}

IconData _timelineIconForName(String? iconName) {
  switch (iconName) {
    case 'member_created':
      return Icons.person_add_alt_1_rounded;
    case 'membership_assigned':
      return Icons.card_membership_rounded;
    case 'membership_renewed':
      return Icons.autorenew_rounded;
    case 'membership_status':
      return Icons.pause_circle_filled_rounded;
    case 'trainer_assigned':
      return Icons.fitness_center_rounded;
    case 'custom_fee':
      return Icons.tune_rounded;
    case 'payment':
      return Icons.payments_rounded;
    case 'attendance':
      return Icons.qr_code_scanner_rounded;
    case 'workout_plan':
      return Icons.assignment_rounded;
    case 'progress_photo':
      return Icons.add_a_photo_rounded;
    default:
      return Icons.bolt_rounded;
  }
}

Color _timelineColorForIcon(String? iconName) {
  switch (iconName) {
    case 'payment':
      return AppColors.success;
    case 'custom_fee':
      return AppColors.warning;
    case 'membership_status':
      return AppColors.error;
    case 'trainer_assigned':
    case 'workout_plan':
    case 'progress_photo':
      return AppColors.primaryBright;
    default:
      return AppColors.primary;
  }
}

class _MetricConfig {
  const _MetricConfig(this.label, this.value, this.icon);

  final String label;
  final String value;
  final IconData icon;
}

String _formatCurrency(dynamic raw) {
  final value = _toDouble(raw);
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: 'Rs ',
    decimalDigits: value == value.truncateToDouble() ? 0 : 2,
  ).format(value);
}

double _toDouble(dynamic raw) =>
    raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0;

String _formatDateTime(dynamic raw) {
  final value = raw?.toString();
  if (value == null || value.isEmpty) {
    return '--';
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null) {
    return value;
  }
  return DateFormat('dd MMM, hh:mm a').format(parsed);
}

String _formatDate(dynamic raw) {
  final value = raw?.toString();
  if (value == null || value.isEmpty) {
    return 'Not added';
  }
  final parsed = DateTime.tryParse(value);
  return parsed == null ? value : DateFormat('dd MMM yyyy').format(parsed);
}

Color _badgeColorForLabel(String label) {
  final normalized = label.trim().toLowerCase().replaceAll('_', ' ');

  if ({
    'active',
    'paid',
    'accepted',
    'completed',
    'converted',
    'open',
    'ready',
    'verified',
    'public',
  }.contains(normalized)) {
    return normalized == 'verified' || normalized == 'public'
        ? AppColors.primaryBright
        : AppColors.success;
  }

  if ({
    'inactive',
    'expired',
    'cancelled',
    'overdue',
    'rejected',
    'closed',
    'private',
    'error',
  }.contains(normalized)) {
    return AppColors.error;
  }

  if ({
    'expiring soon',
    'due',
    'partial',
    'unpaid',
    'frozen',
    'trial',
    'duplicate',
    'attention',
  }.contains(normalized)) {
    return AppColors.warning;
  }

  if ({'pending', 'unverified'}.contains(normalized)) {
    return AppColors.primary;
  }

  if (normalized == 'featured') {
    return const Color(0xFFA78BFA);
  }

  if (normalized == 'promoted') {
    return const Color(0xFFF5C451);
  }

  if (normalized == 'trainer assigned') {
    return AppColors.primaryBright;
  }

  return AppColors.primary;
}

Color _statusChipColor(String? status) {
  switch ((status ?? '').toLowerCase()) {
    case 'approved':
    case 'active':
      return AppColors.success;
    case 'rejected':
    case 'overdue':
      return AppColors.error;
    default:
      return AppColors.warning;
  }
}

class _SingleActionCard extends StatelessWidget {
  const _SingleActionCard({
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.onTap,
  });

  final String title;
  final String description;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return RevealOnBuild(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Text(description),
              const SizedBox(height: 20),
              AppPrimaryButton(label: actionLabel, onPressed: onTap),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceStrong.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.primaryBright),
          const SizedBox(height: 10),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _AdminDestination {
  const _AdminDestination(
    this.title,
    this.icon, {
    this.endpoint,
    this.formType,
  });

  final String title;
  final IconData icon;
  final String? endpoint;
  final _AdminFormType? formType;
}

class _CollectionState {
  List<Map<String, dynamic>> items = [];
  bool loading = false;
  String? error;
  int page = 1;
  int lastPage = 1;

  bool get hasMore => page < lastPage;
}

class _PlatformPrivacyRequestsWorkspace extends StatefulWidget {
  const _PlatformPrivacyRequestsWorkspace({required this.repository});

  final AdminRepository repository;

  @override
  State<_PlatformPrivacyRequestsWorkspace> createState() =>
      _PlatformPrivacyRequestsWorkspaceState();
}

class _PlatformPrivacyRequestsWorkspaceState
    extends State<_PlatformPrivacyRequestsWorkspace> {
  List<Map<String, dynamic>> _requests = const [];
  String _statusFilter = '';
  String? _error;
  bool _loading = true;
  int? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final requests = await widget.repository.fetchPrivacyRequests(
        status: _statusFilter,
      );
      if (!mounted) return;
      setState(() => _requests = requests);
    } catch (exception) {
      if (mounted) setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resolve(Map<String, dynamic> request) async {
    final id = (request['id'] as num?)?.toInt();
    if (id == null || ['fulfilled', 'rejected'].contains(request['status'])) {
      return;
    }
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) {
        var status = request['status'] == 'in_progress'
            ? 'in_progress'
            : 'fulfilled';
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('Update ${_privacyType(request['type'])} request'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(
                      value: 'in_progress',
                      child: Text('In progress'),
                    ),
                    DropdownMenuItem(
                      value: 'fulfilled',
                      child: Text('Fulfilled'),
                    ),
                    DropdownMenuItem(
                      value: 'rejected',
                      child: Text('Rejected'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => status = value);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: request['resolution_note']?.toString() ?? '',
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Resolution note',
                    hintText: 'Required when fulfilled or rejected',
                  ),
                  onChanged: (value) => request['_resolution_note'] = value,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, {
                  'status': status,
                  'resolution_note':
                      request['_resolution_note']?.toString() ??
                      request['resolution_note']?.toString() ??
                      '',
                }),
                child: const Text('Save'),
              ),
            ],
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    final nextStatus = result['status'] ?? '';
    final note = result['resolution_note'] ?? '';
    if ((nextStatus == 'fulfilled' || nextStatus == 'rejected') &&
        note.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a resolution note before closing.')),
      );
      return;
    }
    setState(() => _busyId = id);
    try {
      await widget.repository.updatePrivacyRequest(
        id,
        status: nextStatus,
        resolutionNote: note,
      );
      await _load();
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PremiumCard(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Review member access, correction, erasure, and grievance requests.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 160,
                child: DropdownButtonFormField<String>(
                  initialValue: _statusFilter,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('All requests')),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(
                      value: 'in_progress',
                      child: Text('In progress'),
                    ),
                    DropdownMenuItem(
                      value: 'fulfilled',
                      child: Text('Fulfilled'),
                    ),
                    DropdownMenuItem(
                      value: 'rejected',
                      child: Text('Rejected'),
                    ),
                  ],
                  onChanged: (value) {
                    setState(() => _statusFilter = value ?? '');
                    _load();
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: AsyncStateView(
            isLoading: _loading,
            error: _error,
            onRetry: _load,
            isEmpty: _requests.isEmpty && !_loading,
            emptyTitle: 'No privacy requests',
            emptyMessage: 'New member requests will appear here for review.',
            emptyIcon: Icons.privacy_tip_outlined,
            child: ListView.separated(
              itemCount: _requests.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final request = _requests[index];
                final user = _recordMap(request['user']);
                final closed = [
                  'fulfilled',
                  'rejected',
                ].contains(request['status']);
                return PremiumCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              user['name']?.toString() ?? 'Member request',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          StatusBadge(
                            label: _privacyStatus(request['status']),
                            color: _privacyStatusColor(request['status']),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${_privacyType(request['type'])} · ${user['email'] ?? 'No email'}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if ((request['details']?.toString() ?? '')
                          .isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(request['details'].toString()),
                      ],
                      if ((request['resolution_note']?.toString() ?? '')
                          .isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Resolution: ${request['resolution_note']}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (!closed) ...[
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          onPressed: _busyId == request['id']
                              ? null
                              : () => _resolve(request),
                          icon: const Icon(Icons.edit_note_rounded),
                          label: Text(
                            _busyId == request['id']
                                ? 'Saving...'
                                : 'Update request',
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

String _privacyType(Object? value) => switch (value?.toString()) {
  'access' => 'Access',
  'correction' => 'Correction',
  'erasure' => 'Erasure',
  'grievance' => 'Grievance',
  _ => 'Privacy',
};

String _privacyStatus(Object? value) =>
    (value?.toString() ?? 'pending').replaceAll('_', ' ').toUpperCase();

Color _privacyStatusColor(Object? value) => switch (value?.toString()) {
  'fulfilled' => AppColors.success,
  'rejected' => AppColors.error,
  'in_progress' => AppColors.warning,
  _ => AppColors.info,
};

String _dashboardTitleCase(String value) {
  if (value.trim().isEmpty) {
    return '--';
  }
  return value
      .split('_')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}

class _QuickFilterOption {
  const _QuickFilterOption(this.key, this.label);

  final String key;
  final String label;
}

class _WorkoutBookWorkspaceSection extends StatefulWidget {
  const _WorkoutBookWorkspaceSection({
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<_WorkoutBookWorkspaceSection> createState() =>
      _WorkoutBookWorkspaceSectionState();
}

class _WorkoutBookWorkspaceSectionState
    extends State<_WorkoutBookWorkspaceSection> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _books = const [];
  final TextEditingController _searchController = TextEditingController();
  String? _statusFilter;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final response = await widget.repository.fetchPlatformWorkoutBooks(
        search: _searchController.text.trim().isEmpty
            ? null
            : _searchController.text.trim(),
        status: _statusFilter,
      );
      _books = response.items;
    } catch (exception) {
      _error = userFacingError(exception);
    }

    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _openForm({Map<String, dynamic>? prefill}) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _WorkoutBookFormSheet(
        repository: widget.repository,
        prefill: prefill,
      ),
    );

    if (changed == true && mounted) {
      await _load();
    }
  }

  Future<void> _showDetail(Map<String, dynamic> book) async {
    final id = (book['id'] as num?)?.toInt();
    if (id == null) {
      return;
    }

    final detail = await widget.repository.fetchPlatformWorkoutBookDetail(id);
    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => FitModalSurface(
        title: detail['name']?.toString() ?? 'Workout book',
        subtitle: detail['description']?.toString() ?? 'No description set.',
        icon: Icons.menu_book_rounded,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _InlineBadge(label: '${detail['plans_count'] ?? 0} plans'),
                  if (detail['difficulty'] != null)
                    _InlineBadge(label: '${detail['difficulty']}'),
                  if (detail['days_per_week'] != null)
                    _InlineBadge(label: '${detail['days_per_week']} days/week'),
                  if (detail['total_exercises'] != null)
                    _InlineBadge(
                      label: '${detail['total_exercises']} exercise slots',
                    ),
                ],
              ),
              const SizedBox(height: 16),
              ...((detail['plans'] as List<dynamic>? ?? const [])
                  .map((item) => Map<String, dynamic>.from(item as Map))
                  .map(
                    (plan) => Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        color: AppColors.surfaceSoft,
                        border: Border.all(color: AppColors.strokeStrong),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            plan['name']?.toString() ?? 'Plan',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            plan['goal']?.toString() ??
                                'Structured training plan',
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (plan['total_workout_days'] != null)
                                _InlineBadge(
                                  label: '${plan['total_workout_days']} days',
                                ),
                              if (plan['total_exercises'] != null)
                                _InlineBadge(
                                  label: '${plan['total_exercises']} exercises',
                                ),
                              if (plan['estimated_session_minutes'] != null)
                                _InlineBadge(
                                  label:
                                      '${plan['estimated_session_minutes']} min',
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _delete(Map<String, dynamic> book) async {
    final id = (book['id'] as num?)?.toInt();
    if (id == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Delete workout book?',
        message:
            'Delete ${book['name']?.toString() ?? 'this workout book'} and all plans inside it?',
        confirmLabel: 'Delete',
      ),
    );

    if (confirmed != true) {
      return;
    }

    try {
      await widget.repository.deletePlatformWorkoutBook(id);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Workout book deleted.')));
      await _load();
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(label: 'Loading workout books...'),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Workout Book Catalog',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Manage platform-level training books and the nested plan payload members can adopt into their own workout library.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    GradientButton(
                      label: 'Create Book',
                      icon: Icons.add_rounded,
                      onPressed: _openForm,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          labelText: 'Search workout books',
                          suffixIcon: IconButton(
                            onPressed: _load,
                            icon: const Icon(Icons.search_rounded),
                          ),
                        ),
                        onSubmitted: (_) => _load(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<String?>(
                        initialValue: _statusFilter,
                        decoration: const InputDecoration(labelText: 'Status'),
                        items: const [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text('All'),
                          ),
                          DropdownMenuItem(
                            value: 'active',
                            child: Text('Active'),
                          ),
                          DropdownMenuItem(
                            value: 'inactive',
                            child: Text('Inactive'),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _statusFilter = value),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_books.isEmpty)
            const EmptyState(
              title: 'No workout books created',
              message:
                  'Create a platform workout book to publish catalog plans for members.',
              icon: Icons.menu_book_rounded,
            )
          else
            ..._books.map((book) {
              final plans =
                  (book['plans'] as List<dynamic>? ?? const []).length;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: PremiumCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              book['name']?.toString() ?? 'Workout book',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          _InlineBadge(
                            label: book['status']?.toString() ?? 'active',
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        book['description']?.toString() ??
                            'No description set.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _InlineBadge(label: '$plans plans'),
                          if (book['difficulty'] != null)
                            _InlineBadge(label: '${book['difficulty']}'),
                          if (book['days_per_week'] != null)
                            _InlineBadge(
                              label: '${book['days_per_week']} days/week',
                            ),
                          if (book['estimated_session_minutes'] != null)
                            _InlineBadge(
                              label: '${book['estimated_session_minutes']} min',
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _showDetail(book),
                              icon: const Icon(Icons.visibility_outlined),
                              label: const Text('Preview'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _openForm(prefill: book),
                              icon: const Icon(Icons.edit_rounded),
                              label: const Text('Edit'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _delete(book),
                              icon: const Icon(Icons.delete_outline_rounded),
                              label: const Text('Delete'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _WorkoutBookFormSheet extends StatefulWidget {
  const _WorkoutBookFormSheet({required this.repository, this.prefill});

  final AdminRepository repository;
  final Map<String, dynamic>? prefill;

  @override
  State<_WorkoutBookFormSheet> createState() => _WorkoutBookFormSheetState();
}

class _WorkoutBookFormSheetState extends State<_WorkoutBookFormSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _audienceController;
  late final TextEditingController _goalController;
  late final TextEditingController _programTypeController;
  late final TextEditingController _equipmentController;
  late final TextEditingController _daysController;
  late final TextEditingController _durationController;
  late final TextEditingController _minutesController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _coachNotesController;
  late final TextEditingController _plansJsonController;
  late String _difficulty;
  late String _status;
  bool _featured = false;
  bool _saving = false;
  static const String _samplePlanJson = '''
[
  {
    "name": "Starter Full Body",
    "goal": "General strength and movement quality",
    "difficulty": "beginner",
    "program_type": "full_body",
    "equipment_profile": "mixed_gym",
    "duration_weeks": 4,
    "estimated_session_minutes": 45,
    "weekly_schedule": ["monday", "wednesday", "friday"],
    "notes": "Keep 1-2 reps in reserve on every set.",
    "status": "active",
    "days": [
      {
        "day_number": 1,
        "label": "Day 1",
        "focus": "Squat and push",
        "notes": "",
        "exercises": [
          {"exercise_id": 1, "sort_order": 1, "sets": 3, "reps": "8-10", "target_weight": null, "rest_seconds": 90, "notes": ""}
        ]
      }
    ]
  }
]
''';

  @override
  void initState() {
    super.initState();
    final prefill = widget.prefill ?? const <String, dynamic>{};
    _nameController = TextEditingController(
      text: prefill['name']?.toString() ?? '',
    );
    _audienceController = TextEditingController(
      text: prefill['audience']?.toString() ?? '',
    );
    _goalController = TextEditingController(
      text: prefill['goal']?.toString() ?? '',
    );
    _programTypeController = TextEditingController(
      text: prefill['program_type']?.toString() ?? '',
    );
    _equipmentController = TextEditingController(
      text: prefill['equipment_profile']?.toString() ?? '',
    );
    _daysController = TextEditingController(
      text: '${prefill['days_per_week'] ?? 3}',
    );
    _durationController = TextEditingController(
      text: '${prefill['duration_weeks'] ?? 4}',
    );
    _minutesController = TextEditingController(
      text: '${prefill['estimated_session_minutes'] ?? 45}',
    );
    _descriptionController = TextEditingController(
      text: prefill['description']?.toString() ?? '',
    );
    _coachNotesController = TextEditingController(
      text: prefill['coach_notes']?.toString() ?? '',
    );
    _difficulty = prefill['difficulty']?.toString() ?? 'beginner';
    _status = prefill['status']?.toString() ?? 'active';
    _featured = prefill['is_featured'] == true;
    final plans = (prefill['plans'] as List<dynamic>? ?? const []);
    _plansJsonController = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(
        plans
            .map(
              (item) =>
                  _normalizePlanJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList(),
      ),
    );
    if (plans.isEmpty) {
      _plansJsonController.text = _samplePlanJson;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _audienceController.dispose();
    _goalController.dispose();
    _programTypeController.dispose();
    _equipmentController.dispose();
    _daysController.dispose();
    _durationController.dispose();
    _minutesController.dispose();
    _descriptionController.dispose();
    _coachNotesController.dispose();
    _plansJsonController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Workout book name is required.')),
      );
      return;
    }

    List<dynamic> plans;
    try {
      plans = jsonDecode(_plansJsonController.text.trim()) as List<dynamic>;
    } catch (_) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Plans JSON is not valid.')));
      return;
    }

    final payload = <String, dynamic>{
      'name': name,
      'audience': _audienceController.text.trim(),
      'goal': _goalController.text.trim(),
      'difficulty': _difficulty,
      'program_type': _programTypeController.text.trim(),
      'equipment_profile': _equipmentController.text.trim(),
      'days_per_week': int.tryParse(_daysController.text.trim()) ?? 3,
      'duration_weeks': int.tryParse(_durationController.text.trim()) ?? 4,
      'estimated_session_minutes':
          int.tryParse(_minutesController.text.trim()) ?? 45,
      'description': _descriptionController.text.trim(),
      'coach_notes': _coachNotesController.text.trim(),
      'is_featured': _featured,
      'status': _status,
      'plans': plans,
    };

    setState(() => _saving = true);
    try {
      final id = (widget.prefill?['id'] as num?)?.toInt();
      if (id == null) {
        await widget.repository.createPlatformWorkoutBook(payload);
      } else {
        await widget.repository.updatePlatformWorkoutBook(id, payload);
      }
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(true);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FitModalSurface(
      title: 'Workout book setup',
      subtitle:
          'Edit metadata and plan payloads using the same admin modal pattern.',
      icon: Icons.menu_book_rounded,
      showClose: false,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.prefill == null
                  ? 'Create workout book'
                  : 'Edit workout book',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'Edit the book metadata and nested plan payload. Plans JSON must match the backend schema for days and exercises.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Tip: use the sample JSON and replace exercise ids with ids from your exercise catalog.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _audienceController,
              decoration: const InputDecoration(labelText: 'Audience'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _goalController,
              decoration: const InputDecoration(labelText: 'Goal'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _difficulty,
                    decoration: const InputDecoration(labelText: 'Difficulty'),
                    items: const [
                      DropdownMenuItem(
                        value: 'beginner',
                        child: Text('Beginner'),
                      ),
                      DropdownMenuItem(
                        value: 'intermediate',
                        child: Text('Intermediate'),
                      ),
                      DropdownMenuItem(
                        value: 'advanced',
                        child: Text('Advanced'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _difficulty = value ?? 'beginner'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _status,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(value: 'active', child: Text('Active')),
                      DropdownMenuItem(
                        value: 'inactive',
                        child: Text('Inactive'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _status = value ?? 'active'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _programTypeController,
                    decoration: const InputDecoration(
                      labelText: 'Program type',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _equipmentController,
                    decoration: const InputDecoration(
                      labelText: 'Equipment profile',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _daysController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Days/week'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _durationController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Duration weeks',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _minutesController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Minutes/session',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              value: _featured,
              onChanged: (value) => setState(() => _featured = value),
              title: const Text('Featured in catalog'),
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descriptionController,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _coachNotesController,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Coach notes'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _plansJsonController,
              maxLines: 18,
              decoration: const InputDecoration(
                labelText: 'Plans JSON',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () => setState(
                    () => _plansJsonController.text = _samplePlanJson,
                  ),
                  icon: const Icon(Icons.auto_fix_high_rounded),
                  label: const Text('Load sample JSON'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GradientButton(
                    label: _saving ? 'Saving...' : 'Save workout book',
                    icon: Icons.save_rounded,
                    loading: _saving,
                    onPressed: _saving ? null : _save,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Map<String, dynamic> _normalizePlanJson(Map<String, dynamic> plan) {
  return {
    'name': plan['name'],
    'goal': plan['goal'],
    'difficulty': plan['difficulty'],
    'program_type': plan['program_type'],
    'equipment_profile': plan['equipment_profile'],
    'duration_weeks': plan['duration_weeks'],
    'estimated_session_minutes': plan['estimated_session_minutes'],
    'weekly_schedule': plan['weekly_schedule'] ?? const [],
    'notes': plan['notes'],
    'status': plan['status'] ?? 'active',
    'days': (plan['days'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .map(
          (day) => {
            'day_number': day['day_number'],
            'label': day['label'],
            'focus': day['focus'],
            'notes': day['notes'],
            'exercises': (day['exercises'] as List<dynamic>? ?? const [])
                .map((exercise) => Map<String, dynamic>.from(exercise as Map))
                .map(
                  (exercise) => {
                    'exercise_id': exercise['exercise_id'],
                    'sort_order': exercise['sort_order'],
                    'sets': exercise['sets'],
                    'reps': exercise['reps'],
                    'target_weight': exercise['target_weight'],
                    'rest_seconds': exercise['rest_seconds'],
                    'notes': exercise['notes'],
                  },
                )
                .toList(),
          },
        )
        .toList(),
  };
}

enum _AdminFormType {
  platformGym,
  platformGymOwner,
  platformFacility,
  gymProfile,
  branch,
  staff,
  trainer,
  member,
  plan,
  membershipAssign,
  customFee,
  payment,
  attendance,
  manualAttendance,
  announcement,
  publicListing,
  platformReports,
}
