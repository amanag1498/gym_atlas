import 'package:gym_flutter_core/india_time.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart'
    show PrivacyConsentDialog, PrivacyRequestsDialog;
import 'package:gym_flutter_core/metric_trend_chart.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/user_facing_error.dart';
import '../../core/theme/app_colors.dart';
import '../../core/models/session_models.dart';
import '../../core/widgets/common_widgets.dart';
import '../auth/session_controller.dart';
import 'admin_metric_strip.dart';
import 'team_roster_summary.dart';
import 'admin_repository.dart';
import 'diet_plans_workspace.dart';
import 'communications_workspace.dart';
import 'notification_preferences_sheet.dart';
import 'gym_media_manager.dart';
import 'gym_operations_workspace.dart';
import 'gym_rewards_workspace.dart';
import 'billing_workspace.dart';
import 'compensation_workspace.dart';
import 'custom_fees_workspace.dart';
import 'self_enrollment_workspace.dart';
import 'member_form_sheet.dart';
import 'member_import_sheet.dart';
import 'member_task_sheet.dart';
import 'member_trainer_sheet.dart';
import 'attendance_corrections_sheet.dart';
import 'announcements_workspace.dart';
import 'attendance_entry_card.dart';
import 'biometric_enrollment_sheet.dart';
import 'attendance_member_picker.dart';
import 'manual_check_in_sheet.dart';
import 'membership_plans_workspace.dart';
import 'memberships_workspace.dart';
import 'staff_workspace.dart';
import 'trainer_form_sheet.dart';
import 'trainer_workspace.dart';
import 'trial_requests_workspace.dart';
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
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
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
  final Set<int> _dismissedOnboardingGymIds = <int>{};
  bool _dismissedUnscopedOnboarding = false;
  static const _onboardingDismissStorage = FlutterSecureStorage();

  bool get _isOnboardingBannerDismissed => _selectedGymId == null
      ? _dismissedUnscopedOnboarding
      : _dismissedOnboardingGymIds.contains(_selectedGymId);

  Future<void> _restoreDismissedOnboardingState(int? gymId) async {
    if (gymId == null) return;
    try {
      final raw = await _onboardingDismissStorage.read(
        key: 'dismissed_gym_onboarding_$gymId',
      );
      if (raw == '1' && mounted) {
        setState(() => _dismissedOnboardingGymIds.add(gymId));
      }
    } catch (_) {
      // Ignore storage errors in headless/test environments.
    }
  }

  void _dismissOnboardingBanner() {
    final gymId = _selectedGymId;
    setState(() {
      if (gymId == null) {
        _dismissedUnscopedOnboarding = true;
      } else {
        _dismissedOnboardingGymIds.add(gymId);
      }
    });
    if (gymId != null) {
      _onboardingDismissStorage
          .write(key: 'dismissed_gym_onboarding_$gymId', value: '1')
          .catchError((_) {});
    }
  }

  Future<void> _openOnboardingChecklistSheet() async {
    final user = context.read<SessionController>().user;
    if (user == null) return;
    final onboarding = Map<String, dynamic>.from(
      _dashboard['onboarding'] as Map? ?? const {},
    );
    final visibleTitles = _visibleDestinations(
      user,
    ).map((destination) => destination.title).toSet();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => FitModalSurface(
        title: 'Gym Setup Checklist',
        subtitle: 'Complete core setup steps for your gym workspace.',
        icon: Icons.checklist_rounded,
        child: SingleChildScrollView(
          child: _GymOnboardingCard(
            onboarding: onboarding,
            visibleDestinationTitles: visibleTitles,
            embeddedInSheet: true,
            onOpenStep: (stepKey) {
              Navigator.of(sheetContext).pop();
              _openOnboardingStep(stepKey);
            },
          ),
        ),
      ),
    );
  }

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
      unawaited(_restoreDismissedOnboardingState(gymId));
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

  String _activeGymLabel() {
    for (final gym in _contextGyms) {
      if ((gym['id'] as num?)?.toInt() == _selectedGymId) {
        return gym['name']?.toString() ?? 'Gym';
      }
    }
    return _contextGyms.isNotEmpty
        ? (_contextGyms.first['name']?.toString() ?? 'Gym')
        : 'Workspace';
  }

  String _activeBranchLabel() {
    if (_selectedBranchId == null) {
      return 'All branches';
    }
    for (final branch in _contextBranches) {
      if ((branch['id'] as num?)?.toInt() == _selectedBranchId) {
        return branch['name']?.toString() ?? 'Branch';
      }
    }
    return 'All branches';
  }

  void _applyWorkspaceScope(int? gymId, int? branchId) {
    final targetGymId = _contextGyms.any((gym) => gym['id'] == gymId)
        ? gymId
        : _selectedGymId;
    final branches = _branchesForGym(targetGymId, _contextGyms);
    final user = context.read<SessionController>().user;
    final canAllBranches =
        user?.activeRole == 'gym_owner' || branches.length > 1;
    var resolvedBranchId =
        branchId != null && branches.any((branch) => branch['id'] == branchId)
        ? branchId
        : null;
    if (!canAllBranches && branches.length == 1) {
      resolvedBranchId = (branches.single['id'] as num?)?.toInt();
    }
    if (targetGymId == _selectedGymId &&
        resolvedBranchId == _selectedBranchId) {
      return;
    }
    _selectScope(targetGymId, resolvedBranchId, branches);
  }

  Future<void> _openWorkspaceScopeSheet() async {
    final user = context.read<SessionController>().user;
    if (user == null || !user.isGymSideAdmin || _contextGyms.isEmpty) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _AdminWorkspaceScopeSheet(
        gyms: _contextGyms,
        initialGymId: _selectedGymId,
        initialBranchId: _selectedBranchId,
        isGymOwner: user.activeRole == 'gym_owner',
        onSave: (gymId, branchId) {
          Navigator.of(sheetContext).pop();
          _applyWorkspaceScope(gymId, branchId);
        },
      ),
    );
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
    unawaited(_restoreDismissedOnboardingState(gymId));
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
        'Scheduled Reminders',
        Icons.alarm_rounded,
        endpoint: '/gym/scheduled-reminders',
      ),
      _AdminDestination('Reports', Icons.analytics_rounded),
      _AdminDestination('Settings', Icons.settings_rounded),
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

    if (destination.title == 'Dashboard') {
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

  bool _canManageTrainersInScope(AppUser user) {
    if (user.activeRole == 'gym_owner' || user.activeRole == 'platform_admin') {
      return true;
    }
    if (user.activeRole == 'gym_staff' && _scopePermissions != null) {
      return _hasScopePermission(user, 'manage_trainers') ||
          _directPermissions.contains('trainer.manage');
    }
    return user.hasAnyPermission(['trainer.manage', 'manage_trainers']);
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
        const _AdminDestination(
          'Dashboard',
          Icons.space_dashboard_rounded,
        );
    final scopeKey = ValueKey(
      '${selected.title}-$_selectedGymId-$_selectedBranchId-$_scopeRevision',
    );
    final isOverview = selected.title == 'Dashboard';
    final isAttendance = selected.title == 'Attendance';
    final isStaff = selected.title == 'Staff';
    final isSelfEnrollment = selected.title == 'Self-Enrollment QR';
    final isTrainers = selected.title == 'Trainers';
    final isTrialRequests = selected.title == 'Trial Requests';
    final isMembershipPlans = selected.title == 'Membership Plans';
    final isMemberships = selected.title == 'Memberships';
    final isCustomFees = selected.title == 'Custom Fees';
    final isBilling = selected.title == 'Payments' || selected.title == 'Dues';
    final isCompactWorkspace =
        isAttendance ||
        isStaff ||
        isTrainers ||
        isSelfEnrollment ||
        isTrialRequests ||
        isMembershipPlans ||
        isMemberships ||
        isCustomFees ||
        isBilling;
    final selectedGym = _contextGyms
        .where((gym) => (gym['id'] as num?)?.toInt() == _selectedGymId)
        .firstOrNull;
    final hasAnnouncementsWorkspace =
        user.isGymSideAdmin &&
        destinations.any((destination) => destination.title == 'Announcements');
    final canShowNavigation = _contextReady && _contextError == null;
    final isDockedSidebar =
        canShowNavigation && MediaQuery.sizeOf(context).width >= 1040;
    final sideNavigation = canShowNavigation
        ? _AdminSideNavigationDrawer(
            key: const ValueKey('admin-side-nav'),
            appUser: user,
            destinations: destinations,
            selected: selected,
            navChips: _buildNavSummaryChips(
              user,
              destinations,
              _dashboard,
              selectedGym,
            ),
            isModalDrawer: !isDockedSidebar,
            scopeSummary: user.isGymSideAdmin && _contextGyms.isNotEmpty
                ? '${_activeGymLabel()} · ${_activeBranchLabel()}'
                : null,
            onOpenScopeSettings: user.isGymSideAdmin && _contextGyms.isNotEmpty
                ? _openWorkspaceScopeSheet
                : null,
            onOpenSection: _openDashboardSection,
            onPreferences: _openNotificationPreferences,
            onPrivacyConsents: _openPrivacyConsents,
            onPrivacyRequests: _openPrivacyRequests,
            onRoles: session.hasMultipleRoles
                ? () => context.go('/roles')
                : null,
            onLogout: _confirmAndLogout,
          )
        : null;

    final mainContent = Column(
      children: [
        _AdminFitPageHeader(
          title: isOverview
              ? 'Hi, ${firstNameFromFullName(user.name)}'
              : selected.title,
          subtitle: isOverview
              ? '${_dashboardTitleCase(user.activeRole)} · Ready to run today?'
              : user.isGymSideAdmin && _contextGyms.isNotEmpty
              ? '${_activeGymLabel()} · ${_activeBranchLabel()}'
              : _dashboardTitleCase(user.activeRole),
          icon: selected.icon,
          compact: isCompactWorkspace,
          isOverview: isOverview,
          onOpenDrawer: canShowNavigation && !isDockedSidebar
              ? () => _scaffoldKey.currentState?.openDrawer()
              : null,
          onOpenAnnouncements:
              hasAnnouncementsWorkspace && selected.title != 'Announcements'
              ? () => _openDashboardSection('Announcements')
              : null,
        ),
        Expanded(
          child: Padding(
            padding: isOverview
                ? EdgeInsets.zero
                : isCompactWorkspace
                ? const EdgeInsets.fromLTRB(16, 6, 16, 0)
                : const EdgeInsets.fromLTRB(18, 8, 18, 16),
            child: KeyedSubtree(
              key: scopeKey,
              child: _contextError != null
                  ? Padding(
                      padding: const EdgeInsets.all(18),
                      child: ErrorState(
                        message: _contextError!,
                        onRetry: _refreshActiveWorkspace,
                      ),
                    )
                  : !_contextReady
                  ? const Padding(
                      padding: EdgeInsets.fromLTRB(18, 8, 18, 24),
                      child: _AdminDashboardSkeleton(),
                    )
                  : user.isGymSideAdmin && _selectedGymId == null
                  ? const Padding(
                      padding: EdgeInsets.all(18),
                      child: EmptyState(
                        title: 'No gym access',
                        message:
                            'Ask your gym owner or the platform team to confirm your access, then refresh.',
                        icon: Icons.lock_outline_rounded,
                      ),
                    )
                  : destinations.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(18),
                      child: EmptyState(
                        title: 'No admin workspace available',
                        message:
                            'This account does not have access to any admin sections for the current role.',
                        icon: Icons.lock_outline_rounded,
                      ),
                    )
                  : isBilling
                  ? SafeArea(
                      top: false,
                      left: false,
                      right: false,
                      child: GymBillingWorkspace(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                        initialTab: selected.title == 'Dues'
                            ? BillingWorkspaceTab.dues
                            : BillingWorkspaceTab.payments,
                        canCollectPayment: _canCollectInScope(user),
                        onOpenMemberDetail: _openMemberDetail,
                      ),
                    )
                    : selected.title == 'Salary & Commission'
                    ? CompensationWorkspace(
                        key: scopeKey,
                        appUser: user,
                        repository: _repository,
                      )
                    : isSelfEnrollment
                    ? SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: SelfEnrollmentWorkspace(
                          key: scopeKey,
                          appUser: user,
                          repository: _repository,
                        ),
                      )
                    : isAttendance
                    ? SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: _AttendanceWorkspaceSection(
                          key: scopeKey,
                          appUser: user,
                          repository: _repository,
                          canManageAttendance: _canManageAttendanceInScope(user),
                        ),
                      )
                    : selected.title == 'Staff'
                    ? SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: GymStaffWorkspace(
                          key: scopeKey,
                          appUser: user,
                          repository: _repository,
                        ),
                      )
                    : isTrainers
                    ? SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: GymTrainerWorkspace(
                          key: scopeKey,
                          repository: _repository,
                          canManage: _canManageTrainersInScope(user),
                          onOpenForm: (prefill) => _openTrainerForm(user, prefill),
                        ),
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
                    : isTrialRequests
                    ? SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: GymTrialRequestsWorkspace(
                          key: scopeKey,
                          appUser: user,
                          repository: _repository,
                          onOpenMemberDetail: _openMemberDetail,
                        ),
                      )
                    : isMembershipPlans
                    ? SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: GymMembershipPlansWorkspace(
                          key: scopeKey,
                          appUser: user,
                          repository: _repository,
                        ),
                      )
                    : isMemberships
                    ? SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: GymMembershipsWorkspace(
                          key: scopeKey,
                          appUser: user,
                          repository: _repository,
                          onOpenMemberDetail: _openMemberDetail,
                        ),
                      )
                    : isCustomFees
                    ? SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: GymCustomFeesWorkspace(
                          key: scopeKey,
                          appUser: user,
                          repository: _repository,
                          onOpenMemberDetail: _openMemberDetail,
                        ),
                      )
                    : selected.title == 'Announcements'
                    ? AnnouncementsWorkspace(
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
                    : selected.endpoint == null
                    ? _buildDashboardOrForm(
                        selected,
                        user.activeRole,
                        destinations.map((d) => d.title).toSet(),
                        selectedGym: selectedGym,
                      )
                    : _CollectionSection(
                        key: scopeKey,
                        appUser: user,
                        destination: selected,
                        repository: _repository,
                        onOpenForm: (type, {prefill}) => _showFormSheet(
                          type ?? selected.formType,
                          prefill: prefill,
                          memberWorkflow: selected.title == 'Members',
                        ),
                        onOpenMemberDetail: _openMemberDetail,
                        onContextChanged: _refreshGymContext,
                      ),
            ),
          ),
        ),
      ],
    );

    return AppGradientScaffold(
      scaffoldKey: _scaffoldKey,
      drawer: isDockedSidebar ? null : sideNavigation,
      child: isDockedSidebar && sideNavigation != null
          ? Row(
              children: [
                SizedBox(width: 296, child: sideNavigation),
                Expanded(child: mainContent),
              ],
            )
          : mainContent,
    );
  }

  Map<String, _AdminNavChipInfo> _buildNavSummaryChips(
    AppUser user,
    List<_AdminDestination> destinations,
    Map<String, dynamic> dashboard,
    Map<String, dynamic>? selectedGym,
  ) {
    final navSummary = _recordMap(dashboard['nav_summary']);
    final stats = _recordMap(dashboard['stats']);
    final onboarding = _recordMap(dashboard['onboarding']);
    final branchSnapshots =
        dashboard['branch_snapshots'] as List<dynamic>? ?? const [];
    final gymBranches =
        selectedGym?['branches'] as List<dynamic>? ?? const [];

    int? optInt(Object? raw) {
      if (raw == null) return null;
      if (raw is num) return raw.toInt();
      return int.tryParse(raw.toString().trim());
    }

    String compactRs(double amount) {
      if (amount >= 100000) {
        final scaled = (amount / 100000)
            .toStringAsFixed(1)
            .replaceAll(RegExp(r'\.0$'), '');
        return 'Rs ${scaled}L';
      }
      if (amount >= 1000) {
        final scaled = (amount / 1000)
            .toStringAsFixed(1)
            .replaceAll(RegExp(r'\.0$'), '');
        return 'Rs ${scaled}k';
      }
      return 'Rs ${amount.round()}';
    }

    final isPlatform = user.activeRole == 'platform_admin';
    final totalMembers = optInt(
      isPlatform ? stats['total_members'] : dashboard['total_members'],
    );
    final activeMembers = optInt(
      isPlatform ? stats['active_members'] : dashboard['active_members'],
    );
    final totalTrainers = optInt(
      isPlatform ? stats['total_trainers'] : dashboard['total_trainers'],
    );
    final pendingTrials = optInt(
      isPlatform
          ? stats['total_trial_requests']
          : dashboard['pending_trial_requests'],
    );
    final customFeeCount = optInt(dashboard['custom_fee_members_count']);
    final expiring = optInt(
      dashboard['expiring_memberships'] ?? dashboard['expiring_soon'],
    );
    final todayCheckIns = optInt(
      dashboard['today_check_ins'] ?? dashboard['today_checkins'],
    );
    final inGymNow = optInt(dashboard['members_in_gym_count']);
    final pendingDues = _toDouble(dashboard['pending_dues']);
    final overdueDues = _toDouble(dashboard['overdue_dues']);
    final monthlyCollection = _toDouble(
      dashboard['monthly_collection'] ?? dashboard['revenue'],
    );

    final activeStaff = optInt(navSummary['active_staff']);
    final activeLinks = optInt(navSummary['active_enrollment_links']);
    final activePlans = optInt(navSummary['active_plans']);
    final activeMemberships = optInt(navSummary['active_memberships']);
    final openPayroll = optInt(navSummary['open_payroll_statements']);
    final upcomingEvents = optInt(navSummary['upcoming_events']);
    final activeDietPlans = optInt(navSummary['active_diet_plans']);
    final rewardEvents30d = optInt(navSummary['reward_events_30d']);
    final biometricDevices = optInt(navSummary['biometric_devices']);
    final smartHubs = optInt(navSummary['smart_hubs']);
    final announcementsCount = optInt(navSummary['announcements']);
    final campaignsCount = optInt(navSummary['campaigns']);
    final pendingReminders = optInt(navSummary['pending_reminders']);
    final publicListingStatus = navSummary['public_listing_status']
        ?.toString()
        .trim()
        .toLowerCase();
    final publicListingLive =
        navSummary['public_listing_live'] == true ||
        selectedGym?['public_listing_enabled'] == true;

    final branchCount = _contextBranches.isNotEmpty
        ? _contextBranches.length
        : (branchSnapshots.isNotEmpty
              ? branchSnapshots.length
              : gymBranches.length);
    final onboardingPercent = optInt(
      onboarding['completion_percent'] ?? onboarding['percent'],
    );

    // Platform stats
    final activeGyms = optInt(stats['active_gyms']) ?? optInt(stats['total_gyms']);
    final pendingApprovals = optInt(stats['pending_gym_approvals']);
    final totalUsers = optInt(stats['total_users']);
    final featuredGyms = optInt(stats['featured_gyms']) ?? 0;
    final promotedGyms = optInt(stats['promoted_gyms']) ?? 0;

    final chips = <String, _AdminNavChipInfo>{};
    for (final destination in destinations) {
      final title = destination.title;
      chips[title] = switch (title) {
        'Dashboard' =>
          isPlatform
              ? _AdminNavChipInfo(
                  activeGyms != null ? '$activeGyms live' : 'Pulse',
                  tone: _AdminNavChipTone.primary,
                )
              : _AdminNavChipInfo(
                  activeMembers != null ? '$activeMembers active' : 'Live',
                  tone: _AdminNavChipTone.primary,
                ),
        'Members' =>
          activeMembers != null &&
                  (activeMembers > 0 || (totalMembers ?? 0) == 0)
              ? _AdminNavChipInfo(
                  '$activeMembers active',
                  tone: _AdminNavChipTone.primary,
                )
              : totalMembers != null
              ? _AdminNavChipInfo('$totalMembers total')
              : const _AdminNavChipInfo('Directory'),
        'Trainers' =>
          totalTrainers != null
              ? _AdminNavChipInfo(
                  '$totalTrainers active',
                  tone: totalTrainers > 0
                      ? _AdminNavChipTone.primary
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Coaches'),
        'Staff' =>
          activeStaff != null
              ? _AdminNavChipInfo(
                  '$activeStaff active',
                  tone: activeStaff > 0
                      ? _AdminNavChipTone.primary
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Team'),
        'Trial Requests' =>
          pendingTrials != null && pendingTrials > 0
              ? _AdminNavChipInfo(
                  '$pendingTrials pending',
                  tone: _AdminNavChipTone.warning,
                )
              : pendingTrials != null
              ? const _AdminNavChipInfo('Clear', tone: _AdminNavChipTone.success)
              : const _AdminNavChipInfo('Leads'),
        'Self-Enrollment QR' =>
          activeLinks != null
              ? _AdminNavChipInfo(
                  activeLinks > 0 ? '$activeLinks live' : 'Paused',
                  tone: activeLinks > 0
                      ? _AdminNavChipTone.success
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('QR links'),
        'Membership Plans' =>
          activePlans != null
              ? _AdminNavChipInfo(
                  '$activePlans active',
                  tone: activePlans > 0
                      ? _AdminNavChipTone.primary
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Catalog'),
        'Memberships' =>
          (expiring ?? 0) > 0
              ? _AdminNavChipInfo(
                  '$expiring due',
                  tone: _AdminNavChipTone.warning,
                )
              : activeMemberships != null
              ? _AdminNavChipInfo(
                  '$activeMemberships active',
                  tone: _AdminNavChipTone.primary,
                )
              : const _AdminNavChipInfo('Cycles'),
        'Custom Fees' =>
          customFeeCount != null && customFeeCount > 0
              ? _AdminNavChipInfo(
                  '$customFeeCount active',
                  tone: _AdminNavChipTone.primary,
                )
              : const _AdminNavChipInfo('None'),
        'Payments' =>
          dashboard.isEmpty
              ? const _AdminNavChipInfo('Ledger')
              : _AdminNavChipInfo(
                  compactRs(monthlyCollection),
                  tone: monthlyCollection > 0
                      ? _AdminNavChipTone.success
                      : _AdminNavChipTone.neutral,
                ),
        'Dues' =>
          overdueDues > 0
              ? _AdminNavChipInfo(
                  '${compactRs(overdueDues)} overdue',
                  tone: _AdminNavChipTone.danger,
                )
              : pendingDues > 0
              ? _AdminNavChipInfo(
                  compactRs(pendingDues),
                  tone: _AdminNavChipTone.warning,
                )
              : const _AdminNavChipInfo(
                  'Clear',
                  tone: _AdminNavChipTone.success,
                ),
        'Salary & Commission' =>
          openPayroll != null
              ? _AdminNavChipInfo(
                  openPayroll > 0 ? '$openPayroll open' : 'Settled',
                  tone: openPayroll > 0
                      ? _AdminNavChipTone.warning
                      : _AdminNavChipTone.success,
                )
              : const _AdminNavChipInfo('Payroll'),
        'Attendance' =>
          (inGymNow ?? 0) > 0
              ? _AdminNavChipInfo(
                  '$inGymNow in gym',
                  tone: _AdminNavChipTone.success,
                )
              : todayCheckIns != null
              ? _AdminNavChipInfo(
                  '$todayCheckIns today',
                  tone: todayCheckIns > 0
                      ? _AdminNavChipTone.primary
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Floor'),
        'Events' =>
          upcomingEvents != null
              ? _AdminNavChipInfo(
                  upcomingEvents > 0 ? '$upcomingEvents soon' : 'None',
                  tone: upcomingEvents > 0
                      ? _AdminNavChipTone.primary
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Schedule'),
        'Diet Plans' =>
          activeDietPlans != null
              ? _AdminNavChipInfo(
                  '$activeDietPlans active',
                  tone: activeDietPlans > 0
                      ? _AdminNavChipTone.primary
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Meals'),
        'Rewards' =>
          rewardEvents30d != null
              ? _AdminNavChipInfo(
                  rewardEvents30d > 0 ? '$rewardEvents30d pts' : 'Active',
                  tone: rewardEvents30d > 0
                      ? _AdminNavChipTone.success
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Points'),
        'Biometric Devices' =>
          biometricDevices != null
              ? _AdminNavChipInfo(
                  biometricDevices > 0 ? '$biometricDevices live' : 'None',
                  tone: biometricDevices > 0
                      ? _AdminNavChipTone.success
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Hardware'),
        'Smart Attendance' =>
          smartHubs != null
              ? _AdminNavChipInfo(
                  smartHubs > 0 ? '$smartHubs live' : 'Setup',
                  tone: smartHubs > 0
                      ? _AdminNavChipTone.success
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Hubs'),
        'Branches' => _AdminNavChipInfo(
          branchCount > 0 ? '$branchCount active' : 'Setup',
          tone: branchCount > 0
              ? _AdminNavChipTone.primary
              : _AdminNavChipTone.neutral,
        ),
        'Announcements' =>
          announcementsCount != null
              ? _AdminNavChipInfo('$announcementsCount sent')
              : const _AdminNavChipInfo('Feed'),
        'Communications' =>
          campaignsCount != null
              ? _AdminNavChipInfo('$campaignsCount sent')
              : const _AdminNavChipInfo('Hub'),
        'Scheduled Reminders' =>
          pendingReminders != null
              ? _AdminNavChipInfo(
                  pendingReminders > 0 ? '$pendingReminders queued' : 'Idle',
                  tone: pendingReminders > 0
                      ? _AdminNavChipTone.primary
                      : _AdminNavChipTone.neutral,
                )
              : const _AdminNavChipInfo('Rules'),
        'Gym Profile' =>
          onboardingPercent != null
              ? _AdminNavChipInfo(
                  '$onboardingPercent%',
                  tone: onboardingPercent >= 100
                      ? _AdminNavChipTone.success
                      : _AdminNavChipTone.primary,
                )
              : const _AdminNavChipInfo('Setup'),
        'Public Listing' =>
          publicListingLive || publicListingStatus == 'approved'
              ? const _AdminNavChipInfo(
                  'Live',
                  tone: _AdminNavChipTone.success,
                )
              : publicListingStatus == 'pending'
              ? const _AdminNavChipInfo(
                  'Pending',
                  tone: _AdminNavChipTone.warning,
                )
              : const _AdminNavChipInfo('Draft'),
        'Reports' => const _AdminNavChipInfo(
          'KPIs',
          tone: _AdminNavChipTone.primary,
        ),
        'Settings' => const _AdminNavChipInfo('Config'),
        'Gyms' =>
          (pendingApprovals ?? 0) > 0
              ? _AdminNavChipInfo(
                  '$pendingApprovals pending',
                  tone: _AdminNavChipTone.warning,
                )
              : _AdminNavChipInfo(
                  activeGyms != null ? '$activeGyms live' : 'Network',
                  tone: _AdminNavChipTone.primary,
                ),
        'Users' => _AdminNavChipInfo(
          totalUsers != null ? '$totalUsers total' : 'Accounts',
        ),
        'Facilities' => const _AdminNavChipInfo('Tags'),
        'Listings' => _AdminNavChipInfo(
          (featuredGyms + promotedGyms) > 0
              ? '${featuredGyms + promotedGyms} promo'
              : 'Directory',
        ),
        'Exercises' => const _AdminNavChipInfo('Library'),
        _ => const _AdminNavChipInfo('Info'),
      };
    }
    return chips;
  }

  Widget _buildDashboardOrForm(
    _AdminDestination destination,
    String role,
    Set<String> visibleDestinationTitles, {
    Map<String, dynamic>? selectedGym,
  }) {
    if (destination.title == 'Dashboard') {
      if (_isPermissionError(_error)) {
        return const Padding(
          padding: EdgeInsets.all(18),
          child: EmptyState(
            title: 'Permission denied',
            message:
                'You do not have access to this dashboard workspace for the current admin role.',
            icon: Icons.lock_outline_rounded,
          ),
        );
      }
      return AsyncStateView(
        isLoading: _loading,
        error: _error,
        onRetry: _loadDashboard,
        loadingChild: const Padding(
          padding: EdgeInsets.fromLTRB(18, 8, 18, 86),
          child: _AdminDashboardSkeleton(),
        ),
        child: _DashboardWorkspace(
          appUser: context.read<SessionController>().user!,
          role: role,
          dashboard: _dashboard,
          selectedGym: selectedGym,
          activeBranchLabel: _contextGyms.isNotEmpty
              ? _activeBranchLabel()
              : null,
          onOpenScopeSettings:
              role != 'platform_admin' && _contextGyms.isNotEmpty
              ? _openWorkspaceScopeSheet
              : null,
          visibleDestinationTitles: visibleDestinationTitles,
          onboardingDismissed: _isOnboardingBannerDismissed,
          onDismissOnboarding: _dismissOnboardingBanner,
          onOpenOnboardingSheet: _openOnboardingChecklistSheet,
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

  Future<void> _confirmAndLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'You will be signed out of your admin workspace on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<SessionController>().logout();
    }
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
    final memberId = attendanceRecordId(item['member_id'] ?? item['id']);
    final user = context.read<SessionController>().user;
    if (memberId == null || user == null) return;

    var sheetMutated = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      builder: (_) => _MemberProfileRoute(
        memberId: memberId,
        repository: _repository,
        builder: (detail, reload) => _MemberDetailSheet(
          appUser: user,
          detail: detail,
          repository: _repository,
          onMutated: () => sheetMutated = true,
          onRefresh: reload,
          onOpenForm: (type, {prefill}) async {
            await _showFormSheet(
              type,
              prefill: prefill,
              memberWorkflow: true,
              onSaved: () {
                sheetMutated = true;
                reload();
              },
            );
          },
        ),
      ),
    );
    if (sheetMutated && mounted) {
      setState(() => _scopeRevision++);
      _loadDashboard();
    }
  }

  Future<bool?> _openTrainerForm(
    AppUser user,
    Map<String, dynamic> prefill,
  ) async {
    if (!_canManageTrainersInScope(user)) return false;
    final saved = await showTrainerFormSheet(
      context,
      appUser: user,
      repository: _repository,
      prefill: prefill,
    );
    if (saved == true && mounted) {
      final editing = prefill['id'] != null;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              editing ? 'Trainer updated' : 'Trainer invitation sent',
            ),
          ),
        );
    }
    return saved;
  }

  Future<void> _showFormSheet(
    _AdminFormType? type, {
    Map<String, dynamic>? prefill,
    bool memberWorkflow = false,
    VoidCallback? onSaved,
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
    final taskSheet = memberWorkflow || type == _AdminFormType.branch;
    final saved = type == _AdminFormType.manualAttendance
        ? await showManualCheckInSheet(
            context,
            repository: _repository,
            fallbackGymId: user.gyms.length == 1
                ? attendanceRecordId(user.gyms.first['id'])
                : null,
            prefill: prefill ?? const {},
          )
        : type == _AdminFormType.staff
        ? await showStaffFormSheet(
            context,
            appUser: user,
            repository: _repository,
            prefill: prefill ?? const {},
          )
        : type == _AdminFormType.trainer
        ? await _openTrainerForm(user, prefill ?? const {})
        : type == _AdminFormType.member
        ? await showMemberFormSheet(
            context,
            appUser: user,
            repository: _repository,
            prefill: prefill ?? const {},
          )
        : type == _AdminFormType.plan
        ? await showMembershipPlanFormSheet(
            context,
            appUser: user,
            repository: _repository,
            prefill: prefill ?? const {},
          )
        : type == _AdminFormType.membershipAssign
        ? await showAssignMembershipSheet(
            context,
            appUser: user,
            repository: _repository,
            prefill: prefill ?? const {},
          )
        : type == _AdminFormType.customFee
        ? await showCustomFeeFormSheet(
            context,
            appUser: user,
            repository: _repository,
            prefill: prefill ?? const {},
          )
        : type == _AdminFormType.payment
        ? await showCollectPaymentSheet(
            context,
            appUser: user,
            repository: _repository,
            prefill: prefill ?? const {},
          )
        : await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: taskSheet,
            isDismissible: !taskSheet,
            enableDrag: !taskSheet,
            backgroundColor: taskSheet
                ? Theme.of(context).colorScheme.surface
                : null,
            clipBehavior: taskSheet ? Clip.antiAlias : null,
            builder: (context) => _AdminFormSheet(
              type: type,
              repository: _repository,
              appUser: user,
              userRole: user.activeRole,
              prefill: prefill ?? const {},
              parentContext: this.context,
              memberWorkflow: memberWorkflow,
            ),
          );
    if (saved == true && mounted) {
      if (type == _AdminFormType.manualAttendance) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Manual check-in recorded.')),
        );
      } else if (type == _AdminFormType.plan) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Membership plan saved.')),
        );
      } else if (type == _AdminFormType.member) {
        final editingMember = prefill?['id'] != null;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              editingMember ? 'Member updated' : 'Enrollment invitation sent',
            ),
          ),
        );
      } else if (type == _AdminFormType.customFee) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Custom fee override saved.')),
        );
      } else if (type == _AdminFormType.membershipAssign) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Membership assigned.')),
        );
      } else if (type == _AdminFormType.payment) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payment recorded successfully.')),
        );
      }
      if (onSaved != null) {
        onSaved();
        return;
      }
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
    this.isOverview = false,
    this.compact = false,
    this.onOpenDrawer,
    this.onOpenAnnouncements,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool isOverview;
  final bool compact;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onOpenAnnouncements;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          if (onOpenDrawer != null) ...[
            Tooltip(
              message: 'Open navigation menu',
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const ValueKey('admin-side-nav-trigger'),
                  onTap: onOpenDrawer,
                  borderRadius: BorderRadius.circular(14),
                  child: Ink(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.14),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.08),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.menu_rounded,
                      color: AppColors.textPrimary,
                      size: 21,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ] else if (!isOverview) ...[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.primary.withValues(alpha: 0.12),
                    AppColors.primaryBright.withValues(alpha: 0.06),
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.14),
                ),
              ),
              child: Icon(icon, color: AppColors.primary, size: 21),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (compact ? theme.headlineMedium : theme.headlineSmall)
                      ?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.7,
                        height: 1.04,
                      ),
                ),
                if (!compact) ...[
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onOpenAnnouncements != null) ...[
            const SizedBox(width: 8),
            AdminHeaderActionButton(
              icon: Icons.campaign_outlined,
              tooltip: 'Announcements',
              onTap: onOpenAnnouncements!,
            ),
          ],
        ],
      ),
    );
  }
}

class _AdminWorkspaceScopeSheet extends StatefulWidget {
  const _AdminWorkspaceScopeSheet({
    required this.gyms,
    required this.initialGymId,
    required this.initialBranchId,
    required this.isGymOwner,
    required this.onSave,
  });

  final List<Map<String, dynamic>> gyms;
  final int? initialGymId;
  final int? initialBranchId;
  final bool isGymOwner;
  final void Function(int? gymId, int? branchId) onSave;

  @override
  State<_AdminWorkspaceScopeSheet> createState() =>
      _AdminWorkspaceScopeSheetState();
}

class _AdminWorkspaceScopeSheetState extends State<_AdminWorkspaceScopeSheet> {
  late int? _gymId;
  late int? _branchId;

  List<Map<String, dynamic>> _branchesFor(int? gymId) {
    for (final gym in widget.gyms) {
      if ((gym['id'] as num?)?.toInt() == gymId) {
        return (gym['branches'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();
      }
    }
    return const [];
  }

  @override
  void initState() {
    super.initState();
    _gymId =
        widget.initialGymId ??
        (widget.gyms.isNotEmpty
            ? (widget.gyms.first['id'] as num?)?.toInt()
            : null);
    final branches = _branchesFor(_gymId);
    final canAll = widget.isGymOwner || branches.length > 1;
    _branchId =
        widget.initialBranchId != null &&
            branches.any((b) => (b['id'] as num?)?.toInt() == widget.initialBranchId)
        ? widget.initialBranchId
        : (!canAll && branches.length == 1
              ? (branches.single['id'] as num?)?.toInt()
              : null);
  }

  void _selectGym(int gymId) {
    if (_gymId == gymId) return;
    final branches = _branchesFor(gymId);
    final canAll = widget.isGymOwner || branches.length > 1;
    setState(() {
      _gymId = gymId;
      _branchId = !canAll && branches.length == 1
          ? (branches.single['id'] as num?)?.toInt()
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final branches = _branchesFor(_gymId);
    final canSelectAllBranches = widget.isGymOwner || branches.length > 1;
    final theme = Theme.of(context);
    final gymEntries = widget.gyms.where((gym) => gym['id'] is num).toList();
    final branchEntries = branches
        .where((branch) => branch['id'] is num)
        .toList();
    final totalBranchOptions =
        branchEntries.length + (canSelectAllBranches ? 1 : 0);

    return FractionallySizedBox(
      heightFactor: 0.92,
      child: Material(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Container(
                width: 52,
                height: 5,
                margin: const EdgeInsets.only(top: 10, bottom: 10),
                decoration: BoxDecoration(
                  color: AppColors.strokeStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Workspace Scope',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const AdminSheetCloseButton(
                          tooltip: 'Close workspace scope',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    PremiumCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceSoft,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: AppColors.stroke),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '1',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: AppColors.primaryBright,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Active gym',
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            color: AppColors.textPrimary,
                                            fontWeight: FontWeight.w900,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Primary club workspace in focus',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: AppColors.textSecondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              StatusBadge(
                                label: '${gymEntries.length} items',
                                color: AppColors.primaryBright,
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          for (var i = 0; i < gymEntries.length; i++) ...[
                            _AdminScopeOptionTile(
                              indexLabel: '${i + 1}',
                              title:
                                  gymEntries[i]['name']?.toString() ?? 'Gym',
                              subtitle:
                                  gymEntries[i]['city']
                                          ?.toString()
                                          .trim()
                                          .isNotEmpty ==
                                      true
                                  ? gymEntries[i]['city'].toString().trim()
                                  : 'Gym workspace',
                              selected:
                                  (gymEntries[i]['id'] as num).toInt() ==
                                  _gymId,
                              onTap: () => _selectGym(
                                (gymEntries[i]['id'] as num).toInt(),
                              ),
                            ),
                            if (i < gymEntries.length - 1)
                              const SizedBox(height: 8),
                          ],
                        ],
                      ),
                    ),
                    if (branchEntries.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      PremiumCard(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceSoft,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: AppColors.stroke),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '2',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: AppColors.primaryBright,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Branch scope',
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              color: AppColors.textPrimary,
                                              fontWeight: FontWeight.w900,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'View combined rollup or a single branch',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: AppColors.textSecondary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                StatusBadge(
                                  label: '$totalBranchOptions items',
                                  color: AppColors.primaryBright,
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            if (canSelectAllBranches) ...[
                              _AdminScopeOptionTile(
                                indexLabel: 'ALL',
                                title: 'All branches',
                                subtitle:
                                    'Combined view across ${branchEntries.length} branches',
                                selected: _branchId == null,
                                onTap: () => setState(() => _branchId = null),
                              ),
                              const SizedBox(height: 8),
                            ],
                            for (var j = 0; j < branchEntries.length; j++) ...[
                              _AdminScopeOptionTile(
                                indexLabel: '${j + 1}',
                                title:
                                    branchEntries[j]['name']?.toString() ??
                                    'Branch',
                                subtitle:
                                    branchEntries[j]['city']
                                            ?.toString()
                                            .trim()
                                            .isNotEmpty ==
                                        true
                                    ? branchEntries[j]['city'].toString().trim()
                                    : 'Branch location',
                                selected:
                                    (branchEntries[j]['id'] as num).toInt() ==
                                    _branchId,
                                onTap: () => setState(
                                  () => _branchId =
                                      (branchEntries[j]['id'] as num).toInt(),
                                ),
                              ),
                              if (j < branchEntries.length - 1)
                                const SizedBox(height: 8),
                            ],
                          ],
                        ),
                      ),
                    ],
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.97),
                  border: const Border(top: BorderSide(color: AppColors.stroke)),
                ),
                child: GradientButton(
                  label: 'Save scope',
                  icon: Icons.check_rounded,
                  expanded: true,
                  onPressed: () => widget.onSave(_gymId, _branchId),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminScopeOptionTile extends StatelessWidget {
  const _AdminScopeOptionTile({
    required this.indexLabel,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String indexLabel;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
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
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: selected ? AppColors.primary : AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? AppColors.primary : AppColors.stroke,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                indexLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: selected ? Colors.white : AppColors.primaryBright,
                  fontWeight: FontWeight.w900,
                  fontSize: indexLabel.length > 2 ? 9.5 : 11,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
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
              color: selected ? AppColors.primary : AppColors.strokeStrong,
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminNavGroupSpec {
  const _AdminNavGroupSpec({
    required this.title,
    required this.titles,
  });

  final String title;
  final List<String> titles;
}

enum _AdminNavChipTone { neutral, primary, success, warning, danger }

class _AdminNavChipInfo {
  const _AdminNavChipInfo(this.label, {this.tone = _AdminNavChipTone.neutral});

  final String label;
  final _AdminNavChipTone tone;
}

Map<String, _AdminNavChipInfo> _buildFallbackNavChips(
  AppUser user,
  List<_AdminDestination> destinations,
  Map<String, _AdminNavChipInfo> provided,
) {
  final resolved = <String, _AdminNavChipInfo>{};
  for (final d in destinations) {
    final chip = provided[d.title];
    if (chip != null) {
      resolved[d.title] = chip;
    } else {
      resolved[d.title] = switch (d.title) {
        'Dashboard' => const _AdminNavChipInfo(
          'Live',
          tone: _AdminNavChipTone.primary,
        ),
        'Dues' => const _AdminNavChipInfo(
          'Clear',
          tone: _AdminNavChipTone.success,
        ),
        'Payments' => const _AdminNavChipInfo('Ledger'),
        'Reports' => const _AdminNavChipInfo(
          'KPIs',
          tone: _AdminNavChipTone.primary,
        ),
        'Settings' => const _AdminNavChipInfo('Config'),
        _ => _AdminNavChipInfo(_dashboardTitleCase(user.activeRole)),
      };
    }
  }
  return resolved;
}

class _AdminNavSummaryChip extends StatelessWidget {
  const _AdminNavSummaryChip({
    required this.info,
    this.onGradient = false,
  });

  final _AdminNavChipInfo info;
  final bool onGradient;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, Color border) = onGradient
        ? (
            Colors.white.withValues(alpha: 0.22),
            Colors.white,
            Colors.white.withValues(alpha: 0.34),
          )
        : switch (info.tone) {
            _AdminNavChipTone.primary => (
              AppColors.primary.withValues(alpha: 0.10),
              AppColors.primary,
              AppColors.primary.withValues(alpha: 0.22),
            ),
            _AdminNavChipTone.success => (
              AppColors.success.withValues(alpha: 0.10),
              AppColors.success,
              AppColors.success.withValues(alpha: 0.22),
            ),
            _AdminNavChipTone.warning => (
              AppColors.warning.withValues(alpha: 0.12),
              AppColors.warning,
              AppColors.warning.withValues(alpha: 0.25),
            ),
            _AdminNavChipTone.danger => (
              AppColors.error.withValues(alpha: 0.10),
              AppColors.error,
              AppColors.error.withValues(alpha: 0.22),
            ),
            _AdminNavChipTone.neutral => (
              AppColors.surfaceSoft,
              AppColors.textSecondary,
              AppColors.stroke,
            ),
          };

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 86),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Text(
          info.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: fg,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _AdminSideNavigationDrawer extends StatelessWidget {
  const _AdminSideNavigationDrawer({
    super.key,
    required this.appUser,
    required this.destinations,
    required this.selected,
    required this.onOpenSection,
    required this.onPreferences,
    required this.onLogout,
    this.navChips = const {},
    this.isModalDrawer = true,
    this.scopeSummary,
    this.onOpenScopeSettings,
    this.onPrivacyConsents,
    this.onPrivacyRequests,
    this.onRoles,
  });

  final AppUser appUser;
  final List<_AdminDestination> destinations;
  final _AdminDestination selected;
  final Map<String, _AdminNavChipInfo> navChips;
  final bool isModalDrawer;
  final String? scopeSummary;
  final Future<void> Function()? onOpenScopeSettings;
  final ValueChanged<String> onOpenSection;
  final Future<void> Function() onPreferences;
  final Future<void> Function()? onPrivacyConsents;
  final Future<void> Function()? onPrivacyRequests;
  final VoidCallback? onRoles;
  final Future<void> Function() onLogout;

  static const _groups = <_AdminNavGroupSpec>[
    _AdminNavGroupSpec(
      title: 'People',
      titles: [
        'Members',
        'Trainers',
        'Staff',
        'Trial Requests',
        'Self-Enrollment QR',
      ],
    ),
    _AdminNavGroupSpec(
      title: 'Membership and billing',
      titles: [
        'Membership Plans',
        'Memberships',
        'Custom Fees',
        'Payments',
        'Dues',
        'Salary & Commission',
      ],
    ),
    _AdminNavGroupSpec(
      title: 'Gym operations',
      titles: [
        'Attendance',
        'Events',
        'Diet Plans',
        'Rewards',
        'Biometric Devices',
        'Smart Attendance',
        'Branches',
      ],
    ),
    _AdminNavGroupSpec(
      title: 'Communication',
      titles: [
        'Announcements',
        'Communications',
        'Scheduled Reminders',
      ],
    ),
    _AdminNavGroupSpec(
      title: 'Administration',
      titles: [
        'Gym Profile',
        'Public Listing',
        'Reports',
        'Settings',
      ],
    ),
    _AdminNavGroupSpec(
      title: 'Platform',
      titles: [
        'Gyms',
        'Users',
        'Facilities',
        'Listings',
      ],
    ),
  ];

  void _closeDrawerIfNeeded(BuildContext context) {
    if (isModalDrawer && (Scaffold.maybeOf(context)?.isDrawerOpen ?? false)) {
      Navigator.of(context).pop();
    }
  }

  void _selectSection(BuildContext context, String title) {
    _closeDrawerIfNeeded(context);
    onOpenSection(title);
  }

  void _runDrawerAction(BuildContext context, VoidCallback action) {
    _closeDrawerIfNeeded(context);
    action();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final drawerWidth = (screenWidth * 0.84).clamp(288.0, 332.0);
    final name = appUser.name.trim().isNotEmpty
        ? appUser.name.trim()
        : 'Admin';
    final email = appUser.email.trim().isNotEmpty
        ? appUser.email.trim()
        : 'admin account';
    final roleLabel = _dashboardTitleCase(appUser.activeRole);
    final initials = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();

    final overviewDestination = destinations
        .where((d) => d.title == 'Dashboard')
        .firstOrNull;
    final isOverviewSelected = selected.title == 'Dashboard';
    final navChipMap = _buildFallbackNavChips(appUser, destinations, navChips);

    final visibleGroups = <({String title, List<_AdminDestination> items})>[
      for (final group in _groups)
        (
          title: group.title,
          items: destinations
              .where((d) => group.titles.contains(d.title))
              .toList(),
        ),
    ].where((group) => group.items.isNotEmpty).toList();

    final accountEntries = <({
      IconData icon,
      String title,
      _AdminNavChipInfo chip,
      VoidCallback onTap,
    })>[
      (
        icon: Icons.notifications_active_outlined,
        title: 'Alert preferences',
        chip: const _AdminNavChipInfo('Alerts'),
        onTap: () => _runDrawerAction(context, () => unawaited(onPreferences())),
      ),
      if (onPrivacyConsents != null)
        (
          icon: Icons.tune_rounded,
          title: 'Privacy & consent',
          chip: const _AdminNavChipInfo('Consent'),
          onTap: () => _runDrawerAction(
            context,
            () => unawaited(onPrivacyConsents!()),
          ),
        ),
      if (onPrivacyRequests != null)
        (
          icon: Icons.manage_accounts_outlined,
          title: 'Data & account deletion',
          chip: const _AdminNavChipInfo('Data'),
          onTap: () => _runDrawerAction(
            context,
            () => unawaited(onPrivacyRequests!()),
          ),
        ),
      if (onRoles != null)
        (
          icon: Icons.swap_horiz_rounded,
          title: 'Switch role',
          chip: _AdminNavChipInfo(roleLabel, tone: _AdminNavChipTone.primary),
          onTap: () => _runDrawerAction(context, onRoles!),
        ),
    ];

    final panelContent = DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFF6F8FC),
        borderRadius: isModalDrawer
            ? const BorderRadius.horizontal(right: Radius.circular(28))
            : BorderRadius.zero,
        border: Border(
          right: BorderSide(
            color: AppColors.primary.withValues(alpha: 0.10),
          ),
        ),
        boxShadow: isModalDrawer
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  blurRadius: 36,
                  offset: const Offset(14, 0),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: isModalDrawer
            ? const BorderRadius.horizontal(right: Radius.circular(28))
            : BorderRadius.zero,
        child: Stack(
          children: [
            Positioned(
              top: -64,
              left: -48,
              child: IgnorePointer(
                child: Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        AppColors.primaryBright.withValues(alpha: 0.14),
                        AppColors.primary.withValues(alpha: 0.04),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    AppColors.primaryBright,
                                    AppColors.primary,
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(8),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.24,
                                    ),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.bolt_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'GYM ATLAS ADMIN',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.labelSmall?.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                            if (isModalDrawer)
                              Tooltip(
                                message: 'Close navigation menu',
                                child: Material(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  child: InkWell(
                                    onTap: () => _closeDrawerIfNeeded(context),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      width: 40,
                                      height: 40,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: AppColors.stroke,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.12),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withValues(
                                  alpha: 0.06,
                                ),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 46,
                                      height: 46,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [
                                            AppColors.primaryBright,
                                            AppColors.primary,
                                          ],
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                        ),
                                        borderRadius: BorderRadius.circular(15),
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppColors.primary.withValues(
                                              alpha: 0.22,
                                            ),
                                            blurRadius: 10,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Text(
                                        initials.isEmpty ? 'A' : initials,
                                        style: theme.titleSmall?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme.titleSmall
                                                      ?.copyWith(
                                                        color: AppColors
                                                            .textPrimary,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.primary
                                                      .withValues(alpha: 0.08),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: Text(
                                                  roleLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme.labelSmall
                                                      ?.copyWith(
                                                        color:
                                                            AppColors.primary,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        fontSize: 10,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            email,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.bodySmall?.copyWith(
                                              color: AppColors.textSecondary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (onOpenScopeSettings != null &&
                                  scopeSummary != null) ...[
                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: AppColors.stroke.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                                Material(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.03,
                                  ),
                                  borderRadius: const BorderRadius.vertical(
                                    bottom: Radius.circular(20),
                                  ),
                                  child: InkWell(
                                    onTap: () => _runDrawerAction(
                                      context,
                                      () => unawaited(onOpenScopeSettings!()),
                                    ),
                                    borderRadius: const BorderRadius.vertical(
                                      bottom: Radius.circular(20),
                                    ),
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minHeight: 46,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 9,
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 28,
                                            height: 28,
                                            decoration: BoxDecoration(
                                              color: AppColors.primary
                                                  .withValues(alpha: 0.10),
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                            ),
                                            child: const Icon(
                                              Icons.storefront_rounded,
                                              size: 15,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Text(
                                                  'Active gym & branch',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme.labelSmall
                                                      ?.copyWith(
                                                        color: AppColors
                                                            .textSecondary,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        fontSize: 10.5,
                                                      ),
                                                ),
                                                Text(
                                                  scopeSummary!,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme.bodySmall
                                                      ?.copyWith(
                                                        color: AppColors
                                                            .textPrimary,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              border: Border.all(
                                                color: AppColors.primary
                                                    .withValues(alpha: 0.18),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'Switch',
                                                  style: theme.labelSmall
                                                      ?.copyWith(
                                                        color:
                                                            AppColors.primary,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        fontSize: 10.5,
                                                      ),
                                                ),
                                                const SizedBox(width: 2),
                                                const Icon(
                                                  Icons.unfold_more_rounded,
                                                  size: 14,
                                                  color: AppColors.primary,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      key: const ValueKey('admin-side-nav-scroll'),
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                      children: [
                        if (overviewDestination != null) ...[
                          Semantics(
                            button: true,
                            selected: isOverviewSelected,
                            label: 'Overview',
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () =>
                                    _selectSection(context, 'Dashboard'),
                                borderRadius: BorderRadius.circular(18),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.easeOutCubic,
                                  constraints: const BoxConstraints(
                                    minHeight: 52,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: isOverviewSelected
                                        ? const LinearGradient(
                                            colors: [
                                              AppColors.primaryBright,
                                              AppColors.primary,
                                            ],
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                          )
                                        : null,
                                    color: isOverviewSelected
                                        ? null
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: isOverviewSelected
                                          ? AppColors.primary
                                          : AppColors.stroke.withValues(
                                              alpha: 0.85,
                                            ),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppColors.primary.withValues(
                                          alpha: isOverviewSelected
                                              ? 0.24
                                              : 0.04,
                                        ),
                                        blurRadius: isOverviewSelected
                                            ? 16
                                            : 10,
                                        offset: const Offset(0, 5),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 34,
                                        height: 34,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: isOverviewSelected
                                              ? Colors.white.withValues(
                                                  alpha: 0.18,
                                                )
                                              : AppColors.primary.withValues(
                                                  alpha: 0.08,
                                                ),
                                          borderRadius: BorderRadius.circular(
                                            11,
                                          ),
                                        ),
                                        child: Icon(
                                          overviewDestination.icon,
                                          size: 18,
                                          color: isOverviewSelected
                                              ? Colors.white
                                              : AppColors.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          'Overview',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.bodyMedium?.copyWith(
                                            color: isOverviewSelected
                                                ? Colors.white
                                                : AppColors.textPrimary,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if (navChipMap['Dashboard'] != null) ...[
                                        const SizedBox(width: 8),
                                        _AdminNavSummaryChip(
                                          info: navChipMap['Dashboard']!,
                                          onGradient: isOverviewSelected,
                                        ),
                                      ],
                                      const SizedBox(width: 8),
                                      Icon(
                                        isOverviewSelected
                                            ? Icons.circle
                                            : Icons.chevron_right_rounded,
                                        size: isOverviewSelected ? 8 : 18,
                                        color: isOverviewSelected
                                            ? Colors.white
                                            : AppColors.textMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        for (var i = 0; i < visibleGroups.length; i++) ...[
                          if (i > 0) const SizedBox(height: 16),
                          _AdminSideNavSectionLabel(
                            title: visibleGroups[i].title,
                          ),
                          const SizedBox(height: 6),
                          _AdminSideNavCardGroup(
                            children: [
                              for (
                                var j = 0;
                                j < visibleGroups[i].items.length;
                                j++
                              )
                                _AdminSideNavTile(
                                  icon: visibleGroups[i].items[j].icon,
                                  title: visibleGroups[i].items[j].title,
                                  chip: navChipMap[visibleGroups[i].items[j].title],
                                  active:
                                      visibleGroups[i].items[j].title ==
                                      selected.title,
                                  showDivider:
                                      j < visibleGroups[i].items.length - 1,
                                  onTap: () => _selectSection(
                                    context,
                                    visibleGroups[i].items[j].title,
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),
                        const _AdminSideNavSectionLabel(
                          title: 'Account & Privacy',
                        ),
                        const SizedBox(height: 6),
                        _AdminSideNavCardGroup(
                          children: [
                            for (var k = 0; k < accountEntries.length; k++)
                              _AdminSideNavTile(
                                icon: accountEntries[k].icon,
                                title: accountEntries[k].title,
                                chip: accountEntries[k].chip,
                                active: false,
                                showDivider: k < accountEntries.length - 1,
                                onTap: accountEntries[k].onTap,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        top: BorderSide(
                          color: AppColors.stroke.withValues(alpha: 0.8),
                        ),
                      ),
                    ),
                    child: Material(
                      color: const Color(0xFFF6F8FC),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        onTap: () => _runDrawerAction(
                          context,
                          () => unawaited(onLogout()),
                        ),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.stroke),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.logout_rounded,
                                size: 18,
                                color: AppColors.textPrimary,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Logout',
                                style: theme.bodyMedium?.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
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

    if (!isModalDrawer) {
      return Material(color: Colors.transparent, child: panelContent);
    }

    return Drawer(
      width: drawerWidth,
      elevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
      ),
      child: panelContent,
    );
  }
}

class _AdminSideNavCardGroup extends StatelessWidget {
  const _AdminSideNavCardGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.8)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _AdminSideNavSectionLabel extends StatelessWidget {
  const _AdminSideNavSectionLabel({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.25,
        ),
      ),
    );
  }
}

class _AdminSideNavTile extends StatelessWidget {
  const _AdminSideNavTile({
    required this.icon,
    required this.title,
    required this.active,
    required this.onTap,
    this.chip,
    this.showDivider = false,
  });

  final IconData icon;
  final String title;
  final _AdminNavChipInfo? chip;
  final bool active;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          selected: active,
          label: title,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(14),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                constraints: const BoxConstraints(minHeight: 46),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.primary.withValues(alpha: 0.09)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: active
                            ? const LinearGradient(
                                colors: [
                                  AppColors.primaryBright,
                                  AppColors.primary,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              )
                            : null,
                        color: active
                            ? null
                            : AppColors.primary.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        icon,
                        size: 17,
                        color: active ? Colors.white : AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyMedium?.copyWith(
                          color: active
                              ? AppColors.primary
                              : AppColors.textPrimary,
                          fontWeight: active
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (chip != null) ...[
                      const SizedBox(width: 8),
                      _AdminNavSummaryChip(info: chip!),
                    ],
                    const SizedBox(width: 6),
                    if (active)
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      )
                    else
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: AppColors.textMuted.withValues(alpha: 0.65),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (showDivider)
          Padding(
            padding: const EdgeInsets.only(left: 56, right: 10),
            child: Divider(
              height: 1,
              thickness: 1,
              color: AppColors.stroke.withValues(alpha: 0.55),
            ),
          ),
      ],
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
  Timer? _rosterSearchDebounce;
  int _rosterRequest = 0;
  int? _rosterTotal;
  bool _memberOptionsError = false;
  bool _memberFilterLoading = false;
  List<Map<String, dynamic>> _memberBranches = const [];
  List<Map<String, dynamic>> _memberPlans = const [];
  List<Map<String, dynamic>> _memberTrainers = const [];
  int? _selectedMemberBranchId;
  int? _selectedMemberPlanId;
  int? _selectedMemberTrainerId;
  bool _exportMembersBusy = false;
  int? _activeBranchCount;
  int? _inactiveBranchCount;
  int _branchSummaryRequest = 0;

  bool get _canManageBranches =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.activeRole == 'platform_admin';

  bool get _canManagePlans =>
      _hasAnyAdminPermission(widget.appUser, const ['membership_plan.manage']);

  bool get _canManageMembers => _hasAnyAdminPermission(
    widget.appUser,
    const ['member.manage', 'manage_members'],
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
      final stamp = DateFormat('yyyy-MM-dd').format(indiaNow());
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
    if (widget.destination.title == 'Branches') _loadBranchSummary();
    _load();
  }

  @override
  void dispose() {
    _rosterSearchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMemberFilterOptions() async {
    setState(() {
      _memberFilterLoading = true;
      _memberOptionsError = false;
    });
    Future<List<Map<String, dynamic>>> load(String path) async {
      try {
        return (await widget.repository.fetchCollection(
          path,
          perPage: 100,
        )).items;
      } catch (_) {
        _memberOptionsError = true;
        return [];
      }
    }

    final results = await Future.wait([
      load('/gym/branches'),
      load('/gym/membership-plans'),
      load('/gym/trainers'),
    ]);
    if (!mounted) return;
    setState(() {
      _memberBranches = results[0];
      _memberPlans = results[1];
      _memberTrainers = results[2];
      _memberFilterLoading = false;
    });
  }

  Future<void> _load({bool reset = false}) async {
    if (const {'Members', 'Branches'}.contains(widget.destination.title)) {
      return _loadRoster(reset: reset || _rosterTotal == null);
    }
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
    final id = attendanceRecordId(item['id']);
    if (id == null) return;
    final saved = await showMemberTrainerSheet(
      context,
      repository: widget.repository,
      memberId: id,
      member: item,
      profile: _recordMap(item['member_profile']),
    );
    if (saved && mounted) await _load(reset: true);
  }

  void _scheduleRosterSearch() {
    _rosterSearchDebounce?.cancel();
    setState(() {
      ++_rosterRequest;
      _state.loading = true;
      _state.error = null;
      _state.items = [];
      _state.page = 1;
      _state.lastPage = 1;
      _rosterTotal = null;
    });
    _rosterSearchDebounce = Timer(
      const Duration(milliseconds: 300),
      () => _load(reset: true),
    );
  }

  Future<void> _loadRoster({required bool reset}) async {
    _rosterSearchDebounce?.cancel();
    if (!reset && (_state.loading || !_state.hasMore)) return;
    final request = ++_rosterRequest;
    final page = reset ? 1 : _state.page + 1;
    setState(() {
      _state.loading = true;
      _state.error = null;
      if (reset) {
        _state.page = 1;
        _state.lastPage = 1;
        _state.items = [];
        _rosterTotal = null;
      }
    });

    try {
      final response = await widget.repository.fetchCollection(
        widget.destination.endpoint!,
        page: page,
        queryParameters: _queryParameters(),
      );
      if (!mounted || request != _rosterRequest) return;
      setState(() {
        _state.items = reset
            ? response.items
            : [..._state.items, ...response.items];
        _state.page = response.currentPage;
        _state.lastPage = response.lastPage;
        _rosterTotal = response.total;
      });
    } catch (error) {
      if (mounted && request == _rosterRequest) {
        setState(() => _state.error = userFacingError(error));
      }
    } finally {
      if (mounted && request == _rosterRequest) {
        setState(() => _state.loading = false);
      }
    }
  }

  bool get _hasFollowUpFilter =>
      !{null, 'members_active', 'members_expired'}.contains(_quickFilter);

  bool get _hasMemberFilters =>
      _selectedMemberBranchId != null ||
      _selectedMemberTrainerId != null ||
      _selectedMemberPlanId != null ||
      _hasFollowUpFilter;

  Future<void> _openMemberFilters() async {
    var branch = _selectedMemberBranchId;
    var trainer = _selectedMemberTrainerId;
    var plan = _selectedMemberPlanId;
    var status = _quickFilter;
    final scopedBranch = widget.repository.activeBranchId;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => FitModalSurface(
        title: 'Member filters',
        icon: Icons.tune_rounded,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: status ?? '',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Status or follow-up',
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('All members')),
                  for (final option in _filterOptions())
                    DropdownMenuItem(
                      value: option.key,
                      child: Text(option.label),
                    ),
                ],
                onChanged: (value) => status = value == '' ? null : value,
              ),
              const SizedBox(height: 16),
              _memberFilterField(
                'Branch',
                'All branches',
                _memberBranches,
                scopedBranch ?? branch,
                scopedBranch == null ? (value) => branch = value : null,
              ),
              const SizedBox(height: 16),
              _memberFilterField(
                'Trainer',
                'All trainers',
                _memberTrainers,
                trainer,
                (value) => trainer = value,
              ),
              const SizedBox(height: 16),
              _memberFilterField(
                'Plan',
                'All plans',
                _memberPlans,
                plan,
                (value) => plan = value,
              ),
              if (_memberOptionsError) ...[
                const SizedBox(height: 12),
                const Text('Some filter options could not be loaded.'),
                TextButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    await _loadMemberFilterOptions();
                    if (mounted) await _openMemberFilters();
                  },
                  child: const Text('Retry loading options'),
                ),
              ],
              const SizedBox(height: 20),
              const Divider(height: 1, color: AppColors.stroke),
              const SizedBox(height: 12),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 12,
                overflowSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Clear filters'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Apply filters'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || applied == null) return;
    setState(() {
      _selectedMemberBranchId = applied ? branch : null;
      _selectedMemberTrainerId = applied ? trainer : null;
      _selectedMemberPlanId = applied ? plan : null;
      _quickFilter = applied ? status : null;
    });
    await _load(reset: true);
  }

  Widget _memberFilterField(
    String label,
    String all,
    List<Map<String, dynamic>> records,
    int? selected,
    ValueChanged<int?>? onChanged,
  ) {
    final options = <int, String>{
      for (final record in records)
        if (attendanceRecordId(record['id']) case final id?)
          id: record['name']?.toString() ?? '$label #$id',
    };
    if (selected != null) {
      options.putIfAbsent(selected, () => '$label #$selected');
    }
    return DropdownButtonFormField<int>(
      initialValue: selected ?? 0,
      decoration: InputDecoration(labelText: label),
      isExpanded: true,
      items: [
        DropdownMenuItem(value: 0, child: Text(all)),
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged == null
          ? null
          : (value) => onChanged(value == 0 ? null : value),
    );
  }

  AtlasPillTab _rosterTab(String title, IconData icon, String? filter) =>
      AtlasPillTab(
        label: title,
        icon: icon,
        active: _quickFilter == filter,
        onTap: () {
          if (_quickFilter == filter) return;
          setState(() => _quickFilter = filter);
          _load(reset: true);
        },
        activeColor: AppColors.primary,
        activeBorderColor: AppColors.primaryBright,
        inactiveColor: AppColors.textSecondary,
        compact: true,
      );

  Widget _buildMemberWorkspace(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final count = _rosterTotal;
    final filtered =
        _quickFilter != null ||
        _hasMemberFilters ||
        _searchController.text.trim().isNotEmpty;
    final selectedFollowUp = _hasFollowUpFilter
        ? _filterOptions()
              .where((option) => option.key == _quickFilter)
              .firstOrNull
        : null;
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          labelText: 'Search members',
                          hintText: 'Name, email, or phone',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _searchController.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear member search',
                                  onPressed: () {
                                    _searchController.clear();
                                    _load(reset: true);
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                        onChanged: (_) => _scheduleRosterSearch(),
                        onSubmitted: (_) => _load(reset: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_memberFilterLoading)
                      const SizedBox.square(
                        dimension: 46,
                        child: Center(
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              semanticsLabel: 'Loading member filters',
                            ),
                          ),
                        ),
                      )
                    else
                      AdminHeaderActionButton(
                        icon: _hasMemberFilters
                            ? Icons.filter_alt_rounded
                            : Icons.tune_rounded,
                        tooltip: _hasMemberFilters
                            ? 'Member filters applied'
                            : 'Member filters',
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          _openMemberFilters();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                AtlasPillTabBar(
                  surface: AppColors.surfaceOverlay,
                  borderColor: AppColors.stroke,
                  expand: true,
                  children: [
                    _rosterTab('All', Icons.groups_outlined, null),
                    _rosterTab(
                      'Active',
                      Icons.check_circle_outline_rounded,
                      'members_active',
                    ),
                    _rosterTab(
                      'Expired',
                      Icons.event_busy_outlined,
                      'members_expired',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (_canManageMembers)
                      Expanded(
                        child: GradientButton(
                          label: 'Add member',
                          expanded: true,
                          icon: Icons.person_add_alt_1_rounded,
                          onPressed: () =>
                              widget.onOpenForm(widget.destination.formType),
                        ),
                      ),
                    if (_canManageMembers) const SizedBox(width: 8),
                    PopupMenuButton<bool>(
                      tooltip: 'Member CSV actions',
                      icon: const Icon(Icons.more_horiz_rounded),
                      enabled: !_exportMembersBusy,
                      onSelected: (import) {
                        if (import) {
                          _importMembersCsv();
                        } else {
                          _exportMembersCsv();
                        }
                      },
                      itemBuilder: (_) => [
                        if (_canManageMembers)
                          const PopupMenuItem(
                            value: true,
                            child: Text('Import CSV'),
                          ),
                        const PopupMenuItem(
                          value: false,
                          child: Text('Export CSV'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text('Member roster', style: theme.titleLarge),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          '$count ${count == 1 ? 'member' : 'members'}',
                          textAlign: TextAlign.end,
                          style: theme.bodySmall,
                        ),
                      ),
                    ],
                  ],
                ),
                if (selectedFollowUp != null) ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: StatusBadge(
                      label: selectedFollowUp.label,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
          if (_state.loading && _state.items.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingState(label: 'Loading members…'),
            )
          else if (_state.loading)
            const SliverToBoxAdapter(child: LinearProgressIndicator()),
          if (_state.error case final error?)
            SliverToBoxAdapter(
              child: _isPermissionError(error)
                  ? const EmptyState(
                      title: 'Permission denied',
                      message:
                          'Your role does not have access to this member roster.',
                      icon: Icons.lock_outline_rounded,
                    )
                  : ErrorState(
                      message: error,
                      onRetry: () => _load(reset: _state.items.isEmpty),
                    ),
            )
          else if (_state.items.isEmpty && !_state.loading)
            SliverToBoxAdapter(
              child: EmptyState(
                title: filtered ? 'No matching members' : 'No members yet',
                message: filtered
                    ? 'Try another search or adjust the filters.'
                    : 'New members will appear here.',
                icon: Icons.groups_outlined,
              ),
            ),
          SliverList.builder(
            itemCount: _state.items.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildCollectionRecord(_state.items[index], index),
            ),
          ),
          if (_state.hasMore && !_state.loading && _state.error == null)
            SliverToBoxAdapter(
              child: Center(
                child: OutlinedButton(
                  onPressed: _load,
                  child: const Text('Load more members'),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }

  Future<void> _loadBranchSummary() async {
    final request = ++_branchSummaryRequest;
    Future<int> count(String status) async {
      final result = await widget.repository.fetchCollection(
        widget.destination.endpoint!,
        perPage: 1,
        queryParameters: {'status': status},
      );
      return result.total;
    }

    try {
      final totals = await Future.wait([count('active'), count('inactive')]);
      if (!mounted || request != _branchSummaryRequest) return;
      setState(() {
        _activeBranchCount = totals[0];
        _inactiveBranchCount = totals[1];
      });
    } catch (_) {
      if (!mounted || request != _branchSummaryRequest) return;
      setState(() {
        _activeBranchCount = null;
        _inactiveBranchCount = null;
      });
    }
  }

  Future<void> _refreshBranches() async {
    await Future.wait([_loadBranchSummary(), _load(reset: true)]);
  }

  Widget _buildBranchesWorkspace(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final filtered =
        _quickFilter != null || _searchController.text.trim().isNotEmpty;
    return RefreshIndicator(
      onRefresh: _refreshBranches,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Column(
                  children: [
                    TeamRosterSummary(metrics: {
                      'Total branches': _activeBranchCount == null ||
                              _inactiveBranchCount == null
                          ? null
                          : _activeBranchCount! + _inactiveBranchCount!,
                      'Active': _activeBranchCount,
                      'Inactive': _inactiveBranchCount,
                    }),
                    const Divider(height: 1, color: AppColors.stroke),
                  ],
                ),
                if (_canManageBranches)
                  GradientButton(
                    label: 'Add branch',
                    icon: Icons.add_business_outlined,
                    expanded: true,
                    onPressed: () => widget.onOpenForm(_AdminFormType.branch),
                  ),
                AtlasPillTabBar(
                  surface: AppColors.surfaceOverlay,
                  borderColor: AppColors.stroke,
                  expand: true,
                  children: [
                    _rosterTab('All', Icons.location_city_outlined, null),
                    _rosterTab(
                      'Active',
                      Icons.check_circle_outline_rounded,
                      'branches_active',
                    ),
                    _rosterTab(
                      'Inactive',
                      Icons.pause_circle_outline_rounded,
                      'branches_inactive',
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(child: Text('Locations', style: theme.titleLarge)),
                    if (_rosterTotal case final count?)
                      Expanded(
                        child: Text(
                          '$count ${count == 1 ? 'branch' : 'branches'}',
                          style: theme.bodySmall,
                          textAlign: TextAlign.end,
                        ),
                      ),
                  ],
                ),
                TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search name, city, or pincode',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear branch search',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _searchController.clear();
                              _load(reset: true);
                            },
                          ),
                  ),
                  onChanged: (_) => _scheduleRosterSearch(),
                  onSubmitted: (_) => _load(reset: true),
                ),
                const SizedBox(height: 0),
              ],
            ),
          ),
          if (_state.loading)
            SliverToBoxAdapter(
              child: _state.items.isEmpty
                  ? const LoadingState(label: 'Loading branches…')
                  : const LinearProgressIndicator(),
            ),
          if (_state.error case final error?)
            SliverToBoxAdapter(
              child: ErrorState(
                message: error,
                onRetry: _state.items.isEmpty ? _refreshBranches : _load,
              ),
            )
          else if (_state.items.isEmpty && !_state.loading)
            SliverToBoxAdapter(
              child: EmptyState(
                title: filtered ? 'No matching branches' : 'No branches yet',
                message: filtered
                    ? 'Try another search or status.'
                    : _canManageBranches
                    ? 'Add a branch to manage a gym location.'
                    : 'Branches available to you will appear here.',
                icon: Icons.location_city_outlined,
              ),
            ),
          SliverList.builder(
            itemCount: _state.items.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildCollectionRecord(_state.items[index], index),
            ),
          ),
          if (_state.hasMore && !_state.loading && _state.error == null)
            SliverToBoxAdapter(
              child: Center(
                child: OutlinedButton(
                  onPressed: _load,
                  child: const Text('Load more branches'),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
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
    final now = indiaNow();
    final initial = tryParseIndiaDate(controller.text.trim()) ?? now;
    final picked = await showDatePicker(
      currentDate: indiaToday(),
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
      text: DateFormat('yyyy-MM-dd').format(indiaNow()),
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
    final branchId = attendanceRecordId(item['id']);
    if (branchId == null) {
      return;
    }

    var detail = widget.repository.fetchBranchDetail(branchId);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => FutureBuilder<Map<String, dynamic>>(
          future: detail,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const MemberTaskSheet(
                title: 'Branch details',
                sections: [LoadingState(label: 'Loading branch details…')],
              );
            }
            if (snapshot.hasError) {
              return MemberTaskSheet(
                title: 'Branch details',
                sections: [
                  ErrorState(
                    message: userFacingError(snapshot.error!),
                    onRetry: () => setSheetState(() {
                      detail = widget.repository.fetchBranchDetail(branchId);
                    }),
                  ),
                ],
              );
            }

            final branch = snapshot.data ?? item;
            return _GymBranchDetailSheet(
              branch: branch,
              repository: widget.repository,
              canEdit: _canManageBranches,
              onBranchUpdated: (_) async {
                await widget.onContextChanged?.call();
                if (mounted) {
                  await _load(reset: true);
                }
              },
              onEdit: _canManageBranches
                  ? (updatedBranch) async {
                      Navigator.of(context).pop();
                      await widget.onOpenForm(
                        _AdminFormType.branch,
                        prefill: updatedBranch,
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
      ),
    );
  }

  Future<void> _toggleBranchStatus(Map<String, dynamic> item) async {
    final branchId = attendanceRecordId(item['id']);
    if (branchId == null) {
      return;
    }

    final isActive = _branchIsActive(item);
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
      await _refreshBranches();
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
    final branchId = attendanceRecordId(item['id']);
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
      await _refreshBranches();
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
    if (widget.destination.title == 'Members') {
      return SafeArea(top: false, child: _buildMemberWorkspace(context));
    }
    if (widget.destination.title == 'Branches') {
      return SafeArea(top: false, child: _buildBranchesWorkspace(context));
    }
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

                        return _buildCollectionRecord(_state.items[index], index);
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildCollectionRecord(Map<String, dynamic> item, int index) {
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

    final profile = _recordMap(item['member_profile']);
    String? optionName(List<Map<String, dynamic>> options, Object? rawId) {
      final id = attendanceRecordId(rawId);
      if (id == null) return null;
      return options
          .where((item) => attendanceRecordId(item['id']) == id)
          .firstOrNull?['name']
          ?.toString();
    }

    final isRoster = widget.destination.title == 'Members';
    final rosterMember = <String, dynamic>{
      if (isRoster) 'roster_member': item,
    };

    return RevealOnBuild(
      delay: Duration(milliseconds: 40 * (index % 8)),
      child: _CollectionRecordCard(
        appUser: widget.appUser,
        activeGymId: widget.repository.activeGymId,
        destinationTitle: widget.destination.title,
        item: item,
        title: title,
        subtitle: subtitle,
        memberBranchName: optionName(_memberBranches, profile['branch_id']),
        memberTrainerName: optionName(
          _memberTrainers,
          profile['assigned_trainer_user_id'],
        ),
        onOpenMemberDetail: () => widget.onOpenMemberDetail(item),
        onCollectPayment: () => widget.onOpenForm(
          _AdminFormType.payment,
          prefill: isMembershipItem
              ? {
                  'member_id':
                      (item['member_id'] as num?)?.toInt() ??
                      (_recordMap(item['member'])['id'] as num?)?.toInt(),
                  'member_membership_id': (item['id'] as num?)?.toInt(),
                }
              : {
                  ...rosterMember,
                  'member_id': attendanceRecordId(item['id']),
                  'member_membership_id':
                      (item['current_membership_id'] as num?)?.toInt() ??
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
                      (item['member_id'] as num?)?.toInt() ??
                      (_recordMap(item['member'])['id'] as num?)?.toInt(),
                  'member_membership_id': (item['id'] as num?)?.toInt(),
                }
              : {
                  ...rosterMember,
                  'member_id': attendanceRecordId(item['id']),
                  'member_membership_id':
                      (item['current_membership_id'] as num?)?.toInt() ??
                      (_recordMap(
                                item['member_profile'],
                              )['current_membership_id']
                              as num?)
                          ?.toInt(),
                },
        ),
        onMarkAttendance: () {
          final memberProfile = _recordMap(item['member_profile']);
          widget.onOpenForm(
            _AdminFormType.manualAttendance,
            prefill: {
              'gym_id':
                  (memberProfile['gym_id'] as num?)?.toInt() ??
                  (item['gym_id'] as num?)?.toInt() ??
                  widget.repository.activeGymId,
              'branch_id':
                  (memberProfile['branch_id'] as num?)?.toInt() ??
                  (item['branch_id'] as num?)?.toInt() ??
                  widget.repository.activeBranchId ??
                  _selectedMemberBranchId,
              ...rosterMember,
                  'member_id': attendanceRecordId(item['id']),
              'notes': 'Front-desk manual check-in',
            },
          );
        },
        onAssignTrainer: () => _showAssignTrainerSheet(item),
        onRenewMembership: () => widget.onOpenForm(
          _AdminFormType.membershipAssign,
          prefill: {
            ...rosterMember,
            'member_id': attendanceRecordId(item['id']),
            if (isRoster)
              'branch_id': attendanceRecordId(profile['branch_id'] ?? item['branch_id']),
          },
        ),
        onSendReminder: () {
          final memberProfile = _recordMap(item['member_profile']);
          widget.onOpenForm(
            _AdminFormType.announcement,
            prefill: {
              ...rosterMember,
              'audience_type': 'selected_members',
              'gym_id':
                  (memberProfile['gym_id'] as num?)?.toInt() ??
                  (item['gym_id'] as num?)?.toInt() ??
                  widget.repository.activeGymId,
              'branch_id':
                  (memberProfile['branch_id'] as num?)?.toInt() ??
                  (item['branch_id'] as num?)?.toInt() ??
                  widget.repository.activeBranchId,
              'member_ids': attendanceRecordId(item['id'])?.toString() ?? '',
              'title': 'Friendly reminder',
            },
          );
        },
        onPlatformApprove: () => _updatePlatformGym(item, 'approve'),
        onPlatformReject: () => _updatePlatformGym(item, 'reject'),
        onPlatformVerify: () => _updatePlatformGym(item, 'verify'),
        onPlatformFeature: () => _updatePlatformGym(item, 'feature'),
        onPlatformPromote: () => _updatePlatformGym(item, 'promote'),
        onPlatformDeactivate: () => _updatePlatformGym(
          item,
          item['is_active'] == true ? 'deactivate' : 'activate',
        ),
        onPlatformViewDetails: () => _showPlatformGymDetail(item),
        onPlatformUserViewDetails: () => _showPlatformUserDetail(item),
        onPlatformUserToggle: () => _updatePlatformUser(item),
        onPlatformGymOwnerViewDetails: () => _showPlatformGymOwnerDetail(item),
        onPlatformGymOwnerToggle: () => _updatePlatformGymOwner(item),
        onPlatformFacilityViewDetails: () => _showPlatformFacilityDetail(item),
        onPlatformFacilityToggle: () => _togglePlatformFacilityStatus(item),
        onPlatformFacilityDelete: () => _deletePlatformFacility(item),
        onPlatformFacilityEdit: () =>
            widget.onOpenForm(_AdminFormType.platformFacility, prefill: item),
        onStaffViewDetails: () => _showStaffDetail(item),
        onStaffToggle: _canManageStaff ? () => _toggleStaffStatus(item) : null,
        onStaffDelete: _canManageStaff ? () => _deleteStaff(item) : null,
        onStaffEdit: _canManageStaff
            ? () => widget.onOpenForm(_AdminFormType.staff, prefill: item)
            : null,
        onBranchViewDetails: () => _showBranchDetail(item),
        onBranchToggle: _canManageBranches
            ? () => _toggleBranchStatus(item)
            : null,
        onBranchDelete: _canManageBranches ? () => _deleteBranch(item) : null,
        onBranchEdit: _canManageBranches
            ? () => widget.onOpenForm(_AdminFormType.branch, prefill: item)
            : null,
        onMembershipPlanViewDetails: () => _showMembershipPlanDetail(item),
        onMembershipPlanToggle: _canManagePlans
            ? () => _toggleMembershipPlanStatus(item)
            : null,
        onMembershipViewDetails: () => _showMembershipDetail(item),
        onTap: widget.destination.title == 'Members'
            ? () => widget.onOpenMemberDetail(item)
            : widget.destination.title == 'Custom Fees'
            ? () => widget.onOpenForm(
                _AdminFormType.customFee,
                prefill: {
                  'member_id': (item['member_id'] as num?)?.toInt(),
                  'member_membership_id': (item['id'] as num?)?.toInt(),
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
  }

  Map<String, dynamic>? _queryParameters() {
    final params = <String, dynamic>{};
    final search = _searchController.text.trim();
    if (search.isNotEmpty) {
      params['search'] = search;
      if (!const {'Members', 'Branches'}.contains(widget.destination.title)) {
        params['member_search'] = search;
      }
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
    this.memberWorkflow = false,
  });

  final _AdminFormType type;
  final AdminRepository repository;
  final AppUser appUser;
  final String userRole;
  final Map<String, dynamic> prefill;
  final BuildContext parentContext;
  final bool memberWorkflow;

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
  bool _branchOptionsFailed = false;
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
  String _staffUserMode = 'new';
  String _trainerUserMode = 'new';
  String? _trainerOptionsError;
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
    'view_reports': 'View Reports',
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

  Map<String, dynamic> get _rosterMember =>
      _recordMap(widget.prefill['roster_member']);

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
    if (widget.type == _AdminFormType.payment) {
      _seedPaymentState();
      _loadPaymentOptions();
    }
    if (widget.type == _AdminFormType.announcement) {
      _seedAnnouncementState();
      if (_rosterMember.isEmpty) _loadAnnouncementOptions();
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

  Future<void> _searchEligibleUsers(String targetType) async {
    if (targetType == 'trainer' && _eligibleLookupBusy) return;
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
      if (targetType == 'trainer') {
        _eligibleUsers = const [];
        _selectedEligibleUser = null;
        controllerFor('existing_user_id').clear();
      }
    });
    try {
      final users = await widget.repository.searchEligibleUsers(
        targetType: targetType,
        query: query,
      );
      if (!mounted ||
          (targetType == 'trainer' &&
              controllerFor('eligible_lookup_query').text.trim() != query)) {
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
                onChanged: targetType == 'trainer'
                    ? (_) {
                        if (_selectedEligibleUser == null &&
                            _eligibleLookupError == null) {
                          return;
                        }
                        setState(() {
                          _selectedEligibleUser = null;
                          _eligibleUsers = const [];
                          _eligibleLookupError = null;
                          controllerFor('existing_user_id').clear();
                        });
                      }
                    : null,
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
              final contact = candidate['email']?.toString().isNotEmpty == true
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
              roleLabel == 'trainer'
                  ? (_trainerUserMode == 'existing'
                        ? 'This trainer will receive an approval request in the trainer app.'
                        : 'This trainer will receive an email and join the roster after accepting.')
                  : 'Gym Atlas automatically sends an approval invitation email and in-app invite so this $roleLabel can confirm and activate access.',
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
    setState(() {
      _optionsLoading = true;
      _submitError = null;
      _branchOptionsFailed = false;
    });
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
        controllerFor('timezone', indiaTimeZone).text = indiaTimeZone;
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
        controllerFor('timezone', indiaTimeZone).text = indiaTimeZone;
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
      setState(() {
        _submitError = userFacingError(exception);
        _branchOptionsFailed = widget.type == _AdminFormType.branch;
      });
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
    controllerFor(
      'existing_user_id',
      widget.prefill['existing_user_id']?.toString() ?? '',
    );
    controllerFor('name', widget.prefill['name']?.toString() ?? '');
    controllerFor('email', widget.prefill['email']?.toString() ?? '');
    controllerFor('phone', widget.prefill['phone']?.toString() ?? '');
    controllerFor(
      'branch_id',
      (profile['branch_id'] ??
                  assignedBranch['id'] ??
                  widget.prefill['branch_id'] ??
                  (isEditing ? null : widget.repository.activeBranchId))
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
    final primarySpecialization =
        profile['primary_specialization']?.toString() ??
        profile['specialization']?.toString() ??
        '';
    final specializations =
        (profile['specializations'] as List<dynamic>? ?? const [])
            .map((entry) => entry.toString().trim())
            .where(
              (entry) => entry.isNotEmpty && entry != primarySpecialization,
            );
    controllerFor('specialization', primarySpecialization);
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
    setState(() {
      _optionsLoading = true;
      _trainerOptionsError = null;
      _submitError = null;
    });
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
        if (controllerFor('branch_id').text.isEmpty &&
            !const ['gym_owner', 'platform_admin'].contains(widget.userRole) &&
            _gymBranches.length == 1) {
          controllerFor('branch_id').text = _gymBranches.single['id']
              .toString();
        }
      });
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() {
        _trainerOptionsError = userFacingError(exception);
        _submitError = _trainerOptionsError;
      });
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
    final parsedDob = tryParseIndiaDate(rawDob);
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
          DateFormat('yyyy-MM-dd').format(indiaNow()),
    );
    controllerFor('notes', widget.prefill['notes']?.toString() ?? '');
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
    if (_busy) return;
    final form = _formKey.currentState!;
    if (widget.type == _AdminFormType.trainer) {
      final invalid = form.validateGranularly();
      if (invalid.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final field = invalid.first;
          if (field.mounted) Scrollable.ensureVisible(field.context);
        });
        return;
      }
      if (_trainerUserMode == 'existing' &&
          attendanceRecordId(controllerFor('existing_user_id').text) == null) {
        setState(() => _eligibleLookupError = 'Find and select an existing trainer account.');
        return;
      }
    } else if (!form.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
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
            'timezone': indiaTimeZone,
            'opening_time': openingTime.isEmpty ? null : openingTime,
            'closing_time': closingTime.isEmpty ? null : closingTime,
            'weekly_off': _selectedWeeklyOff.toList(),
            'facility_ids': _selectedFacilityIds.toList(),
          });
          break;
        case _AdminFormType.branch:
          final branchId = attendanceRecordId(widget.prefill['id']);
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
            'timezone': indiaTimeZone,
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
          final primarySpecialization = controllerFor(
            'specialization',
          ).text.trim();
          final specializations = <String>{
            if (primarySpecialization.isNotEmpty) primarySpecialization,
            ...controllerFor('specializations').text
                .split(',')
                .map((item) => item.trim())
                .where((item) => item.isNotEmpty),
          }.toList();
          final photo = _trainerUserMode == 'existing'
              ? null
              : _pickedProfilePhotoBytes;
          final branchId = attendanceRecordId(
            controllerFor('branch_id').text.trim(),
          );
          final payload = <String, dynamic>{
            'branch_id': branchId ?? (photo == null ? null : ''),
            'profile_photo_url': controllerFor('profile_photo_url').text.trim(),
            'bio': controllerFor('bio').text.trim(),
            'specialization': primarySpecialization,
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
            if (trainerId != null ||
                controllerFor('phone').text.trim().isNotEmpty) {
              payload['phone'] = controllerFor('phone').text.trim();
            }
          }
          if (trainerId == null) {
            await widget.repository.createTrainer(
              payload,
              profilePhotoBytes: photo,
            );
            postPopSnackMessage = 'Trainer invitation sent';
          } else {
            await widget.repository.updateTrainer(
              trainerId,
              payload,
              profilePhotoBytes: photo,
            );
            postPopSnackMessage = 'Trainer updated';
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
          throw StateError('Membership assignments use the dedicated sheet.');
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
              DateFormat('yyyy-MM-dd').format(indiaNow()),
            ).text,
          });
          break;
        case _AdminFormType.manualAttendance:
          throw StateError('Manual check-in uses its own sheet.');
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
      if (widget.type != _AdminFormType.trainer && !widget.memberWorkflow) {
        await _showSuccessCelebration();
      } else if (widget.memberWorkflow) {
        postPopSnackMessage ??= 'Changes saved.';
      }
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
    } else if (widget.type == _AdminFormType.attendance) {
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
    if (widget.type == _AdminFormType.trainer) return _buildTrainerForm(context);
    final plan = _recordMap(_membershipDetail['membership_plan']);
    final rosterMember = _rosterMember;
    final fields = <Widget>[
      if (rosterMember.isNotEmpty) ...[
        MemberSheetRecipient(member: rosterMember),
        const SizedBox(height: 16),
      ],
      if (_submitError != null) ...[
        ErrorState(
          message: _submitError!,
          onRetry: widget.type == _AdminFormType.platformGym
              ? _loadPlatformGymOptions
              : widget.type == _AdminFormType.branch && _branchOptionsFailed
              ? _loadGymScopedOptions
              : () => setState(() => _submitError = null),
        ),
        const SizedBox(height: 16),
      ],
      if (widget.type == _AdminFormType.customFee && !_canEditCustomFee) ...[
        PremiumCard(
          child: Row(
            children: [
              const Icon(Icons.lock_outline_rounded, color: AppColors.warning),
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
          subtitle: 'Every pricing change remains visible to operations.',
        ),
        const SizedBox(height: 12),
        _TimelineCard(
          items: _customFeeAudits.map((item) {
            final changedBy = Map<String, dynamic>.from(
              item['changed_by_user'] as Map? ?? const {},
            );
            return _TimelineEntry(
              title: changedBy['name']?.toString() ?? 'Pricing change',
              subtitle: item['reason']?.toString() ?? 'Reason not provided',
              valueLabel: 'Changed',
              value: _formatDateTime(item['changed_at']),
            );
          }).toList(),
        ),
      ],
      if ((widget.type == _AdminFormType.customFee ||
              widget.type == _AdminFormType.payment) &&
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
              subtitle: item['notes']?.toString() ?? 'No receipt notes added.',
              valueLabel: 'Amount',
              value: _formatCurrency(item['amount']),
            );
          }).toList(),
        ),
      ],
    ];
    final disabled =
        _busy ||
        (widget.type == _AdminFormType.customFee && !_canEditCustomFee);
    if (widget.memberWorkflow || widget.type == _AdminFormType.branch) {
      final (title, submitLabel, icon) = switch (widget.type) {
        _AdminFormType.branch when attendanceRecordId(widget.prefill['id']) == null =>
          ('Add branch', 'Create branch', Icons.add_business_outlined),
        _AdminFormType.branch =>
          ('Edit branch', 'Save changes', Icons.check_rounded),
        _AdminFormType.member
            when attendanceRecordId(widget.prefill['id']) == null =>
          ('Add member', 'Send invitation', Icons.person_add_alt_1_outlined),
        _AdminFormType.member => (
          'Edit member',
          'Save changes',
          Icons.check_rounded,
        ),
        _AdminFormType.payment => (
          'Collect payment',
          'Record payment',
          Icons.payments_outlined,
        ),
        _AdminFormType.customFee => (
          'Custom fee',
          'Save custom fee',
          Icons.tune_rounded,
        ),
        _AdminFormType.announcement => (
          'Send reminder',
          'Send reminder',
          Icons.send_outlined,
        ),
        _ => (_titleFor(widget.type), 'Save changes', Icons.check_rounded),
      };
      return MemberTaskSheet(
        title: title,
        busy: _busy,
        formKey: _formKey,
        sections: fields,
        footer: GradientButton(
          label: _busy ? 'Saving…' : submitLabel,
          icon: icon,
          loading: _busy,
          expanded: true,
          onPressed: disabled || _optionsLoading || _branchOptionsFailed
              ? null
              : _submit,
        ),
      );
    }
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
              ...fields,
              const SizedBox(height: 24),
              AppPrimaryButton(
                label: _busy ? 'Saving...' : 'Save',
                loading: _busy,
                onPressed: disabled ? null : _submit,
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
        return 'Trainer profile';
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
                  initialValue: DateFormat('yyyy-MM-dd').format(indiaNow()),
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
        return const [];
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
                    initialValue: indiaTimeZone,
                    readOnly: true,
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
          MemberSheetPanel(
            title: 'Branch details',
            child: Column(
              children: [
                _responsiveRow(
                  _field('Branch name', 'name'),
                  _field('Slug', 'slug', required: false),
                ),
                const SizedBox(height: 12),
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
              ],
            ),
          ),
          const SizedBox(height: 12),
          MemberSheetPanel(
            title: 'Location',
            child: Column(
              children: [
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
              ],
            ),
          ),
          const SizedBox(height: 12),
          MemberSheetPanel(
            title: 'Operating hours',
            child: Column(
              children: [
                _field(
                  'Timezone',
                  'timezone',
                  required: false,
                  initialValue: indiaTimeZone,
                  readOnly: true,
                ),
                const SizedBox(height: 12),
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
          const SizedBox(height: 12),
          MemberSheetPanel(
            title: 'Facilities',
            child: _optionsLoading && _platformFacilities.isEmpty
                ? const LoadingState(label: 'Loading facilities...')
                : _platformFacilities.isEmpty
                ? const Text('No facilities available.')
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
        return const [];
      case _AdminFormType.member:
        final editing = attendanceRecordId(widget.prefill['id']) != null;
        final selectedMemberBranchVal = controllerFor('branch_id').text.trim();
        final memberBranchMatches = _gymBranches.any(
          (b) => b['id']?.toString() == selectedMemberBranchVal,
        );
        final currentMemberStatus =
            const [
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
        final resolvedGender =
            const [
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
        final resolvedExperience =
            const [
              'beginner',
              'intermediate',
              'advanced',
            ].contains(rawExperience)
            ? rawExperience
            : 'beginner';
        return [
          _memberFormPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Identity', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (!editing)
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment<String>(
                        value: 'new',
                        label: Text('New account'),
                      ),
                      ButtonSegment<String>(
                        value: 'existing',
                        label: Text('Existing account'),
                      ),
                    ],
                    selected: {_memberUserMode},
                    onSelectionChanged: editing
                        ? null
                        : (selection) {
                            setState(() {
                              _memberUserMode = selection.first;
                              _eligibleUsers = const [];
                              _eligibleLookupError = null;
                            });
                          },
                  ),
                if (!editing) ...[
                  const SizedBox(height: 12),
                  _buildInvitationNoticeBanner(context, roleLabel: 'member'),
                ],
                const SizedBox(height: 16),
                if (_memberUserMode == 'existing' && !editing)
                  _buildEligibleUserLookupSection(context, targetType: 'member')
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
          _memberFormPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Membership and profile',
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
                    lastDate: indiaNow(),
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
        return const [];
      case _AdminFormType.announcement:
        final fromRoster = _rosterMember.isNotEmpty;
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
            title: fromRoster ? 'Message' : 'Send Announcement / Reminder',
            subtitle: fromRoster
                ? 'This reminder goes directly to the member shown above.'
                : 'Deliver an in-app and push notification to the selected audience.',
            child: Column(
              children: [
                _field('Title', 'title'),
                const SizedBox(height: 14),
                TextFormField(
                  controller: controllerFor('message'),
                  enabled: !_busy,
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
                if (!fromRoster) ...[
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

  Widget _buildTrainerForm(BuildContext context) {
    final editing = attendanceRecordId(widget.prefill['id']) != null;
    final gymWide = const [
      'gym_owner',
      'platform_admin',
    ].contains(widget.userRole);
    final branchController = controllerFor('branch_id');
    final statusController = controllerFor('status', 'active');
    final branchValue =
        _gymBranches.any(
          (branch) => branch['id']?.toString() == branchController.text,
        )
        ? branchController.text
        : (gymWide && branchController.text.isEmpty ? '' : null);
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: AttendanceSheetFrame(
        title: editing ? 'Edit trainer' : 'Add trainer',
        busy: _busy,
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              Expanded(
                child: Form(
                  key: _formKey,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Identity', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 12),
                        if (!editing) ...[
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                value: 'new',
                                label: Text('New account'),
                              ),
                              ButtonSegment(
                                value: 'existing',
                                label: Text('Existing account'),
                              ),
                            ],
                            selected: {_trainerUserMode},
                            onSelectionChanged: _busy || _eligibleLookupBusy
                                ? null
                                : (selection) => setState(() {
                                    _trainerUserMode = selection.first;
                                    _eligibleUsers = const [];
                                    _selectedEligibleUser = null;
                                    _eligibleLookupError = null;
                                    controllerFor('existing_user_id').clear();
                                  }),
                          ),
                          const SizedBox(height: 12),
                          _buildInvitationNoticeBanner(
                            context,
                            roleLabel: 'trainer',
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (_trainerUserMode == 'existing')
                          _buildEligibleUserLookupSection(
                            context,
                            targetType: 'trainer',
                          )
                        else ...[
                          _field('Name', 'name'),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: controllerFor('email'),
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                            ),
                            validator: (value) =>
                                RegExp(
                                  r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                ).hasMatch(value?.trim() ?? '')
                                ? null
                                : 'Enter a valid email',
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: controllerFor('phone'),
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Phone (optional)',
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        const Divider(height: 1, color: AppColors.stroke),
                        const SizedBox(height: 20),
                        Text(
                          'Branch & status',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        if (_optionsLoading)
                          const LinearProgressIndicator()
                        else
                          _responsiveRow(
                            DropdownButtonFormField<String>(
                              key: ValueKey(branchValue),
                              initialValue: branchValue,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Branch',
                              ),
                              items: [
                                if (gymWide)
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Text('All gym branches'),
                                  ),
                                for (final branch in _gymBranches)
                                  if (branch['id'] != null)
                                    DropdownMenuItem(
                                      value: branch['id'].toString(),
                                      child: Text(
                                        branch['name']?.toString() ?? 'Branch',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                              ],
                              validator: (value) =>
                                  value == null ? 'Select a branch' : null,
                              onChanged: _busy
                                  ? null
                                  : (value) =>
                                        branchController.text = value ?? '',
                            ),
                            DropdownButtonFormField<String>(
                              initialValue: statusController.text == 'inactive'
                                  ? 'inactive'
                                  : 'active',
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Status',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'active',
                                  child: Text('Active'),
                                ),
                                DropdownMenuItem(
                                  value: 'inactive',
                                  child: Text('Inactive'),
                                ),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) => statusController.text =
                                        value ?? 'active',
                            ),
                          ),
                        const SizedBox(height: 20),
                        const Divider(height: 1, color: AppColors.stroke),
                        const SizedBox(height: 20),
                        Text(
                          'Coaching profile',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        if (_trainerUserMode != 'existing') ...[
                          AdminProfilePhotoField(
                            label: 'trainer photo',
                            selectedBytes: _pickedProfilePhotoBytes,
                            existingUrl: controllerFor(
                              'profile_photo_url',
                            ).text,
                            onPicked: (bytes) {
                              if (mounted) {
                                setState(() => _pickedProfilePhotoBytes = bytes);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          _field(
                            'Photo URL',
                            'profile_photo_url',
                            required: false,
                          ),
                          const SizedBox(height: 12),
                        ],
                        _field(
                          'Primary specialization',
                          'specialization',
                          required: false,
                        ),
                        const SizedBox(height: 12),
                        _field(
                          'Additional specializations (comma separated)',
                          'specializations',
                          required: false,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: controllerFor('experience_years', '0'),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Experience (years)',
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return null;
                            }
                            final years = int.tryParse(value.trim());
                            return years == null || years < 0 || years > 80
                                ? 'Enter a number from 0 to 80'
                                : null;
                          },
                        ),
                        const SizedBox(height: 12),
                        _field(
                          'Certifications (comma separated)',
                          'certifications',
                          required: false,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: controllerFor('bio'),
                          minLines: 2,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            labelText: 'Bio (optional)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (constraints.maxHeight >= 140) ...[
                const Divider(height: 1, color: AppColors.stroke),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_trainerOptionsError != null &&
                          MediaQuery.viewInsetsOf(context).bottom == 0)
                        TextButton(
                          onPressed: _loadTrainerOptions,
                          child: const Text('Retry loading branches'),
                        ),
                      if (_submitError != null &&
                          MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _submitError!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      GradientButton(
                        label: _busy
                            ? 'Saving…'
                            : (editing ? 'Save changes' : 'Send invitation'),
                        icon: editing
                            ? Icons.check_rounded
                            : Icons.person_add_alt_1_rounded,
                        expanded: true,
                        loading: _busy,
                        onPressed:
                            _busy ||
                                _optionsLoading ||
                                _trainerOptionsError != null ||
                                _eligibleLookupBusy
                            ? null
                            : _submit,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _memberFormPanel({required Widget child}) => widget.memberWorkflow
      ? MemberSheetPanel(child: child)
      : PremiumCard(child: child);

  Widget _formSection(
    BuildContext context, {
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        child,
      ],
    );
    return widget.memberWorkflow
        ? MemberSheetPanel(child: content)
        : PremiumCard(child: content);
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
    bool readOnly = false,
  }) {
    return TextFormField(
      controller: controllerFor(key, initialValue),
      readOnly: readOnly,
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
        final now = indiaNow();
        final minDate = firstDate ?? DateTime(1920);
        final maxDate = lastDate ?? DateTime(now.year + 10);
        var initial = tryParseIndiaDate(controller.text.trim()) ?? now;
        if (initial.isBefore(minDate)) initial = minDate;
        if (initial.isAfter(maxDate)) initial = maxDate;
        final picked = await showDatePicker(
          currentDate: indiaToday(),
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
    final planPrice =
        double.tryParse(controllerFor('default_plan_price', '0').text) ??
        _toDouble(_membershipDetail['default_plan_price']);
    final joiningFee =
        double.tryParse(controllerFor('default_joining_fee', '0').text) ??
        _toDouble(_membershipDetail['default_joining_fee']);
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
                      if (widget.type == _AdminFormType.customFee) ...[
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
    this.selectedGym,
    this.activeBranchLabel,
    this.onOpenScopeSettings,
    this.onboardingDismissed = false,
    this.onDismissOnboarding,
    this.onOpenOnboardingSheet,
  });

  final AppUser appUser;
  final String role;
  final Map<String, dynamic> dashboard;
  final Map<String, dynamic>? selectedGym;
  final String? activeBranchLabel;
  final VoidCallback? onOpenScopeSettings;
  final Set<String> visibleDestinationTitles;
  final bool onboardingDismissed;
  final VoidCallback? onDismissOnboarding;
  final VoidCallback? onOpenOnboardingSheet;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onOpenOnboardingStep;
  final ValueChanged<String> onOpenSection;
  final ValueChanged<_AdminFormType> onOpenForm;

  List<MetricChartPoint> _chartPoints(Object? rawSeries) {
    final entries = (rawSeries as List<dynamic>? ?? const []).whereType<Map>();
    return entries.map((entry) {
      final rawDate =
          entry['date']?.toString() ?? entry['label']?.toString() ?? '';
      final parsedDate = tryParseIndiaDate(rawDate);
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
    final onboardingCompleted = (onboarding['completed'] as bool?) ?? true;
    final hasOnboardingSteps =
        (onboarding['steps'] as List<dynamic>? ?? const []).isNotEmpty;
    final snapshot = role == 'platform_admin'
        ? _buildPlatformSnapshot(stats)
        : _buildGymOperationalSnapshot(visibility);
    final gymQuickActions = _gymQuickActions();
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < 980;
    final trendSeries = <_AdminTrendSeriesConfig>[
      if (role != 'platform_admin' && _canSeeAttendance(visibility))
        () {
          final points = _chartPoints(charts['attendance']);
          final totalCheckIns = points.fold<int>(
            0,
            (sum, point) => sum + point.value.round(),
          );
          return _AdminTrendSeriesConfig(
            id: 'attendance',
            tabLabel: 'Attendance',
            tabIcon: Icons.how_to_reg_rounded,
            chartTitle: 'Attendance Trend',
            chartSubtitle: 'Daily member check-ins over the last 30 days',
            summaryBadgeLabel:
                '$totalCheckIns check-in${totalCheckIns == 1 ? '' : 's'}',
            summaryBadgeColor: AppColors.primary,
            accentColor: AppColors.primaryBright,
            points: points,
            unit: ' check-ins',
            emptyMessage:
                'Attendance trend will appear once check-ins are logged.',
          );
        }(),
      if (role != 'platform_admin' && _canSeeBilling(visibility))
        () {
          final points = _chartPoints(charts['collections']);
          final totalCollected = points.fold<double>(
            0,
            (sum, point) => sum + point.value,
          );
          return _AdminTrendSeriesConfig(
            id: 'collections',
            tabLabel: 'Collections',
            tabIcon: Icons.payments_rounded,
            chartTitle: 'Collections Trend',
            chartSubtitle: 'Daily recorded collections over the last 30 days',
            summaryBadgeLabel: '${_formatCurrency(totalCollected)} collected',
            summaryBadgeColor: AppColors.accentPurple,
            accentColor: AppColors.accentPurple,
            points: points,
            unitPrefix: '₹',
            emptyMessage:
                'Collections trend will appear once payments are recorded.',
          );
        }(),
    ];
    final branchSnapshots = _list(dashboard['branch_snapshots']);
    final panels = _sectionPanels(context);
    final focusBanner = _buildFocusBanner(visibility, stats);
    final heroData = _buildHeroData(visibility, stats);

    return _AdminQuickActionsFabHost(
      actions: gymQuickActions,
      child: RefreshIndicator(
        onRefresh: onRefresh,
        color: AppColors.primary,
        backgroundColor: Colors.white,
        child: _AdminPremiumDashboardBackground(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              18,
              8,
              18,
              MediaQuery.paddingOf(context).bottom +
                  (gymQuickActions.isEmpty
                      ? 24
                      : _AdminQuickActionsFabHost.bottomClearance),
            ),
            children: [
              RevealOnBuild(
                child: _AdminPerformanceHeroPanel(
                  key: const ValueKey('admin-unified-hero'),
                  identity: _AdminWorkspaceIdentity(
                    isPlatformAdmin: role == 'platform_admin',
                    gym: selectedGym,
                    fallbackGymName: dashboard['gym_name']?.toString(),
                    roleLabel: _dashboardTitleCase(role),
                    branchLabel: activeBranchLabel,
                    onTapScope: onOpenScopeSettings,
                  ),
                  badge: heroData.badge,
                  title: heroData.title,
                  subtitle: heroData.subtitle,
                  progress: heroData.progress,
                  progressLabel: heroData.progressLabel,
                  chips: heroData.chips,
                  primaryActionLabel: heroData.primaryLabel,
                  onPrimaryAction: heroData.onPrimary,
                  secondaryActionLabel: heroData.secondaryLabel,
                  onSecondaryAction: heroData.onSecondary,
                ),
              ),
              const SizedBox(height: 14),
              if (role != 'platform_admin' &&
                  !onboardingCompleted &&
                  hasOnboardingSteps &&
                  !onboardingDismissed) ...[
                RevealOnBuild(
                  delay: const Duration(milliseconds: 30),
                  child: _AdminSetupSlimPill(
                    onboarding: onboarding,
                    visibleDestinationTitles: visibleDestinationTitles,
                    onContinueStep: onOpenOnboardingStep,
                    onOpenChecklist: onOpenOnboardingSheet,
                    onDismiss: onDismissOnboarding,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (focusBanner != null) ...[
                RevealOnBuild(
                  delay: const Duration(milliseconds: 45),
                  child: _AdminDashboardSection(
                    eyebrow: 'Focus',
                    title: 'Your next best move',
                    child: _AdminDashboardFocusBanner(data: focusBanner),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (snapshot.hasContent) ...[
              RevealOnBuild(
                delay: const Duration(milliseconds: 75),
                child: _AdminDashboardSection(
                  eyebrow: 'Pulse',
                  title: role == 'platform_admin'
                      ? 'Platform snapshot'
                      : 'Operational snapshot',
                  child: _AdminOperationalSnapshotView(
                    key: const ValueKey('admin-operational-snapshot'),
                    data: snapshot,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (trendSeries.isNotEmpty) ...[
              RevealOnBuild(
                delay: const Duration(milliseconds: 90),
                child: _AdminDashboardSection(
                  eyebrow: 'Momentum',
                  title: '30-day activity & collections',
                  child: _AdminTabbedTrendCard(
                    key: const ValueKey('admin-30d-trend-card'),
                    periodLabel: '30-day total',
                    series: trendSeries,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (role != 'platform_admin' && branchSnapshots.length > 1) ...[
              RevealOnBuild(
                delay: const Duration(milliseconds: 105),
                child: _AdminDashboardSection(
                  eyebrow: 'Locations',
                  title: 'Branch Snapshots',
                  trailing: visibleDestinationTitles.contains('Branches')
                      ? TextButton(
                          onPressed: () => onOpenSection('Branches'),
                          child: Text(
                            'View Branches',
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w900,
                                ),
                          ),
                        )
                      : null,
                  child: _AdminBranchSnapshotsCard(
                    snapshots: branchSnapshots,
                    canSeeMembers: _canSeeMemberData(visibility),
                    canSeeAttendance: _canSeeAttendance(visibility),
                    canSeeBilling: _canSeeBilling(visibility),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (panels.isNotEmpty)
              RevealOnBuild(
                delay: const Duration(milliseconds: 120),
                child: _AdminDashboardSection(
                  eyebrow: 'Queues',
                  title: role == 'platform_admin'
                      ? 'Approvals & recent activity'
                      : 'Follow-ups & alerts',
                  child: compact
                      ? Column(
                          children: [
                            for (var i = 0; i < panels.length; i++) ...[
                              if (i > 0) const SizedBox(height: 14),
                              panels[i],
                            ],
                          ],
                        )
                        : Wrap(
                            spacing: 16,
                            runSpacing: 16,
                            children: panels,
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  _AdminHeroViewData _buildHeroData(
    Map<String, dynamic> visibility,
    Map<String, dynamic> stats,
  ) {
    if (role == 'platform_admin') {
      final totalGyms = _toInt(stats['total_gyms']);
      final activeGyms = _toInt(stats['active_gyms']);
      final approvals = _toInt(stats['pending_gym_approvals']);
      final trials = _toInt(stats['total_trial_requests']);
      final ratio = totalGyms > 0
          ? (activeGyms / totalGyms).clamp(0.0, 1.0)
          : (activeGyms > 0 ? 1.0 : 0.0);
      return _AdminHeroViewData(
        badge: 'Platform pulse',
        title: 'Platform operations at a glance',
        subtitle: approvals > 0
            ? '$approvals gym submission${approvals == 1 ? '' : 's'} waiting review'
            : 'All onboarded gyms and public listings aligned',
        progress: ratio,
        progressLabel: '${(ratio * 100).round()}%',
        chips: [
          _AdminHeroChipData(
            icon: Icons.approval_rounded,
            label: '$approvals approvals',
          ),
          _AdminHeroChipData(
            icon: Icons.verified_rounded,
            label: '$activeGyms active gyms',
          ),
          _AdminHeroChipData(
            icon: Icons.flag_rounded,
            label: '$trials trials',
          ),
        ],
        primaryLabel: visibleDestinationTitles.contains('Gyms')
            ? 'Open Gyms'
            : null,
        onPrimary: visibleDestinationTitles.contains('Gyms')
            ? () => onOpenSection('Gyms')
            : null,
        secondaryLabel: visibleDestinationTitles.contains('Reports')
            ? 'View Reports'
            : null,
        onSecondary: visibleDestinationTitles.contains('Reports')
            ? () => onOpenSection('Reports')
            : null,
      );
    }

    final totalMembers = _toInt(dashboard['total_members']);
    final activeMembers = _toInt(dashboard['active_members']);
    final expiringSoon = _toInt(
      dashboard['expiring_soon'] ?? dashboard['expiring_memberships'],
    );
    final todayCheckIns = _toInt(
      dashboard['today_check_ins'] ?? dashboard['today_checkins'],
    );
    final overdueDues = _toDouble(dashboard['overdue_dues']);
    final pendingDues = _toDouble(dashboard['pending_dues']);
    final ratio = totalMembers > 0
        ? (activeMembers / totalMembers).clamp(0.0, 1.0)
        : (activeMembers > 0 ? 1.0 : 0.0);

    final chips = <_AdminHeroChipData>[
      if (_canSeeAttendance(visibility))
        _AdminHeroChipData(
          icon: Icons.qr_code_scanner_rounded,
          label: '$todayCheckIns today',
        ),
      if (_canSeeAttendance(visibility) &&
          dashboard['members_in_gym_count'] != null)
        _AdminHeroChipData(
          icon: Icons.sensor_occupied_rounded,
          label: '${dashboard['members_in_gym_count']} in gym',
        ),
      if (_canSeeBilling(visibility))
        _AdminHeroChipData(
          icon: Icons.currency_rupee_rounded,
          label: _formatCurrency(
            dashboard['monthly_collection'] ?? dashboard['revenue'] ?? 0,
          ),
        ),
      if (_canSeeMemberData(visibility))
        _AdminHeroChipData(
          icon: Icons.verified_user_rounded,
          label: '$activeMembers active',
        ),
    ];

    final subtitle = overdueDues > 0
        ? '${_formatCurrency(overdueDues)} overdue across open cycles'
        : expiringSoon > 0
        ? '$expiringSoon membership${expiringSoon == 1 ? '' : 's'} nearing renewal'
        : pendingDues > 0
        ? '${_formatCurrency(pendingDues)} in open member dues'
        : 'Floor check-ins, memberships, and collections aligned';

    String? primaryLabel;
    VoidCallback? onPrimary;
    if (visibleDestinationTitles.contains('Members')) {
      primaryLabel = 'Open Members';
      onPrimary = () => onOpenSection('Members');
    } else if (visibleDestinationTitles.contains('Attendance')) {
      primaryLabel = 'Open Attendance';
      onPrimary = () => onOpenSection('Attendance');
    }

    String? secondaryLabel;
    VoidCallback? onSecondary;
    if (visibleDestinationTitles.contains('Memberships')) {
      secondaryLabel = 'Memberships';
      onSecondary = () => onOpenSection('Memberships');
    } else if (visibleDestinationTitles.contains('Attendance') &&
        primaryLabel != 'Open Attendance') {
      secondaryLabel = 'Attendance';
      onSecondary = () => onOpenSection('Attendance');
    }

    return _AdminHeroViewData(
      badge: 'Today\'s pulse',
      title: 'Gym overview',
      subtitle: subtitle,
      progress: ratio,
      progressLabel: '${(ratio * 100).round()}%',
      chips: chips,
      primaryLabel: primaryLabel,
      onPrimary: onPrimary,
      secondaryLabel: secondaryLabel,
      onSecondary: onSecondary,
    );
  }

  _AdminFocusBannerData? _buildFocusBanner(
    Map<String, dynamic> visibility,
    Map<String, dynamic> stats,
  ) {
    if (role == 'platform_admin') {
      final approvals = _toInt(stats['pending_gym_approvals']);
      if (approvals > 0 && visibleDestinationTitles.contains('Gyms')) {
        return _AdminFocusBannerData(
          eyebrow: 'Approval Queue',
          title: '$approvals gym approval${approvals == 1 ? '' : 's'} waiting',
          description:
              'Review submitted gym profiles and activate verified listings.',
          label: 'Review gyms',
          icon: Icons.approval_rounded,
          color: AppColors.primaryBright,
          onTap: () => onOpenSection('Gyms'),
        );
      }
      if (visibleDestinationTitles.contains('Listings')) {
        return _AdminFocusBannerData(
          eyebrow: 'Marketplace',
          title: 'Keep featured and promoted gyms fresh',
          description:
              'Review public visibility, featured badges, and listing metadata.',
          label: 'Open listings',
          icon: Icons.workspace_premium_rounded,
          color: AppColors.accentPurple,
          onTap: () => onOpenSection('Listings'),
        );
      }
      return null;
    }

    final pendingDues = _toDouble(dashboard['pending_dues']);
    final expiringSoon = _toInt(
      dashboard['expiring_soon'] ?? dashboard['expiring_memberships'],
    );
    final pendingTrials = _toInt(
      dashboard['pending_trial_requests'] ?? dashboard['trial_requests_waiting'],
    );
    final pendingCorrections = _toInt(dashboard['pending_corrections_count']);

    if (_canSeeBilling(visibility) &&
        pendingDues > 0 &&
        visibleDestinationTitles.contains('Payments')) {
      return _AdminFocusBannerData(
        eyebrow: 'Collections Focus',
        title: '${_formatCurrency(pendingDues)} in open member dues',
        description:
            'Follow up on partial and unpaid cycles to keep collections healthy.',
        label: 'Open billing',
        icon: Icons.payments_rounded,
        color: AppColors.primaryBright,
        onTap: () => onOpenSection('Payments'),
      );
    }

    if (_canSeeMemberData(visibility) &&
        expiringSoon > 0 &&
        (visibleDestinationTitles.contains('Memberships') ||
            visibleDestinationTitles.contains('Members'))) {
      final target = visibleDestinationTitles.contains('Memberships')
          ? 'Memberships'
          : 'Members';
      return _AdminFocusBannerData(
        eyebrow: 'Renewal Watch',
        title:
            '$expiringSoon membership${expiringSoon == 1 ? '' : 's'} expiring this week',
        description:
            'Reach out early and renew upcoming expiries without losing PT add-ons.',
        label: 'Review renewals',
        icon: Icons.autorenew_rounded,
        color: AppColors.primary,
        onTap: () => onOpenSection(target),
      );
    }

    if (_canSeeTrials(visibility) &&
        pendingTrials > 0 &&
        visibleDestinationTitles.contains('Trial Requests')) {
      return _AdminFocusBannerData(
        eyebrow: 'Lead Pipeline',
        title:
            '$pendingTrials trial lead${pendingTrials == 1 ? '' : 's'} awaiting contact',
        description:
            'Confirm preferred visit slots and convert high-intent visitors.',
        label: 'Review trials',
        icon: Icons.flag_rounded,
        color: AppColors.accentPurple,
        onTap: () => onOpenSection('Trial Requests'),
      );
    }

    if (_canSeeAttendance(visibility) &&
        pendingCorrections > 0 &&
        visibleDestinationTitles.contains('Attendance')) {
      return _AdminFocusBannerData(
        eyebrow: 'Attendance Review',
        title:
            '$pendingCorrections correction request${pendingCorrections == 1 ? '' : 's'} pending',
        description:
            'Verify missed punches and keep member check-in streaks accurate.',
        label: 'Review attendance',
        icon: Icons.fact_check_rounded,
        color: AppColors.primaryBright,
        onTap: () => onOpenSection('Attendance'),
      );
    }

    if (visibleDestinationTitles.contains('Attendance')) {
      return _AdminFocusBannerData(
        eyebrow: 'Floor Momentum',
        title: 'Today\'s front-desk operations are ready',
        description:
            'Monitor live check-ins, verify active memberships, and support members.',
        label: 'Open attendance',
        icon: Icons.bolt_rounded,
        color: AppColors.primary,
        onTap: () => onOpenSection('Attendance'),
      );
    }

    return null;
  }

  int _toInt(Object? raw) =>
      raw is num ? raw.toInt() : int.tryParse('${raw ?? 0}') ?? 0;

  VoidCallback? _openIfVisible(String? sectionTitle) {
    if (sectionTitle == null ||
        !visibleDestinationTitles.contains(sectionTitle)) {
      return null;
    }
    return () => onOpenSection(sectionTitle);
  }

  _AdminOperationalSnapshotData _buildGymOperationalSnapshot(
    Map<String, dynamic> visibility,
  ) {
    final canSeeMembers = _canSeeMemberData(visibility);
    final canSeeBilling = _canSeeBilling(visibility);
    final canSeeAttendance = _canSeeAttendance(visibility);
    final canSeeTrainers = _canSeeTrainers(visibility);
    final canSeeTrials = _canSeeTrials(visibility);

    final totalMembers = _toInt(dashboard['total_members']);
    final activeMembers = _toInt(dashboard['active_members']);
    final expiredMembers = _toInt(dashboard['expired_members']);
    final expiringSoon = _toInt(
      dashboard['expiring_soon'] ?? dashboard['expiring_memberships'],
    );
    final todayCheckIns = _toInt(
      dashboard['today_check_ins'] ?? dashboard['today_checkins'],
    );
    final inGymNow = dashboard['members_in_gym_count'] != null
        ? _toInt(dashboard['members_in_gym_count'])
        : null;
    final pendingCorrections = _toInt(dashboard['pending_corrections_count']);
    final pendingDues = _toDouble(dashboard['pending_dues']);
    final overdueDues = _toDouble(dashboard['overdue_dues']);
    final monthlyCollection = _toDouble(
      dashboard['monthly_collection'] ?? dashboard['revenue'],
    );
    final customFeeCount = _toInt(dashboard['custom_fee_members_count']);
    final totalTrainers = _toInt(dashboard['total_trainers']);
    final trainerRatio =
        dashboard['trainer_member_ratio']?.toString().trim().isNotEmpty == true
        ? dashboard['trainer_member_ratio'].toString().trim()
        : '--';
    final pendingTrials = _toInt(
      dashboard['pending_trial_requests'] ?? dashboard['trial_requests_waiting'],
    );

    final activeRatio = totalMembers > 0
        ? (activeMembers / totalMembers).clamp(0.0, 1.0)
        : 0.0;
    final billedPool = monthlyCollection + pendingDues;
    final collectionRate = billedPool > 0
        ? (monthlyCollection / billedPool).clamp(0.0, 1.0)
        : (monthlyCollection > 0 ? 1.0 : 0.0);

    final primaryKpis = <_AdminPrimaryKpiData>[
      if (canSeeMembers)
        _AdminPrimaryKpiData(
          label: 'Active Members',
          value: '$activeMembers',
          helper: 'of $totalMembers total roster',
          badgeLabel: '${(activeRatio * 100).round()}% active',
          badgeColor: AppColors.primary,
          icon: Icons.groups_rounded,
          color: AppColors.primary,
          progress: activeRatio,
          onTap: _openIfVisible('Members'),
        ),
      if (canSeeAttendance)
        _AdminPrimaryKpiData(
          label: 'Today Check-ins',
          value: '$todayCheckIns',
          helper: activeMembers > 0
              ? '${((todayCheckIns / activeMembers).clamp(0.0, 1.0) * 100).round()}% daily turnout'
              : 'Front-desk check-ins',
          badgeLabel: inGymNow != null ? '$inGymNow on floor' : 'Live',
          badgeColor: AppColors.primaryBright,
          icon: Icons.qr_code_scanner_rounded,
          color: AppColors.primaryBright,
          progress: activeMembers > 0
              ? (todayCheckIns / activeMembers).clamp(0.0, 1.0)
              : (todayCheckIns > 0 ? 0.5 : 0.0),
          onTap: _openIfVisible('Attendance'),
        ),
      if (canSeeBilling)
        _AdminPrimaryKpiData(
          label: 'Monthly Collection',
          value: _formatCurrency(monthlyCollection),
          helper: billedPool > 0
              ? '${(collectionRate * 100).round()}% of cycle billed'
              : 'Recorded this month',
          badgeLabel: '${(collectionRate * 100).round()}% collected',
          badgeColor: AppColors.accentPurple,
          icon: Icons.payments_rounded,
          color: AppColors.accentPurple,
          progress: collectionRate,
          onTap: _openIfVisible('Payments'),
        ),
      if (canSeeBilling)
        _AdminPrimaryKpiData(
          label: 'Pending Dues',
          value: _formatCurrency(pendingDues),
          helper: overdueDues > 0
              ? '${_formatCurrency(overdueDues)} overdue'
              : pendingDues > 0
              ? 'No overdue cycles yet'
              : 'All cycles settled',
          badgeLabel: overdueDues > 0
              ? 'Overdue'
              : pendingDues > 0
              ? 'Open'
              : 'Clear',
          badgeColor: overdueDues > 0
              ? AppColors.accentPurple
              : AppColors.primaryBright,
          icon: Icons.account_balance_wallet_rounded,
          color: AppColors.primaryBright,
          progress: pendingDues <= 0
              ? 1.0
              : (overdueDues / pendingDues).clamp(0.14, 1.0),
          onTap: _openIfVisible('Dues') ?? _openIfVisible('Payments'),
        ),
    ];

    final summaryCells = <_AdminSummaryCellData>[
      if (canSeeMembers)
        _AdminSummaryCellData(
          value: '$expiringSoon',
          label: 'Expiring soon',
          accentColor: expiringSoon > 0
              ? AppColors.primaryBright
              : AppColors.textPrimary,
        ),
      if (canSeeMembers)
        _AdminSummaryCellData(
          value: '$expiredMembers',
          label: 'Expired cycles',
          accentColor: expiredMembers > 0
              ? AppColors.accentPurple
              : AppColors.textPrimary,
        ),
      if (canSeeTrainers)
        _AdminSummaryCellData(
          value: '$totalTrainers · $trainerRatio',
          label: 'Coaches · Ratio',
          accentColor: AppColors.primary,
        )
      else if (canSeeBilling)
        _AdminSummaryCellData(
          value: '$customFeeCount',
          label: 'Custom / PT fees',
          accentColor: AppColors.primary,
        ),
    ];

    var openActionCount = 0;
    if (canSeeMembers && expiringSoon > 0) openActionCount++;
    if (canSeeBilling && (overdueDues > 0 || pendingDues > 0)) openActionCount++;
    if (canSeeAttendance && pendingCorrections > 0) openActionCount++;
    if (canSeeTrials && pendingTrials > 0) openActionCount++;

    final queues = <_AdminOperationalQueueData>[
      if (canSeeMembers)
        _AdminOperationalQueueData(
          title: 'Membership Renewals',
          subtitle:
              '$expiringSoon expiring within 7 days · $expiredMembers expired cycles',
          badgeLabel: expiringSoon > 0
              ? '$expiringSoon due'
              : '$expiredMembers expired',
          badgeColor: expiringSoon > 0
              ? AppColors.primaryBright
              : AppColors.primary,
          icon: Icons.autorenew_rounded,
          color: AppColors.primary,
          onTap: _openIfVisible('Memberships') ?? _openIfVisible('Members'),
        ),
      if (canSeeBilling)
        _AdminOperationalQueueData(
          title: 'Overdue & Custom Pricing',
          subtitle:
              '${_formatCurrency(overdueDues)} overdue · $customFeeCount custom/PT fee cycle${customFeeCount == 1 ? '' : 's'}',
          badgeLabel: overdueDues > 0 ? 'Collect' : '$customFeeCount custom',
          badgeColor: AppColors.accentPurple,
          icon: Icons.sell_outlined,
          color: AppColors.accentPurple,
          onTap: overdueDues > 0 || pendingDues > 0
              ? (_openIfVisible('Dues') ?? _openIfVisible('Payments'))
              : (_openIfVisible('Custom Fees') ?? _openIfVisible('Payments')),
        ),
      if (canSeeAttendance)
        _AdminOperationalQueueData(
          title: 'Floor & Punch Corrections',
          subtitle:
              '${inGymNow != null ? '$inGymNow members on floor · ' : ''}$pendingCorrections punch correction${pendingCorrections == 1 ? '' : 's'} waiting',
          badgeLabel: pendingCorrections > 0
              ? '$pendingCorrections pending'
              : 'Verified',
          badgeColor: AppColors.primaryBright,
          icon: Icons.fact_check_rounded,
          color: AppColors.primaryBright,
          onTap: _openIfVisible('Attendance'),
        ),
      if (canSeeTrials || canSeeTrainers)
        _AdminOperationalQueueData(
          title: 'Trial Leads & Coaching',
          subtitle: [
            if (canSeeTrials)
              '$pendingTrials trial lead${pendingTrials == 1 ? '' : 's'} waiting',
            if (canSeeTrainers)
              '$totalTrainers trainer${totalTrainers == 1 ? '' : 's'} ($trainerRatio)',
          ].join(' · '),
          badgeLabel: pendingTrials > 0 ? '$pendingTrials waiting' : 'Balanced',
          badgeColor: pendingTrials > 0
              ? AppColors.accentPurple
              : AppColors.primary,
          icon: Icons.flag_rounded,
          color: AppColors.accentPurple,
          onTap: pendingTrials > 0
              ? (_openIfVisible('Trial Requests') ?? _openIfVisible('Trainers'))
              : (_openIfVisible('Trainers') ?? _openIfVisible('Trial Requests')),
        ),
    ];

    return _AdminOperationalSnapshotData(
      controlTitle: 'Live desk & floor queues',
      controlSubtitle: 'Tap any queue to review renewals, dues, or check-ins',
      openActionCount: openActionCount,
      primaryKpis: primaryKpis,
      summaryCells: summaryCells,
      queues: queues,
    );
  }

  _AdminOperationalSnapshotData _buildPlatformSnapshot(
    Map<String, dynamic> stats,
  ) {
    final totalGyms = _toInt(stats['total_gyms']);
    final activeGyms = _toInt(stats['active_gyms']);
    final pendingApprovals = _toInt(stats['pending_gym_approvals']);
    final totalMembers = _toInt(stats['total_members']);
    final totalTrainers = _toInt(stats['total_trainers']);
    final totalBranches = _toInt(stats['total_branches']);
    final totalTrials = _toInt(stats['total_trial_requests']);
    final featuredGyms = _toInt(stats['featured_gyms']);
    final promotedGyms = _toInt(stats['promoted_gyms']);
    final activeRatio = totalGyms > 0
        ? (activeGyms / totalGyms).clamp(0.0, 1.0)
        : 0.0;

    return _AdminOperationalSnapshotData(
      controlTitle: 'Marketplace & network queues',
      controlSubtitle: 'Monitor onboarding approvals and public listings',
      openActionCount: pendingApprovals > 0 ? 1 : 0,
      primaryKpis: [
        _AdminPrimaryKpiData(
          label: 'Active Gyms',
          value: '$activeGyms',
          helper: 'of $totalGyms network gyms',
          badgeLabel: '${(activeRatio * 100).round()}% live',
          badgeColor: AppColors.primary,
          icon: Icons.store_mall_directory_rounded,
          color: AppColors.primary,
          progress: activeRatio,
          onTap: _openIfVisible('Gyms'),
        ),
        _AdminPrimaryKpiData(
          label: 'Pending Approvals',
          value: '$pendingApprovals',
          helper: pendingApprovals > 0 ? 'Awaiting review' : 'Queue clear',
          badgeLabel: pendingApprovals > 0 ? 'Review' : 'Clear',
          badgeColor: pendingApprovals > 0
              ? AppColors.accentPurple
              : AppColors.primary,
          icon: Icons.approval_rounded,
          color: AppColors.primaryBright,
          progress: pendingApprovals > 0 ? 0.65 : 1.0,
          onTap: _openIfVisible('Gyms'),
        ),
        _AdminPrimaryKpiData(
          label: 'Platform Members',
          value: '$totalMembers',
          helper: '$totalBranches active branches',
          badgeLabel: 'Network',
          badgeColor: AppColors.primaryBright,
          icon: Icons.groups_rounded,
          color: AppColors.primaryBright,
          progress: totalMembers > 0 ? 0.8 : 0.0,
          onTap: _openIfVisible('Users'),
        ),
        _AdminPrimaryKpiData(
          label: 'Featured Listings',
          value: '$featuredGyms',
          helper: '$promotedGyms promoted gyms',
          badgeLabel: 'Catalog',
          badgeColor: AppColors.accentPurple,
          icon: Icons.workspace_premium_rounded,
          color: AppColors.accentPurple,
          progress: totalGyms > 0
              ? ((featuredGyms + promotedGyms) / totalGyms).clamp(0.0, 1.0)
              : 0.0,
          onTap: _openIfVisible('Listings'),
        ),
      ],
      summaryCells: [
        _AdminSummaryCellData(
          value: '$totalBranches',
          label: 'Branches',
          accentColor: AppColors.primary,
        ),
        _AdminSummaryCellData(
          value: '$totalTrainers',
          label: 'Trainers',
          accentColor: AppColors.primaryBright,
        ),
        _AdminSummaryCellData(
          value: '$totalTrials',
          label: 'Trial requests',
          accentColor: AppColors.accentPurple,
        ),
      ],
      queues: [
        _AdminOperationalQueueData(
          title: 'Gym Onboarding Approvals',
          subtitle: '$pendingApprovals gym submission${pendingApprovals == 1 ? '' : 's'} awaiting verification',
          badgeLabel: pendingApprovals > 0 ? '$pendingApprovals waiting' : 'Clear',
          badgeColor: pendingApprovals > 0 ? AppColors.primaryBright : AppColors.primary,
          icon: Icons.approval_rounded,
          color: AppColors.primary,
          onTap: _openIfVisible('Gyms'),
        ),
        _AdminOperationalQueueData(
          title: 'Public Marketplace Listings',
          subtitle: '$featuredGyms featured · $promotedGyms promoted gym profiles',
          badgeLabel: '${featuredGyms + promotedGyms} highlighted',
          badgeColor: AppColors.accentPurple,
          icon: Icons.workspace_premium_rounded,
          color: AppColors.accentPurple,
          onTap: _openIfVisible('Listings'),
        ),
      ],
    );
  }

  List<Widget> _sectionPanels(BuildContext context) {
    if (role == 'platform_admin') {
      final activity = _map(dashboard['platform_activity']);
      return [
        _DashboardSectionPanel(
          title: 'Pending gym approvals',
          icon: Icons.approval_rounded,
          accentColor: AppColors.primaryBright,
          actionLabel: visibleDestinationTitles.contains('Gyms')
              ? 'Open gyms'
              : null,
          onAction: visibleDestinationTitles.contains('Gyms')
              ? () => onOpenSection('Gyms')
              : null,
          items: _list(dashboard['pending_gym_approvals']).map((item) {
            return _DashboardLineItem(
              title: item['name']?.toString() ?? 'Gym',
              subtitle:
                  '${item['owner_name'] ?? 'Unassigned'} · ${item['city'] ?? 'N/A'} · ${prettyDateTime(item['submitted_at'])}',
              trailing: _dashboardTitleCase(
                item['status']?.toString() ?? 'pending',
              ),
              icon: Icons.storefront_rounded,
            );
          }).toList(),
          emptyTitle: 'No gyms waiting approval',
          emptyMessage:
              'New gym submissions will appear here when approval is needed.',
        ),
        _DashboardSectionPanel(
          title: 'Recently added gyms',
          icon: Icons.store_mall_directory_rounded,
          accentColor: AppColors.primary,
          actionLabel: visibleDestinationTitles.contains('Gyms')
              ? 'View all'
              : null,
          onAction: visibleDestinationTitles.contains('Gyms')
              ? () => onOpenSection('Gyms')
              : null,
          items: _list(dashboard['recently_added_gyms']).map((item) {
            final badges = <String>[
              if (item['is_verified'] == true) 'Verified',
              if (item['is_featured'] == true) 'Featured',
              if (item['is_promoted'] == true) 'Promoted',
            ];
            return _DashboardLineItem(
              title: item['name']?.toString() ?? 'Gym',
              subtitle:
                  '${item['city'] ?? 'N/A'} · ${item['owner_name'] ?? 'Unassigned'}${badges.isEmpty ? '' : ' · ${badges.join(' · ')}'}',
              trailing: _dashboardTitleCase(
                item['status']?.toString() ?? 'active',
              ),
              icon: Icons.verified_rounded,
            );
          }).toList(),
          emptyTitle: 'No recent gyms',
          emptyMessage: 'Newly onboarded gyms will appear here.',
        ),
        _DashboardSectionPanel(
          title: 'Platform activity',
          icon: Icons.bolt_rounded,
          accentColor: AppColors.accentPurple,
          items: [
            ..._list(activity['latest_gym_approvals']).map((item) {
              return _DashboardLineItem(
                title: item['title']?.toString() ?? 'Gym approval updated',
                subtitle:
                    '${item['description'] ?? 'Activity recorded'} · ${item['actor_name'] ?? 'System'}',
                trailing: prettyDateTime(item['occurred_at']),
                icon: Icons.check_circle_outline_rounded,
              );
            }),
            ..._list(activity['latest_gym_creations']).map((item) {
              return _DashboardLineItem(
                title: item['title']?.toString() ?? 'Gym created',
                subtitle:
                    '${item['description'] ?? 'Activity recorded'} · ${item['actor_name'] ?? 'System'}',
                trailing: prettyDateTime(item['occurred_at']),
                icon: Icons.add_business_rounded,
              );
            }),
            ..._list(activity['latest_feature_promote_changes']).map((item) {
              return _DashboardLineItem(
                title: item['title']?.toString() ?? 'Listing updated',
                subtitle:
                    '${item['description'] ?? 'Activity recorded'} · ${item['actor_name'] ?? 'System'}',
                trailing: prettyDateTime(item['occurred_at']),
                icon: Icons.workspace_premium_rounded,
              );
            }),
            ..._list(activity['latest_facility_changes']).map((item) {
              return _DashboardLineItem(
                title: item['title']?.toString() ?? 'Facility updated',
                subtitle:
                    '${item['description'] ?? 'Activity recorded'} · ${item['actor_name'] ?? 'System'}',
                trailing: prettyDateTime(item['occurred_at']),
                icon: Icons.tune_rounded,
              );
            }),
          ],
          emptyTitle: 'No recent activity',
          emptyMessage:
              'Platform audit activity will appear here as gyms and listings change.',
        ),
      ];
    }

    final visibility = _map(dashboard['visibility']);
    return [
      if (_canSeeMemberData(visibility))
        _DashboardSectionPanel(
          title: 'Expiring memberships',
          icon: Icons.autorenew_rounded,
          accentColor: AppColors.primary,
          actionLabel: visibleDestinationTitles.contains('Memberships')
              ? 'Open ledger'
              : null,
          onAction: visibleDestinationTitles.contains('Memberships')
              ? () => onOpenSection('Memberships')
              : null,
          items: _list(dashboard['expiring_memberships_list']).map((item) {
            return _DashboardLineItem(
              title: item['member_name']?.toString() ?? 'Member',
              subtitle:
                  '${item['plan_name'] ?? 'Membership'} · expires ${item['expiry_date'] ?? 'soon'}',
              trailing: _formatCurrency(item['due_amount'] ?? 0),
              icon: Icons.card_membership_rounded,
            );
          }).toList(),
          emptyTitle: 'No renewals due',
          emptyMessage: 'No memberships expire within the next seven days.',
        ),
      if (_canSeeBilling(visibility))
        _DashboardSectionPanel(
          title: 'Pending dues',
          icon: Icons.payments_rounded,
          accentColor: AppColors.primaryBright,
          actionLabel: visibleDestinationTitles.contains('Dues')
              ? 'Open dues'
              : null,
          onAction: visibleDestinationTitles.contains('Dues')
              ? () => onOpenSection('Dues')
              : null,
          items: _list(dashboard['pending_dues_list']).map((item) {
            return _DashboardLineItem(
              title: item['member_name']?.toString() ?? 'Member',
              subtitle: 'Due date ${item['due_date'] ?? 'pending'}',
              trailing: _formatCurrency(item['due_amount'] ?? 0),
              icon: Icons.account_balance_wallet_rounded,
            );
          }).toList(),
          emptyTitle: 'No pending dues',
          emptyMessage: 'Collections are clear for the current scope.',
        ),
      if (_canSeeTrials(visibility))
        _DashboardSectionPanel(
          title: 'Pending trial requests',
          icon: Icons.flag_rounded,
          accentColor: AppColors.accentPurple,
          actionLabel: visibleDestinationTitles.contains('Trial Requests')
              ? 'Open trials'
              : null,
          onAction: visibleDestinationTitles.contains('Trial Requests')
              ? () => onOpenSection('Trial Requests')
              : null,
          items: _list(dashboard['trial_requests_waiting_list']).map((item) {
            return _DashboardLineItem(
              title: item['name']?.toString() ?? 'Trial request',
              subtitle:
                  'Preferred ${item['preferred_date'] ?? 'any day'}${item['preferred_time'] != null ? ' · ${item['preferred_time']}' : ''}',
              trailing: _dashboardTitleCase(
                item['status']?.toString() ?? 'pending',
              ),
              icon: Icons.person_search_rounded,
            );
          }).toList(),
          emptyTitle: 'No trials waiting',
          emptyMessage:
              'New trial leads will appear here when members request a visit.',
        ),
      if (_canSeeAttendance(visibility) || _canSeeMemberData(visibility))
        _DashboardSectionPanel(
          title: 'Retention watch',
          icon: Icons.favorite_border_rounded,
          accentColor: AppColors.primary,
          actionLabel: visibleDestinationTitles.contains('Members')
              ? 'Open members'
              : null,
          onAction: visibleDestinationTitles.contains('Members')
              ? () => onOpenSection('Members')
              : null,
          lines: [
            'Today check-ins · ${dashboard['today_check_ins'] ?? dashboard['today_checkins'] ?? 0}',
            'Inactive members · ${dashboard['inactive_members_count'] ?? 0}',
            'Without trainer · ${dashboard['members_without_trainer_count'] ?? 0}',
            'High risk engagement · ${dashboard['high_risk_engagement_count'] ?? 0}',
          ],
        ),
      if (_canSeeTrainers(visibility))
        _DashboardSectionPanel(
          title: 'Trainer load alerts',
          icon: Icons.fitness_center_rounded,
          accentColor: AppColors.primaryBright,
          actionLabel: visibleDestinationTitles.contains('Trainers')
              ? 'Open trainers'
              : null,
          onAction: visibleDestinationTitles.contains('Trainers')
              ? () => onOpenSection('Trainers')
              : null,
          items: _list(dashboard['overloaded_trainers_list']).map((item) {
            return _DashboardLineItem(
              title: item['name']?.toString() ?? 'Trainer',
              subtitle:
                  '${item['assigned_members_count'] ?? 0} assigned members',
              icon: Icons.sports_gymnastics_rounded,
            );
          }).toList(),
          emptyTitle: 'No load alerts',
          emptyMessage:
              'Trainer capacity is balanced across the current scope.',
        ),
      if (_canSeeBilling(visibility))
        _DashboardSectionPanel(
          title: 'Custom fee reviews',
          icon: Icons.tune_rounded,
          accentColor: AppColors.accentPurple,
          actionLabel: visibleDestinationTitles.contains('Custom Fees')
              ? 'Open pricing'
              : null,
          onAction: visibleDestinationTitles.contains('Custom Fees')
              ? () => onOpenSection('Custom Fees')
              : null,
          items: _list(dashboard['pending_custom_fee_review_list']).map((item) {
            return _DashboardLineItem(
              title: item['member_name']?.toString() ?? 'Member',
              subtitle:
                  item['custom_fee_reason']?.toString() ?? 'Reason pending',
              trailing: _formatCurrency(item['custom_fee_amount'] ?? 0),
              icon: Icons.sell_outlined,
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
    if (role == 'platform_admin') {
      return [
        if (visibleDestinationTitles.contains('Gyms'))
          _QuickDashboardAction(
            label: 'Manage Gyms',
            subtitle: 'Approvals & onboarding',
            icon: Icons.storefront_rounded,
            onPressed: () => onOpenSection('Gyms'),
          ),
        if (visibleDestinationTitles.contains('Facilities'))
          _QuickDashboardAction(
            label: 'Facilities',
            subtitle: 'Platform catalog',
            icon: Icons.tune_rounded,
            onPressed: () => onOpenSection('Facilities'),
          ),
        if (visibleDestinationTitles.contains('Listings'))
          _QuickDashboardAction(
            label: 'Listings',
            subtitle: 'Featured & promoted',
            icon: Icons.workspace_premium_rounded,
            onPressed: () => onOpenSection('Listings'),
          ),
        if (visibleDestinationTitles.contains('Reports'))
          _QuickDashboardAction(
            label: 'Reports',
            subtitle: 'Platform analytics',
            icon: Icons.analytics_rounded,
            onPressed: () => onOpenSection('Reports'),
          ),
      ];
    }

    final visibility = _map(dashboard['visibility']);
    final actions = <_QuickDashboardAction>[];

    if (visibility['manage_members_action'] == true ||
        appUser.activeRole == 'gym_owner') {
      actions.add(
        _QuickDashboardAction(
          label: 'Add Member',
          subtitle: 'Enroll new profile',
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
          label: 'Record Payment',
          subtitle: 'Settle cycle dues',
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
          subtitle: 'Manual check-in',
          icon: Icons.qr_code_scanner_rounded,
          onPressed: () => onOpenForm(_AdminFormType.manualAttendance),
        ),
      );
    }

    if (visibility['send_announcements_action'] == true ||
        appUser.activeRole == 'gym_owner') {
      actions.add(
        _QuickDashboardAction(
          label: 'Announcement',
          subtitle: 'Broadcast update',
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
          subtitle: 'Coach onboarding',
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
          subtitle: 'Billing & duration',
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

class _AdminHeroChipData {
  const _AdminHeroChipData({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

class _AdminHeroViewData {
  const _AdminHeroViewData({
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.progressLabel,
    required this.chips,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String badge;
  final String title;
  final String subtitle;
  final double progress;
  final String progressLabel;
  final List<_AdminHeroChipData> chips;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
}

class _AdminFocusBannerData {
  const _AdminFocusBannerData({
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String eyebrow;
  final String title;
  final String description;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
}

class _AdminPremiumDashboardBackground extends StatelessWidget {
  const _AdminPremiumDashboardBackground({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFFF8FAFC),
                  const Color(0xFFF1F5F9).withValues(alpha: 0.92),
                ],
              ),
            ),
          ),
        ),
        const Positioned(
          top: -88,
          right: -76,
          child: _AdminDashboardGlowOrb(
            size: 220,
            color: AppColors.primary,
            opacity: 0.09,
          ),
        ),
        const Positioned(
          top: 280,
          left: -104,
          child: _AdminDashboardGlowOrb(
            size: 210,
            color: AppColors.primaryBright,
            opacity: 0.05,
          ),
        ),
        const Positioned(
          bottom: 140,
          right: -112,
          child: _AdminDashboardGlowOrb(
            size: 230,
            color: AppColors.accentPurple,
            opacity: 0.045,
          ),
        ),
        child,
      ],
    );
  }
}

class _AdminDashboardGlowOrb extends StatelessWidget {
  const _AdminDashboardGlowOrb({
    required this.size,
    required this.color,
    required this.opacity,
  });

  final double size;
  final Color color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: opacity),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminDashboardSection extends StatelessWidget {
  const _AdminDashboardSection({
    required this.eyebrow,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String eyebrow;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eyebrow.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
        child,
      ],
    );
  }
}

class _AdminWorkspaceIdentity extends StatelessWidget {
  const _AdminWorkspaceIdentity({
    required this.isPlatformAdmin,
    required this.gym,
    required this.fallbackGymName,
    required this.roleLabel,
    this.branchLabel,
    this.onTapScope,
  });

  final bool isPlatformAdmin;
  final Map<String, dynamic>? gym;
  final String? fallbackGymName;
  final String roleLabel;
  final String? branchLabel;
  final VoidCallback? onTapScope;

  @override
  Widget build(BuildContext context) {
    final gymName = isPlatformAdmin
        ? 'Gym Atlas Network'
        : (gym?['name']?.toString().trim().isNotEmpty == true
              ? gym!['name'].toString().trim()
              : (fallbackGymName?.trim().isNotEmpty == true
                    ? fallbackGymName!.trim()
                    : 'Active Gym Workspace'));
    final city = gym?['city']?.toString().trim();
    final detail = isPlatformAdmin
        ? 'Multi-gym approvals, listings & analytics'
        : [
            if (branchLabel != null && branchLabel!.trim().isNotEmpty)
              branchLabel!.trim()
            else
              roleLabel,
            if (city != null && city.isNotEmpty) city,
          ].join(' · ');
    final initials = gymName
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 340;
        final size = compact ? 54.0 : 62.0;
        final row = Row(
          children: [
            Container(
              width: size,
              height: size,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.primaryBright, AppColors.primary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(21),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.18),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(18),
                ),
                alignment: Alignment.center,
                child: isPlatformAdmin
                    ? const Icon(
                        Icons.hub_rounded,
                        color: Colors.white,
                        size: 26,
                      )
                    : Text(
                        initials.isEmpty ? 'GA' : initials,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.4,
                            ),
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.13),
                      ),
                    ),
                    child: Text(
                      isPlatformAdmin ? 'PLATFORM ADMIN' : 'ACTIVE GYM',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    gymName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                      height: 1.06,
                      letterSpacing: -0.35,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        isPlatformAdmin
                            ? Icons.public_rounded
                            : Icons.location_on_outlined,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (onTapScope != null) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: 'Workspace scope',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.stroke),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.tune_rounded,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      if (!compact) ...[
                        const SizedBox(width: 5),
                        Text(
                          'Scope',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w900,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        );

        if (onTapScope == null) return row;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('admin-hero-scope-trigger'),
            onTap: onTapScope,
            borderRadius: BorderRadius.circular(22),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: row,
            ),
          ),
        );
      },
    );
  }
}

class _AdminPerformanceHeroPanel extends StatelessWidget {
  const _AdminPerformanceHeroPanel({
    super.key,
    required this.identity,
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.progressLabel,
    required this.chips,
    this.primaryActionLabel,
    this.secondaryActionLabel,
    this.onPrimaryAction,
    this.onSecondaryAction,
  });

  final Widget identity;
  final String badge;
  final String title;
  final String subtitle;
  final double progress;
  final String progressLabel;
  final List<_AdminHeroChipData> chips;
  final String? primaryActionLabel;
  final String? secondaryActionLabel;
  final VoidCallback? onPrimaryAction;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(34),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.98),
              const Color(0xFFF6FBFF),
              const Color(0xFFF8FAFC),
            ],
          ),
          border: Border.all(color: AppColors.stroke.withValues(alpha: 0.82)),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow.withValues(alpha: 0.07),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              top: -54,
              left: -28,
              child: Container(
                width: 134,
                height: 134,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.34),
                ),
              ),
            ),
            const Positioned(
              top: -34,
              right: -28,
              child: _AdminDashboardGlowOrb(
                size: 154,
                color: AppColors.primary,
                opacity: 0.14,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final largeText =
                      MediaQuery.textScalerOf(context).scale(1) > 1.3;
                  final compact = constraints.maxWidth < 360 || largeText;
                  final ringSize = compact ? 72.0 : 82.0;
                  final summary = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AppColors.primaryBright,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              badge.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.9,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w900,
                          height: 1.04,
                          letterSpacing: -0.7,
                          fontSize: compact ? 23 : 26,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w800,
                          height: 1.3,
                        ),
                      ),
                    ],
                  );
                  final ring = _AdminHeroRing(
                    progress: progress,
                    label: progressLabel,
                    size: ringSize,
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      identity,
                      const SizedBox(height: 16),
                      if (largeText) ...[
                        summary,
                        const SizedBox(height: 14),
                        Align(alignment: Alignment.centerRight, child: ring),
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(child: summary),
                            const SizedBox(width: 14),
                            ring,
                          ],
                        ),
                      if (chips.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: chips
                              .map((chip) => _AdminHeroChip(data: chip))
                              .toList(),
                        ),
                      ],
                      if (primaryActionLabel != null &&
                          onPrimaryAction != null) ...[
                        const SizedBox(height: 16),
                        if (largeText) ...[
                          _AdminDashboardPillButton(
                            label: primaryActionLabel!,
                            onTap: onPrimaryAction!,
                            filled: true,
                          ),
                          if (secondaryActionLabel != null &&
                              onSecondaryAction != null) ...[
                            const SizedBox(height: 10),
                            _AdminDashboardPillButton(
                              label: secondaryActionLabel!,
                              onTap: onSecondaryAction!,
                              filled: false,
                            ),
                          ],
                        ] else
                          Row(
                            children: [
                              Expanded(
                                child: _AdminDashboardPillButton(
                                  label: primaryActionLabel!,
                                  onTap: onPrimaryAction!,
                                  filled: true,
                                ),
                              ),
                              if (secondaryActionLabel != null &&
                                  onSecondaryAction != null) ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _AdminDashboardPillButton(
                                    label: secondaryActionLabel!,
                                    onTap: onSecondaryAction!,
                                    filled: false,
                                  ),
                                ),
                              ],
                            ],
                          ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminHeroRing extends StatelessWidget {
  const _AdminHeroRing({
    required this.progress,
    required this.label,
    required this.size,
  });

  final double progress;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.80),
                border: Border.all(
                  color: AppColors.stroke.withValues(alpha: 0.72),
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.10),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: progress),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 650),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => SizedBox(
                width: size - 24,
                height: size - 24,
                child: CircularProgressIndicator(
                  value: value,
                  strokeWidth: size < 80 ? 7 : 8.5,
                  backgroundColor: AppColors.stroke.withValues(alpha: 0.8),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.primary,
                  ),
                ),
              ),
            ),
            Text(
              label,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w900,
                fontSize: size < 80 ? 15 : 17,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminHeroChip extends StatelessWidget {
  const _AdminHeroChip({required this.data});

  final _AdminHeroChipData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.76),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(data.icon, size: 14, color: AppColors.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              data.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminDashboardPillButton extends StatelessWidget {
  const _AdminDashboardPillButton({
    required this.label,
    required this.onTap,
    required this.filled,
  });

  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Ink(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            gradient: filled
                ? const LinearGradient(
                    colors: [AppColors.primaryBright, AppColors.primary],
                  )
                : null,
            color: filled ? null : Colors.white.withValues(alpha: 0.74),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: filled
                  ? Colors.transparent
                  : AppColors.stroke.withValues(alpha: 0.78),
            ),
            boxShadow: filled
                ? [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.20),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: filled ? Colors.white : AppColors.textPrimary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AdminDashboardFocusBanner extends StatelessWidget {
  const _AdminDashboardFocusBanner({required this.data});

  final _AdminFocusBannerData data;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: data.onTap,
        borderRadius: BorderRadius.circular(28),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.surface, AppColors.surfaceSoft],
            ),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.stroke.withValues(alpha: 0.74)),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadow.withValues(alpha: 0.08),
                blurRadius: 16,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: data.color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: data.color.withValues(alpha: 0.18)),
                ),
                child: Icon(data.icon, color: data.color, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.eyebrow.toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: data.color,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      data.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      data.description,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            data.label,
                            maxLines: 2,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: AppColors.primaryBright,
                                  fontWeight: FontWeight.w900,
                                ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          color: AppColors.primaryBright,
                          size: 18,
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
    );
  }
}

class _AdminQuickActionsFabHost extends StatefulWidget {
  const _AdminQuickActionsFabHost({required this.actions, required this.child});

  final List<_QuickDashboardAction> actions;
  final Widget child;

  static const _buttonSize = 48.0;
  static const _buttonGap = 12.0;
  static const bottomClearance = _buttonSize + 2 * _buttonGap;

  @override
  State<_AdminQuickActionsFabHost> createState() =>
      _AdminQuickActionsFabHostState();
}

class _AdminQuickActionsFabHostState extends State<_AdminQuickActionsFabHost> {
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  void _close() {
    if (_expanded) {
      setState(() => _expanded = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) {
      return widget.child;
    }

    const buttonSize = _AdminQuickActionsFabHost._buttonSize;
    const gutter = 18.0;
    // The extended Scaffold body includes the navigation bar in its padding.
    final bottom =
        MediaQuery.paddingOf(context).bottom +
        _AdminQuickActionsFabHost._buttonGap;
    final menuWidth = (MediaQuery.sizeOf(context).width * 0.66).clamp(
      244.0,
      288.0,
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return PopScope(
      canPop: !_expanded,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(excluding: _expanded, child: widget.child),
          if (_expanded)
            ModalBarrier(
              color: AppColors.textPrimary.withValues(alpha: 0.30),
              onDismiss: _close,
              semanticsLabel: 'Dismiss quick desk actions',
            ),
          if (_expanded)
            Positioned(
              left: gutter - 6,
              right: gutter - 6,
              top: 0,
              bottom: bottom + buttonSize + 8,
              child: Align(
                alignment: AlignmentDirectional.bottomEnd,
                child: SizedBox(
                  width: menuWidth + 12,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              child: Text(
                                'QUICK DESK ACTIONS',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: AppColors.primaryBright,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final (index, action) in widget.actions.indexed) ...[
                          if (index > 0) const SizedBox(height: 8),
                          _AdminSpeedDialActionItem(
                            action: action,
                            onSelect: () {
                              _close();
                              action.onPressed();
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          PositionedDirectional(
            end: gutter,
            bottom: bottom,
            child: Semantics(
              expanded: _expanded,
              child: Tooltip(
                message: _expanded
                    ? 'Close quick desk actions'
                    : 'Quick desk actions',
                child: Material(
                  color: AppColors.surface,
                  shape: const CircleBorder(),
                  elevation: 5,
                  shadowColor: AppColors.primary,
                  child: InkWell(
                    key: const ValueKey('admin-quick-actions-fab'),
                    onTap: _toggle,
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: buttonSize,
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Ink(
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [
                                AppColors.primaryBright,
                                AppColors.primary,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                          child: AnimatedRotation(
                            turns: _expanded ? 0.125 : 0,
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: const Icon(
                              Icons.add_rounded,
                              color: Colors.white,
                              size: 26,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminSpeedDialActionItem extends StatelessWidget {
  const _AdminSpeedDialActionItem({
    required this.action,
    required this.onSelect,
  });

  final _QuickDashboardAction action;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );

    return Material(
      color: AppColors.surface,
      shape: shape,
      elevation: 2,
      shadowColor: AppColors.textPrimary.withValues(alpha: 0.35),
      child: InkWell(
        onTap: onSelect,
        customBorder: shape,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primaryBright.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  action.icon,
                  color: AppColors.primaryBright,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      action.label,
                      style: textTheme.labelLarge?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      action.subtitle,
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.arrow_forward_rounded,
                size: 17,
                color: AppColors.primaryBright,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminPrimaryKpiData {
  const _AdminPrimaryKpiData({
    required this.label,
    required this.value,
    required this.helper,
    required this.badgeLabel,
    required this.badgeColor,
    required this.icon,
    required this.color,
    required this.progress,
    this.onTap,
  });

  final String label;
  final String value;
  final String helper;
  final String badgeLabel;
  final Color badgeColor;
  final IconData icon;
  final Color color;
  final double progress;
  final VoidCallback? onTap;
}

class _AdminSummaryCellData {
  const _AdminSummaryCellData({
    required this.value,
    required this.label,
    required this.accentColor,
  });

  final String value;
  final String label;
  final Color accentColor;
}

class _AdminOperationalQueueData {
  const _AdminOperationalQueueData({
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.badgeColor,
    required this.icon,
    required this.color,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final String badgeLabel;
  final Color badgeColor;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
}

class _AdminOperationalSnapshotData {
  const _AdminOperationalSnapshotData({
    required this.controlTitle,
    required this.controlSubtitle,
    required this.openActionCount,
    required this.primaryKpis,
    required this.summaryCells,
    required this.queues,
  });

  final String controlTitle;
  final String controlSubtitle;
  final int openActionCount;
  final List<_AdminPrimaryKpiData> primaryKpis;
  final List<_AdminSummaryCellData> summaryCells;
  final List<_AdminOperationalQueueData> queues;

  bool get hasContent =>
      primaryKpis.isNotEmpty || summaryCells.isNotEmpty || queues.isNotEmpty;
}

class _AdminOperationalSnapshotView extends StatelessWidget {
  const _AdminOperationalSnapshotView({super.key, required this.data});

  final _AdminOperationalSnapshotData data;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (data.primaryKpis.isNotEmpty)
          LayoutBuilder(
            builder: (context, constraints) {
              final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
              final columns = constraints.maxWidth >= 960
                  ? 4
                  : constraints.maxWidth >= 310 && !largeText
                  ? 2
                  : 1;
              const spacing = 10.0;
              final tileWidth =
                  (constraints.maxWidth - (spacing * (columns - 1))) / columns;

              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final kpi in data.primaryKpis)
                    SizedBox(
                      width: tileWidth,
                      child: _AdminPrimaryKpiCard(data: kpi),
                    ),
                ],
              );
            },
          ),
        if (data.primaryKpis.isNotEmpty &&
            (data.summaryCells.isNotEmpty || data.queues.isNotEmpty))
          const SizedBox(height: 12),
        if (data.summaryCells.isNotEmpty || data.queues.isNotEmpty)
          _AdminOperationalControlCard(data: data),
      ],
    );
  }
}

class _AdminPrimaryKpiCard extends StatelessWidget {
  const _AdminPrimaryKpiCard({required this.data});

  final _AdminPrimaryKpiData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inner = Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: data.color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: data.color.withValues(alpha: 0.14),
                  ),
                ),
                child: Icon(data.icon, color: data.color, size: 19),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: data.badgeColor.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: data.badgeColor.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Text(
                      data.badgeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: data.badgeColor,
                        fontWeight: FontWeight.w900,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              data.value,
              maxLines: 1,
              style: theme.textTheme.titleLarge?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.4,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (data.onTap != null) ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.arrow_outward_rounded,
                  size: 14,
                  color: AppColors.textMuted,
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            data.helper,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textMuted,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: data.progress.clamp(0.0, 1.0),
              backgroundColor: AppColors.surfaceMuted,
              valueColor: AlwaysStoppedAnimation<Color>(data.color),
            ),
          ),
        ],
      ),
    );

    return PremiumCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: Material(
          color: Colors.transparent,
          child: data.onTap == null
              ? inner
              : InkWell(onTap: data.onTap, child: inner),
        ),
      ),
    );
  }
}

class _AdminOperationalControlCard extends StatelessWidget {
  const _AdminOperationalControlCard({required this.data});

  final _AdminOperationalSnapshotData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasOpenActions = data.openActionCount > 0;

    return PremiumCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.15),
                    ),
                  ),
                  child: const Icon(
                    Icons.tune_rounded,
                    color: AppColors.primary,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.controlTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        data.controlSubtitle,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                StatusBadge(
                  label: hasOpenActions
                      ? '${data.openActionCount} need action'
                      : 'All clear',
                  color: hasOpenActions
                      ? AppColors.primaryBright
                      : AppColors.primary,
                ),
              ],
            ),
            if (data.summaryCells.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSoft,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.stroke),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final largeText =
                        MediaQuery.textScalerOf(context).scale(1) > 1.3;
                    if (constraints.maxWidth < 260 || largeText) {
                      return Wrap(
                        spacing: 14,
                        runSpacing: 10,
                        children: [
                          for (final cell in data.summaryCells)
                            _AdminSummaryCellView(data: cell, centered: false),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        for (
                          var index = 0;
                          index < data.summaryCells.length;
                          index++
                        ) ...[
                          if (index > 0)
                            Container(
                              width: 1,
                              height: 30,
                              margin: const EdgeInsets.symmetric(horizontal: 6),
                              color: AppColors.stroke,
                            ),
                          Expanded(
                            child: _AdminSummaryCellView(
                              data: data.summaryCells[index],
                              centered: true,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
            if (data.queues.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (var index = 0; index < data.queues.length; index++) ...[
                if (index > 0) const Divider(height: 1, color: AppColors.stroke),
                _AdminOperationalQueueTile(item: data.queues[index]),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _AdminSummaryCellView extends StatelessWidget {
  const _AdminSummaryCellView({required this.data, required this.centered});

  final _AdminSummaryCellData data;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            data.value,
            maxLines: 1,
            style: theme.textTheme.titleSmall?.copyWith(
              color: data.accentColor,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          data.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: theme.textTheme.labelSmall?.copyWith(
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w700,
            fontSize: 10.5,
          ),
        ),
      ],
    );
  }
}

class _AdminOperationalQueueTile extends StatelessWidget {
  const _AdminOperationalQueueTile({required this.item});

  final _AdminOperationalQueueData item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  item.color.withValues(alpha: 0.14),
                  item.color.withValues(alpha: 0.06),
                ],
              ),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: item.color.withValues(alpha: 0.16)),
            ),
            child: Icon(item.icon, color: item.color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusBadge(label: item.badgeLabel, color: item.badgeColor),
          if (item.onTap != null) ...[
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textMuted,
            ),
          ],
        ],
      ),
    );

    if (item.onTap == null) return row;
    return InkWell(
      onTap: item.onTap,
      borderRadius: BorderRadius.circular(16),
      child: row,
    );
  }
}

class _AdminTrendSeriesConfig {
  const _AdminTrendSeriesConfig({
    required this.id,
    required this.tabLabel,
    required this.tabIcon,
    required this.chartTitle,
    required this.chartSubtitle,
    required this.summaryBadgeLabel,
    required this.summaryBadgeColor,
    required this.accentColor,
    required this.points,
    this.unit = '',
    this.unitPrefix = '',
    required this.emptyMessage,
  });

  final String id;
  final String tabLabel;
  final IconData tabIcon;
  final String chartTitle;
  final String chartSubtitle;
  final String summaryBadgeLabel;
  final Color summaryBadgeColor;
  final Color accentColor;
  final List<MetricChartPoint> points;
  final String unit;
  final String unitPrefix;
  final String emptyMessage;
}

class _AdminTabbedTrendCard extends StatefulWidget {
  const _AdminTabbedTrendCard({
    super.key,
    required this.periodLabel,
    required this.series,
  });

  final String periodLabel;
  final List<_AdminTrendSeriesConfig> series;

  @override
  State<_AdminTabbedTrendCard> createState() => _AdminTabbedTrendCardState();
}

class _AdminTabbedTrendCardState extends State<_AdminTabbedTrendCard> {
  int _selectedIndex = 0;

  @override
  void didUpdateWidget(covariant _AdminTabbedTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex >= widget.series.length) {
      _selectedIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.series.isEmpty) return const SizedBox.shrink();
    final safeIndex = _selectedIndex.clamp(0, widget.series.length - 1);
    final activeSeries = widget.series[safeIndex];

    return PremiumCard(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.series.length > 1) ...[
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.stroke),
                ),
                child: Row(
                  children: [
                    for (var index = 0; index < widget.series.length; index++)
                      Expanded(
                        child: _AdminTrendTabPill(
                          label: widget.series[index].tabLabel,
                          icon: widget.series[index].tabIcon,
                          active: safeIndex == index,
                          onTap: () => setState(() => _selectedIndex = index),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                final badge = StatusBadge(
                  label: activeSeries.summaryBadgeLabel,
                  color: activeSeries.summaryBadgeColor,
                );
                final label = Text(
                  widget.periodLabel,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                );
                if (constraints.maxWidth < 260) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [label, const SizedBox(height: 6), badge],
                  );
                }
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: label),
                    const SizedBox(width: 8),
                    badge,
                  ],
                );
              },
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1, color: AppColors.stroke),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: MetricTrendChart(
                key: ValueKey<String>(activeSeries.id),
                embedded: true,
                title: activeSeries.chartTitle,
                subtitle: activeSeries.chartSubtitle,
                points: activeSeries.points,
                accentColor: activeSeries.accentColor,
                unit: activeSeries.unit,
                unitPrefix: activeSeries.unitPrefix,
                emptyMessage: activeSeries.emptyMessage,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminTrendTabPill extends StatelessWidget {
  const _AdminTrendTabPill({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: '$label tab',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 42),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: active ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: active
                ? Border.all(color: AppColors.primaryBright, width: 1.2)
                : null,
            boxShadow: active
                ? [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.22),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color: active ? Colors.white : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: active ? Colors.white : AppColors.textSecondary,
                    fontWeight: active ? FontWeight.w900 : FontWeight.w700,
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

class _AdminBranchSnapshotsCard extends StatelessWidget {
  const _AdminBranchSnapshotsCard({
    required this.snapshots,
    required this.canSeeMembers,
    required this.canSeeAttendance,
    required this.canSeeBilling,
  });

  final List<Map<String, dynamic>> snapshots;
  final bool canSeeMembers;
  final bool canSeeAttendance;
  final bool canSeeBilling;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.78)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          for (var i = 0; i < snapshots.length; i++) ...[
            if (i > 0) const Divider(height: 18, color: AppColors.stroke),
            Builder(
              builder: (context) {
                final snapshot = snapshots[i];
                final active = snapshot['is_active'] != false;
                final details = <String>[
                  if (canSeeMembers)
                    '${snapshot['members_count'] ?? 0} members',
                  if (canSeeAttendance)
                    '${snapshot['today_check_ins'] ?? 0} today',
                  if (canSeeBilling)
                    'Dues ${_formatCurrency(snapshot['pending_dues'] ?? 0)}',
                ];
                return Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppColors.primary.withValues(alpha: 0.12),
                            AppColors.primaryBright.withValues(alpha: 0.06),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(17),
                      ),
                      child: const Icon(
                        Icons.storefront_rounded,
                        color: AppColors.primary,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            snapshot['name']?.toString() ?? 'Branch',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w900,
                                ),
                          ),
                          if (details.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              details.join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(
                      label: active ? 'Active' : 'Inactive',
                      color: active ? AppColors.primary : AppColors.accentPurple,
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickDashboardAction {
  const _QuickDashboardAction({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final VoidCallback onPressed;
}

class _DashboardSectionPanel extends StatelessWidget {
  const _DashboardSectionPanel({
    required this.title,
    this.icon = Icons.bolt_rounded,
    this.accentColor = AppColors.primary,
    this.actionLabel,
    this.onAction,
    this.lines = const [],
    this.items = const [],
    this.emptyTitle,
    this.emptyMessage,
  });

  final String title;
  final IconData icon;
  final Color accentColor;
  final String? actionLabel;
  final VoidCallback? onAction;
  final List<String> lines;
  final List<_DashboardLineItem> items;
  final String? emptyTitle;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context) {
    final fullWidth = MediaQuery.sizeOf(context).width < 980;
    final theme = Theme.of(context);
    return SizedBox(
      width: fullWidth ? double.infinity : 370,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.90),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: AppColors.stroke.withValues(alpha: 0.76)),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadow.withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                if (actionLabel != null && onAction != null)
                  TextButton(
                    onPressed: onAction,
                    child: Text(
                      actionLabel!,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
              ],
            ),
            if (lines.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (var i = 0; i < lines.length; i++) ...[
                if (i > 0) const Divider(height: 16, color: AppColors.stroke),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        lines[i],
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
            if (items.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (var i = 0; i < items.length; i++)
                _DashboardLineItemRow(
                  item: items[i],
                  accentColor: accentColor,
                  showDivider: i < items.length - 1,
                ),
            ],
            if (lines.isEmpty && items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(icon, color: accentColor, size: 19),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (emptyTitle != null)
                            Text(
                              emptyTitle!,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          Text(
                            emptyMessage ?? 'No data available yet.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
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
}

class _DashboardLineItem {
  const _DashboardLineItem({
    required this.title,
    required this.subtitle,
    this.trailing,
    this.icon = Icons.bolt_rounded,
  });

  final String title;
  final String subtitle;
  final String? trailing;
  final IconData icon;
}

class _DashboardLineItemRow extends StatelessWidget {
  const _DashboardLineItemRow({
    required this.item,
    required this.accentColor,
    required this.showDivider,
  });

  final _DashboardLineItem item;
  final Color accentColor;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      accentColor.withValues(alpha: 0.12),
                      accentColor.withValues(alpha: 0.06),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(item.icon, color: accentColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.trailing != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: accentColor.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Text(
                    item.trailing!,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: accentColor,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (showDivider) const Divider(height: 1, color: AppColors.stroke),
      ],
    );
  }
}

class _AdminSetupSlimPill extends StatelessWidget {
  const _AdminSetupSlimPill({
    required this.onboarding,
    required this.visibleDestinationTitles,
    required this.onContinueStep,
    this.onOpenChecklist,
    this.onDismiss,
  });

  final Map<String, dynamic> onboarding;
  final Set<String> visibleDestinationTitles;
  final ValueChanged<String> onContinueStep;
  final VoidCallback? onOpenChecklist;
  final VoidCallback? onDismiss;

  bool _canAccessStep(Map<String, dynamic> step) {
    final targetTitle = _onboardingStepTargetTitle(
      step['key']?.toString() ?? '',
    );
    return visibleDestinationTitles.contains(targetTitle);
  }

  @override
  Widget build(BuildContext context) {
    final steps = (onboarding['steps'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map(Map<String, dynamic>.from)
        .toList();
    final completedCount =
        (onboarding['completed_count'] as num?)?.toInt() ??
        steps.where((step) => step['completed'] == true).length;
    final totalSteps =
        (onboarding['total_steps'] as num?)?.toInt() ?? steps.length;
    final nextStep = steps.cast<Map<String, dynamic>?>().firstWhere(
      (step) =>
          step != null &&
          (step['completed'] as bool?) != true &&
          _canAccessStep(step),
      orElse: () => null,
    );

    final label = nextStep != null
        ? 'Setup $completedCount/$totalSteps · Continue: ${nextStep['label']?.toString() ?? 'Next step'}'
        : 'Setup $completedCount/$totalSteps · View setup checklist';

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.85)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(999),
                  right: Radius.circular(999),
                ),
                onTap:
                    onOpenChecklist ??
                    (nextStep != null
                        ? () => onContinueStep(
                            nextStep['key']?.toString() ?? '',
                          )
                        : null),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.11),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.checklist_rounded,
                              size: 14,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '$completedCount/$totalSteps',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w900,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                              ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: AppColors.primaryBright,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (onDismiss != null) ...[
              Container(
                width: 1,
                height: 20,
                color: AppColors.stroke.withValues(alpha: 0.8),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: IconButton(
                  tooltip: 'Dismiss setup reminder',
                  onPressed: onDismiss,
                  constraints: const BoxConstraints.tightFor(
                    width: 34,
                    height: 34,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GymOnboardingCard extends StatelessWidget {
  const _GymOnboardingCard({
    required this.onboarding,
    required this.visibleDestinationTitles,
    required this.onOpenStep,
    this.embeddedInSheet = false,
  });

  final Map<String, dynamic> onboarding;
  final Set<String> visibleDestinationTitles;
  final ValueChanged<String> onOpenStep;
  final bool embeddedInSheet;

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
    final completedCount =
        onboarding['completed_count'] ??
        steps.where((step) => step['completed'] == true).length;
    final totalSteps = onboarding['total_steps'] ?? steps.length;
    final progress =
        ((onboarding['progress_percent'] as num?)?.toDouble() ??
            (steps.isEmpty
                ? 0
                : (steps.where((step) => step['completed'] == true).length /
                          steps.length) *
                      100)) /
        100;
    final nextStep = steps.cast<Map<String, dynamic>?>().firstWhere(
      (step) =>
          step != null &&
          (step['completed'] as bool?) != true &&
          _canAccessStep(step),
      orElse: () => null,
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                embeddedInSheet ? 'Checklist progress' : 'Gym Setup Onboarding',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            StatusBadge(
              label: '$completedCount/$totalSteps done',
              color: AppColors.accent,
            ),
          ],
        ),
        if (!embeddedInSheet) ...[
          const SizedBox(height: 6),
          Text(
            'Complete the core setup checklist before handing the workspace to the full team.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            minHeight: 8,
            value: progress.clamp(0.0, 1.0),
            backgroundColor: AppColors.stroke.withValues(alpha: 0.7),
            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.stroke),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color:
                        ((steps[i]['completed'] as bool? ?? false)
                                ? AppColors.success
                                : AppColors.warning)
                            .withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    (steps[i]['completed'] as bool? ?? false)
                        ? Icons.check_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: (steps[i]['completed'] as bool? ?? false)
                        ? AppColors.success
                        : AppColors.warning,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    steps[i]['label']?.toString() ?? 'Setup step',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (!(steps[i]['completed'] as bool? ?? false) &&
                    _canAccessStep(steps[i]))
                  TextButton(
                    onPressed: () =>
                        onOpenStep(steps[i]['key']?.toString() ?? ''),
                    child: const Text('Open'),
                  ),
              ],
            ),
          ),
        ],
        if (nextStep != null) ...[
          const SizedBox(height: 10),
          GradientButton(
            label:
                'Continue: ${nextStep['label']?.toString() ?? 'Next setup step'}',
            onPressed: () => onOpenStep(nextStep['key']?.toString() ?? ''),
            expanded: true,
          ),
        ],
      ],
    );

    if (embeddedInSheet) {
      return Material(type: MaterialType.transparency, child: body);
    }
    return PremiumCard(child: body);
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
  final now = indiaNow();
  final parsed = tryParseIndiaDate(controller.text.trim());
  final minDate = firstDate ?? DateTime(2000);
  final maxDate = lastDate ?? DateTime(now.year + 10, 12, 31);
  var initial = parsed ?? now;
  if (initial.isBefore(minDate)) initial = minDate;
  if (initial.isAfter(maxDate)) initial = maxDate;
  final picked = await showDatePicker(
    currentDate: indiaToday(),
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
  final now = indiaNow();
  final raw = controller.text.trim();
  final parsed = tryParseIndiaDate(raw.replaceFirst(' ', 'T')) ?? now;
  final date = await showDatePicker(
    currentDate: indiaToday(),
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
  final combined = indiaDateTime(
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
  // ignore: unused_element
  const _PaymentsAndDuesSection({
    required this.appUser,
    required this.repository,
    required this.onOpenForm,
    required this.onOpenMemberDetail,
    required this.canCollectPayment,
    required this.initialTab,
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
      final stamp = DateFormat('yyyy-MM-dd').format(indiaNow());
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
      text: DateFormat('yyyy-MM-dd HH:mm:ss').format(indiaNow()),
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
    text: DateFormat('yyyy-MM-dd').format(indiaNow()),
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

enum _AttendanceWorkspaceTab { today, history }

class _AttendanceWorkspaceSection extends StatefulWidget {
  const _AttendanceWorkspaceSection({
    super.key,
    required this.appUser,
    required this.repository,
    required this.canManageAttendance,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final bool canManageAttendance;

  @override
  State<_AttendanceWorkspaceSection> createState() =>
      _AttendanceWorkspaceSectionState();
}

class _AttendanceWorkspaceSectionState
    extends State<_AttendanceWorkspaceSection> {
  _AttendanceWorkspaceTab _selectedTab = _AttendanceWorkspaceTab.today;
  int _todayRequest = 0;
  int _historyRequest = 0;
  String? _optionsError;
  String? _todayError;
  String? _historyError;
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
  int? _todayTotal;
  List<Map<String, dynamic>> _currentPresence = const [];
  int? _pendingCorrectionsCount;
  bool _busy = false;
  String? _error;
  String? _successMessage;
  final TextEditingController _historySearchController =
      TextEditingController();
  final TextEditingController _startDateController = TextEditingController();
  final TextEditingController _endDateController = TextEditingController();
  int? get _selectedBranchId => widget.repository.activeBranchId;
  int? _selectedMemberId;
  String _selectedMethod = '';

  bool get _canManageAttendance => widget.canManageAttendance;

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  @override
  void dispose() {
    _historySearchController.dispose();
    _startDateController.dispose();
    _endDateController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _optionsError = null;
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
      });
      await Future.wait([_loadToday(), _loadHistory()]);
    } catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() => _optionsError = userFacingError(exception));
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
    if (!reset && (_loadingToday || _loadingMoreToday || !_todayHasMore)) {
      return;
    }
    final request = ++_todayRequest;
    final query = _visitQuery;
    final page = reset ? 1 : _todayPage + 1;
    setState(() {
      _loadingToday = reset;
      _loadingMoreToday = !reset;
      _todayError = null;
    });
    try {
      final future = widget.repository.fetchGymAttendanceTodayOverview(
        page: page,
        queryParameters: query,
      );
      final hasFilters = query.length > 1;
      final responses = await Future.wait([
        future,
        if (reset && hasFilters)
          widget.repository.fetchGymAttendanceTodayOverview(
            perPage: 1,
            queryParameters: {'branch_id': _selectedBranchId},
          ),
      ]);
      if (!mounted || request != _todayRequest) return;
      final overview = responses.first;
      final response =
          overview['page'] as PaginatedResponse<Map<String, dynamic>>;
      final summary = responses.last;
      setState(() {
        _currentPresence =
            (summary['current_presence'] as List<Map<String, dynamic>>?) ??
            const [];
        _pendingCorrectionsCount =
            (summary['pending_corrections_count'] as int?) ?? 0;
        if (reset || !hasFilters) {
          _todayTotal =
              (summary['page'] as PaginatedResponse<Map<String, dynamic>>)
                  .total;
        }
        _todayItems = reset
            ? response.items
            : _mergeTodayItems(_todayItems, response.items);
        _todayPage = response.currentPage;
        _todayLastPage = response.lastPage;
      });
    } catch (exception) {
      if (mounted && request == _todayRequest) {
        setState(() => _todayError = userFacingError(exception));
      }
    } finally {
      if (mounted && request == _todayRequest) {
        setState(() {
          _loadingToday = false;
          _loadingMoreToday = false;
        });
      }
    }
  }

  bool get _historyHasMore => _historyPage < _historyLastPage;

  Future<void> _loadHistory({bool reset = true}) async {
    if (!reset && (_loadingHistory || !_historyHasMore)) return;
    final request = ++_historyRequest;
    final page = reset ? 1 : _historyPage + 1;
    setState(() {
      _loadingHistory = true;
      _historyError = null;
    });
    try {
      final response = await widget.repository.fetchGymAttendance(
        page: page,
        perPage: 20,
        queryParameters: {
          ..._visitQuery,
          if (_startDateController.text.isNotEmpty)
            'start_date': _startDateController.text,
          if (_endDateController.text.isNotEmpty)
            'end_date': _endDateController.text,
        },
      );
      if (!mounted || request != _historyRequest) return;
      setState(() {
        _historyItems = reset
            ? response.items
            : [..._historyItems, ...response.items];
        _historyPage = response.currentPage;
        _historyLastPage = response.lastPage;
      });
    } catch (exception) {
      if (mounted && request == _historyRequest) {
        setState(() => _historyError = userFacingError(exception));
      }
    } finally {
      if (mounted && request == _historyRequest) {
        setState(() => _loadingHistory = false);
      }
    }
  }

  Future<void> _refreshActiveTab() async {
    if (_optionsError != null) {
      await _loadOptions();
    } else if (_selectedTab == _AttendanceWorkspaceTab.today) {
      await _loadToday();
    } else if (_selectedTab == _AttendanceWorkspaceTab.history) {
      await _loadHistory();
    }
  }

  bool _isOpenVisit(Map<String, dynamic> item) {
    if (item['checked_out_at'] != null) return false;
    final id = item['id'];
    if (id == null) return false;
    if (_currentPresence.isNotEmpty) {
      return _currentPresence.any(
        (presence) =>
            presence['id']?.toString() == id.toString() ||
            presence['attendance_log_id']?.toString() == id.toString(),
      );
    }
    final windowEndRaw = item['attendance_window_ends_at']?.toString();
    final windowEnd = windowEndRaw != null && windowEndRaw.isNotEmpty
        ? DateTime.tryParse(windowEndRaw)?.toUtc()
        : null;
    if (windowEnd != null) {
      return windowEnd.isAfter(DateTime.now().toUtc());
    }
    final checkedInRaw = item['checked_in_at']?.toString();
    final checkedIn = checkedInRaw != null && checkedInRaw.isNotEmpty
        ? DateTime.tryParse(checkedInRaw)?.toUtc()
        : null;
    if (checkedIn == null) return false;
    return checkedIn.add(const Duration(hours: 2)).isAfter(DateTime.now().toUtc());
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

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      left: false,
      right: false,
      child: _buildWorkspace(context),
    );
  }

  Widget _buildWorkspace(BuildContext context) {
    final header = _buildOverview(context);
    final today = _selectedTab == _AttendanceWorkspaceTab.today;
    final items = today ? _todayItems : _historyItems;
    final loading = today ? _loadingToday : _loadingHistory;
    final error = today ? _todayError : _historyError;
    final hasMore = today ? _todayHasMore : _historyHasMore;

    return RefreshIndicator(
      onRefresh: _refreshActiveTab,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: header),
          if (_loadingOptions || _optionsError != null)
            SliverToBoxAdapter(
              child: _loadingOptions
                  ? const LoadingState(label: 'Loading attendance workspace…')
                  : ErrorState(message: _optionsError!, onRetry: _loadOptions),
            )
          else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      today ? 'Today’s check-ins' : 'Attendance history',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    _buildSearchBar(showDateFilters: !today),
                  ],
                ),
              ),
            ),
            if (loading && items.isEmpty)
              const SliverToBoxAdapter(
                child: LoadingState(label: 'Loading check-ins…'),
              )
            else if (loading)
              const SliverToBoxAdapter(child: LinearProgressIndicator())
            else if (error != null)
              SliverToBoxAdapter(
                child: ErrorState(message: error, onRetry: _refreshActiveTab),
              )
            else if (items.isEmpty)
              SliverToBoxAdapter(child: _buildEmptyCheckIns(context, today)),
            if (error == null)
              SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return _AttendanceLogCard(
                    item: item,
                    onCheckout: today && _canManageAttendance && _isOpenVisit(item)
                        ? () => _checkoutVisit(item)
                        : null,
                    checkoutBusy: _busy,
                  );
                },
              ),
            if (hasMore && error == null)
              SliverToBoxAdapter(
                child: Center(
                  child: GradientButton(
                    label: 'Load more check-ins',
                    icon: Icons.expand_more_rounded,
                    variant: GradientButtonVariant.secondary,
                    loading: today ? _loadingMoreToday : _loadingHistory,
                    onPressed: today
                        ? () => _loadToday(reset: false)
                        : () => _loadHistory(reset: false),
                  ),
                ),
              ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }

  Widget _buildOverview(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Today', style: theme.titleMedium),
              const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildMetric(theme, 'Check-ins', _todayTotal),
                    const VerticalDivider(width: 1, color: AppColors.stroke),
                    _buildMetric(
                      theme,
                      'In gym now',
                      _todayTotal == null ? null : _currentPresence.length,
                    ),
                    const VerticalDivider(width: 1, color: AppColors.stroke),
                    _buildMetric(theme, 'Corrections', _pendingCorrectionsCount),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.stroke),
        const SizedBox(height: 12),
        if (_canManageAttendance) ...[
          GradientButton(
            label: 'Manual check-in',
            icon: Icons.person_add_alt_1_rounded,
            expanded: true,
            onPressed: _loadingOptions || _optionsError != null
                ? null
                : _openManualCheckIn,
          ),
          const SizedBox(height: 8),
        ],
        GradientButton(
          label: 'Corrections',
          icon: Icons.fact_check_outlined,
          variant: GradientButtonVariant.secondary,
          expanded: true,
          onPressed: _openCorrections,
        ),
        if (_successMessage != null || _error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error ?? _successMessage!,
            style: theme.bodySmall?.copyWith(
              color: _error == null ? AppColors.success : AppColors.error,
            ),
          ),
        ],
        const SizedBox(height: 12),
        AtlasPillTabBar(
          surface: AppColors.surfaceOverlay,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            _buildTab(
              _AttendanceWorkspaceTab.today,
              'Today',
              Icons.today_rounded,
            ),
            _buildTab(
              _AttendanceWorkspaceTab.history,
              'History',
              Icons.history_rounded,
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildMetric(TextTheme theme, String label, int? value) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(value?.toString() ?? '—', style: theme.headlineMedium),
            Text(label, style: theme.bodySmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  AtlasPillTab _buildTab(
    _AttendanceWorkspaceTab tab,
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
      onTap: () {
        if (_selectedTab == tab) return;
        setState(() => _selectedTab = tab);
        if (!_loadingOptions && _optionsError == null) _refreshActiveTab();
      },
    );
  }

  Widget _attendanceIcon(IconData icon, {double size = 36}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 21, color: AppColors.primary),
    );
  }

  Widget _buildEmptyCheckIns(BuildContext context, bool today) {
    final filtering = _hasListFilters || (!today && _hasDateFilters);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          _attendanceIcon(
            today ? Icons.qr_code_scanner_rounded : Icons.history_rounded,
          ),
          const SizedBox(height: 6),
          Text(
            filtering
                ? 'No matching check-ins'
                : today
                ? 'No check-ins yet'
                : 'No attendance history',
            style: Theme.of(context).textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          Text(
            filtering
                ? 'Try another search or filter.'
                : 'New entries will appear here.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Future<void> _openCorrections() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AttendanceCorrectionsView(
      appUser: widget.appUser,
      repository: widget.repository,
      members: _members,
      selectedBranchId: _selectedBranchId,
      showAsSheet: true,
      onChanged: () {
        if (!mounted) return;
        _loadToday();
        if (_selectedTab == _AttendanceWorkspaceTab.history) _loadHistory();
      },
    ),
  );

  Future<void> _openManualCheckIn() async {
    final saved = await showManualCheckInSheet(
      context,
      repository: widget.repository,
      branches: _branches,
      members: _members,
      fallbackGymId: widget.appUser.gyms.length == 1
          ? attendanceRecordId(widget.appUser.gyms.first['id'])
          : null,
    );
    if (saved != true || !mounted) return;
    setState(() {
      _error = null;
      _successMessage = 'Manual check-in recorded.';
    });
    await Future.wait([_loadToday(), _loadHistory()]);
  }

  bool get _hasListFilters =>
      _selectedMemberId != null ||
      _selectedMethod.isNotEmpty ||
      _historySearchController.text.trim().isNotEmpty;

  bool get _hasDateFilters =>
      _startDateController.text.isNotEmpty ||
      _endDateController.text.isNotEmpty;

  Map<String, dynamic> get _visitQuery => {
    'branch_id': _selectedBranchId,
    if (_selectedMemberId != null) 'member_id': _selectedMemberId,
    if (_selectedMethod.isNotEmpty) 'check_in_method': _selectedMethod,
    if (_historySearchController.text.trim().isNotEmpty)
      'member_search': _historySearchController.text.trim(),
  };

  Widget _buildSearchBar({required bool showDateFilters}) {
    final filtersApplied =
        _selectedMemberId != null ||
        _selectedMethod.isNotEmpty ||
        (showDateFilters && _hasDateFilters);
    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _historySearchController,
            builder: (context, value, _) => TextField(
              controller: _historySearchController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _refreshActiveTab(),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search name or email',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: value.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _historySearchController.clear();
                          _refreshActiveTab();
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        AdminHeaderActionButton(
          icon: filtersApplied ? Icons.filter_alt_rounded : Icons.tune_rounded,
          tooltip: filtersApplied
              ? 'Attendance filters applied'
              : 'Attendance filters',
          onTap: () => _openFilters(showDateFilters: showDateFilters),
        ),
      ],
    );
  }

  Future<void> _openFilters({required bool showDateFilters}) async {
    final start = TextEditingController(text: _startDateController.text);
    final end = TextEditingController(text: _endDateController.text);
    var startDate = start.text;
    var endDate = end.text;
    var memberId = _selectedMemberId;
    var method = _selectedMethod;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [start, end],
        child: StatefulBuilder(
          builder: (context, updateSheet) {
            final invalidRange =
                start.text.isNotEmpty &&
                end.text.isNotEmpty &&
                start.text.compareTo(end.text) > 0;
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
                    24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 5,
                          decoration: BoxDecoration(
                            color: AppColors.textSecondary.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Attendance filters',
                              style: theme.headlineSmall,
                            ),
                          ),
                          const AdminSheetCloseButton(
                            tooltip: 'Close attendance filters',
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Find check-ins in the current gym and branch.',
                        style: theme.bodyMedium,
                      ),
                      const SizedBox(height: 20),
                      AttendanceMemberField(
                        member: memberId == null
                            ? null
                            : _members.where(
                                (member) =>
                                    attendanceRecordId(member['id']) == memberId,
                              ).firstOrNull,
                        placeholder: 'All members',
                        onTap: () async {
                          final selected = await showAttendanceMemberPicker(
                            context,
                            members: _members,
                            selectedId: memberId,
                            allowAll: true,
                          );
                          if (!context.mounted || selected == null) return;
                          updateSheet(
                            () => memberId = attendanceRecordId(selected['id']),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: method,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Check-in method',
                          prefixIcon: Icon(Icons.how_to_reg_outlined),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: '',
                            child: Text('All methods'),
                          ),
                          DropdownMenuItem(
                            value: 'manual',
                            child: Text('Manual'),
                          ),
                          DropdownMenuItem(
                            value: 'biometric',
                            child: Text('Biometric'),
                          ),
                          DropdownMenuItem(
                            value: 'smart_attendance',
                            child: Text('Smart Hub / BLE'),
                          ),
                        ],
                        onChanged: (value) => method = value ?? '',
                      ),
                      if (showDateFilters) ...[
                        const SizedBox(height: 20),
                        Text('Date range', style: theme.titleMedium),
                        const SizedBox(height: 12),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final startField = _buildFilterDate(
                              context, 'Start date', start, updateSheet,
                            );
                            final endField = _buildFilterDate(
                              context, 'End date', end, updateSheet,
                            );
                            final sideBySide = constraints.maxWidth >= 300 &&
                                MediaQuery.textScalerOf(context).scale(14) <= 18;
                            return sideBySide
                                ? Row(
                                    children: [
                                      Expanded(child: startField),
                                      const SizedBox(width: 12),
                                      Expanded(child: endField),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      startField,
                                      const SizedBox(height: 12),
                                      endField,
                                    ],
                                  );
                          },
                        ),
                        if (invalidRange) ...[
                          const SizedBox(height: 8),
                          Text(
                            'End date must be on or after start date.',
                            style: theme.bodySmall?.copyWith(color: AppColors.error),
                          ),
                        ],
                      ],
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              onPressed: () => Navigator.pop(sheetContext, false),
                              child: const Text('Clear filters', textAlign: TextAlign.center),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: GradientButton(
                              label: 'Apply filters',
                              icon: Icons.check_rounded,
                              expanded: true,
                              onPressed: invalidRange && showDateFilters
                                  ? null
                                  : () {
                                      startDate = start.text;
                                      endDate = end.text;
                                      Navigator.pop(sheetContext, true);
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
          },
        ),
      ),
    );
    if (!mounted || applied == null) return;
    setState(() {
      _selectedMemberId = applied ? memberId : null;
      _selectedMethod = applied ? method : '';
      if (showDateFilters) {
        _startDateController.text = applied ? startDate : '';
        _endDateController.text = applied ? endDate : '';
      }
    });
    await _refreshActiveTab();
  }

  Widget _buildFilterDate(
    BuildContext context,
    String label,
    TextEditingController controller,
    StateSetter updateSheet,
  ) {
    return TextFormField(
      controller: controller,
      style: Theme.of(context).textTheme.bodyMedium,
      readOnly: true,
      onTap: () => _pickIsoDateInto(
        context,
        controller,
        onChanged: () => updateSheet(() {}),
      ),
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear ${label.toLowerCase()}',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => updateSheet(controller.clear),
              ),
      ),
    );
  }
}

class _AttendanceLogCard extends StatelessWidget {
  const _AttendanceLogCard({
    required this.item,
    this.onCheckout,
    this.checkoutBusy = false,
  });

  final Map<String, dynamic> item;
  final VoidCallback? onCheckout;
  final bool checkoutBusy;

  @override
  Widget build(BuildContext context) {
    final member = _recordMap(item['member']);
    final memberName = member['name']?.toString() ?? 'Member';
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

    final theme = Theme.of(context).textTheme;
    final notes = item['notes']?.toString().trim() ?? '';
    final checkedBy = checkedInBy['name']?.toString() ?? 'System';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: memberName,
        subtitle: branch['name']?.toString() ?? 'Branch not available',
        icon: methodIcon,
        leading: AttendanceMemberAvatar(member: member, name: memberName),
        badge: StatusBadge(label: methodLabel, color: methodColor),
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _visitMetric(
                    theme,
                    'Check-in',
                    _formatDateTime(item['checked_in_at']),
                  ),
                  const VerticalDivider(width: 1, color: AppColors.stroke),
                  const SizedBox(width: 12),
                  _visitMetric(
                    theme,
                    'Check-out',
                    checkedOutAt == null
                        ? 'Open visit'
                        : _formatDateTime(checkedOutAt),
                    subtitle: checkedOutAt == null
                        ? 'Auto-out at 2h max'
                        : (item['checkout_source'] == 'system_auto' ||
                                  item['auto_checked_out'] == true)
                              ? 'Auto · 2h max'
                              : null,
                  ),
                ],
              ),
            ),
            const Divider(height: 16, color: AppColors.stroke),
            Text('Checked by $checkedBy', style: theme.bodySmall),
            if (item['last_presence_at'] != null) ...[
              const SizedBox(height: 4),
              Text(
                'Last seen: ${_formatDateTime(item['last_presence_at'])}',
                style: theme.bodySmall,
              ),
            ],
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(notes, style: theme.bodySmall),
            ],
          ],
        ),
        actions: onCheckout == null
            ? null
            : Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: checkoutBusy ? null : onCheckout,
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text('Check out'),
                ),
              ),
      ),
    );
  }

  Widget _visitMetric(
    TextTheme theme,
    String label,
    String value, {
    String? subtitle,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.bodySmall),
          const SizedBox(height: 4),
          Text(value, style: theme.titleSmall),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: theme.labelSmall?.copyWith(color: AppColors.textMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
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
      final stamp = DateFormat('yyyyMMdd-HHmm').format(indiaNow());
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
      final parsedDate = tryParseIndiaDate(rawDate);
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
    final overviewReportSeries = <_AdminTrendSeriesConfig>[
      if (singleSeriesPoints.isEmpty && overviewAttendancePoints.isNotEmpty)
        () {
          final totalVisits = overviewAttendancePoints.fold<int>(
            0,
            (sum, point) => sum + point.value.round(),
          );
          return _AdminTrendSeriesConfig(
            id: 'attendance',
            tabLabel: 'Attendance',
            tabIcon: Icons.how_to_reg_rounded,
            chartTitle: 'Attendance Trend',
            chartSubtitle: 'Member check-ins across selected period',
            summaryBadgeLabel:
                '$totalVisits check-in${totalVisits == 1 ? '' : 's'}',
            summaryBadgeColor: AppColors.primary,
            accentColor: AppColors.primaryBright,
            points: overviewAttendancePoints,
            unit: ' check-ins',
            emptyMessage: 'No check-ins recorded in the selected period.',
          );
        }(),
      if (singleSeriesPoints.isEmpty && overviewRevenuePoints.isNotEmpty)
        () {
          final totalRevenue = overviewRevenuePoints.fold<double>(
            0,
            (sum, point) => sum + point.value,
          );
          return _AdminTrendSeriesConfig(
            id: 'revenue',
            tabLabel: 'Collections',
            tabIcon: Icons.payments_rounded,
            chartTitle: 'Revenue Trend',
            chartSubtitle: 'Recorded collections across selected period',
            summaryBadgeLabel: '${_formatCurrency(totalRevenue)} collected',
            summaryBadgeColor: AppColors.accentPurple,
            accentColor: AppColors.accentPurple,
            points: overviewRevenuePoints,
            unitPrefix: '₹',
            emptyMessage: 'No collections recorded in the selected period.',
          );
        }(),
    ];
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
          unitPrefix: _reportKey == 'revenue' ? '₹' : '',
          unit: _reportKey == 'revenue'
              ? ''
              : (_report['chart_unit']?.toString().trim().isNotEmpty == true
                    ? ' ${_report['chart_unit']!.toString().trim()}'
                    : ''),
        ),
      if (overviewReportSeries.isNotEmpty)
        _AdminTabbedTrendCard(
          key: const ValueKey('admin-reports-trend-card'),
          periodLabel: 'Selected period total',
          series: overviewReportSeries,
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
    this.memberBranchName,
    this.memberTrainerName,
    required this.onOpenMemberDetail,
    required this.onCollectPayment,
    required this.onSetCustomFee,
    required this.onMarkAttendance,
    required this.onAssignTrainer,
    required this.onRenewMembership,
    required this.onSendReminder,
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
  final String? memberBranchName;
  final String? memberTrainerName;
  final VoidCallback onOpenMemberDetail;
  final VoidCallback onCollectPayment;
  final VoidCallback onSetCustomFee;
  final VoidCallback onMarkAttendance;
  final VoidCallback onAssignTrainer;
  final VoidCallback onRenewMembership;
  final VoidCallback onSendReminder;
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
        branchName: memberProfile['branch_name']?.toString() ?? memberBranchName,
        trainerName: memberProfile['assigned_trainer_name']?.toString() ?? memberTrainerName,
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
    this.branchName,
    this.trainerName,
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
  final String? branchName;
  final String? trainerName;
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
    final colors = Theme.of(context).colorScheme;
    final dueAmount = _toDouble(
      memberProfile['due_amount'] ?? item['due_amount'],
    );
    final trainerAssigned = memberProfile['assigned_trainer_user_id'] != null;
    final membershipStatus = _dashboardTitleCase(
      memberProfile['membership_status']?.toString() ?? 'Unknown',
    );
    final expiry = tryParseIndiaDate(
      memberProfile['membership_expires_on']?.toString() ?? '',
    );
    final engagement = _recordMap(item['engagement_score']);
    final category = engagement['category']?.toString();
    final score = (engagement['score'] as num?)?.toInt();
    final lastCheckIn = (engagement['days_since_last_check_in'] as num?)
        ?.toInt();
    final canCollect = _canAny(['payment.manage', 'collect_payment']);
    final canCheckIn = _canAny(['attendance.manage', 'manage_attendance']);
    final showCollect = canCollect && dueAmount > 0;
    final actions = <({String label, IconData icon, VoidCallback run})>[
      if (canCollect && !showCollect)
        (
          label: 'Collect payment',
          icon: Icons.payments_outlined,
          run: onCollectPayment,
        ),
      if (_canAny(['member.manage', 'manage_members']))
        (
          label: 'Assign trainer',
          icon: Icons.person_add_alt_1_rounded,
          run: onAssignTrainer,
        ),
      if (_canAny(['membership.manage']))
        (
          label: 'Assign membership',
          icon: Icons.autorenew_rounded,
          run: onRenewMembership,
        ),
      if (_canAny(['edit_custom_fee']))
        (
          label: 'Set custom fee',
          icon: Icons.tune_rounded,
          run: onSetCustomFee,
        ),
      if (canCheckIn && showCollect)
        (
          label: 'Manual check-in',
          icon: Icons.how_to_reg_outlined,
          run: onMarkAttendance,
        ),
      if (_canAny([
        'announcement.manage',
        'notification.manage',
        'send_announcements',
      ]))
        (
          label: 'Send reminder',
          icon: Icons.notifications_outlined,
          run: onSendReminder,
        ),
    ];

    return AttendanceEntryCard(
      title: title,
      subtitle: [
        subtitle,
        item['phone']?.toString() ?? '',
      ].where((value) => value.trim().isNotEmpty).join(' · '),
      icon: Icons.person_outline_rounded,
      leading: AttendanceMemberAvatar(member: item, name: title),
      badge: StatusBadge(
        label: membershipStatus,
        color: Color.lerp(
          AppColors.statusColor(membershipStatus),
          colors.onSurface,
          0.30,
        ),
      ),
      onTap: onOpenProfile,
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _MemberRosterFact(
                  label: expiry == null ? 'Trainer' : 'Membership ends',
                  value: expiry == null
                      ? trainerName ??
                            (trainerAssigned ? 'Assigned' : 'Unassigned')
                      : DateFormat('d MMM yyyy').format(expiry),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MemberRosterFact(
                  label: 'Last check-in',
                  value: switch (lastCheckIn) {
                    null => '—',
                    0 => 'Today',
                    1 => 'Yesterday',
                    _ => '$lastCheckIn days ago',
                  },
                ),
              ),
            ],
          ),
          if (expiry != null ||
              category != null ||
              dueAmount > 0 ||
              branchName != null) ...[
            const Divider(height: 16, color: AppColors.stroke),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                if (branchName != null)
                  _detail(context, Icons.location_on_outlined, branchName!),
                if (expiry != null)
                  _detail(
                    context,
                    Icons.fitness_center_outlined,
                    trainerName ??
                        (trainerAssigned ? 'Trainer assigned' : 'No trainer'),
                  ),
                if (category != null)
                  _detail(
                    context,
                    Icons.insights_outlined,
                    score == null ? category : '$category · $score/100',
                  ),
                if (dueAmount > 0)
                  _detail(
                    context,
                    Icons.receipt_long_outlined,
                    'Due ${_formatCurrency(dueAmount)}',
                  ),
              ],
            ),
          ],
        ],
      ),
      actions: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          TextButton(
            onPressed: onOpenProfile,
            child: const Text('View profile'),
          ),
          if (showCollect)
            TextButton.icon(
              onPressed: onCollectPayment,
              icon: const Icon(Icons.payments_outlined, size: 17),
              label: const Text('Collect'),
            )
          else if (canCheckIn)
            TextButton.icon(
              onPressed: onMarkAttendance,
              icon: const Icon(Icons.how_to_reg_outlined, size: 17),
              label: const Text('Check in'),
            ),
          if (actions.isNotEmpty)
            PopupMenuButton<int>(
              tooltip: 'Actions for $title',
              onSelected: (index) => actions[index].run(),
              itemBuilder: (_) => [
                for (var i = 0; i < actions.length; i++)
                  PopupMenuItem(
                    value: i,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(actions[i].icon, size: 19),
                      title: Text(actions[i].label),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _detail(BuildContext context, IconData icon, String text) => Text.rich(
    TextSpan(
      children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Icon(icon, size: 15, color: AppColors.textSecondary),
          ),
        ),
        TextSpan(text: text),
      ],
    ),
    style: Theme.of(context).textTheme.bodySmall,
  );
}

class _MemberRosterFact extends StatelessWidget {
  const _MemberRosterFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Text(label, style: theme.bodySmall),
        Text(value, style: theme.titleSmall),
      ],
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

String? _branchNonEmpty(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

bool _branchIsActive(Map<String, dynamic> branch) =>
    branch['status'] == null
        ? branch['is_active'] != false
        : branch['status'] == 'active';

String? _branchLocation(Map<String, dynamic> branch) {
  final address = _branchNonEmpty(branch['address_line']) ??
      _branchNonEmpty(branch['address']);
  if (address != null) return address;
  final area = [branch['city'], branch['state'], branch['pincode']]
      .map(_branchNonEmpty)
      .whereType<String>()
      .join(', ');
  return area.isEmpty ? null : area;
}

Widget _branchStatusBadge(Map<String, dynamic> branch) =>
    StatusBadge(label: _branchIsActive(branch) ? 'Active' : 'Inactive');

class _BranchMetrics extends StatelessWidget {
  const _BranchMetrics(this.branch);

  final Map<String, dynamic> branch;

  @override
  Widget build(BuildContext context) {
    const fields = [
      ('Members', 'member_profiles_count'),
      ('Trainers', 'trainer_profiles_count'),
      ('Check-ins today', 'today_check_ins_count'),
    ];
    final metrics = [
      for (final (label, key) in fields)
        if (branch[key] case final value?)
          (label: label, value: value.toString()),
    ];
    return metrics.isEmpty
        ? const SizedBox.shrink()
        : AdminMetricStrip(metrics: metrics);
  }
}

class _BranchActionMenu extends StatelessWidget {
  const _BranchActionMenu({
    required this.name,
    required this.active,
    this.onEdit,
    this.onToggleStatus,
    this.onDelete,
  });

  final String name;
  final bool active;
  final VoidCallback? onEdit;
  final VoidCallback? onToggleStatus;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'Actions for $name',
    icon: const Icon(Icons.more_vert_rounded),
    onSelected: (action) => action(),
    itemBuilder: (context) => [
      if (onEdit != null)
        PopupMenuItem(value: onEdit, child: const Text('Edit branch')),
      if (onToggleStatus != null)
        PopupMenuItem(
          value: onToggleStatus,
          child: Text(active ? 'Deactivate branch' : 'Activate branch'),
        ),
      if (onDelete != null)
        PopupMenuItem(
          value: onDelete,
          child: Text(
            'Delete branch',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ],
  );
}

class _BranchAvatar extends StatelessWidget {
  const _BranchAvatar({required this.branch});

  final Map<String, dynamic> branch;

  @override
  Widget build(BuildContext context) {
    const fallback = AttendanceEntryIcon(icon: Icons.location_city_outlined);
    final photo = (branch['photo_urls'] as List?)
        ?.map(_branchNonEmpty)
        .whereType<String>()
        .firstOrNull;
    if (photo == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        photo,
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        cacheWidth: (40 * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

class _GymBranchSmartCard extends StatelessWidget {
  const _GymBranchSmartCard({
    required this.item,
    required this.title,
    required this.onViewDetails,
    this.onToggleStatus,
    this.onDelete,
    this.onEdit,
  });

  final Map<String, dynamic> item;
  final String title;
  final VoidCallback onViewDetails;
  final VoidCallback? onToggleStatus;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final facilities = (item['facilities'] as List<dynamic>? ?? const [])
        .map((entry) => _branchNonEmpty(_recordMap(entry)['name']))
        .whereType<String>()
        .toList();
    return AttendanceEntryCard(
      title: title,
      subtitle: _branchLocation(item),
      icon: Icons.location_city_outlined,
      leading: _BranchAvatar(branch: item),
      badge: _branchStatusBadge(item),
      onTap: onViewDetails,
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          _BranchMetrics(item),
          if (facilities.isNotEmpty) ...[
            const Divider(height: 8, color: AppColors.stroke),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in facilities.take(3)) _InlineBadge(label: name),
                if (facilities.length > 3)
                  _InlineBadge(label: '+${facilities.length - 3} facilities'),
              ],
            ),
          ],
        ],
      ),
      actions: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          TextButton(
            onPressed: onViewDetails,
            child: const Text('View branch'),
          ),
          if (onEdit != null || onToggleStatus != null || onDelete != null)
            _BranchActionMenu(
              name: title,
              active: _branchIsActive(item),
              onEdit: onEdit,
              onToggleStatus: onToggleStatus,
              onDelete: onDelete,
            ),
        ],
      ),
    );
  }
}

class _GymBranchDetailSheet extends StatefulWidget {
  const _GymBranchDetailSheet({
    required this.branch,
    required this.repository,
    required this.canEdit,
    required this.onBranchUpdated,
    this.onEdit,
    this.onToggleStatus,
    this.onDelete,
  });

  final Map<String, dynamic> branch;
  final AdminRepository repository;
  final bool canEdit;
  final ValueChanged<Map<String, dynamic>> onBranchUpdated;
  final ValueChanged<Map<String, dynamic>>? onEdit;
  final VoidCallback? onToggleStatus;
  final VoidCallback? onDelete;

  @override
  State<_GymBranchDetailSheet> createState() => _GymBranchDetailSheetState();
}

class _GymBranchDetailSheetState extends State<_GymBranchDetailSheet> {
  late Map<String, dynamic> _branch = Map<String, dynamic>.from(widget.branch);
  int _tab = 0;
  bool _openedPhotos = false;

  @override
  Widget build(BuildContext context) {
    final name = _branchNonEmpty(_branch['name']) ?? 'Branch';
    final address = _branchLocation(_branch);
    final theme = Theme.of(context).textTheme;
    return AttendanceSheetFrame(
      title: 'Branch details',
      dividerColor: AppColors.stroke,
      child: DefaultTabController(
        length: 3,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            ColoredBox(
              color: AppColors.surfaceMuted,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 8, 16),
                child: Row(
                  children: [
                    _BranchAvatar(branch: _branch),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(name, style: theme.headlineSmall),
                          if (address != null)
                            Text(address, style: theme.bodySmall),
                          _branchStatusBadge(_branch),
                        ],
                      ),
                    ),
                    if (widget.onEdit != null)
                      IconButton(
                        tooltip: 'Edit branch',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => widget.onEdit?.call(_branch),
                      ),
                    if (widget.onToggleStatus != null || widget.onDelete != null)
                      _BranchActionMenu(
                        name: name,
                        active: _branchIsActive(_branch),
                        onToggleStatus: widget.onToggleStatus,
                        onDelete: widget.onDelete,
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TabBar(
                dividerColor: AppColors.stroke,
                indicatorSize: TabBarIndicatorSize.label,
                indicator: const UnderlineTabIndicator(
                  borderSide: BorderSide(width: 2, color: AppColors.primary),
                ),
                indicatorColor: AppColors.primary,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                labelColor: AppColors.primaryBright,
                unselectedLabelColor: AppColors.textSecondary,
                onTap: (index) => setState(() {
                  _tab = index;
                  _openedPhotos |= index == 2;
                }),
                tabs: const [
                  Tab(child: Text('Overview', textAlign: TextAlign.center)),
                  Tab(child: Text('Facilities', textAlign: TextAlign.center)),
                  Tab(child: Text('Photos', textAlign: TextAlign.center)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_tab == 0) _buildOverview(),
                  if (_tab == 1) _buildFacilities(context),
                  if (_openedPhotos)
                    Visibility(
                      key: const ValueKey('branch-gallery'),
                      visible: _tab == 2,
                      maintainState: true,
                      child: BranchMediaManager(
                        repository: widget.repository,
                        branch: _branch,
                        canEdit: widget.canEdit,
                        onUpdated: (updated) {
                          setState(() => _branch = {..._branch, ...updated});
                          widget.onBranchUpdated(_branch);
                        },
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

  Widget _buildOverview() {
    final metrics = {
      'Members': _branch['member_profiles_count'],
      'Trainers': _branch['trainer_profiles_count'],
      'Check-ins today': _branch['today_check_ins_count'],
    };
    final hours = [_branch['opening_time'], _branch['closing_time']]
        .map(_branchNonEmpty)
        .whereType<String>()
        .join(' – ');
    final daysOff = (_branch['weekly_off'] as List?)
        ?.map((day) => _dashboardTitleCase(day.toString()))
        .join(', ');
    final details = {
      'City': _branch['city'],
      'State': _branch['state'],
      'Pincode': _branch['pincode'],
      'Timezone': indiaTimeZone,
      'Opening hours': hours,
      'Weekly off': daysOff,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metrics.values.any((value) => value != null)) ...[
          TeamRosterSummary(metrics: metrics),
          const Divider(height: 1, color: AppColors.stroke),
          const SizedBox(height: 16),
        ],
        MemberSheetPanel(
          title: 'Location and hours',
          child: details.values.any((value) => _branchNonEmpty(value) != null)
              ? Column(
                  children: [
                    for (final entry in details.entries)
                      if (_branchNonEmpty(entry.value) case final value?)
                        _MemberProfileFact(label: entry.key, value: value),
                  ],
                )
              : const Text('No location or hours recorded.'),
        ),
      ],
    );
  }

  Widget _buildFacilities(BuildContext context) {
    final facilities = (_branch['facilities'] as List? ?? const [])
        .map((entry) => _branchNonEmpty(_recordMap(entry)['name']))
        .whereType<String>()
        .toList();
    if (facilities.isEmpty) {
      return const Center(child: Text('No facilities assigned.'));
    }
    return MemberSheetPanel(
      child: Column(
        children: [
          for (var index = 0; index < facilities.length; index++) ...[
            if (index > 0) const Divider(height: 16, color: AppColors.stroke),
            Row(
              children: [
                const AttendanceEntryIcon(icon: Icons.check_rounded),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    facilities[index],
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ],
            ),
          ],
        ],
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
    final now = indiaNow();
    final initial = tryParseIndiaDate(controller.text.trim()) ?? now;
    final picked = await showDatePicker(
      currentDate: indiaToday(),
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

class _MemberProfileRoute extends StatefulWidget {
  const _MemberProfileRoute({
    required this.memberId,
    required this.repository,
    required this.builder,
  });

  final int memberId;
  final AdminRepository repository;
  final Widget Function(Map<String, dynamic>, VoidCallback) builder;

  @override
  State<_MemberProfileRoute> createState() => _MemberProfileRouteState();
}

class _MemberProfileRouteState extends State<_MemberProfileRoute> {
  late Future<Map<String, dynamic>> _detail = _load();

  Future<Map<String, dynamic>> _load() async {
    final detail = await widget.repository.fetchMemberDetail(widget.memberId);
    final member = detail['member'] is Map
        ? _recordMap(detail['member'])
        : detail;
    if (attendanceRecordId(member['id']) != widget.memberId) {
      throw StateError('The member profile is unavailable.');
    }
    return {
      ...detail,
      'member': {...member, 'id': widget.memberId},
    };
  }

  void _reload() {
    if (!mounted) return;
    final request = _load();
    setState(() {
      _detail = request;
    });
  }

  @override
  Widget build(BuildContext context) => AttendanceSheetFrame(
    title: 'Member profile',
    dividerColor: AppColors.stroke,
    child: FutureBuilder<Map<String, dynamic>>(
      future: _detail,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_isPermissionError(snapshot.error!))
                const EmptyState(
                  title: 'Permission denied',
                  message:
                      'Your role does not have access to this member profile.',
                  icon: Icons.lock_outline_rounded,
                )
              else
                ErrorState(
                  message: userFacingError(snapshot.error!),
                  onRetry: _reload,
                ),
            ],
          );
        }
        if (snapshot.data case final detail?) {
          return widget.builder(detail, _reload);
        }
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              CircularProgressIndicator(),
              Text('Loading member profile…'),
            ],
          ),
        );
      },
    ),
  );
}

class _MemberDetailSheet extends StatefulWidget {
  const _MemberDetailSheet({
    required this.appUser,
    required this.detail,
    required this.repository,
    required this.onOpenForm,
    required this.onRefresh,
    this.onMutated,
  });

  final AppUser appUser;
  final Map<String, dynamic> detail;
  final AdminRepository repository;
  final Future<void> Function(
    _AdminFormType? type, {
    Map<String, dynamic>? prefill,
  })
  onOpenForm;
  final VoidCallback onRefresh;
  final VoidCallback? onMutated;

  @override
  State<_MemberDetailSheet> createState() => _MemberDetailSheetState();
}

class _MemberDetailSheetState extends State<_MemberDetailSheet> {
  int _tab = 0;
  AppUser get appUser => widget.appUser;
  AdminRepository get repository => widget.repository;
  VoidCallback? get onMutated => widget.onMutated;

  bool _canAny(List<String> permissions) {
    return _hasAnyAdminPermission(appUser, permissions);
  }

  Future<void> _assignTrainer(
    BuildContext context,
    int memberId,
    Map<String, dynamic> member,
    Map<String, dynamic> profile,
  ) async {
    final saved = await showMemberTrainerSheet(
      context,
      repository: repository,
      memberId: memberId,
      member: member,
      profile: profile,
    );
    if (!mounted || !saved) return;
    onMutated?.call();
    widget.onRefresh();
  }

  Future<void> _setMemberActive(
    BuildContext context,
    int memberId,
    String memberName,
    bool active,
  ) async {
    final action = active ? 'activate' : 'deactivate';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ConfirmationDialog(
        title: '${_dashboardTitleCase(action)} member',
        message: active
            ? 'Restore gym access for $memberName?'
            : 'Gym access for $memberName will be paused. You can reactivate the member later.',
        confirmLabel: _dashboardTitleCase(action),
        isDestructive: !active,
        icon: active
            ? Icons.person_add_alt_1_outlined
            : Icons.person_off_outlined,
        confirmAction: () => active
            ? repository.activateMember(memberId)
            : repository.deactivateMember(memberId),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    _completeMemberAction(
      context,
      'Member ${active ? 'activated' : 'deactivated'}.',
    );
  }

  Future<void> _removeMember(
    BuildContext context,
    int memberId,
    String memberName,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ConfirmationDialog(
        title: 'Remove member from gym?',
        message:
            '$memberName will lose access to this gym. Payment, attendance, and membership history will be kept.',
        confirmLabel: 'Remove member',
        isDestructive: true,
        icon: Icons.person_remove_outlined,
        confirmAction: () => repository.removeMemberFromGym(memberId),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    _completeMemberAction(
      context,
      'Member removed from this gym. History was retained.',
    );
  }

  void _completeMemberAction(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.of(context);
    onMutated?.call();
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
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
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
    final activityTimeline =
        (detail['activity_timeline'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();

    final memberId = attendanceRecordId(member['id'])!;
    final assignedTrainerId = (profile['assigned_trainer_user_id'] as num?)
        ?.toInt();
    final membershipStatus = profile['membership_status']?.toString() ?? '--';
    final membershipExpiry = _formatDate(profile['membership_expires_on']);
    final currentMembershipId = (member['current_membership_id'] as num?)
        ?.toInt();
    final appPresence = _recordMap(detail['member_app_presence']);
    final bluetoothPermission = _recordMap(appPresence['bluetooth_permission']);
    final consentItems =
        (_recordMap(detail['consent_state'])['items'] as List<dynamic>? ??
                const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
    final emergencyContactDisplay =
        [profile['emergency_contact_name'], profile['emergency_contact_phone']]
            .map((v) => v?.toString().trim() ?? '')
            .where((v) => v.isNotEmpty)
            .join(' • ');
    final lastSeenDisplay =
        appPresence['last_seen_at']?.toString().trim().isNotEmpty == true
        ? _formatDateTime(appPresence['last_seen_at'])
        : 'Never';

    final theme = Theme.of(context);
    final memberName = member['name']?.toString() ?? 'Member';
    return DefaultTabController(
      length: 3,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ColoredBox(
                  color: AppColors.surfaceMuted,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        AttendanceMemberAvatar(
                          member: member,
                          name: memberName,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              Text(
                                memberName,
                                style: theme.textTheme.headlineSmall,
                              ),
                              if (member['email'] case final String email)
                                Text(email, style: theme.textTheme.bodySmall),
                              StatusBadge(
                                label: _dashboardTitleCase(membershipStatus),
                                color: Color.lerp(
                                  AppColors.statusColor(membershipStatus),
                                  theme.colorScheme.onSurface,
                                  0.30,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_canAny(['member.manage', 'manage_members']))
                          IconButton(
                            tooltip: 'Edit member',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () async {
                              await widget.onOpenForm(
                                _AdminFormType.member,
                                prefill: member,
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: TabBar(
                    dividerColor: AppColors.stroke,
                    indicatorSize: TabBarIndicatorSize.label,
                    indicator: const UnderlineTabIndicator(
                      borderSide: BorderSide(
                        width: 2,
                        color: AppColors.primary,
                      ),
                    ),
                    labelColor: AppColors.primary,
                    unselectedLabelColor: AppColors.textSecondary,
                    onTap: (index) => setState(() => _tab = index),
                    tabs: const [
                      Tab(text: 'Profile'),
                      Tab(text: 'Activity'),
                      Tab(text: 'Manage'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(20),
            sliver: SliverList.list(
              children: [
                if (_tab == 0) ...[
                  MemberSheetPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Membership',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        _MemberProfileFact(label: 'Expiry date', value: membershipExpiry),
                        _MemberProfileFact(
                          label: 'Current membership',
                          value: currentMembershipId != null
                              ? '#$currentMembershipId'
                              : 'No active membership',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  MemberSheetPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Profile Snapshot',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        _MemberProfileFact(
                          label: 'Branch',
                          value:
                              detail['branch_name']?.toString() ??
                              _recordMap(
                                detail['branch'],
                              )['name']?.toString() ??
                              _recordMap(
                                profile['branch'],
                              )['name']?.toString() ??
                              profile['branch_name']?.toString() ??
                              (profile['branch_id'] != null
                                  ? 'Branch #${profile['branch_id']}'
                                  : '--'),
                        ),
                        _MemberProfileFact(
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
                        for (final field in {
                          'Fitness goal': profile['fitness_goal']?.toString(),
                          'Experience': profile['experience_level']?.toString(),
                          'Height': profile['height_cm'] == null
                              ? null
                              : '${profile['height_cm']} cm',
                          'Weight': profile['weight_kg'] == null
                              ? null
                              : '${profile['weight_kg']} kg',
                          'Medical notes': profile['medical_notes']?.toString(),
                          'Injury notes': profile['injury_notes']?.toString(),
                          'Emergency contact': emergencyContactDisplay,
                        }.entries)
                          if (field.value?.trim().isNotEmpty == true)
                            _MemberProfileFact(label: field.key, value: field.value!),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  MemberSheetPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Consent and app access',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 10),
                        _MemberProfileFact(
                          label: 'Gym Atlas app',
                          value:
                              appPresence['label']?.toString() ??
                              'Not reported',
                        ),
                        _MemberProfileFact(
                          label: 'Last app open',
                          value: lastSeenDisplay,
                        ),
                        _MemberProfileFact(
                          label: 'Known devices',
                          value: appPresence['device_count']?.toString() ?? '0',
                        ),
                        _MemberProfileFact(
                          label: 'Bluetooth permission',
                          value:
                              bluetoothPermission['label']?.toString() ??
                              'Awaiting app report',
                        ),
                        if (consentItems.isNotEmpty) ...[
                          const Divider(height: 22),
                          ...consentItems.map(
                            (consent) => _MemberProfileFact(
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
                  if (engagement.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    MemberSheetPanel(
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
                                value:
                                    engagement['category']?.toString() ?? '--',
                              ),
                              _MiniHighlight(
                                label: 'Attendance 30d',
                                value:
                                    '${engagement['attendance_last_30_days'] ?? 0}',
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
                ],
                if (_tab == 1) ...[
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
                                  item['change_summary']
                                          ?.toString()
                                          .isNotEmpty ==
                                      true
                                  ? item['change_summary'].toString()
                                  : (item['reason']?.toString().isNotEmpty ==
                                            true
                                        ? item['reason'].toString()
                                        : 'Activity recorded in the gym timeline'),
                              valueLabel:
                                  item['amount_label']?.toString().isNotEmpty ==
                                      true
                                  ? item['amount_label'].toString()
                                  : 'When',
                              value:
                                  item['amount_value']?.toString().isNotEmpty ==
                                      true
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
                      subtitle:
                          'Recent operational events tracked against this member.',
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
                      final workoutSummary = _recordMap(
                        detail['workout_summary'],
                      );
                      final recentSessions =
                          (detail['recent_workout_sessions']
                                      as List<dynamic>? ??
                                  const [])
                              .whereType<Map>()
                              .map((item) => Map<String, dynamic>.from(item))
                              .toList();
                      return MemberSheetPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Workout Summary & Recent Sessions',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 12),
                            if (workoutSummary.isEmpty &&
                                recentSessions.isEmpty)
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
                                    if (workoutSummary['workouts_this_week'] !=
                                        null)
                                      _MiniHighlight(
                                        label: 'This Week',
                                        value:
                                            '${workoutSummary['workouts_this_week']}',
                                      ),
                                    if (workoutSummary['active_plan_name']
                                            ?.toString()
                                            .isNotEmpty ==
                                        true)
                                      _MiniHighlight(
                                        label: 'Active Plan',
                                        value:
                                            workoutSummary['active_plan_name']
                                                .toString(),
                                      ),
                                  ],
                                ),
                                if (workoutSummary['last_workout_at'] !=
                                    null) ...[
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
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 8),
                                ...recentSessions.take(6).map((session) {
                                  final sessionTitle =
                                      session['title']?.toString() ??
                                      session['workout_name']?.toString() ??
                                      session['day_name']?.toString() ??
                                      session['plan_name']?.toString() ??
                                      _recordMap(
                                        session['plan'],
                                      )['name']?.toString() ??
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
                                        color: AppColors.surface.withValues(
                                          alpha: 0.5,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: AppColors.strokeStrong,
                                        ),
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
                                          if (status != null &&
                                              status.isNotEmpty)
                                            _InlineBadge(
                                              label: status.replaceAll(
                                                '_',
                                                ' ',
                                              ),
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
                ],
                if (_tab == 2)
                  MemberSheetPanel(
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_canAny(['member.manage', 'manage_members']))
                            _MemberManageAction(
                              label: member['is_active'] == true
                                  ? 'Deactivate Member'
                                  : 'Activate Member',
                              icon: member['is_active'] == true
                                  ? Icons.person_off_rounded
                                  : Icons.person_add_alt_1_rounded,
                              onPressed: () => _setMemberActive(
                                context,
                                memberId,
                                memberName,
                                member['is_active'] != true,
                              ),
                            ),
                          if (appUser.activeRole == 'gym_owner')
                            _MemberManageAction(
                              label: 'Remove from Gym',
                              icon: Icons.person_remove_rounded,
                              onPressed: () =>
                                  _removeMember(context, memberId, memberName),
                            ),
                          if (_canAny([
                            'attendance.manage',
                            'manage_attendance',
                          ]))
                            _MemberManageAction(
                              label: 'Manage Biometrics',
                              icon: Icons.fingerprint_rounded,
                              onPressed: () => showMemberBiometricEnrollment(
                                context,
                                repository: repository,
                                memberId: memberId,
                                onChanged: onMutated,
                              ),
                            ),
                          if (_canAny(['member.manage', 'manage_members']))
                            _MemberManageAction(
                              label: 'Assign Trainer',
                              icon: Icons.person_add_alt_1_rounded,
                              onPressed: () => _assignTrainer(
                                context,
                                memberId,
                                member,
                                profile,
                              ),
                            ),
                          if (_canAny(['membership.manage']))
                            _MemberManageAction(
                              label: 'Assign Membership',
                              icon: Icons.autorenew_rounded,
                              onPressed: () async {
                                await widget.onOpenForm(
                                  _AdminFormType.membershipAssign,
                                  prefill: {
                                    'member_id': memberId,
                                    'roster_member': {
                                      ...member,
                                      'member_profile': profile,
                                    },
                                    'branch_id': attendanceRecordId(
                                      profile['branch_id'] ?? member['branch_id'],
                                    ),
                                  },
                                );
                              },
                            ),
                          if (_canAny([
                            'payment.manage',
                            'payment.view',
                            'collect_payment',
                            'view_billing',
                          ]))
                            _MemberManageAction(
                              label: 'Collect',
                              icon: Icons.payments_rounded,
                              onPressed: () async {
                                await widget.onOpenForm(
                                  _AdminFormType.payment,
                                  prefill: {
                                    'member_id': memberId,
                                    if (currentMembershipId != null)
                                      'member_membership_id':
                                          currentMembershipId,
                                  },
                                );
                              },
                            ),
                          if (_canAny(['edit_custom_fee']))
                            _MemberManageAction(
                              label: 'Custom Fee',
                              icon: Icons.tune_rounded,
                              onPressed: () async {
                                await widget.onOpenForm(
                                  _AdminFormType.customFee,
                                  prefill: {
                                    'member_id': memberId,
                                    if (currentMembershipId != null)
                                      'member_membership_id':
                                          currentMembershipId,
                                  },
                                );
                              },
                            ),
                          if (_canAny([
                            'attendance.manage',
                            'manage_attendance',
                          ]))
                            _MemberManageAction(
                              label: 'Attendance',
                              icon: Icons.how_to_reg_rounded,
                              onPressed: () async {
                                await widget.onOpenForm(
                                  _AdminFormType.manualAttendance,
                                  prefill: {
                                    'gym_id':
                                        (profile['gym_id'] as num?)?.toInt() ??
                                        (member['gym_id'] as num?)?.toInt() ??
                                        repository.activeGymId,
                                    'branch_id':
                                        (profile['branch_id'] as num?)
                                            ?.toInt() ??
                                        (member['branch_id'] as num?)
                                            ?.toInt() ??
                                        repository.activeBranchId,
                                    'member_id': memberId,
                                    'notes': 'Front-desk manual check-in',
                                  },
                                );
                              },
                            ),
                          if (_canAny([
                            'announcement.manage',
                            'announcement.view',
                            'notification.manage',
                            'send_announcements',
                          ]))
                            _MemberManageAction(
                              label: 'Reminder',
                              icon: Icons.notifications_active_rounded,
                              onPressed: () => widget.onOpenForm(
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
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberProfileFact extends StatelessWidget {
  const _MemberProfileFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final field = Text(label, style: theme.bodySmall);
    final data = Text(value, style: theme.bodyMedium);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 246 || MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 3, children: [field, data]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: field),
              const SizedBox(width: 12),
              Expanded(flex: 3, child: data),
            ],
          );
        },
      ),
    );
  }
}

class _MemberManageAction extends StatelessWidget {
  const _MemberManageAction({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    leading: Icon(icon, size: 20, color: AppColors.textSecondary),
    title: Text(label),
    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
    onTap: onPressed,
  );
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
          return const MemberSheetPanel(
            child: LoadingState(label: 'Loading member activity...'),
          );
        }

        if (snapshot.hasError) {
          return MemberSheetPanel(
            child: ErrorState(
              message: userFacingError(snapshot.error!),
              onRetry: () {
                final request = _fetch();
                setState(() {
                  _future = request;
                });
              },
            ),
          );
        }

        final payments = snapshot.data?.$1 ?? const <Map<String, dynamic>>[];
        final attendance = snapshot.data?.$2 ?? const <Map<String, dynamic>>[];

        return Column(
          children: [
            MemberSheetPanel(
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
            MemberSheetPanel(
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
        borderRadius: BorderRadius.circular(20),
        color: Colors.white.withValues(alpha: 0.86),
        border: Border.all(color: AppColors.stroke.withValues(alpha: 0.72)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w900,
            ),
          ),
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
  final parsed = tryParseIndiaDate(value);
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
  final parsed = tryParseIndiaDate(value);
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
    return AppColors.primaryBright;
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
